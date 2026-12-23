--!strict
--[[
	================================================================================
	WavePreviewUI.luau — Carte d'Aperçu de la Prochaine Vague (GW2 Moderne 2026)
	================================================================================
	Rôle dans Brainrot Garden :
	  - Affiche en haut à droite sous le bouton `MenuButton` une carte ardoise sombre
	    repliable (`Panel_GW2_Steel`, zéro fond blanc) entre deux vagues avec la
	    palette `UIThemeAssets.GW2_COLORS` (`TextPrimary`, `TextSecondary`, `GoldText`,
	    `GreenText`, `RedText`, `CyanText`) :
	    * Le numéro de la prochaine vague et sa prime de victoire estimée
	    * La composition dynamique des 25 zombies attendus + badge Mini-Boss
	      (`ZombieTitanChantier`) et Boss (`ZombieBoss`)
	    * Le build dominant détecté et la ou les mutations zombies probables
	    * Un conseil concret de contre-stratégie appuyé sur `ZOMBIE_COUNTER_ADVICE`
	      (roster 21 plantes) et les mutations actives
	  - Se masque automatiquement en combat, devant un panneau modal ou lorsque le
	    tiroir `MenuDrawer` est déplié (`ctx.IsMenuDrawerOpen()`).
	  - Nettoie toutes ses connexions via `Trove`.
	================================================================================
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local SharedFolder = ReplicatedStorage:WaitForChild("Shared")
local Trove = (require :: any)(SharedFolder:WaitForChild("Trove"))
local GW2Components = (require :: any)(script.Parent:WaitForChild("GW2Components"))
local PetSimMenuTheme: any = (require :: any)(script.Parent:WaitForChild("PetSimMenuTheme"))

local WavePreviewUI = {}

export type ClientContext = {
	ScreenGui: ScreenGui,
	GameConfig: any?,
	UIHelpers: any,
	UISkinHelper: any?,
	UIThemeAssets: any?,
	GetState: () -> any,
	IsAnyModalOpen: () -> boolean,
	IsMenuDrawerOpen: (() -> boolean)?,
	OnMenuDrawerToggled: (((isOpen: boolean) -> ()) -> () -> ())?,
}

export type WavePreviewController = {
	Card: Frame,
	Refresh: () -> (),
	Open: () -> (),
	Close: () -> (),
	Toggle: () -> (),
	IsOpen: () -> boolean,
}

type GW2Palette = GW2Components.GW2Palette

-- Ordre de priorité tactique parmi les 25 zombies pour le conseil de contre intelligent
local ZOMBIE_COUNTER_PRIORITY: { string } = {
	"ZombieBoss",
	"ZombieTitanChantier",
	"ZombieMiroir",
	"ZombieFumee",
	"ZombieGigogne",
	"ZombieRuche",
	"ZombieTambour",
	"ZombieBarilTox",
	"ZombieBelier",
	"ZombieChefMetal",
	"ZombieCryo",
	"ZombieAspiCash",
	"ZombieCatapulte",
	"ZombieParkour",
	"ZombieInfirmier",
	"ZombieRoller",
	"ZombieInvoqueur",
	"ZombieVRGlitch",
	"ZombieBouclier",
	"ZombieConeTriple",
	"ZombieTresor",
	"ZombieSprinter",
	"ZombieCone",
	"ZombieBasique",
}

local function trimText(text: string, maxChars: number): string
	if #text <= maxChars then
		return text
	end
	return string.sub(text, 1, math.max(1, maxChars - 1)) .. "…"
end

function WavePreviewUI.Init(ctx: ClientContext): WavePreviewController
	local GameConfig = ctx.GameConfig or (require :: any)(SharedFolder:WaitForChild("GameConfig"))
	local UIHelpers = ctx.UIHelpers
	local UISkinHelper = ctx.UISkinHelper or (require :: any)(script.Parent:WaitForChild("UISkinHelper"))
	local UIThemeAssets = ctx.UIThemeAssets or (require :: any)(SharedFolder:WaitForChild("UIThemeAssets"))
	local ThemePalette = PetSimMenuTheme.GetPalette()
	local GW2: GW2Palette = GW2Components.GetPalette(UIThemeAssets)
	local _ = GW2
	local _ = UISkinHelper
	local addCorner = UIHelpers.addCorner
	local addPadding = UIHelpers.addPadding

	local cardTrove = Trove.new()
	local isManuallyOpen = false
	local isCollapsed = false

	-- Carte modale centrée d'Aperçu Vague (Pet Sim 99) : ouverte UNIQUEMENT sur demande via `☰ Menu`
	local WavePreviewCard = Instance.new("Frame")
	WavePreviewCard.Name = "WavePreviewCard"
	WavePreviewCard.AnchorPoint = Vector2.new(0.5, 0.5)
	WavePreviewCard.Position = UDim2.fromScale(0.5, 0.5)
	WavePreviewCard.Size = UDim2.fromScale(0.38, 0)
	WavePreviewCard.AutomaticSize = Enum.AutomaticSize.Y
	WavePreviewCard.BackgroundColor3 = ThemePalette.WindowTop
	WavePreviewCard.BackgroundTransparency = 0
	WavePreviewCard.Visible = false
	WavePreviewCard.ZIndex = 36
	WavePreviewCard.Parent = ctx.ScreenGui
	PetSimMenuTheme.ApplyPanelFrame(WavePreviewCard, {
		isCompact = true,
		cornerRadius = 16,
		strokeThickness = 3.2,
		withShadow = false,
	})

	cardTrove:Connect(WavePreviewCard.Destroying, function()
		cardTrove:Clean()
	end)

	local sizeConstraint = Instance.new("UISizeConstraint")
	sizeConstraint.MinSize = Vector2.new(240, 0)
	sizeConstraint.MaxSize = Vector2.new(330, 270)
	sizeConstraint.Parent = WavePreviewCard

	-- Adaptation responsive mobile (évite tout chevauchement sur écrans < 450 px de haut)
	local responsiveScale = Instance.new("UIScale")
	responsiveScale.Name = "ResponsiveScale"
	responsiveScale.Scale = 1
	responsiveScale.Parent = WavePreviewCard

	local wavePreviewAnimScale = Instance.new("UIScale")
	wavePreviewAnimScale.Name = "WavePreviewAnimScale"
	wavePreviewAnimScale.Scale = 1
	wavePreviewAnimScale.Parent = WavePreviewCard
	cardTrove:Add(function()
		if type(PetSimMenuTheme.SpringStop) == "function" then
			PetSimMenuTheme.SpringStop(wavePreviewAnimScale, "Scale")
		end
	end)

	local isCompactViewport = false
	local Content: Frame
	local contentPadding: UIPadding
	local AccentBar: Frame
	local TitleLabel: TextLabel
	local BonusLabel: TextLabel
	local ToggleBtn: TextButton
	local Body: Frame

	-- Carte modale centrée unifiée (Mobile ET PC) — zéro affichage automatique sur le HUD
	local function updateResponsivePreviewScale()
		local cam = Workspace.CurrentCamera
		local vpY = if cam and cam.ViewportSize.Y > 0 then cam.ViewportSize.Y else 1080
		isCompactViewport = vpY > 0 and vpY < 450
		local isLargeDesktop = vpY >= 1300

		if ToggleBtn and Body then
			ToggleBtn.Text = "X"
			Body.Visible = true
		end

		WavePreviewCard.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
		WavePreviewCard.BackgroundTransparency = 0

		if WavePreviewCard.Parent ~= ctx.ScreenGui then
			WavePreviewCard.Parent = ctx.ScreenGui
		end
		responsiveScale.Scale = 1
		WavePreviewCard.AnchorPoint = Vector2.new(0.5, 0.5)
		WavePreviewCard.Position = UDim2.fromScale(0.5, 0.5)
		WavePreviewCard.AutomaticSize = Enum.AutomaticSize.Y
		WavePreviewCard.Size = if isCompactViewport
			then UDim2.fromOffset(320, 0)
			elseif isLargeDesktop then UDim2.fromOffset(480, 0)
			else UDim2.fromOffset(380, 0)
		sizeConstraint.MinSize = if isCompactViewport then Vector2.new(300, 0) else Vector2.new(340, 0)
		sizeConstraint.MaxSize = if isCompactViewport
			then Vector2.new(350, 260)
			elseif isLargeDesktop then Vector2.new(520, 380)
			else Vector2.new(420, 320)
		if AccentBar then
			AccentBar.Visible = true
		end
		if contentPadding then
			contentPadding.PaddingTop = UDim.new(0, 12)
			contentPadding.PaddingBottom = UDim.new(0, 14)
			contentPadding.PaddingLeft = UDim.new(0, 14)
			contentPadding.PaddingRight = UDim.new(0, 14)
		end
		if ToggleBtn then
			ToggleBtn.Size = UDim2.fromOffset(26, 26)
		end
		if TitleLabel then
			TitleLabel.Size = UDim2.new(1, -110, 1, 0)
			TitleLabel.TextScaled = false
			TitleLabel.TextSize = if isCompactViewport then 13 else 15
			TitleLabel.TextTruncate = Enum.TextTruncate.AtEnd
		end
		if BonusLabel then
			BonusLabel.Position = UDim2.new(1, -32, 0.5, 0)
			BonusLabel.Size = UDim2.fromOffset(68, 20)
			BonusLabel.TextScaled = false
			BonusLabel.TextSize = if isCompactViewport then 12 else 13
			BonusLabel.TextTruncate = Enum.TextTruncate.None
		end
	end
	local camRef = Workspace.CurrentCamera
	if camRef then
		cardTrove:Connect(camRef:GetPropertyChangedSignal("ViewportSize"), updateResponsivePreviewScale)
	end

	-- Conteneur interne dédié au padding + layout afin que `__UISkinBg` couvre 100 % de la carte
	Content = Instance.new("Frame")
	Content.Name = "Content"
	Content.BackgroundTransparency = 1
	Content.Size = UDim2.fromScale(1, 0)
	Content.AutomaticSize = Enum.AutomaticSize.Y
	Content.ZIndex = 13
	Content.Parent = WavePreviewCard
	contentPadding = addPadding(Content, 12, 14, 14, 14)

	local rootLayout = Instance.new("UIListLayout")
	rootLayout.SortOrder = Enum.SortOrder.LayoutOrder
	rootLayout.Padding = UDim.new(0, 6)
	rootLayout.Parent = Content

	-- Liseré supérieur indiquant le niveau de menace (Boss / Mutations / Standard)
	AccentBar = Instance.new("Frame")
	AccentBar.Name = "WaveAccentBar"
	AccentBar.LayoutOrder = 0
	AccentBar.Size = UDim2.new(1, 0, 0, 5)
	AccentBar.BackgroundColor3 = ThemePalette.GreenAccent
	AccentBar.BorderSizePixel = 0
	AccentBar.ZIndex = 38
	AccentBar.Parent = Content
	addCorner(AccentBar, 3)

	-- En-tête : titre de vague, prime estimée et bouton fermer rouge dodu
	local Header = Instance.new("Frame")
	Header.Name = "WavePreviewHeader"
	Header.LayoutOrder = 1
	Header.BackgroundTransparency = 1
	Header.Size = UDim2.new(1, 0, 0, 30)
	Header.ZIndex = 38
	Header.Parent = Content

	TitleLabel = Instance.new("TextLabel")
	TitleLabel.Name = "WavePreviewTitleLabel"
	TitleLabel.BackgroundTransparency = 1
	TitleLabel.Position = UDim2.fromOffset(0, 0)
	TitleLabel.Size = UDim2.new(1, -110, 1, 0)
	TitleLabel.Font = Enum.Font.GothamBlack
	TitleLabel.TextSize = 15
	TitleLabel.TextXAlignment = Enum.TextXAlignment.Left
	TitleLabel.TextTruncate = Enum.TextTruncate.AtEnd
	TitleLabel.TextColor3 = ThemePalette.TextDark
	TitleLabel.Text = "Aperçu Vague 1"
	TitleLabel.ZIndex = 39
	TitleLabel.Parent = Header

	local titleTextConstraint = Instance.new("UITextSizeConstraint")
	titleTextConstraint.MinTextSize = 10
	titleTextConstraint.MaxTextSize = 16
	titleTextConstraint.Parent = TitleLabel

	BonusLabel = Instance.new("TextLabel")
	BonusLabel.Name = "WaveBonusLabel"
	BonusLabel.BackgroundTransparency = 1
	BonusLabel.AnchorPoint = Vector2.new(1, 0.5)
	BonusLabel.Position = UDim2.new(1, -38, 0.5, 0)
	BonusLabel.Size = UDim2.fromOffset(68, 20)
	BonusLabel.Font = Enum.Font.GothamBlack
	BonusLabel.TextSize = 13
	BonusLabel.TextXAlignment = Enum.TextXAlignment.Right
	BonusLabel.TextColor3 = ThemePalette.OrangeText
	BonusLabel.Text = "+50 $"
	BonusLabel.ZIndex = 39
	BonusLabel.Parent = Header

	local bonusTextConstraint = Instance.new("UITextSizeConstraint")
	bonusTextConstraint.MinTextSize = 9
	bonusTextConstraint.MaxTextSize = 14
	bonusTextConstraint.Parent = BonusLabel

	ToggleBtn = Instance.new("TextButton")
	ToggleBtn.Name = "WavePreviewToggleBtn"
	ToggleBtn.AnchorPoint = Vector2.new(1, 0.5)
	ToggleBtn.Position = UDim2.fromScale(1, 0.5)
	ToggleBtn.Size = UDim2.fromOffset(26, 26)
	ToggleBtn.ZIndex = 40
	ToggleBtn.Parent = Header
	PetSimMenuTheme.ApplyCloseButton(ToggleBtn, true)

	-- Corps repliable contenant composition, menace mutation et contre-conseil (sur cuve pastel)
	local BodyTray = Instance.new("Frame")
	BodyTray.Name = "WavePreviewBodyTray"
	BodyTray.LayoutOrder = 2
	BodyTray.Size = UDim2.fromScale(1, 0)
	BodyTray.AutomaticSize = Enum.AutomaticSize.Y
	BodyTray.ZIndex = 38
	BodyTray.Parent = Content
	PetSimMenuTheme.ApplyInsetTray(BodyTray, { cornerRadius = 11, strokeThickness = 1.8 })

	Body = Instance.new("Frame")
	Body.Name = "WavePreviewBody"
	Body.BackgroundTransparency = 1
	Body.Size = UDim2.fromScale(1, 0)
	Body.AutomaticSize = Enum.AutomaticSize.Y
	Body.ZIndex = 39
	Body.Parent = BodyTray
	addPadding(Body, 8, 10, 8, 10)

	local bodyLayout = Instance.new("UIListLayout")
	bodyLayout.SortOrder = Enum.SortOrder.LayoutOrder
	bodyLayout.Padding = UDim.new(0, 5)
	bodyLayout.Parent = Body

	local CompLabel = Instance.new("TextLabel")
	CompLabel.Name = "WaveCompLabel"
	CompLabel.LayoutOrder = 1
	CompLabel.BackgroundTransparency = 1
	CompLabel.Size = UDim2.fromScale(1, 0)
	CompLabel.AutomaticSize = Enum.AutomaticSize.Y
	CompLabel.TextWrapped = true
	CompLabel.TextTruncate = Enum.TextTruncate.AtEnd
	CompLabel.Font = Enum.Font.GothamBold
	CompLabel.TextSize = 11
	CompLabel.TextXAlignment = Enum.TextXAlignment.Left
	CompLabel.TextColor3 = ThemePalette.TextDark
	CompLabel.Text = ""
	CompLabel.ZIndex = 40
	CompLabel.Parent = Body

	local ThreatLabel = Instance.new("TextLabel")
	ThreatLabel.Name = "WaveThreatLabel"
	ThreatLabel.LayoutOrder = 2
	ThreatLabel.BackgroundTransparency = 1
	ThreatLabel.Size = UDim2.fromScale(1, 0)
	ThreatLabel.AutomaticSize = Enum.AutomaticSize.Y
	ThreatLabel.TextWrapped = true
	ThreatLabel.TextTruncate = Enum.TextTruncate.AtEnd
	ThreatLabel.Font = Enum.Font.GothamBlack
	ThreatLabel.TextSize = 11
	ThreatLabel.TextXAlignment = Enum.TextXAlignment.Left
	ThreatLabel.TextColor3 = ThemePalette.OrangeText
	ThreatLabel.Text = ""
	ThreatLabel.ZIndex = 40
	ThreatLabel.Parent = Body

	local CounterLabel = Instance.new("TextLabel")
	CounterLabel.Name = "WaveCounterLabel"
	CounterLabel.LayoutOrder = 3
	CounterLabel.BackgroundTransparency = 1
	CounterLabel.Size = UDim2.fromScale(1, 0)
	CounterLabel.AutomaticSize = Enum.AutomaticSize.Y
	CounterLabel.TextWrapped = true
	CounterLabel.TextTruncate = Enum.TextTruncate.AtEnd
	CounterLabel.Font = Enum.Font.GothamBold
	CounterLabel.TextSize = 11
	CounterLabel.TextXAlignment = Enum.TextXAlignment.Left
	CounterLabel.TextColor3 = ThemePalette.CyanText
	CounterLabel.Text = ""
	CounterLabel.ZIndex = 40
	CounterLabel.Parent = Body

	updateResponsivePreviewScale()

	local refreshPendingFn: (() -> ())? = nil
	cardTrove:Connect(ToggleBtn.MouseButton1Click, function()
		isManuallyOpen = false
		WavePreviewCard.Visible = false
		if refreshPendingFn then
			refreshPendingFn()
		end
	end)

	-- Résout dynamiquement le nom court d'un zombie parmi les 25 espèces de `GameConfig.ZOMBIES`
	local function resolveZombieDisplayName(zombieId: string, serverLabel: string?): string
		local zombiesMap = if typeof(GameConfig) == "table" then GameConfig.ZOMBIES else nil
		local zCfg = if typeof(zombiesMap) == "table" then zombiesMap[zombieId] else nil
		local rawName = if typeof(zCfg) == "table"
				and type(zCfg.name) == "string"
				and zCfg.name ~= ""
			then zCfg.name
			elseif type(serverLabel) == "string" and serverLabel ~= "" and serverLabel ~= zombieId then serverLabel
			else zombieId
		local shortName = string.gsub(rawName, "^Zombie%s+", "")
		return shortName
	end

	-- Résout un conseil de contre intelligent basé sur les 25 zombies + roster 21 plantes
	local function buildSmartCounterText(
		countsById: { [string]: number },
		mutations: { any },
		baseServerTip: string
	): string
		local priorityId: string? = nil
		for _, candidateId in ipairs(ZOMBIE_COUNTER_PRIORITY) do
			if (countsById[candidateId] or 0) > 0 then
				priorityId = candidateId
				break
			end
		end

		local adviceMap = if typeof(GameConfig) == "table" then GameConfig.ZOMBIE_COUNTER_ADVICE else nil
		local plantsMap = if typeof(GameConfig) == "table" then GameConfig.PLANTS else nil
		local advice = if priorityId and typeof(adviceMap) == "table" then adviceMap[priorityId] else nil

		local mutList: { string } = {}
		for _, m in ipairs(mutations) do
			if type(m) == "string" and m ~= "" then
				table.insert(mutList, m)
			end
		end

		if advice and priorityId and priorityId ~= "ZombieBasique" then
			local plantCfg = if typeof(plantsMap) == "table" and type(advice.speciesId) == "string"
				then plantsMap[advice.speciesId]
				else nil
			local plantName = if typeof(plantCfg) == "table" and type(plantCfg.name) == "string"
				then plantCfg.name
				else tostring(advice.speciesId or "Plante adaptée")
			local zombieName = resolveZombieDisplayName(priorityId, nil)
			local elemTag = if type(advice.element) == "string" and advice.element ~= ""
				then (" [" .. advice.element .. "]")
				else ""
			local rosterLine = string.format("🎯 %s%s vs %s", plantName, elemTag, zombieName)
			if #mutList > 0 and baseServerTip ~= "" then
				return trimText(
					string.format("%s • %s", baseServerTip, rosterLine),
					if isCompactViewport then 96 else 145
				)
			end
			local detailText = if type(advice.reasonText) == "string" and not isCompactViewport
				then (" — " .. advice.reasonText)
				else ""
			return trimText(rosterLine .. detailText, if isCompactViewport then 96 else 145)
		end

		if baseServerTip ~= "" then
			return trimText(baseServerTip, if isCompactViewport then 96 else 145)
		end
		return ""
	end

	-- N'affiche la carte QUE si l'utilisateur a cliqué « Aperçu Vague » dans `☰ Menu`
	local function refresh()
		local state = ctx.GetState()
		if
			not isManuallyOpen
			or typeof(state) ~= "table"
			or state.waveActive == true
			or state.gameOver == true
			or (ctx.IsMenuDrawerOpen ~= nil and ctx.IsMenuDrawerOpen() == true)
		then
			if typeof(state) == "table" and (state.waveActive == true or state.gameOver == true) then
				isManuallyOpen = false
			end
			WavePreviewCard.Visible = false
			return
		end

		local preview = state.nextWavePreview
		if typeof(preview) ~= "table" then
			WavePreviewCard.Visible = false
			return
		end

		local nextWave = math.max(1, math.floor(tonumber(preview.wave) or 1))
		local totalZombies = math.max(0, math.floor(tonumber(preview.totalZombies) or 0))
		local clearBonus = math.max(0, math.floor(tonumber(preview.clearBonus) or 50))
		local mutations = if typeof(preview.mutations) == "table" then preview.mutations else {}
		local hasMutations = #mutations > 0

		local countsById: { [string]: number } = {}
		local compParts: { string } = {}
		if typeof(preview.composition) == "table" then
			for _, item in ipairs(preview.composition) do
				if typeof(item) == "table" and (tonumber(item.count) or 0) > 0 then
					local zId = tostring(item.id or "")
					local cnt = math.floor(tonumber(item.count) or 0)
					if zId ~= "" then
						countsById[zId] = (countsById[zId] or 0) + cnt
					end
					local labelName = resolveZombieDisplayName(zId, if item.label then tostring(item.label) else nil)
					table.insert(compParts, string.format("%s ×%d", labelName, cnt))
				end
			end
		end

		local isBossWave = (preview.isBossWave == true) or ((countsById.ZombieBoss or 0) > 0)
		local hasMiniBoss = (preview.isMiniBossWave == true) or ((countsById.ZombieTitanChantier or 0) > 0)

		local isCompactPill = isCompactViewport and isCollapsed
		if isBossWave and hasMiniBoss then
			TitleLabel.Text = string.format("👑 BOSS + TITAN — V%d", nextWave)
		elseif isBossWave then
			TitleLabel.Text = if isCompactPill
				then string.format("👑 BOSS V%d", nextWave)
				else string.format("👑 BOSS — VAGUE %d", nextWave)
		elseif hasMiniBoss then
			TitleLabel.Text = if isCompactPill
				then string.format("🚜 TITAN V%d", nextWave)
				else string.format("🚜 MINI-BOSS — VAGUE %d", nextWave)
		else
			TitleLabel.Text = if isCompactPill
				then string.format("APERÇU V%d", nextWave)
				else string.format("APERÇU VAGUE %d", nextWave)
		end
		BonusLabel.Text = "+" .. UIHelpers.formatCash(clearBonus)

		if isBossWave then
			AccentBar.BackgroundColor3 = ThemePalette.SelectedBorder
			TitleLabel.TextColor3 = ThemePalette.OrangeText
		elseif hasMiniBoss then
			AccentBar.BackgroundColor3 = Color3.fromRGB(255, 168, 56)
			TitleLabel.TextColor3 = ThemePalette.OrangeText
		elseif hasMutations then
			AccentBar.BackgroundColor3 = ThemePalette.RedText
			TitleLabel.TextColor3 = ThemePalette.RedText
		else
			AccentBar.BackgroundColor3 = ThemePalette.GreenAccent
			TitleLabel.TextColor3 = ThemePalette.TextDark
		end

		local maxCompShown = if isCompactViewport then 4 else 6
		local compText: string
		if #compParts > maxCompShown then
			local shown: { string } = {}
			for idx = 1, maxCompShown do
				table.insert(shown, compParts[idx])
			end
			compText = string.format(
				"%d zombies : %s +%d types",
				totalZombies,
				table.concat(shown, " • "),
				#compParts - maxCompShown
			)
		else
			compText = string.format("%d zombies : %s", totalZombies, table.concat(compParts, " • "))
		end
		CompLabel.Text = trimText(compText, if isCompactViewport then 92 else 140)

		local mutSummary = tostring(preview.mutationSummary or "Aucune mutation")
		local domThreat = tostring(preview.dominantThreat or "")
		if hasMutations then
			ThreatLabel.TextColor3 = if isBossWave or hasMiniBoss then ThemePalette.OrangeText else ThemePalette.RedText
			local threatRaw = if domThreat ~= ""
				then string.format("Menace : %s → %s", domThreat, mutSummary)
				else string.format("Menace : %s", mutSummary)
			ThreatLabel.Text = trimText(threatRaw, if isCompactViewport then 84 else 120)
		else
			ThreatLabel.TextColor3 = ThemePalette.GreenText
			ThreatLabel.Text = trimText("Statut : " .. mutSummary, if isCompactViewport then 78 else 110)
		end

		local baseTip = tostring(preview.counterTip or "")
		local smartTip = buildSmartCounterText(countsById, mutations, baseTip)
		CounterLabel.Visible = smartTip ~= ""
		CounterLabel.Text = if smartTip ~= "" then ("Contre : " .. smartTip) else ""

		updateResponsivePreviewScale()
		Body.Visible = true
		WavePreviewCard.Visible = true
	end
	refreshPendingFn = refresh

	local function closePreview()
		isManuallyOpen = false
		if type(PetSimMenuTheme.SpringStop) == "function" then
			PetSimMenuTheme.SpringStop(wavePreviewAnimScale, "Scale")
		end
		wavePreviewAnimScale.Scale = 1
		WavePreviewCard.Visible = false
	end

	local function openPreview()
		local st = ctx.GetState()
		if typeof(st) ~= "table" or st.waveActive == true or st.gameOver == true then
			isManuallyOpen = false
			if type(PetSimMenuTheme.SpringStop) == "function" then
				PetSimMenuTheme.SpringStop(wavePreviewAnimScale, "Scale")
			end
			wavePreviewAnimScale.Scale = 1
			WavePreviewCard.Visible = false
			return
		end
		local wasVisible = WavePreviewCard.Visible
		isManuallyOpen = true
		isCollapsed = false
		refresh()
		if not wasVisible and WavePreviewCard.Visible then
			if type(PetSimMenuTheme.AnimatePopoverOpen) == "function" then
				PetSimMenuTheme.AnimatePopoverOpen(wavePreviewAnimScale)
			end
		end
	end

	local function togglePreview()
		if isManuallyOpen and WavePreviewCard.Visible then
			closePreview()
		else
			openPreview()
		end
	end

	return {
		Card = WavePreviewCard,
		Refresh = refresh,
		Open = openPreview,
		Close = closePreview,
		Toggle = togglePreview,
		IsOpen = function(): boolean
			return isManuallyOpen and WavePreviewCard.Visible
		end,
	}
end

return WavePreviewUI

--!strict
--[[
	================================================================================
	QuestsUI.luau — Fenêtre des Quêtes & Succès « PvZ GW2 Moderne 2026 »
	================================================================================
	Rôle de ce module :
	  1. Afficher le panneau central "QUÊTES & SUCCÈS" habillé en GW2 Moderne 2026
	     (`Panel_GW2_Steel`, `sliceScale = 0.50`, feuilles PvZ discrètes en haut à
	     gauche, ruban titre `Header_GW2_Slate` centré à `Y = -6`, bouton fermer
	     `38×38` encastré à l'intérieur du coin haut-droit), 100 % débranchable via
	     `UIThemeAssets.USE_SKIN_ASSETS = true / false`.
	  2. Aligner sur une même barre sous-en-tête (`Y = 50`, `36 px`) le bandeau
	     `Reset UTC` à gauche (`ApplyInsetSkin`) et les 2 onglets à droite
	     (`"Gold"` + `TextOnGold` actif, `"Slate"` + `TextPrimary` inactif) :
	     - "Journalières (UTC)" : les 3 quêtes du jour (reset à minuit UTC).
	     - "Succès de Ferme"    : les 5 objectifs permanents à long terme.
	  3. Afficher chaque objectif dans une cuve `ApplyInsetSkin` (`Y = 94` à
	     `Height - 16`, marges `X = 20`) sur carte sombre `ApplySlotSkin(card, canClaim)`
	     (`Slot_GW2_Slate` en cours, `Slot_GW2_Gold` prête à réclamer avec encres
	     sombres lisibles et bouton vert `"Green"` `"Réclamer"`), piste sombre
	     `SlateDeep` + barre verte `GW2.GreenBg`, récompense dorée `GW2.GoldText`
	     + icône `Hud/BrainCash` dans une pilule sombre dédiée. Zéro fond blanc !
	  4. Mettre à jour proprement la pastille `ctx.QuestsBadge` via `UpdateBadge`
	     et envoyer l'événement sécurisé `ClaimQuestReward` au serveur.
	================================================================================
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local SharedFolder = ReplicatedStorage:WaitForChild("Shared")
local Trove = (require :: any)(SharedFolder:WaitForChild("Trove"))
local DefaultUIThemeAssets = (require :: any)(SharedFolder:WaitForChild("UIThemeAssets"))
local DefaultUISkinHelper = (require :: any)(script.Parent:WaitForChild("UISkinHelper"))
local GW2Components = (require :: any)(script.Parent:WaitForChild("GW2Components"))
local PetSimMenuTheme: any = (require :: any)(script.Parent:WaitForChild("PetSimMenuTheme"))
local AudioManager = (require :: any)(script.Parent:WaitForChild("AudioManager"))

export type QuestsUIContext = {
	ScreenGui: ScreenGui,
	QuestsBadge: GuiObject?,
	GameConfig: any,
	UIHelpers: any,
	UISkinHelper: any?,
	UIThemeAssets: any?,
	Remotes: { [string]: RemoteEvent? }?,
	GetState: () -> any,
	CloseAllPanels: () -> (),
	ShowToast: (message: string, accentColor: Color3?, duration: number?) -> (),
}

type GW2Palette = GW2Components.GW2Palette

local SLOT_SLATE_TINT = GW2Components.SLOT_SLATE_TINT
local GOLD_CARD_BODY_INK = GW2Components.GOLD_CARD_BODY_INK
local COLOR_GREEN_STROKE = GW2Components.COLOR_GREEN_STROKE

local QuestsUI = {}

-- Retire tout emoji potentiellement cassé dans les textes de quêtes (U+1FAD8)
local function sanitizeText(raw: string): string
	local cleaned = string.gsub(raw, "\u{1FAD8}", "")
	cleaned = string.gsub(cleaned, "^%s+", "")
	return cleaned
end

-- Fonction d'initialisation appelée une seule fois par GardenClient au démarrage.
-- Crée toute l'interface du panneau Quêtes et retourne `{ Panel, Refresh, UpdateBadge }`.
function QuestsUI.Init(ctx: QuestsUIContext)
	local ScreenGui = ctx.ScreenGui
	local UIHelpers = ctx.UIHelpers
	local UISkinHelper = ctx.UISkinHelper or DefaultUISkinHelper
	local UIThemeAssets = ctx.UIThemeAssets or DefaultUIThemeAssets
	local COLORS = UIHelpers.COLORS
	local ThemePalette = PetSimMenuTheme.GetPalette()
	local GW2: GW2Palette = GW2Components.GetPalette(UIThemeAssets)
	local _ = GW2
	local _ = SLOT_SLATE_TINT
	local _ = GOLD_CARD_BODY_INK
	local _ = COLOR_GREEN_STROKE
	local Remotes = ctx.Remotes or {}
	local ClaimQuestRewardRemote = Remotes.ClaimQuestReward

	local panelTrove = Trove.new()
	local isAlive = true
	panelTrove:Add(function()
		isAlive = false
	end)

	-- Onglet actif par défaut ("daily" = Quêtes du jour, "achievement" = Succès permanents)
	local activeTab: "daily" | "achievement" = "daily"
	-- Horloge locale de référence pour décompter le temps restant jusqu'au reset UTC
	local resetDeadlineClock: number? = nil
	-- Dernière référence `st.quests` reçue du serveur (évite de réinitialiser le timer sur un delta partiel ou changement d'onglet)
	local lastQuestsRef: any = nil
	-- Indique que la liste doit être synchronisée dès la prochaine ouverture
	local panelDirty: boolean = true

	-- Ajoute un contour contextuel net autour d'un texte (jamais Border)
	local function addTextStroke(label: TextLabel, color: Color3, thickness: number, transparency: number): UIStroke
		return PetSimMenuTheme.AddTextStroke(label, color, thickness, transparency)
	end

	-- Crée un label enfant dédié sur un TextButton (`btn.Text = ""`) pour contrôler
	-- proprement les variantes Pet Sim 99 (`Gold` / `InactiveTab` / `Green` / `Muted`).
	local function attachButtonLabel(
		btn: TextButton,
		text: string,
		minSize: number,
		maxSize: number,
		zIndex: number
	): (TextLabel, UIStroke)
		btn.Text = ""
		local lbl = Instance.new("TextLabel")
		lbl.Name = "ButtonLabel"
		lbl.BackgroundTransparency = 1
		lbl.BorderSizePixel = 0
		lbl.AnchorPoint = Vector2.new(0.5, 0.5)
		lbl.Position = UDim2.fromScale(0.5, 0.5)
		lbl.Size = UDim2.fromScale(0.88, 0.72)
		lbl.Font = Enum.Font.GothamBlack
		lbl.TextScaled = true
		lbl.TextColor3 = ThemePalette.TextDark
		lbl.Text = text
		lbl.Active = false
		lbl.Selectable = false
		lbl.ZIndex = zIndex
		lbl.Parent = btn
		PetSimMenuTheme.AddTextConstraint(lbl, minSize, maxSize)
		local stroke = PetSimMenuTheme.AddTextStroke(lbl, ThemePalette.InkBorder, 1.8, 0.08)
		stroke.Enabled = false
		return lbl, stroke
	end

	-- ========================================================================
	-- SECTION 1 : CADRE PRINCIPAL PET SIMULATOR 99 (Crème lumineux + contour net)
	-- ========================================================================
	local QuestsPanel = Instance.new("Frame")
	QuestsPanel.Name = "QuestsPanel"
	QuestsPanel.AnchorPoint = Vector2.new(0.5, 0.5)
	QuestsPanel.Position = UDim2.fromScale(0.5, 0.5)
	QuestsPanel.Size = UDim2.fromScale(0.84, 0.80)
	QuestsPanel.BackgroundColor3 = ThemePalette.WindowTop
	QuestsPanel.BackgroundTransparency = 0
	QuestsPanel.ClipsDescendants = false
	QuestsPanel.Visible = false
	QuestsPanel.ZIndex = 20
	QuestsPanel.Parent = ScreenGui
	PetSimMenuTheme.ApplyPanelFrame(QuestsPanel, { isCompact = false, cornerRadius = 18, strokeThickness = 3.5 })

	panelTrove:Connect(QuestsPanel.Destroying, function()
		panelTrove:Clean()
	end)

	-- Contrainte de taille pour rester lisible sur téléphone comme sur écran 1080p
	local QuestsSizeConstraint = Instance.new("UISizeConstraint")
	QuestsSizeConstraint.MaxSize = Vector2.new(900, 600)
	QuestsSizeConstraint.MinSize = Vector2.new(320, 300)
	QuestsSizeConstraint.Parent = QuestsPanel

	-- ========================================================================
	-- SECTION 2 : RUBAN TITRE BOMBÉ « EMERALD » & BOUTON `X` ENCASTRÉ (`38×38`)
	-- ========================================================================
	local QuestsHeader = Instance.new("Frame")
	QuestsHeader.Name = "QuestsHeader"
	QuestsHeader.AnchorPoint = Vector2.new(0.5, 0)
	QuestsHeader.Position = UDim2.new(0.5, 0, 0, -6)
	QuestsHeader.Size = UDim2.new(0.50, 0, 0, 48)
	QuestsHeader.BackgroundColor3 = ThemePalette.WindowTop
	QuestsHeader.ZIndex = 24
	QuestsHeader.Parent = QuestsPanel

	local HeaderSizeConstraint = Instance.new("UISizeConstraint")
	HeaderSizeConstraint.MinSize = Vector2.new(200, 44)
	HeaderSizeConstraint.MaxSize = Vector2.new(340, 50)
	HeaderSizeConstraint.Parent = QuestsHeader

	local QuestsTitle = Instance.new("TextLabel")
	QuestsTitle.Name = "QuestsTitle"
	QuestsTitle.BackgroundTransparency = 1
	QuestsTitle.AnchorPoint = Vector2.new(0.5, 0.5)
	QuestsTitle.Position = UDim2.fromScale(0.5, 0.5)
	QuestsTitle.Size = UDim2.fromScale(0.86, 0.68)
	QuestsTitle.Font = Enum.Font.GothamBlack
	QuestsTitle.TextScaled = true
	QuestsTitle.TextXAlignment = Enum.TextXAlignment.Center
	QuestsTitle.TextColor3 = ThemePalette.TextWhite
	QuestsTitle.Text = "QUÊTES & SUCCÈS"
	QuestsTitle.ZIndex = 26
	QuestsTitle.Parent = QuestsHeader

	PetSimMenuTheme.ApplyHeaderRibbon(QuestsHeader, QuestsTitle, "Emerald", {
		isCompact = false,
		attachLeaves = true,
		minTextSize = 14,
		maxTextSize = 22,
	})

	local TitleConstraint = QuestsTitle:FindFirstChildOfClass("UITextSizeConstraint") :: UITextSizeConstraint

	-- Bouton fermer `38×38` strictement encastré à l'intérieur du coin haut-droit
	local QuestsCloseBtn = Instance.new("TextButton")
	QuestsCloseBtn.Name = "QuestsCloseBtn"
	QuestsCloseBtn.AnchorPoint = Vector2.new(1, 0)
	QuestsCloseBtn.Position = UDim2.new(1, -14, 0, 12)
	QuestsCloseBtn.Size = UDim2.fromOffset(38, 38)
	QuestsCloseBtn.ZIndex = 26
	QuestsCloseBtn.Parent = QuestsPanel
	PetSimMenuTheme.ApplyCloseButton(QuestsCloseBtn, false)

	-- ========================================================================
	-- SECTION 3 : BARRE SOUS-EN-TÊTE ALIGNÉE (RESET UTC + 2 ONGLETS PET SIM)
	-- ========================================================================
	local QuestsSubHeaderBar = Instance.new("Frame")
	QuestsSubHeaderBar.Name = "QuestsSubHeaderBar"
	QuestsSubHeaderBar.Position = UDim2.fromOffset(20, 50)
	QuestsSubHeaderBar.Size = UDim2.new(1, -40, 0, 36)
	QuestsSubHeaderBar.BackgroundTransparency = 1
	QuestsSubHeaderBar.ZIndex = 21
	QuestsSubHeaderBar.Parent = QuestsPanel

	-- Pilule lumineuse du compte à rebours UTC alignée à gauche sur le même axe Y que les onglets
	local QuestsResetBar = Instance.new("Frame")
	QuestsResetBar.Name = "QuestsResetBar"
	QuestsResetBar.Position = UDim2.fromOffset(0, 0)
	QuestsResetBar.Size = UDim2.new(0.32, -6, 1, 0)
	QuestsResetBar.BackgroundColor3 = ThemePalette.SkyPillBg
	QuestsResetBar.BorderSizePixel = 0
	QuestsResetBar.ZIndex = 22
	QuestsResetBar.Parent = QuestsSubHeaderBar
	PetSimMenuTheme.ApplyInsetTray(QuestsResetBar, {
		cornerRadius = 999,
		strokeThickness = 2.2,
		bgColor = ThemePalette.SkyPillBg,
		bgBottomColor = ThemePalette.InsetBg,
		borderColor = ThemePalette.SkyPillBorder,
	})

	local QuestsResetLabel = Instance.new("TextLabel")
	QuestsResetLabel.Name = "QuestsResetLabel"
	QuestsResetLabel.BackgroundTransparency = 1
	QuestsResetLabel.Position = UDim2.fromOffset(10, 2)
	QuestsResetLabel.Size = UDim2.new(1, -20, 1, -4)
	QuestsResetLabel.Font = Enum.Font.GothamBlack
	QuestsResetLabel.TextScaled = true
	QuestsResetLabel.TextXAlignment = Enum.TextXAlignment.Center
	QuestsResetLabel.TextColor3 = ThemePalette.TextDark
	QuestsResetLabel.Text = "Reset UTC : --h --m"
	QuestsResetLabel.ZIndex = 23
	QuestsResetLabel.Parent = QuestsResetBar

	local ResetTextConstraint = Instance.new("UITextSizeConstraint")
	ResetTextConstraint.MinTextSize = 9
	ResetTextConstraint.MaxTextSize = 12
	ResetTextConstraint.Parent = QuestsResetLabel

	local TabDailyQuestsBtn = Instance.new("TextButton")
	TabDailyQuestsBtn.Name = "TabDailyQuestsBtn"
	TabDailyQuestsBtn.Position = UDim2.new(0.32, 2, 0, 0)
	TabDailyQuestsBtn.Size = UDim2.new(0.34, -5, 1, 0)
	TabDailyQuestsBtn.AutoButtonColor = false
	TabDailyQuestsBtn.ZIndex = 22
	TabDailyQuestsBtn.Parent = QuestsSubHeaderBar
	local dailyTabLabel, dailyTabStroke = attachButtonLabel(TabDailyQuestsBtn, "Journalières (UTC)", 10, 13, 25)

	local TabAchievementsBtn = Instance.new("TextButton")
	TabAchievementsBtn.Name = "TabAchievementsBtn"
	TabAchievementsBtn.Position = UDim2.new(0.66, 3, 0, 0)
	TabAchievementsBtn.Size = UDim2.new(0.34, -3, 1, 0)
	TabAchievementsBtn.AutoButtonColor = false
	TabAchievementsBtn.ZIndex = 22
	TabAchievementsBtn.Parent = QuestsSubHeaderBar
	local achTabLabel, achTabStroke = attachButtonLabel(TabAchievementsBtn, "Succès de Ferme", 10, 13, 25)

	-- ========================================================================
	-- SECTION 4 : CUVE ENCASTRÉE PASTEL & ZONE DÉFILANTE (`Y = 94`)
	-- ========================================================================
	local QuestsScrollTray = Instance.new("Frame")
	QuestsScrollTray.Name = "QuestsScrollTray"
	QuestsScrollTray.Position = UDim2.fromOffset(20, 94)
	QuestsScrollTray.Size = UDim2.new(1, -40, 1, -110)
	QuestsScrollTray.BackgroundColor3 = ThemePalette.InsetBg
	QuestsScrollTray.ZIndex = 21
	QuestsScrollTray.Parent = QuestsPanel
	PetSimMenuTheme.ApplyInsetTray(QuestsScrollTray, { cornerRadius = 14, strokeThickness = 2.2 })

	-- Adapte la fenêtre, le ruban titre et les marges sur mobile compact (`800×360` / `vpY < 450`)
	local function updateQuestsResponsiveLayout()
		local cam = Workspace.CurrentCamera
		local vpY = if cam and cam.ViewportSize.Y > 0 then cam.ViewportSize.Y else ScreenGui.AbsoluteSize.Y
		local guiH = ScreenGui.AbsoluteSize.Y
		local isUltraCompact = (vpY > 0 and vpY < 390) or (guiH > 0 and guiH <= 290)
		local isCompactViewport = (vpY > 0 and vpY < 450) or (guiH > 0 and guiH <= 320)
		local isLargeDesktop = vpY >= 1300
		local closeSz = if isUltraCompact then 36 elseif isCompactViewport then 44 else 40

		if isCompactViewport then
			QuestsPanel.Position = UDim2.fromScale(0.5, 0.5)
			QuestsPanel.Size = UDim2.fromScale(0.95, 0.94)
			QuestsSizeConstraint.MinSize = Vector2.new(300, 248)
			QuestsSizeConstraint.MaxSize = Vector2.new(900, 600)
			QuestsHeader.AnchorPoint = Vector2.new(0.5, 0)
			QuestsHeader.Position = UDim2.new(0.5, 0, 0, 4)
			QuestsHeader.Size = UDim2.new(0.46, 0, 0, if isUltraCompact then 30 else 34)
			HeaderSizeConstraint.MinSize = Vector2.new(150, 28)
			TitleConstraint.MinTextSize = 12
			TitleConstraint.MaxTextSize = 16
			QuestsCloseBtn.Size = UDim2.fromOffset(closeSz, closeSz)
			QuestsCloseBtn.Position = UDim2.new(1, -10, 0, 4)
			local subY = if isUltraCompact then 44 else 52
			local subH = if isUltraCompact then 30 else 34
			QuestsSubHeaderBar.Position = UDim2.fromOffset(12, subY)
			QuestsSubHeaderBar.Size = UDim2.new(1, -24, 0, subH)
			local trayY = subY + subH + 4
			QuestsScrollTray.Position = UDim2.fromOffset(12, trayY)
			QuestsScrollTray.Size = UDim2.new(1, -24, 1, -(trayY + 8))
		else
			QuestsPanel.Position = UDim2.fromScale(0.5, 0.5)
			QuestsPanel.Size = UDim2.fromScale(0.84, 0.80)
			QuestsSizeConstraint.MinSize = Vector2.new(320, 300)
			QuestsSizeConstraint.MaxSize = if isLargeDesktop then Vector2.new(1080, 720) else Vector2.new(900, 600)
			QuestsHeader.AnchorPoint = Vector2.new(0.5, 0)
			QuestsHeader.Position = UDim2.new(0.5, 0, 0, -6)
			QuestsHeader.Size = UDim2.new(0.50, 0, 0, 48)
			HeaderSizeConstraint.MinSize = Vector2.new(200, 44)
			TitleConstraint.MinTextSize = 14
			TitleConstraint.MaxTextSize = 22
			QuestsCloseBtn.Size = UDim2.fromOffset(closeSz, closeSz)
			QuestsCloseBtn.Position = UDim2.new(1, -14, 0, 12)
			QuestsSubHeaderBar.Position = UDim2.fromOffset(20, 56)
			QuestsSubHeaderBar.Size = UDim2.new(1, -40, 0, 36)
			QuestsScrollTray.Position = UDim2.fromOffset(20, 100)
			QuestsScrollTray.Size = UDim2.new(1, -40, 1, -116)
		end
	end
	updateQuestsResponsiveLayout()
	panelTrove:Connect(ScreenGui:GetPropertyChangedSignal("AbsoluteSize"), updateQuestsResponsiveLayout)
	local camInit = Workspace.CurrentCamera
	if camInit then
		panelTrove:Connect(camInit:GetPropertyChangedSignal("ViewportSize"), updateQuestsResponsiveLayout)
	end

	-- ScrollingFrame enfant de la cuve (jamais de UIPadding/UIListLayout direct sur cible UISkinHelper)
	local QuestsScroll = Instance.new("ScrollingFrame")
	QuestsScroll.Name = "QuestsScroll"
	QuestsScroll.Position = UDim2.fromOffset(4, 4)
	QuestsScroll.Size = UDim2.new(1, -8, 1, -8)
	QuestsScroll.BackgroundTransparency = 1
	QuestsScroll.BorderSizePixel = 0
	QuestsScroll.ScrollBarThickness = 6
	QuestsScroll.ScrollBarImageColor3 = ThemePalette.InsetBorder
	QuestsScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	QuestsScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
	QuestsScroll.ZIndex = 22
	QuestsScroll.Parent = QuestsScrollTray
	UIHelpers.addPadding(QuestsScroll, 8, 8, 10, 8)

	local QuestsLayout = Instance.new("UIListLayout")
	QuestsLayout.Name = "QuestsLayout"
	QuestsLayout.SortOrder = Enum.SortOrder.LayoutOrder
	QuestsLayout.Padding = UDim.new(0, 8)
	QuestsLayout.Parent = QuestsScroll

	-- ========================================================================
	-- SECTION 5 : FONCTIONS DE MISE À JOUR (Pastille, Timer, Onglets, Cartes)
	-- ========================================================================

	-- Met à jour la pastille rouge sur le bouton Quêtes/Menu du HUD.
	-- Si readyCount > 0, la pastille s'allume avec le nombre de primes prêtes.
	local function updateBadge(readyCount: number?)
		local badge = ctx.QuestsBadge
		if not badge then
			return
		end
		local count = math.max(0, math.floor(tonumber(readyCount) or 0))
		badge.Visible = count > 0
		local countLbl = badge:FindFirstChild("Count")
		if countLbl and countLbl:IsA("TextLabel") then
			countLbl.Text = if count > 9 then "9+" else tostring(count)
		end
	end

	-- Formate et rafraîchit le texte du compte à rebours avant le reset UTC.
	local function updateResetLabelText()
		local st = ctx.GetState()
		local qState = if typeof(st) == "table" then st.quests else nil
		local remaining = 0
		if resetDeadlineClock then
			remaining = math.max(0, math.ceil(resetDeadlineClock - os.clock()))
		elseif typeof(qState) == "table" and typeof(qState.secondsUntilReset) == "number" then
			remaining = math.max(0, math.floor(qState.secondsUntilReset))
		end

		if remaining <= 0 then
			QuestsResetLabel.Text = "Reset UTC : Actif"
			return
		end
		local hours = math.floor(remaining / 3600)
		local mins = math.floor((remaining % 3600) / 60)
		QuestsResetLabel.Text = string.format("Reset UTC : %02dh %02dm", hours, mins)
	end

	-- Applique le style Pet Sim 99 des 2 onglets (`"Gold"` actif, `"InactiveTab"` inactif)
	local function updateTabsVisuals()
		local isDaily = (activeTab == "daily")

		if isDaily then
			PetSimMenuTheme.ApplyChunkyButton(TabDailyQuestsBtn, "Gold", {
				label = dailyTabLabel,
				cornerRadius = 11,
				strokeThickness = 2.4,
				enableBounce = true,
			})
			dailyTabLabel.Font = Enum.Font.GothamBlack
			dailyTabStroke.Enabled = false

			PetSimMenuTheme.ApplyChunkyButton(TabAchievementsBtn, "InactiveTab", {
				label = achTabLabel,
				cornerRadius = 11,
				strokeThickness = 2.2,
				enableBounce = true,
			})
			achTabLabel.Font = Enum.Font.GothamBold
			achTabStroke.Enabled = false
		else
			PetSimMenuTheme.ApplyChunkyButton(TabDailyQuestsBtn, "InactiveTab", {
				label = dailyTabLabel,
				cornerRadius = 11,
				strokeThickness = 2.2,
				enableBounce = true,
			})
			dailyTabLabel.Font = Enum.Font.GothamBold
			dailyTabStroke.Enabled = false

			PetSimMenuTheme.ApplyChunkyButton(TabAchievementsBtn, "Gold", {
				label = achTabLabel,
				cornerRadius = 11,
				strokeThickness = 2.4,
				enableBounce = true,
			})
			achTabLabel.Font = Enum.Font.GothamBlack
			achTabStroke.Enabled = false
		end
	end

	type QuestCardHandle = {
		key: string,
		category: "daily" | "achievement",
		questId: string,
		card: Frame,
		titleLbl: TextLabel,
		descLbl: TextLabel,
		rewardPill: Frame,
		rewardPillStroke: UIStroke,
		cashIcon: GuiObject,
		rewardLbl: TextLabel,
		partsIcon: GuiObject,
		partsLbl: TextLabel,
		progressBg: Frame,
		progressBgStroke: UIStroke,
		progressFill: Frame,
		progressText: TextLabel,
		claimBtn: TextButton,
		claimLbl: TextLabel,
		claimStroke: UIStroke,
		progress: number,
		target: number,
		claimed: boolean,
		isReadyToClaim: boolean,
		lastSkinReady: boolean?,
		lastBtnMode: string?,
	}

	local cardHandles: { [string]: QuestCardHandle } = {}

	local emptyQuestsLabel = Instance.new("TextLabel")
	emptyQuestsLabel.Name = "EmptyQuestsLabel"
	emptyQuestsLabel.BackgroundTransparency = 1
	emptyQuestsLabel.Size = UDim2.new(1, 0, 0, 48)
	emptyQuestsLabel.Font = Enum.Font.GothamBold
	emptyQuestsLabel.TextSize = 13
	emptyQuestsLabel.TextColor3 = ThemePalette.TextMuted
	emptyQuestsLabel.Text = "Synchronisation des quêtes avec le serveur..."
	emptyQuestsLabel.Visible = false
	emptyQuestsLabel.ZIndex = 23
	emptyQuestsLabel.Parent = QuestsScroll

	-- Crée une carte persistante de quête/succès (réutilisée en place sans Destroy/Instance.new à chaque mise à jour)
	local function createQuestCardHandle(qId: string, category: "daily" | "achievement"): QuestCardHandle
		local key = category .. ":" .. qId

		local card = Instance.new("Frame")
		card.Name = "QuestCard_" .. qId
		card.Size = UDim2.new(1, -4, 0, 104)
		card.BackgroundColor3 = ThemePalette.CardTop
		card.ZIndex = 23
		card.Parent = QuestsScroll

		-- Conteneur interne dédié aux marges (compatible décorations Pet Sim)
		local content = Instance.new("Frame")
		content.Name = "Content"
		content.BackgroundTransparency = 1
		content.Size = UDim2.fromScale(1, 1)
		content.ZIndex = 24
		content.Parent = card
		UIHelpers.addPadding(content, 10, 14, 12, 14)

		local titleLbl = Instance.new("TextLabel")
		titleLbl.Name = "Title"
		titleLbl.BackgroundTransparency = 1
		-- Largeur plafonnée à <= 0.40 (0.39) pour ne jamais chevaucher le bloc récompense
		titleLbl.Size = UDim2.new(0.39, -4, 0, 22)
		titleLbl.Font = Enum.Font.GothamBlack
		titleLbl.TextSize = 14
		titleLbl.TextXAlignment = Enum.TextXAlignment.Left
		titleLbl.TextTruncate = Enum.TextTruncate.AtEnd
		titleLbl.TextColor3 = ThemePalette.TextDark
		titleLbl.ZIndex = 25
		titleLbl.Parent = content

		-- Pilule dorée lumineuse garantissant un contraste ultra net + icônes PNG
		local rewardPill = Instance.new("Frame")
		rewardPill.Name = "RewardGroup"
		rewardPill.AnchorPoint = Vector2.new(1, 0)
		rewardPill.Position = UDim2.new(0.67, -8, 0, -1)
		rewardPill.Size = UDim2.fromOffset(0, 24)
		rewardPill.AutomaticSize = Enum.AutomaticSize.X
		rewardPill.BackgroundColor3 = ThemePalette.GoldPillBg
		rewardPill.BorderSizePixel = 0
		rewardPill.ZIndex = 25
		rewardPill.Parent = content
		UIHelpers.addCorner(rewardPill, 999)
		local rewardPillStroke = UIHelpers.addStroke(rewardPill, ThemePalette.GoldPillBorder, 1.8, 0)
		UIHelpers.addPadding(rewardPill, 0, 8, 0, 8)

		local rewardLayout = Instance.new("UIListLayout")
		rewardLayout.FillDirection = Enum.FillDirection.Horizontal
		rewardLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
		rewardLayout.VerticalAlignment = Enum.VerticalAlignment.Center
		rewardLayout.SortOrder = Enum.SortOrder.LayoutOrder
		rewardLayout.Padding = UDim.new(0, 4)
		rewardLayout.Parent = rewardPill

		local cashIcon = UISkinHelper.CreateIcon("Hud", "BrainCash", {
			name = "BrainCashIcon",
			size = UDim2.fromOffset(16, 16),
			layoutOrder = 1,
			zIndex = 26,
			parent = rewardPill,
		})

		local rewardLbl = Instance.new("TextLabel")
		rewardLbl.Name = "Reward"
		rewardLbl.LayoutOrder = 2
		rewardLbl.BackgroundTransparency = 1
		rewardLbl.AutomaticSize = Enum.AutomaticSize.X
		rewardLbl.Size = UDim2.fromOffset(0, 20)
		rewardLbl.Font = Enum.Font.GothamBlack
		rewardLbl.TextSize = 12
		rewardLbl.TextXAlignment = Enum.TextXAlignment.Right
		rewardLbl.TextColor3 = ThemePalette.TextDark
		rewardLbl.Text = "+0 $"
		rewardLbl.ZIndex = 26
		rewardLbl.Parent = rewardPill

		local partsIcon = UISkinHelper.CreateIcon("Hud", "OrganParts", {
			name = "OrganPartsIcon",
			size = UDim2.fromOffset(16, 16),
			layoutOrder = 3,
			zIndex = 26,
			parent = rewardPill,
		})

		local partsLbl = Instance.new("TextLabel")
		partsLbl.Name = "OrganPartsReward"
		partsLbl.LayoutOrder = 4
		partsLbl.BackgroundTransparency = 1
		partsLbl.AutomaticSize = Enum.AutomaticSize.X
		partsLbl.Size = UDim2.fromOffset(0, 20)
		partsLbl.Font = Enum.Font.GothamBlack
		partsLbl.TextSize = 12
		partsLbl.TextXAlignment = Enum.TextXAlignment.Right
		partsLbl.TextColor3 = ThemePalette.CyanText
		partsLbl.Text = "+0"
		partsLbl.ZIndex = 26
		partsLbl.Parent = rewardPill

		local descLbl = Instance.new("TextLabel")
		descLbl.Name = "Description"
		descLbl.BackgroundTransparency = 1
		descLbl.Position = UDim2.fromOffset(0, 25)
		descLbl.Size = UDim2.new(0.67, -8, 0, 18)
		descLbl.Font = Enum.Font.GothamBold
		descLbl.TextSize = 11
		descLbl.TextXAlignment = Enum.TextXAlignment.Left
		descLbl.TextTruncate = Enum.TextTruncate.AtEnd
		descLbl.TextColor3 = ThemePalette.TextBody
		descLbl.ZIndex = 25
		descLbl.Parent = content

		-- Piste de progression pastel ciel + barre de remplissage verte vive
		local progressBg = Instance.new("Frame")
		progressBg.Name = "ProgressBarBg"
		progressBg.Position = UDim2.fromOffset(0, 50)
		progressBg.Size = UDim2.new(0.67, -8, 0, 24)
		progressBg.BackgroundColor3 = ThemePalette.InsetBg
		progressBg.BorderSizePixel = 0
		progressBg.ClipsDescendants = true
		progressBg.ZIndex = 25
		progressBg.Parent = content
		UIHelpers.addCorner(progressBg, 10)
		local progressBgStroke = UIHelpers.addStroke(progressBg, ThemePalette.InsetBorder, 1.8, 0)

		local progressFill = Instance.new("Frame")
		progressFill.Name = "ProgressBarFill"
		progressFill.Size = UDim2.fromScale(0, 1)
		progressFill.BackgroundColor3 = ThemePalette.GreenAccent
		progressFill.BorderSizePixel = 0
		progressFill.ZIndex = 26
		progressFill.Parent = progressBg
		UIHelpers.addCorner(progressFill, 10)

		local progressText = Instance.new("TextLabel")
		progressText.Name = "ProgressText"
		progressText.BackgroundTransparency = 1
		progressText.Size = UDim2.fromScale(1, 1)
		progressText.Font = Enum.Font.GothamBlack
		progressText.TextSize = 11
		progressText.TextColor3 = ThemePalette.TextWhite
		progressText.Text = "0 / 1"
		progressText.ZIndex = 27
		progressText.Parent = progressBg
		addTextStroke(progressText, ThemePalette.InkBorder, 1.8, 0.08)

		-- Bouton statut/action aligné à droite (`"Green"` si prête, `"InactiveTab"` / `"Muted"` sinon)
		local claimBtn = Instance.new("TextButton")
		claimBtn.Name = "ClaimQuestBtn"
		claimBtn.AnchorPoint = Vector2.new(1, 0.5)
		claimBtn.Position = UDim2.fromScale(1, 0.5)
		claimBtn.Size = UDim2.new(0.30, 0, 0, 46)
		claimBtn.AutoButtonColor = false
		claimBtn.ZIndex = 25
		claimBtn.Parent = content
		local claimLbl, claimStroke = attachButtonLabel(claimBtn, "", 10, 14, 28)

		local handle: QuestCardHandle = {
			key = key,
			category = category,
			questId = qId,
			card = card,
			titleLbl = titleLbl,
			descLbl = descLbl,
			rewardPill = rewardPill,
			rewardPillStroke = rewardPillStroke,
			cashIcon = cashIcon,
			rewardLbl = rewardLbl,
			partsIcon = partsIcon,
			partsLbl = partsLbl,
			progressBg = progressBg,
			progressBgStroke = progressBgStroke,
			progressFill = progressFill,
			progressText = progressText,
			claimBtn = claimBtn,
			claimLbl = claimLbl,
			claimStroke = claimStroke,
			progress = 0,
			target = 1,
			claimed = false,
			isReadyToClaim = false,
			lastSkinReady = nil,
			lastBtnMode = nil,
		}

		panelTrove:Connect(claimBtn.MouseButton1Click, function()
			if handle.claimed then
				return
			end
			AudioManager.PlayUI("Click")
			if handle.isReadyToClaim then
				if ClaimQuestRewardRemote then
					ClaimQuestRewardRemote:FireServer(handle.category, handle.questId)
				end
			else
				ctx.ShowToast(
					string.format("⏳ Objectif en cours (%d / %d).", handle.progress, handle.target),
					COLORS.AccentBlue,
					1.8
				)
			end
		end)

		cardHandles[key] = handle
		return handle
	end

	-- Met à jour en place une carte de quête ou de succès sans destruction inutile
	local function patchQuestCard(
		entry: { [string]: any },
		orderIndex: number,
		category: "daily" | "achievement"
	): string
		local qId = tostring(entry.id or "")
		local key = category .. ":" .. qId
		local handle = cardHandles[key] or createQuestCardHandle(qId, category)

		local titleText = sanitizeText(tostring(entry.title or "Objectif"))
		local descText = sanitizeText(tostring(entry.description or ""))
		local iconText = sanitizeText(tostring(entry.icon or "🎯"))
		local target = math.max(1, tonumber(entry.target) or 1)
		local progress = math.clamp(math.floor(tonumber(entry.progress) or 0), 0, target)
		local reward = math.max(0, math.floor(tonumber(entry.reward) or 0))
		local organPartsReward =
			math.max(0, math.floor(tonumber(entry.organPartsReward or entry.rewardOrganParts or entry.organParts) or 0))
		local claimed = (entry.claimed == true)
		local canClaim = (entry.canClaim == true)
		local isReadyToClaim = canClaim and not claimed
		local ratio = math.clamp(progress / target, 0, 1)

		handle.progress = progress
		handle.target = target
		handle.claimed = claimed
		handle.isReadyToClaim = isReadyToClaim

		handle.card.LayoutOrder = orderIndex
		handle.card.Visible = true

		local skinState = if isReadyToClaim then "ready" elseif claimed then "claimed" else "normal"
		if handle.lastSkinReady ~= (skinState :: any) then
			handle.lastSkinReady = skinState :: any
			PetSimMenuTheme.ApplyCardStyle(handle.card, {
				isSelected = isReadyToClaim,
				accentColor = if claimed then ThemePalette.GreenAccent else nil,
				cornerRadius = 12,
				strokeThickness = if isReadyToClaim then 3.0 else 2.4,
			})
			handle.titleLbl.TextColor3 = ThemePalette.TextDark
			handle.descLbl.TextColor3 = ThemePalette.TextBody
			local strokeColor = if isReadyToClaim
				then ThemePalette.SelectedBorder
				elseif claimed then ThemePalette.GreenAccent
				else ThemePalette.GoldPillBorder
			handle.rewardPillStroke.Color = strokeColor
			handle.progressBgStroke.Color = if isReadyToClaim
				then ThemePalette.SelectedBorder
				else ThemePalette.InsetBorder
		end

		local fullTitle = if iconText ~= "" then string.format("%s %s", iconText, titleText) else titleText
		if handle.titleLbl.Text ~= fullTitle then
			handle.titleLbl.Text = fullTitle
		end
		if handle.descLbl.Text ~= descText then
			handle.descLbl.Text = descText
		end

		local showCash = (reward > 0 or organPartsReward <= 0)
		handle.cashIcon.Visible = showCash
		handle.rewardLbl.Visible = showCash
		if showCash then
			local cashText = string.format("+%s", UIHelpers.formatCash(reward))
			if handle.rewardLbl.Text ~= cashText then
				handle.rewardLbl.Text = cashText
			end
		end

		local showParts = organPartsReward > 0
		handle.partsIcon.Visible = showParts
		handle.partsLbl.Visible = showParts
		if showParts then
			local partsText = string.format("+%d", organPartsReward)
			if handle.partsLbl.Text ~= partsText then
				handle.partsLbl.Text = partsText
			end
		end

		handle.progressFill.Size = UDim2.fromScale(ratio, 1)
		local progText = string.format("%d / %d", progress, target)
		if handle.progressText.Text ~= progText then
			handle.progressText.Text = progText
		end

		local nextBtnMode = if claimed then "claimed" elseif isReadyToClaim then "ready" else "progress"
		if handle.lastBtnMode ~= nextBtnMode then
			handle.lastBtnMode = nextBtnMode
			if nextBtnMode == "claimed" then
				handle.claimBtn.Active = false
				PetSimMenuTheme.ApplyChunkyButton(handle.claimBtn, "Muted", {
					label = handle.claimLbl,
					text = "Réclamé",
					cornerRadius = 12,
					strokeThickness = 2.2,
					enableBounce = false,
				})
				handle.claimLbl.Font = Enum.Font.GothamBlack
				handle.claimLbl.TextColor3 = ThemePalette.TextWhite
				handle.claimStroke.Enabled = true
			elseif nextBtnMode == "ready" then
				handle.claimBtn.Active = true
				PetSimMenuTheme.ApplyChunkyButton(handle.claimBtn, "Green", {
					label = handle.claimLbl,
					text = "Réclamer",
					cornerRadius = 12,
					strokeThickness = 2.6,
					enableBounce = true,
				})
				handle.claimLbl.Font = Enum.Font.GothamBlack
				handle.claimStroke.Enabled = true
			else
				handle.claimBtn.Active = true
				PetSimMenuTheme.ApplyChunkyButton(handle.claimBtn, "InactiveTab", {
					label = handle.claimLbl,
					text = "En cours",
					cornerRadius = 12,
					strokeThickness = 2.2,
					enableBounce = true,
				})
				handle.claimLbl.Font = Enum.Font.GothamBold
				handle.claimLbl.TextColor3 = ThemePalette.TextBody
				handle.claimStroke.Enabled = false
			end
		end

		return key
	end

	-- Rafraîchit la liste en place selon l'onglet choisi ("daily" ou "achievement")
	-- et synchronise la pastille de notification sur le HUD sans reconstruire si fermé.
	local function refreshQuestsPanel()
		local st = ctx.GetState() or {}
		local questsState = if typeof(st) == "table" then st.quests else nil

		if typeof(questsState) == "table" then
			-- Ne réinitialise l'horloge UTC que si un nouveau payload serveur `quests` est arrivé
			if questsState ~= lastQuestsRef then
				lastQuestsRef = questsState
				if typeof(questsState.secondsUntilReset) == "number" then
					resetDeadlineClock = os.clock() + math.max(0, questsState.secondsUntilReset)
				end
			end
			updateBadge(questsState.readyCount)
		else
			lastQuestsRef = nil
			updateBadge(0)
		end

		if not QuestsPanel.Visible then
			panelDirty = true
			return
		end

		panelDirty = false
		updateTabsVisuals()
		updateResetLabelText()

		local items = if typeof(questsState) == "table"
			then (if activeTab == "daily" then questsState.daily else questsState.achievements)
			else nil

		if typeof(items) ~= "table" or #items == 0 then
			emptyQuestsLabel.Visible = true
			for _, handle in pairs(cardHandles) do
				handle.card.Visible = false
			end
			return
		end

		emptyQuestsLabel.Visible = false
		local visibleKeys: { [string]: boolean } = {}

		for index, entry in ipairs(items) do
			if typeof(entry) == "table" then
				local key = patchQuestCard(entry, index, activeTab)
				visibleKeys[key] = true
			end
		end

		-- Masque les cartes de l'autre onglet et supprime uniquement d'anciennes cartes du même onglet retirées au reset
		for key, handle in pairs(cardHandles) do
			if not visibleKeys[key] then
				if handle.category == activeTab then
					handle.card:Destroy()
					cardHandles[key] = nil
				else
					handle.card.Visible = false
				end
			end
		end
	end

	-- Connexions des boutons d'onglets et de fermeture (nettoyées par Trove)
	panelTrove:Connect(QuestsCloseBtn.MouseButton1Click, function()
		AudioManager.PlayUI("Close")
		ctx.CloseAllPanels()
	end)

	panelTrove:Connect(TabDailyQuestsBtn.MouseButton1Click, function()
		AudioManager.PlayUI("Tab")
		if activeTab == "daily" and not panelDirty then
			return
		end
		activeTab = "daily"
		refreshQuestsPanel()
	end)

	panelTrove:Connect(TabAchievementsBtn.MouseButton1Click, function()
		AudioManager.PlayUI("Tab")
		if activeTab == "achievement" and not panelDirty then
			return
		end
		activeTab = "achievement"
		refreshQuestsPanel()
	end)

	-- Style initial des onglets dès la création
	updateTabsVisuals()

	-- Petite boucle légère rafraîchissant le timer UTC quand le panneau est affiché
	panelTrove:Add(task.spawn(function()
		while isAlive and QuestsPanel.Parent do
			task.wait(10)
			if isAlive and QuestsPanel.Visible then
				updateResetLabelText()
			end
		end
	end))

	return {
		Panel = QuestsPanel,
		Refresh = refreshQuestsPanel,
		UpdateBadge = updateBadge,
	}
end

return QuestsUI

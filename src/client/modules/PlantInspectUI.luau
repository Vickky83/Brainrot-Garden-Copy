--!strict
--[[
	============================================================================
	PlantInspectUI.luau — Carte d'inspection et d'amélioration locale (Étape 15)
	============================================================================
	Rôle de ce module :
	1. Afficher une carte flottante ("PlantInspectCard") en bas à droite de
	   l'écran lorsque le joueur inspecte une plante posée sur sa parcelle
	   (via l'outil 🔍 Inspecter, Clic Droit sur PC, ou appui long sur mobile).
	2. Présenter en temps réel les statistiques complètes de la plante :
	   - Nom, coordonnées (ligne, colonne), rareté et compteur d'améliorations locales
	   - Points de vie actuels / max avec barre de vie colorée
	   - Puissance offensive (Dégâts, Cadence, DPS) et/ou Récolte solaire
	   - Statut actif (🚿 Arrosée avec compte à rebours, ✨ Engrais restant, Standard)
	   - Génétique active (🧬 Élément et ✨ Trait Spécial)
	3. Permettre d'améliorer directement sur la case les 4 gènes numériques
	   ("Degats", "Cadence", "Vitalite", "Rendement") en envoyant le Remote
	   `UpgradePlacedPlant` au serveur, sans avoir à déterrer la plante.
	4. Mettre à jour automatiquement l'affichage quand le serveur renvoie un
	   nouveau snapshot sur `InspectPlant`, ou fermer la carte si `closed == true`
	   (plante déterrée ou détruite par un zombie).
]]

-- ============================================================================
-- TYPES STRICT LUAU (Contrats d'interface & données serveur)
-- ============================================================================

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local SharedFolder = ReplicatedStorage:WaitForChild("Shared")
local Trove = (require :: any)(SharedFolder:WaitForChild("Trove"))
local PetSimMenuTheme: any = (require :: any)(script.Parent:WaitForChild("PetSimMenuTheme"))
local AudioManager = (require :: any)(script.Parent:WaitForChild("AudioManager"))

export type UpgradeSlotKey = "Degats" | "Cadence" | "Vitalite" | "Rendement"

export type UpgradeSlotInfo = {
	level: number?,
	cost: number?,
	diffText: string?,
	isMaxed: boolean?,
}

export type InspectSnapshot = {
	closed: boolean?,
	plotId: number?,
	row: number?,
	col: number?,
	plantId: string?,
	secondaryId: string?,
	displayName: string?,
	rarity: string?,
	category: string?,
	role: string?,
	hp: number?,
	maxHp: number?,
	canShoot: boolean?,
	canFarm: boolean?,
	damage: number?,
	fireRate: number?,
	shotsPerVolley: number?,
	dps: number?,
	harvestValue: number?,
	harvestInterval: number?,
	harvestReady: boolean?,
	wateredRemaining: number?,
	fertilizerCharges: number?,
	element: string?,
	trait: string?,
	localUpgrades: number | { [string]: number }?,
	dna: { [string]: any }?,
	organs: { [string]: string }?,
	upgrades: { [string]: UpgradeSlotInfo }?,
}

export type PlantInspectContext = {
	ScreenGui: ScreenGui,
	GameConfig: any,
	GeneticsSystem: any,
	UIHelpers: any,
	Remotes: { [string]: RemoteEvent? }?,
	GetState: () -> any,
	ShowToast: (message: string, accentColor: Color3?, duration: number?) -> (),
}

export type PlantInspectHandle = {
	Panel: Frame,
	Close: () -> (),
	IsOpen: () -> boolean,
	UpdateCash: (cash: number) -> (),
	RefreshJuiceButton: () -> (),
}

type UpgradeSlotMeta = {
	key: UpgradeSlotKey,
	label: string,
	icon: string,
	defaultOrganIcon: string,
	defaultOrganLabel: string,
}

type UpgradeRowRefs = {
	row: Frame,
	infoLabel: TextLabel,
	upgradeBtn: TextButton,
	cost: number,
	isMaxed: boolean,
}

-- Liste ordonnée des 4 emplacements améliorables directement sur la parcelle
local UPGRADE_SLOTS: { UpgradeSlotMeta } = {
	{
		key = "Degats",
		label = "Dégâts",
		icon = "⚔️",
		defaultOrganIcon = "🗣️",
		defaultOrganLabel = "Tête",
	},
	{
		key = "Cadence",
		label = "Cadence",
		icon = "⚡",
		defaultOrganIcon = "🍃",
		defaultOrganLabel = "Membres",
	},
	{
		key = "Vitalite",
		label = "Vitalité",
		icon = "💚",
		defaultOrganIcon = "🪵",
		defaultOrganLabel = "Tige",
	},
	{
		key = "Rendement",
		label = "Rendement",
		icon = "🌾",
		defaultOrganIcon = "🪴",
		defaultOrganLabel = "Base",
	},
}

local INSPECT_ACCENT = Color3.fromRGB(42, 168, 232)
local MAXED_BTN_COLOR = Color3.fromRGB(54, 210, 74)

local PlantInspectUI = {}

--[[
	Point d'entrée appelé une seule fois par GardenClient au démarrage.
	Construit toute l'interface de la carte d'inspection dans `ctx.ScreenGui`,
	connecte les événements serveur (`InspectPlant`) et retourne les méthodes
	publiques permettant au reste du client de piloter la carte.
]]
function PlantInspectUI.Init(ctx: PlantInspectContext): PlantInspectHandle
	local ScreenGui = ctx.ScreenGui
	local UIHelpers = ctx.UIHelpers
	local COLORS = UIHelpers.COLORS
	local ThemePalette = PetSimMenuTheme.GetPalette()
	local _ = INSPECT_ACCENT
	local _ = MAXED_BTN_COLOR
	local Remotes = ctx.Remotes or {}
	local InspectPlantRemote = Remotes.InspectPlant
	local UpgradePlacedPlantRemote = Remotes.UpgradePlacedPlant
	local TriggerJuiceBoostRemote = Remotes.TriggerJuiceBoost

	-- État interne conservé tant que la carte est ouverte
	local uiTrove = Trove.new()
	local currentInspectData: InspectSnapshot? = nil
	local currentCash = 0
	local wateredDeadlineClock: number? = nil
	local wateredTickerToken = 0

	-- ========================================================================
	-- SECTION 1 : CADRE PRINCIPAL PET SIM 99 DE LA CARTE D'INSPECTION
	-- ========================================================================
	local PlantInspectCard = Instance.new("Frame")
	PlantInspectCard.Name = "PlantInspectCard"
	PlantInspectCard.AnchorPoint = Vector2.new(1, 1)
	PlantInspectCard.Position = UDim2.new(1, -14, 1, -104)
	PlantInspectCard.Size = UDim2.fromOffset(338, 326)
	PlantInspectCard.BackgroundColor3 = ThemePalette.WindowTop
	PlantInspectCard.BackgroundTransparency = 0
	PlantInspectCard.Visible = false
	PlantInspectCard.ZIndex = 18
	PlantInspectCard.Parent = ScreenGui
	uiTrove:Add(PlantInspectCard)
	PetSimMenuTheme.ApplyPanelFrame(PlantInspectCard, {
		isCompact = true,
		cornerRadius = 16,
		strokeThickness = 3.0,
		withShadow = false,
	})

	-- Contrainte responsive pour rester compact sur mobile (`< 360 px`) et lisible sur PC
	local cardSizeConstraint = Instance.new("UISizeConstraint")
	cardSizeConstraint.MinSize = Vector2.new(280, 270)
	cardSizeConstraint.MaxSize = Vector2.new(365, 350)
	cardSizeConstraint.Parent = PlantInspectCard

	local cardResponsiveScale = Instance.new("UIScale")
	cardResponsiveScale.Name = "ResponsiveScale"
	cardResponsiveScale.Scale = 1
	cardResponsiveScale.Parent = PlantInspectCard

	local function updateResponsiveInspectCard()
		local cam = Workspace.CurrentCamera
		local vpY = if cam and cam.ViewportSize.Y > 0 then cam.ViewportSize.Y else ScreenGui.AbsoluteSize.Y
		local guiH = ScreenGui.AbsoluteSize.Y
		if (vpY > 0 and vpY < 390) or (guiH > 0 and guiH <= 290) then
			cardResponsiveScale.Scale = 0.66
			cardSizeConstraint.MinSize = Vector2.new(260, 240)
			PlantInspectCard.Size = UDim2.fromOffset(310, 276)
			PlantInspectCard.AnchorPoint = Vector2.new(0, 0.5)
			PlantInspectCard.Position = UDim2.new(0, 68, 0.52, 0)
		elseif vpY > 0 and vpY < 450 then
			cardResponsiveScale.Scale = 0.84
			cardSizeConstraint.MinSize = Vector2.new(280, 260)
			PlantInspectCard.Size = UDim2.fromOffset(320, 290)
			PlantInspectCard.AnchorPoint = Vector2.new(0, 0.5)
			PlantInspectCard.Position = UDim2.new(0, 68, 0.54, 0)
		elseif vpY > 0 and vpY < 640 then
			cardResponsiveScale.Scale = 0.90
			cardSizeConstraint.MinSize = Vector2.new(280, 270)
			PlantInspectCard.Size = UDim2.fromOffset(338, 328)
			PlantInspectCard.AnchorPoint = Vector2.new(1, 1)
			PlantInspectCard.Position = UDim2.new(1, -12, 1, -96)
		elseif vpY >= 1300 then
			cardResponsiveScale.Scale = 1.16
			cardSizeConstraint.MinSize = Vector2.new(280, 270)
			PlantInspectCard.Size = UDim2.fromOffset(338, 328)
			PlantInspectCard.AnchorPoint = Vector2.new(1, 1)
			PlantInspectCard.Position = UDim2.new(1, -18, 1, -112)
		else
			cardResponsiveScale.Scale = 1
			cardSizeConstraint.MinSize = Vector2.new(280, 270)
			PlantInspectCard.Size = UDim2.fromOffset(338, 328)
			PlantInspectCard.AnchorPoint = Vector2.new(1, 1)
			PlantInspectCard.Position = UDim2.new(1, -14, 1, -104)
		end
	end

	updateResponsiveInspectCard()
	local camInit = Workspace.CurrentCamera
	if camInit then
		uiTrove:Connect(camInit:GetPropertyChangedSignal("ViewportSize"), updateResponsiveInspectCard)
	end
	uiTrove:Connect(ScreenGui:GetPropertyChangedSignal("AbsoluteSize"), updateResponsiveInspectCard)
	uiTrove:Connect(PlantInspectCard.Destroying, function()
		uiTrove:Clean()
	end)

	-- ========================================================================
	-- SECTION 2 : EN-TÊTE « SKY » (Nom, Coordonnées, Badge Rareté & Fermer)
	-- ========================================================================
	local InspectHeader = Instance.new("Frame")
	InspectHeader.Name = "InspectHeader"
	InspectHeader.Position = UDim2.fromOffset(6, 6)
	InspectHeader.Size = UDim2.new(1, -12, 0, 48)
	InspectHeader.ZIndex = 19
	InspectHeader.Parent = PlantInspectCard
	PetSimMenuTheme.ApplyHeaderRibbon(InspectHeader, nil, "Sky", {
		isCompact = true,
		cornerRadius = 11,
		strokeThickness = 2.2,
	})

	local InspectTitleLabel = Instance.new("TextLabel")
	InspectTitleLabel.Name = "InspectTitleLabel"
	InspectTitleLabel.BackgroundTransparency = 1
	InspectTitleLabel.Position = UDim2.fromOffset(10, 4)
	InspectTitleLabel.Size = UDim2.new(1, -56, 0, 20)
	InspectTitleLabel.Font = Enum.Font.GothamBlack
	InspectTitleLabel.TextSize = 13
	InspectTitleLabel.TextXAlignment = Enum.TextXAlignment.Left
	InspectTitleLabel.TextTruncate = Enum.TextTruncate.AtEnd
	InspectTitleLabel.TextColor3 = ThemePalette.TextWhite
	InspectTitleLabel.Text = "🔍 Plante (1, 1)"
	InspectTitleLabel.ZIndex = 22
	InspectTitleLabel.Parent = InspectHeader
	PetSimMenuTheme.AddTextStroke(InspectTitleLabel, ThemePalette.InkBorder, 1.6, 0.08)

	local InspectBadgeLabel = Instance.new("TextLabel")
	InspectBadgeLabel.Name = "InspectBadgeLabel"
	InspectBadgeLabel.BackgroundTransparency = 1
	InspectBadgeLabel.Position = UDim2.fromOffset(10, 25)
	InspectBadgeLabel.Size = UDim2.new(1, -56, 0, 17)
	InspectBadgeLabel.Font = Enum.Font.GothamBold
	InspectBadgeLabel.TextSize = 12
	InspectBadgeLabel.TextXAlignment = Enum.TextXAlignment.Left
	InspectBadgeLabel.TextTruncate = Enum.TextTruncate.AtEnd
	InspectBadgeLabel.TextColor3 = Color3.fromRGB(255, 248, 198)
	InspectBadgeLabel.Text = "Commune • Base"
	InspectBadgeLabel.ZIndex = 22
	InspectBadgeLabel.Parent = InspectHeader
	PetSimMenuTheme.AddTextStroke(InspectBadgeLabel, ThemePalette.InkBorder, 1.3, 0.14)

	local InspectCloseBtn = Instance.new("TextButton")
	InspectCloseBtn.Name = "InspectCloseBtn"
	InspectCloseBtn.AnchorPoint = Vector2.new(1, 0.5)
	InspectCloseBtn.Position = UDim2.new(1, -5, 0.5, 0)
	InspectCloseBtn.Size = UDim2.fromOffset(40, 40)
	InspectCloseBtn.ZIndex = 23
	InspectCloseBtn.Parent = InspectHeader
	PetSimMenuTheme.ApplyCloseButton(InspectCloseBtn, true)

	-- ========================================================================
	-- SECTION 3 : BLOC STATISTIQUES PASTEL (PV, Barre, DPS/Récolte, Statuts)
	-- ========================================================================
	local InspectStatsBox = Instance.new("Frame")
	InspectStatsBox.Name = "InspectStatsBox"
	InspectStatsBox.Position = UDim2.fromOffset(10, 58)
	InspectStatsBox.Size = UDim2.new(1, -20, 0, 90)
	InspectStatsBox.ZIndex = 19
	InspectStatsBox.Parent = PlantInspectCard
	PetSimMenuTheme.ApplyInsetTray(InspectStatsBox, { cornerRadius = 11, strokeThickness = 1.8 })
	local statsContent = Instance.new("Frame")
	statsContent.Name = "Content"
	statsContent.BackgroundTransparency = 1
	statsContent.Size = UDim2.fromScale(1, 1)
	statsContent.ZIndex = 20
	statsContent.Parent = InspectStatsBox
	UIHelpers.addPadding(statsContent, 6, 8, 6, 8)

	local InspectHpLabel = Instance.new("TextLabel")
	InspectHpLabel.Name = "InspectHpLabel"
	InspectHpLabel.BackgroundTransparency = 1
	InspectHpLabel.Position = UDim2.fromOffset(0, 0)
	InspectHpLabel.Size = UDim2.new(1, 0, 0, 16)
	InspectHpLabel.Font = Enum.Font.GothamBlack
	InspectHpLabel.TextSize = 11
	InspectHpLabel.TextXAlignment = Enum.TextXAlignment.Left
	InspectHpLabel.TextTruncate = Enum.TextTruncate.AtEnd
	InspectHpLabel.TextColor3 = ThemePalette.TextDark
	InspectHpLabel.Text = "❤️ PV : 100 / 100"
	InspectHpLabel.ZIndex = 21
	InspectHpLabel.Parent = statsContent

	local HpBarBg = Instance.new("Frame")
	HpBarBg.Name = "HpBarBg"
	HpBarBg.Position = UDim2.fromOffset(0, 18)
	HpBarBg.Size = UDim2.new(1, 0, 0, 9)
	HpBarBg.BackgroundColor3 = ThemePalette.WindowBottom
	HpBarBg.ZIndex = 21
	HpBarBg.Parent = statsContent
	UIHelpers.addCorner(HpBarBg, 5)
	UIHelpers.addStroke(HpBarBg, ThemePalette.InsetBorder, 1.4, 0)

	local HpBarFill = Instance.new("Frame")
	HpBarFill.Name = "HpBarFill"
	HpBarFill.Size = UDim2.fromScale(1, 1)
	HpBarFill.BackgroundColor3 = ThemePalette.GreenAccent
	HpBarFill.ZIndex = 22
	HpBarFill.Parent = HpBarBg
	UIHelpers.addCorner(HpBarFill, 5)

	local InspectDpsLabel = Instance.new("TextLabel")
	InspectDpsLabel.Name = "InspectDpsLabel"
	InspectDpsLabel.BackgroundTransparency = 1
	InspectDpsLabel.Position = UDim2.fromOffset(0, 30)
	InspectDpsLabel.Size = UDim2.new(1, 0, 0, 17)
	InspectDpsLabel.Font = Enum.Font.GothamBold
	InspectDpsLabel.TextSize = 11
	InspectDpsLabel.TextXAlignment = Enum.TextXAlignment.Left
	InspectDpsLabel.TextTruncate = Enum.TextTruncate.AtEnd
	InspectDpsLabel.TextColor3 = ThemePalette.OrangeText
	InspectDpsLabel.Text = "⚔️ Dégâts : 0"
	InspectDpsLabel.ZIndex = 21
	InspectDpsLabel.Parent = statsContent

	local InspectStatusLabel = Instance.new("TextLabel")
	InspectStatusLabel.Name = "InspectStatusLabel"
	InspectStatusLabel.BackgroundTransparency = 1
	InspectStatusLabel.Position = UDim2.fromOffset(0, 48)
	InspectStatusLabel.Size = UDim2.new(1, 0, 0, 16)
	InspectStatusLabel.Font = Enum.Font.GothamBold
	InspectStatusLabel.TextSize = 11
	InspectStatusLabel.TextXAlignment = Enum.TextXAlignment.Left
	InspectStatusLabel.TextTruncate = Enum.TextTruncate.AtEnd
	InspectStatusLabel.TextColor3 = ThemePalette.CyanText
	InspectStatusLabel.Text = "Statut : Standard"
	InspectStatusLabel.ZIndex = 21
	InspectStatusLabel.Parent = statsContent

	local InspectTraitsLabel = Instance.new("TextLabel")
	InspectTraitsLabel.Name = "InspectTraitsLabel"
	InspectTraitsLabel.BackgroundTransparency = 1
	InspectTraitsLabel.Position = UDim2.fromOffset(0, 65)
	InspectTraitsLabel.Size = UDim2.new(1, 0, 0, 16)
	InspectTraitsLabel.Font = Enum.Font.GothamBold
	InspectTraitsLabel.TextSize = 11
	InspectTraitsLabel.TextXAlignment = Enum.TextXAlignment.Left
	InspectTraitsLabel.TextTruncate = Enum.TextTruncate.AtEnd
	InspectTraitsLabel.TextColor3 = ThemePalette.PurpleText
	InspectTraitsLabel.Text = "🧬 Neutre • ✨ Aucun"
	InspectTraitsLabel.ZIndex = 21
	InspectTraitsLabel.Parent = statsContent

	-- ========================================================================
	-- SECTION 4 : LISTE DES 4 AMÉLIORATIONS LOCALES SUR LA CASE
	-- ========================================================================
	local InspectUpgradesBox = Instance.new("Frame")
	InspectUpgradesBox.Name = "InspectUpgradesBox"
	InspectUpgradesBox.BackgroundTransparency = 1
	InspectUpgradesBox.Position = UDim2.fromOffset(10, 154)
	InspectUpgradesBox.Size = UDim2.new(1, -20, 1, -162)
	InspectUpgradesBox.ZIndex = 19
	InspectUpgradesBox.Parent = PlantInspectCard

	local upgradesLayout = Instance.new("UIListLayout")
	upgradesLayout.FillDirection = Enum.FillDirection.Vertical
	upgradesLayout.SortOrder = Enum.SortOrder.LayoutOrder
	upgradesLayout.Padding = UDim.new(0, 4)
	upgradesLayout.Parent = InspectUpgradesBox

	-- Bouton de secours Coup de Jus / Survoltage 4 s (`juiceGauge >= 100` en vague)
	local JuiceSurvoltBtn = Instance.new("TextButton")
	JuiceSurvoltBtn.Name = "JuiceBoostBtn"
	JuiceSurvoltBtn.AnchorPoint = Vector2.new(0, 1)
	JuiceSurvoltBtn.Position = UDim2.new(0, 10, 1, -8)
	JuiceSurvoltBtn.Size = UDim2.new(1, -20, 0, 28)
	JuiceSurvoltBtn.Text = "⚡ Survolter (4s)"
	JuiceSurvoltBtn.Visible = false
	JuiceSurvoltBtn.Active = false
	JuiceSurvoltBtn.ZIndex = 21
	JuiceSurvoltBtn.Parent = PlantInspectCard
	PetSimMenuTheme.ApplyChunkyButton(JuiceSurvoltBtn, "Gold", {
		text = "⚡ Survolter (4s)",
		cornerRadius = 9,
		strokeThickness = 2.0,
		enableBounce = true,
		minTextSize = 10,
		maxTextSize = 13,
	})

	local function refreshJuiceButton()
		local state = ctx.GetState()
		local isWave = typeof(state) == "table" and ((state.waveActive == true) or (state.inWave == true))
		local isGameOver = typeof(state) == "table" and (state.gameOver == true)
		local juiceGauge = if typeof(state) == "table" then (tonumber(state.juiceGauge) or 0) else 0
		local canSurvolt = PlantInspectCard.Visible
			and currentInspectData ~= nil
			and currentInspectData.closed ~= true
			and isWave
			and not isGameOver
			and juiceGauge >= 100

		JuiceSurvoltBtn.Visible = canSurvolt
		JuiceSurvoltBtn.Active = canSurvolt
		InspectUpgradesBox.Size = if canSurvolt then UDim2.new(1, -20, 1, -192) else UDim2.new(1, -20, 1, -160)
	end

	local upgradeRows: { [UpgradeSlotKey]: UpgradeRowRefs } = {}

	-- Helper interne : résout le BrainCash disponible en priorité depuis l'état global
	local function getEffectiveCash(): number
		local state = ctx.GetState()
		if typeof(state) == "table" and typeof(state.cash) == "number" then
			currentCash = state.cash
		end
		return currentCash
	end

	-- Helper interne : met à jour le style Pet Sim 99 d'un bouton d'amélioration selon le cash
	local function refreshUpgradeButtonsVisuals()
		local cash = getEffectiveCash()
		for _, slotMeta in ipairs(UPGRADE_SLOTS) do
			local rowRef = upgradeRows[slotMeta.key]
			if rowRef then
				if rowRef.isMaxed then
					PetSimMenuTheme.ApplyChunkyButton(rowRef.upgradeBtn, "Green", {
						text = "MAX",
						cornerRadius = 8,
						strokeThickness = 1.8,
						enableBounce = false,
						minTextSize = 9,
						maxTextSize = 12,
					})
				elseif cash >= rowRef.cost then
					PetSimMenuTheme.ApplyChunkyButton(rowRef.upgradeBtn, "Green", {
						text = string.format("▲ %d $", math.floor(rowRef.cost)),
						cornerRadius = 8,
						strokeThickness = 2.0,
						enableBounce = true,
						minTextSize = 9,
						maxTextSize = 12,
					})
				else
					PetSimMenuTheme.ApplyChunkyButton(rowRef.upgradeBtn, "Muted", {
						text = string.format("▲ %d $", math.floor(rowRef.cost)),
						cornerRadius = 8,
						strokeThickness = 1.8,
						enableBounce = false,
						minTextSize = 9,
						maxTextSize = 12,
					})
				end
			end
		end
	end

	-- Construction des 4 lignes d'amélioration exactement nommées selon le contrat
	for idx, slotMeta in ipairs(UPGRADE_SLOTS) do
		local row = Instance.new("Frame")
		row.Name = "InspectUpgradeRow_" .. slotMeta.key
		row.LayoutOrder = idx
		row.Size = UDim2.new(1, 0, 0.25, -3)
		row.ZIndex = 19
		row.Parent = InspectUpgradesBox
		PetSimMenuTheme.ApplyCardStyle(row, { cornerRadius = 9, strokeThickness = 2.0 })

		local rowContent = Instance.new("Frame")
		rowContent.Name = "Content"
		rowContent.BackgroundTransparency = 1
		rowContent.Size = UDim2.fromScale(1, 1)
		rowContent.ZIndex = 20
		rowContent.Parent = row
		UIHelpers.addPadding(rowContent, 3, 6, 3, 8)

		local infoLabel = Instance.new("TextLabel")
		infoLabel.Name = "InfoLabel"
		infoLabel.BackgroundTransparency = 1
		infoLabel.Size = UDim2.new(1, -86, 1, 0)
		infoLabel.Font = Enum.Font.GothamBold
		infoLabel.TextSize = 10
		infoLabel.TextXAlignment = Enum.TextXAlignment.Left
		infoLabel.TextWrapped = true
		infoLabel.TextTruncate = Enum.TextTruncate.AtEnd
		infoLabel.TextColor3 = ThemePalette.TextDark
		infoLabel.Text = string.format("%s %s Nv.1", slotMeta.icon, slotMeta.label)
		infoLabel.ZIndex = 21
		infoLabel.Parent = rowContent

		local upgradeBtn = Instance.new("TextButton")
		upgradeBtn.Name = "UpgradeBtn"
		upgradeBtn.AnchorPoint = Vector2.new(1, 0.5)
		upgradeBtn.Position = UDim2.fromScale(1, 0.5)
		upgradeBtn.Size = UDim2.new(0, 78, 1, -4)
		upgradeBtn.Font = Enum.Font.GothamBlack
		upgradeBtn.TextSize = 11
		upgradeBtn.TextColor3 = ThemePalette.TextWhite
		upgradeBtn.Text = "▲ 0 $"
		upgradeBtn.ZIndex = 22
		upgradeBtn.Parent = rowContent

		local btnConstraint = Instance.new("UISizeConstraint")
		btnConstraint.MaxSize = Vector2.new(82, 30)
		btnConstraint.Parent = upgradeBtn

		local slotKey = slotMeta.key
		upgradeRows[slotKey] = {
			row = row,
			infoLabel = infoLabel,
			upgradeBtn = upgradeBtn,
			cost = 0,
			isMaxed = false,
		}

		-- Envoi sécurisé de la demande d'amélioration locale au serveur
		upgradeBtn.MouseButton1Click:Connect(function()
			local data = currentInspectData
			if not data or data.closed == true then
				return
			end
			local ref = upgradeRows[slotKey]
			if not ref or ref.isMaxed then
				return
			end
			local cash = getEffectiveCash()
			if cash < ref.cost then
				AudioManager.PlayUI("Error")
				ctx.ShowToast(
					string.format("💰 Pas assez de BrainCash (%s requis) !", UIHelpers.formatCash(ref.cost)),
					COLORS.AccentOrange,
					1.8
				)
				return
			end
			if typeof(data.plotId) ~= "number" or typeof(data.row) ~= "number" or typeof(data.col) ~= "number" then
				return
			end
			AudioManager.PlayUI("Click")
			if UpgradePlacedPlantRemote then
				UpgradePlacedPlantRemote:FireServer(data.plotId, data.row, data.col, slotKey)
			end
		end)
	end

	-- ========================================================================
	-- SECTION 5 : FONCTIONS DE MISE À JOUR & CONTRÔLE DE LA CARTE
	-- ========================================================================

	-- Met à jour uniquement la ligne de statut (utilisé aussi par le décompte d'arrosage)
	local function renderStatusLine(data: InspectSnapshot, remainingWaterSeconds: number)
		local parts: { string } = {}
		if remainingWaterSeconds > 0 then
			table.insert(parts, string.format("🚿 Arrosée (%ds)", math.ceil(remainingWaterSeconds)))
		end
		local fertCharges = if typeof(data.fertilizerCharges) == "number" then data.fertilizerCharges else 0
		if fertCharges > 0 then
			table.insert(parts, string.format("✨ Engrais x%d", math.floor(fertCharges)))
		end

		if #parts > 0 then
			if data.harvestReady == true then
				table.insert(parts, "☀️ Prête")
			end
			InspectStatusLabel.Text = table.concat(parts, " • ")
			InspectStatusLabel.TextColor3 = if remainingWaterSeconds > 0 then INSPECT_ACCENT else COLORS.AccentGold
		else
			InspectStatusLabel.Text = if data.harvestReady == true
				then "Statut : Standard • ☀️ Récolte prête"
				else "Statut : Standard"
			InspectStatusLabel.TextColor3 = COLORS.TextMuted
		end
	end

	-- Lance un léger décompte visuel 1x/sec tant que la plante arrosée reste inspectée
	local function startWateredTicker(data: InspectSnapshot, initialRemaining: number)
		wateredTickerToken += 1
		local myToken = wateredTickerToken

		if initialRemaining <= 0 then
			wateredDeadlineClock = nil
			renderStatusLine(data, 0)
			return
		end

		wateredDeadlineClock = os.clock() + initialRemaining
		renderStatusLine(data, initialRemaining)

		task.spawn(function()
			while wateredTickerToken == myToken and PlantInspectCard.Visible and currentInspectData == data do
				local deadline = wateredDeadlineClock
				if not deadline then
					break
				end
				local rem = math.max(0, deadline - os.clock())
				renderStatusLine(data, rem)
				if rem <= 0 then
					wateredDeadlineClock = nil
					break
				end
				task.wait(1)
			end
		end)
	end

	-- Résout un libellé d'organe lisible (ex. "🗣️ Tête/Visage") pour un gène donné
	local function getOrganDisplayText(slotMeta: UpgradeSlotMeta, organs: { [string]: string }?): string
		local organIcon = slotMeta.defaultOrganIcon
		local organLabel = slotMeta.defaultOrganLabel
		local organKey: string? = nil

		if typeof(ctx.GeneticsSystem) == "table" and typeof(ctx.GeneticsSystem.GetOrganMapping) == "function" then
			local ok, info = pcall(ctx.GeneticsSystem.GetOrganMapping, slotMeta.key)
			if ok and typeof(info) == "table" then
				if typeof(info.icon) == "string" and info.icon ~= "" then
					organIcon = info.icon
				end
				if typeof(info.label) == "string" and info.label ~= "" then
					organLabel = info.label
				end
				if typeof(info.organKey) == "string" and info.organKey ~= "" then
					organKey = info.organKey
				end
			end
		end

		-- Ajoute l'icône de l'espèce donneuse d'organe si elle est disponible
		local speciesIcon = ""
		if organKey and typeof(organs) == "table" and typeof(organs[organKey]) == "string" then
			local srcDef = UIHelpers.getPlantDef(ctx.GameConfig, organs[organKey])
			if srcDef and typeof(srcDef.icon) == "string" then
				speciesIcon = " " .. srcDef.icon
			end
		end

		return string.format("%s %s%s", organIcon, organLabel, speciesIcon)
	end

	-- Remplit l'intégralité de la carte à partir d'un snapshot reçu du serveur
	local function applySnapshot(data: InspectSnapshot)
		currentInspectData = data

		local rowNum = if typeof(data.row) == "number" then math.floor(data.row) else 0
		local colNum = if typeof(data.col) == "number" then math.floor(data.col) else 0
		local displayName = if typeof(data.displayName) == "string" and data.displayName ~= ""
			then data.displayName
			elseif typeof(data.plantId) == "string" then data.plantId
			else "Plante"

		InspectTitleLabel.Text = string.format("🔍 %s (%d, %d)", displayName, rowNum, colNum)

		-- Badge rareté / rôle / nombre total d'améliorations locales sur la case
		local totalLocal = 0
		if typeof(data.localUpgrades) == "number" then
			totalLocal = math.max(0, math.floor(data.localUpgrades))
		elseif typeof(data.localUpgrades) == "table" then
			for _, count in pairs(data.localUpgrades) do
				if typeof(count) == "number" and count > 0 then
					totalLocal += math.floor(count)
				end
			end
		end

		local badgeParts: { string } = {}
		local rarity = if typeof(data.rarity) == "string" and data.rarity ~= "" then data.rarity else "Commune"
		table.insert(badgeParts, rarity)
		if typeof(data.secondaryId) == "string" and data.secondaryId ~= "" then
			table.insert(badgeParts, "🧬 Hybride")
		elseif typeof(data.role) == "string" and data.role ~= "" then
			table.insert(badgeParts, data.role)
		elseif typeof(data.category) == "string" and data.category ~= "" then
			table.insert(badgeParts, UIHelpers.getCategoryLabel(ctx.GameConfig, data.category))
		end
		table.insert(
			badgeParts,
			if totalLocal > 0
				then string.format("+%d amél. locale%s", totalLocal, if totalLocal > 1 then "s" else "")
				else "Base"
		)
		InspectBadgeLabel.Text = table.concat(badgeParts, " • ")
		InspectBadgeLabel.TextColor3 = Color3.fromRGB(255, 248, 198)

		-- Points de vie et barre de progression HP
		local hp = if typeof(data.hp) == "number" then math.max(0, data.hp) else 0
		local maxHp = if typeof(data.maxHp) == "number" then math.max(1, data.maxHp) else 100
		local hpRatio = math.clamp(hp / maxHp, 0, 1)
		InspectHpLabel.Text = string.format("❤️ PV : %d / %d", math.round(hp), math.round(maxHp))
		HpBarFill.Size = UDim2.fromScale(hpRatio, 1)
		if hpRatio > 0.5 then
			HpBarFill.BackgroundColor3 = COLORS.AccentGreen
		elseif hpRatio > 0.25 then
			HpBarFill.BackgroundColor3 = COLORS.AccentGold
		else
			HpBarFill.BackgroundColor3 = COLORS.AccentRed
		end

		-- Statistiques offensives (Dégâts / Cadence / DPS) et/ou Récolte solaire
		local canShoot = data.canShoot == true
		local canFarm = data.canFarm == true
		local statSegments: { string } = {}

		if canShoot then
			local damage = if typeof(data.damage) == "number" then data.damage else 0
			local fireRate = if typeof(data.fireRate) == "number" then data.fireRate else 1
			local shots = if typeof(data.shotsPerVolley) == "number"
				then math.max(1, math.round(data.shotsPerVolley))
				else 1
			local dps = if typeof(data.dps) == "number"
				then data.dps
				else (if fireRate > 0 then (damage * shots) / fireRate else 0)
			local dmgText = if shots > 1
				then string.format("%dx%d", shots, math.round(damage))
				else tostring(math.round(damage))
			table.insert(statSegments, string.format("⚔️ %s / %.2fs • DPS %.1f", dmgText, fireRate, dps))
		end

		if canFarm then
			local harvestVal = if typeof(data.harvestValue) == "number" then data.harvestValue else 0
			local harvestInt = if typeof(data.harvestInterval) == "number" then data.harvestInterval else 6
			table.insert(statSegments, string.format("☀️ +%d$ / %.1fs", math.round(harvestVal), harvestInt))
		end

		if #statSegments == 0 then
			local roleLabel = if typeof(data.role) == "string" and data.role ~= "" then data.role else "Défense / Tank"
			InspectDpsLabel.Text = "🛡️ Rôle : " .. roleLabel
			InspectDpsLabel.TextColor3 = ThemePalette.TextDark
		else
			InspectDpsLabel.Text = table.concat(statSegments, "  |  ")
			InspectDpsLabel.TextColor3 = ThemePalette.OrangeText
		end

		-- Élément & Trait spécial
		local elementStr = if typeof(data.element) == "string" and data.element ~= "" then data.element else "Neutre"
		local traitStr = if typeof(data.trait) == "string" and data.trait ~= "" then data.trait else "Aucun"
		InspectTraitsLabel.Text = string.format("🧬 %s  •  ✨ %s", elementStr, traitStr)

		-- Mise à jour des 4 lignes d'amélioration locale
		local upgradesTable = if typeof(data.upgrades) == "table" then data.upgrades else {}
		local localTable = if typeof(data.localUpgrades) == "table" then data.localUpgrades else {}
		for _, slotMeta in ipairs(UPGRADE_SLOTS) do
			local rowRef = upgradeRows[slotMeta.key]
			if rowRef then
				local slotInfo = upgradesTable[slotMeta.key]
				local level = if typeof(slotInfo) == "table" and typeof(slotInfo.level) == "number"
					then slotInfo.level
					elseif typeof(localTable[slotMeta.key]) == "number" then (1 + localTable[slotMeta.key])
					else 1
				local cost = if typeof(slotInfo) == "table" and typeof(slotInfo.cost) == "number"
					then slotInfo.cost
					else 0
				local diffText = if typeof(slotInfo) == "table" and typeof(slotInfo.diffText) == "string"
					then slotInfo.diffText
					else ""
				local isMaxed = typeof(slotInfo) == "table" and slotInfo.isMaxed == true

				local organText = getOrganDisplayText(slotMeta, data.organs)
				local suffix = if diffText ~= "" then (" • " .. diffText) elseif isMaxed then " • MAX" else ""

				rowRef.infoLabel.Text = string.format(
					"%s %s Nv.%d (%s)%s",
					slotMeta.icon,
					slotMeta.label,
					math.floor(level),
					organText,
					suffix
				)
				rowRef.cost = cost
				rowRef.isMaxed = isMaxed
			end
		end

		refreshUpgradeButtonsVisuals()
		PlantInspectCard.Visible = true
		refreshJuiceButton()

		-- Démarrer ou rafraîchir le statut (arrosage + engrais) après avoir rendu la carte visible
		local wateredRem = if typeof(data.wateredRemaining) == "number" then math.max(0, data.wateredRemaining) else 0
		startWateredTicker(data, wateredRem)
	end

	-- Ferme la carte d'inspection et arrête le décompte d'arrosage
	local function close()
		wateredTickerToken += 1
		wateredDeadlineClock = nil
		currentInspectData = nil
		PlantInspectCard.Visible = false
		JuiceSurvoltBtn.Visible = false
		JuiceSurvoltBtn.Active = false
	end

	local function isOpen(): boolean
		return PlantInspectCard.Visible
	end

	local function updateCash(cash: number)
		currentCash = cash
		if PlantInspectCard.Visible and currentInspectData ~= nil then
			refreshUpgradeButtonsVisuals()
			refreshJuiceButton()
		end
	end

	uiTrove:Connect(JuiceSurvoltBtn.MouseButton1Click, function()
		local data = currentInspectData
		if not data or data.closed == true then
			return
		end
		if typeof(data.row) ~= "number" or typeof(data.col) ~= "number" then
			return
		end
		local state = ctx.GetState()
		local isWave = typeof(state) == "table" and ((state.waveActive == true) or (state.inWave == true))
		local juiceGauge = if typeof(state) == "table" then (tonumber(state.juiceGauge) or 0) else 0
		if not isWave or juiceGauge < 100 then
			AudioManager.PlayUI("Error")
			refreshJuiceButton()
			return
		end
		AudioManager.PlayUI("Click")
		if TriggerJuiceBoostRemote then
			TriggerJuiceBoostRemote:FireServer(data.row, data.col)
		end
		close()
	end)

	uiTrove:Connect(InspectCloseBtn.MouseButton1Click, function()
		AudioManager.PlayUI("Close")
		close()
	end)

	-- ========================================================================
	-- SECTION 6 : ÉCOUTE DU REMOTE InspectPlant (Server -> Client)
	-- ========================================================================
	if InspectPlantRemote then
		uiTrove:Connect(InspectPlantRemote.OnClientEvent, function(payload: any)
			if typeof(payload) ~= "table" then
				return
			end
			local data = payload :: InspectSnapshot

			-- Cas de fermeture envoyé par le serveur (plante déterrée ou détruite)
			if data.closed == true then
				local openData = currentInspectData
				if openData ~= nil then
					local samePlot = (data.plotId == nil) or (data.plotId == openData.plotId)
					local sameRow = (data.row == nil) or (data.row == openData.row)
					local sameCol = (data.col == nil) or (data.col == openData.col)
					if samePlot and sameRow and sameCol then
						close()
					end
				end
				return
			end

			if ctx.IsAnyModalOpen and ctx.IsAnyModalOpen() then
				return
			end
			applySnapshot(data)
		end)
	end

	return {
		Panel = PlantInspectCard,
		Close = close,
		IsOpen = isOpen,
		UpdateCash = updateCash,
		RefreshJuiceButton = refreshJuiceButton,
	}
end

return PlantInspectUI

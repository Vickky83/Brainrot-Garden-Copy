--!strict
--[[
	================================================================================
	MachineUI.luau — ORGAN LAB « Pet Sim 99 / TDAH-Friendly (Mix A + touches B & C) »
	================================================================================
	NOTE : Ce module UI inclut des commentaires explicatifs en français pour décrire
	son architecture modulaire, mobile-first (`800×360` & `1920×1080`) et habillée
	via `PetSimMenuTheme` (strictement découplé du HUD v298 et des 9-slices GW2).

	Architecture visuelle :
	  1. Cadre principal lumineux crème-ciel `PetSimMenuTheme.ApplyPanelFrame`
	     (`0.84 × 0.80` PC / `0.95 × 0.96` mobile), ruban titre cyan bombé
	     `ApplyHeaderRibbon` ("ORGAN LAB") + feuilles discrètes en coin, et
	     bouton fermer rouge dodu `ApplyCloseButton` ("X") encastré à l'intérieur.
	  2. Barre sous-en-tête alignée (`SubHeaderBar`) :
	     - Gauche : 2 pilules ressources lumineuses `CreateResourcePill` (`BrainCash`
	       or + `OrganParts` cyan, `TextTruncate.None`).
	     - Droite : 3 onglets dodus (`Greffer`, `Gènes`, `Fusion ???`) — actif
	       en `Gold`, inactifs en `InactiveTab` (bleu ciel doux).
	  3. Corps 2 colonnes (`LeftPlantsCol` + `RightStageHost`) :
	     - Colonne gauche (`ApplyInsetTray`) : cartes horizontales arrondies avec
	       portrait 3D dans un carré ciel doux, nom `TextDark`, losange rareté
	       et sous-libellé, bordure or + lueur chaude sur sélection.
	     - Scène droite (`Greffer`) : ciel lumineux + rayons sunburst doux
	       (`AttachSkySunburst`), aperçu 3D `OrganViewportPreview` transparent avec
	       pilules françaises lumineuses, 6 slots organes clairs à icône + nom
	       français (`Coiffe`, `Pétales`, `Tige`, `Bras`, `Cœur`, `Racines`),
	       connecteurs blanc/or, barre comparative pastel `#EFF7FF` lisible et
	       gros CTA `GREFFER / FUSER`.
	================================================================================
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local SharedFolder = ReplicatedStorage:WaitForChild("Shared")
local DefaultUIThemeAssets: any = (require :: any)(SharedFolder:WaitForChild("UIThemeAssets"))
local JuiceConfig: any = (require :: any)(SharedFolder:WaitForChild("JuiceConfig"))
local Trove: any = (require :: any)(SharedFolder:WaitForChild("Trove"))

local ScriptModules = script.Parent
local PetSimMenuTheme = (require :: any)(ScriptModules:WaitForChild("PetSimMenuTheme"))
local OrganViewportPreview: any = (require :: any)(ScriptModules:WaitForChild("OrganViewportPreview"))
local DefaultUISkinHelper: any = (require :: any)(ScriptModules:WaitForChild("UISkinHelper"))
local AudioManager: any = (require :: any)(ScriptModules:WaitForChild("AudioManager"))
local MachineUIHelpers = (require :: any)(ScriptModules:WaitForChild("MachineUIHelpers"))
local MachineUIGenesFusionTabs = (require :: any)(ScriptModules:WaitForChild("MachineUIGenesFusionTabs"))
local MachineUIDonorPopover = (require :: any)(ScriptModules:WaitForChild("MachineUIDonorPopover"))
local VFXCore: any = nil
local ClientUIStore: any = nil
do
	local vfxMod = ScriptModules:FindFirstChild("VFXCore")
	if vfxMod and vfxMod:IsA("ModuleScript") then
		local ok, loaded = pcall(require, vfxMod)
		if ok then
			VFXCore = loaded
		end
	end
	local storeMod = ScriptModules:FindFirstChild("ClientUIStore")
	if storeMod and storeMod:IsA("ModuleScript") then
		local ok, loaded = pcall(require, storeMod)
		if ok then
			ClientUIStore = loaded
		end
	end
end

export type ClientContext = MachineUIHelpers.ClientContext
export type CounterSpec = MachineUIHelpers.CounterSpec
export type MachineController = MachineUIHelpers.MachineController
type RadialSlotSpec = MachineUIHelpers.RadialSlotSpec
type OrganSlotWidget = MachineUIHelpers.OrganSlotWidget
type GeneRowRef = MachineUIHelpers.GeneRowRef

local MachineUI = {}

local THEME = PetSimMenuTheme.Colors
local WHITE_TEXT = MachineUIHelpers.WHITE_TEXT
local CONNECTOR_WHITE = MachineUIHelpers.CONNECTOR_WHITE
local CONNECTOR_GOLD = MachineUIHelpers.CONNECTOR_GOLD
local RADIAL_SLOT_SPECS = MachineUIHelpers.RADIAL_SLOT_SPECS
local DEFAULT_ORGAN_INFO = MachineUIHelpers.DEFAULT_ORGAN_INFO
local addTextSizeConstraint = MachineUIHelpers.AddTextSizeConstraint

-- État interne persistant entre les rafraîchissements du panneau
local selectedMachineSeedKey: string? = nil
local selectedOrganSlot: string = "Core"
local previewCandidateSpecies: string? = nil
local previewFromInventory: boolean = false
local selectedGeneSlot: string = "Degats"
local activeRightTab: "Graft" | "Genes" | "Fusion" = "Graft"
local hybridParentA: string? = nil
local hybridParentB: string? = nil
local absorbHybridIntoA: boolean = true
local renameBarOpen: boolean = false
local activeCounterSpec: CounterSpec? = nil
local recycleConfirmSeedKey: string? = nil
local recycleConfirmDeadline: number = 0
-- Initialise et câble tout le Labo d'Organes « Pet Sim 99 / TDAH-Friendly » (`MachineUI`)
function MachineUI.Init(ctx: ClientContext): MachineController
	selectedMachineSeedKey = nil
	selectedOrganSlot = "Core"
	previewCandidateSpecies = nil
	previewFromInventory = false
	selectedGeneSlot = "Degats"
	activeRightTab = "Graft"
	hybridParentA = nil
	hybridParentB = nil
	absorbHybridIntoA = true
	renameBarOpen = false

	local UIHelpers = ctx.UIHelpers
	local Skin: any = ctx.UISkinHelper or DefaultUISkinHelper
	local ThemeAssets: any = ctx.UIThemeAssets or DefaultUIThemeAssets
	local COLORS = UIHelpers.COLORS
	local GENE_SLOTS = UIHelpers.GENE_SLOTS
	local addCorner = UIHelpers.addCorner
	local addStroke = UIHelpers.addStroke
	local addPadding = UIHelpers.addPadding

	-- Trove de cycle de vie pour nettoyer connexions et Viewport 3D à la destruction du panneau
	local panelTrove = Trove.new()

	local H = MachineUIHelpers.CreateHelpers({
		ctx = ctx,
		UIHelpers = UIHelpers,
		Skin = Skin,
		ThemeAssets = ThemeAssets,
		PetSim = PetSimMenuTheme,
		addCorner = addCorner,
		addStroke = addStroke,
		addPadding = addPadding,
		getSelectedOrganSlot = function()
			return selectedOrganSlot
		end,
		getSelectedGeneSlot = function()
			return selectedGeneSlot
		end,
	})
	local applyButtonVariant = H.applyButtonVariant
	local createPaddedContent = H.createPaddedContent
	local createElementCircleSafe = H.createElementCircleSafe
	local createRarityDiamondSafe = H.createRarityDiamondSafe
	local createDottedConnectorSafe = H.createDottedConnectorSafe
	local setConnectorStyle = H.setConnectorStyle
	local getOrganUiInfo = H.getOrganUiInfo
	local getShortSpeciesName = H.getShortSpeciesName
	local resolveThemeKey = H.resolveThemeKey
	local clearGuiChildren = H.clearGuiChildren
	local createSpeciesPortrait = H.createSpeciesPortrait
	local resolveSeedMeta = H.resolveSeedMeta
	local getNormalizedOrgans = H.getNormalizedOrgans
	local previewGraftSafe = H.previewGraftSafe
	local formatGraftComparisonRichText = H.formatGraftComparisonRichText
	local getDnaVoucherCount = H.getDnaVoucherCount
	local evaluateSynergiesSafe = H.evaluateSynergiesSafe
	local buildPreviewDiffText = H.buildPreviewDiffText

	-- ========================================================================
	-- 1. CADRE PRINCIPAL PET SIM 99 CRÈME-CIEL (`MachinePanel`, ZÉRO COUPE)
	-- ========================================================================

	local MachinePanel = Instance.new("Frame")
	MachinePanel.Name = "MachinePanel"
	MachinePanel.AnchorPoint = Vector2.new(0.5, 0.5)
	MachinePanel.Position = UDim2.fromScale(0.5, 0.5)
	MachinePanel.Size = UDim2.fromScale(0.84, 0.80)
	MachinePanel.BackgroundColor3 = THEME.WindowTop
	MachinePanel.BackgroundTransparency = 0
	MachinePanel.ClipsDescendants = false
	MachinePanel.Visible = false
	MachinePanel.ZIndex = 20
	MachinePanel.Parent = ctx.ScreenGui
	PetSimMenuTheme.ApplyPanelFrame(MachinePanel, { isCompact = false })

	local MachineSizeConstraint = Instance.new("UISizeConstraint")
	MachineSizeConstraint.MinSize = Vector2.new(320, 300)
	MachineSizeConstraint.MaxSize = Vector2.new(940, 610)
	MachineSizeConstraint.Parent = MachinePanel

	-- Ruban titre cyan bombé centré en haut (`Y = -6`, jusqu'à `270×44`) + feuilles discrètes
	local HeaderRibbon = Instance.new("Frame")
	HeaderRibbon.Name = "HeaderRibbon"
	HeaderRibbon.AnchorPoint = Vector2.new(0.5, 0)
	HeaderRibbon.Position = UDim2.new(0.5, 0, 0, -6)
	HeaderRibbon.Size = UDim2.new(0.42, 0, 0, 44)
	HeaderRibbon.BackgroundColor3 = Color3.fromRGB(38, 189, 255)
	HeaderRibbon.ZIndex = 29
	HeaderRibbon.Parent = MachinePanel

	local HeaderRibbonConstraint = Instance.new("UISizeConstraint")
	HeaderRibbonConstraint.MinSize = Vector2.new(150, 36)
	HeaderRibbonConstraint.MaxSize = Vector2.new(270, 44)
	HeaderRibbonConstraint.Parent = HeaderRibbon

	local HeaderTitle = Instance.new("TextLabel")
	HeaderTitle.Name = "HeaderTitle"
	HeaderTitle.BackgroundTransparency = 1
	HeaderTitle.AnchorPoint = Vector2.new(0.5, 0.5)
	HeaderTitle.Position = UDim2.fromScale(0.5, 0.5)
	HeaderTitle.Size = UDim2.fromScale(0.88, 0.72)
	HeaderTitle.Font = Enum.Font.GothamBlack
	HeaderTitle.TextScaled = true
	HeaderTitle.TextColor3 = THEME.TextWhite
	HeaderTitle.Text = "ORGAN LAB"
	HeaderTitle.ZIndex = 31
	HeaderTitle.Parent = HeaderRibbon

	PetSimMenuTheme.ApplyHeaderRibbon(HeaderRibbon, HeaderTitle, "Cyan", {
		attachLeaves = true,
		titleText = "ORGAN LAB",
		isCompact = false,
	})

	-- Bouton fermer `CloseButton` (`38×38`) ENCASTRÉ À L'INTÉRIEUR du coin haut-droit
	local CloseButton = Instance.new("TextButton")
	CloseButton.Name = "CloseButton"
	CloseButton.AnchorPoint = Vector2.new(1, 0)
	CloseButton.Position = UDim2.new(1, -14, 0, 10)
	CloseButton.Size = UDim2.fromOffset(36, 36)
	CloseButton.BackgroundColor3 = Color3.fromRGB(255, 88, 94)
	CloseButton.Font = Enum.Font.GothamBlack
	CloseButton.TextSize = 18
	CloseButton.TextColor3 = WHITE_TEXT
	CloseButton.Text = "X"
	CloseButton.ZIndex = 32
	CloseButton.Parent = MachinePanel
	PetSimMenuTheme.ApplyCloseButton(CloseButton, false)
	panelTrove:Connect(CloseButton.MouseButton1Click, function()
		AudioManager.PlayLab("Close")
		ctx.CloseAllPanels()
	end)

	-- ========================================================================
	-- 2. BARRE SOUS-EN-TÊTE UNIQUE ALIGNÉE (`SubHeaderBar`, Y = 46, H = 40)
	-- ========================================================================

	local SubHeaderBar = Instance.new("Frame")
	SubHeaderBar.Name = "SubHeaderBar"
	SubHeaderBar.Position = UDim2.fromOffset(20, 46)
	SubHeaderBar.Size = UDim2.new(1, -40, 0, 40)
	SubHeaderBar.BackgroundTransparency = 1
	SubHeaderBar.ZIndex = 22
	SubHeaderBar.Parent = MachinePanel

	-- Gauche : 2 pilules ressources lumineuses (`BrainCash` or + `OrganParts` cyan)
	local ResourcesRow = Instance.new("Frame")
	ResourcesRow.Name = "ResourcesRow"
	ResourcesRow.AnchorPoint = Vector2.new(0, 0.5)
	ResourcesRow.Position = UDim2.fromScale(0, 0.5)
	ResourcesRow.Size = UDim2.new(0.35, -6, 0, 34)
	ResourcesRow.BackgroundTransparency = 1
	ResourcesRow.ZIndex = 23
	ResourcesRow.Parent = SubHeaderBar

	local ResourcesLayout = Instance.new("UIListLayout")
	ResourcesLayout.FillDirection = Enum.FillDirection.Horizontal
	ResourcesLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	ResourcesLayout.SortOrder = Enum.SortOrder.LayoutOrder
	ResourcesLayout.Padding = UDim.new(0, 8)
	ResourcesLayout.Parent = ResourcesRow

	local cashPillHandle = PetSimMenuTheme.CreateResourcePill({
		name = "CashPill",
		parent = ResourcesRow,
		kind = "BrainCash",
		initialText = "75 $",
		layoutOrder = 1,
		zIndex = 23,
		minWidth = 76,
		height = 34,
		iconSize = 20,
		textSize = 14,
	})
	local CashPill = cashPillHandle.frame
	local CashValueLabel = cashPillHandle.valueLabel
	local CashPillConstraint = CashPill:FindFirstChildOfClass("UISizeConstraint") :: UISizeConstraint

	local partsPillHandle = PetSimMenuTheme.CreateResourcePill({
		name = "PartsPill",
		parent = ResourcesRow,
		kind = "OrganParts",
		initialText = "0",
		layoutOrder = 2,
		zIndex = 23,
		minWidth = 54,
		height = 34,
		iconSize = 20,
		textSize = 14,
	})
	local PartsPill = partsPillHandle.frame
	local PartsValueLabel = partsPillHandle.valueLabel
	local PartsPillConstraint = PartsPill:FindFirstChildOfClass("UISizeConstraint") :: UISizeConstraint

	-- Droite (même axe Y) : 3 onglets alignés côte à côte (`Greffer`, `Gènes`, `Fusion ???`)
	local TabBar = Instance.new("Frame")
	TabBar.Name = "TabBar"
	TabBar.AnchorPoint = Vector2.new(1, 0.5)
	TabBar.Position = UDim2.fromScale(1, 0.5)
	TabBar.Size = UDim2.new(0.64, 0, 0, 34)
	TabBar.BackgroundTransparency = 1
	TabBar.ZIndex = 23
	TabBar.Parent = SubHeaderBar

	local TabBarConstraint = Instance.new("UISizeConstraint")
	TabBarConstraint.MaxSize = Vector2.new(476, 36)
	TabBarConstraint.Parent = TabBar

	local TabGraftBtn = Instance.new("TextButton")
	TabGraftBtn.Name = "TabGraftBtn"
	TabGraftBtn.Position = UDim2.fromScale(0, 0)
	TabGraftBtn.Size = UDim2.new(0.333, -4, 1, 0)
	TabGraftBtn.BackgroundColor3 = THEME.GoldAccent
	TabGraftBtn.Font = Enum.Font.GothamBlack
	TabGraftBtn.TextScaled = true
	TabGraftBtn.TextColor3 = THEME.TextDark
	TabGraftBtn.Text = "Greffer"
	TabGraftBtn.ZIndex = 24
	TabGraftBtn.Parent = TabBar
	addTextSizeConstraint(TabGraftBtn, 9, 14)

	local TabGenesBtn = Instance.new("TextButton")
	TabGenesBtn.Name = "TabGenesBtn"
	TabGenesBtn.Position = UDim2.new(0.333, 2, 0, 0)
	TabGenesBtn.Size = UDim2.new(0.333, -4, 1, 0)
	TabGenesBtn.BackgroundColor3 = THEME.InsetBg
	TabGenesBtn.Font = Enum.Font.GothamBlack
	TabGenesBtn.TextScaled = true
	TabGenesBtn.TextColor3 = THEME.TextDark
	TabGenesBtn.Text = "Gènes"
	TabGenesBtn.ZIndex = 24
	TabGenesBtn.Parent = TabBar
	addTextSizeConstraint(TabGenesBtn, 9, 14)

	local TabFusionBtn = Instance.new("TextButton")
	TabFusionBtn.Name = "TabFusionBtn"
	TabFusionBtn.AnchorPoint = Vector2.new(1, 0)
	TabFusionBtn.Position = UDim2.fromScale(1, 0)
	TabFusionBtn.Size = UDim2.new(0.333, -4, 1, 0)
	TabFusionBtn.BackgroundColor3 = THEME.InsetBg
	TabFusionBtn.Font = Enum.Font.GothamBlack
	TabFusionBtn.TextScaled = true
	TabFusionBtn.TextColor3 = THEME.TextDark
	TabFusionBtn.Text = "Fusion ???"
	TabFusionBtn.ZIndex = 24
	TabFusionBtn.Parent = TabBar
	addTextSizeConstraint(TabFusionBtn, 9, 14)

	-- ========================================================================
	-- 3. CORPS 2 COLONNES STRICT (Y = 94 à Height - 16, MARGES X = 20, GAP 12)
	-- ========================================================================

	local BodyContainer = Instance.new("Frame")
	BodyContainer.Name = "BodyContainer"
	BodyContainer.Position = UDim2.fromOffset(20, 94)
	BodyContainer.Size = UDim2.new(1, -40, 1, -110)
	BodyContainer.BackgroundTransparency = 1
	BodyContainer.ZIndex = 22
	BodyContainer.Parent = MachinePanel

	-- ------------------------------------------------------------------------
	-- 3A. COLONNE GAUCHE (28 % — Liste verticale de cartes horizontales)
	-- ------------------------------------------------------------------------

	local LeftPlantsCol = Instance.new("Frame")
	LeftPlantsCol.Name = "LeftPlantsCol"
	LeftPlantsCol.Position = UDim2.fromOffset(0, 0)
	LeftPlantsCol.Size = UDim2.fromScale(0.28, 1)
	LeftPlantsCol.BackgroundColor3 = THEME.InsetBg
	LeftPlantsCol.ZIndex = 22
	LeftPlantsCol.Parent = BodyContainer
	PetSimMenuTheme.ApplyInsetTray(LeftPlantsCol, { cornerRadius = 14, strokeThickness = 2.0 })

	local LeftColContent = createPaddedContent(LeftPlantsCol, 8, 8, 8, 8)

	local SeedListScroll = Instance.new("ScrollingFrame")
	SeedListScroll.Name = "SeedListScroll"
	SeedListScroll.Position = UDim2.fromOffset(0, 0)
	SeedListScroll.Size = UDim2.fromScale(1, 1)
	SeedListScroll.BackgroundTransparency = 1
	SeedListScroll.BorderSizePixel = 0
	SeedListScroll.ScrollingDirection = Enum.ScrollingDirection.Y
	SeedListScroll.ScrollBarThickness = 4
	SeedListScroll.ScrollBarImageColor3 = THEME.InsetBorder
	SeedListScroll.AutomaticCanvasSize = Enum.AutomaticSize.None
	SeedListScroll.CanvasSize = UDim2.fromOffset(0, 0)
	SeedListScroll.ZIndex = 23
	SeedListScroll.Parent = LeftColContent

	-- Barre inline de renommage (visible uniquement quand l'utilisateur clique ✏️ sur une custom)
	local RenameInlineBar = Instance.new("Frame")
	RenameInlineBar.Name = "RenameInlineBar"
	RenameInlineBar.AnchorPoint = Vector2.new(0, 1)
	RenameInlineBar.Position = UDim2.new(0, 0, 1, -38)
	RenameInlineBar.Size = UDim2.new(1, 0, 0, 30)
	RenameInlineBar.BackgroundTransparency = 1
	RenameInlineBar.Visible = false
	RenameInlineBar.ZIndex = 25
	RenameInlineBar.Parent = LeftColContent

	local RenameSeedInput = Instance.new("TextBox")
	RenameSeedInput.Name = "RenameSeedInput"
	RenameSeedInput.Position = UDim2.fromScale(0, 0)
	RenameSeedInput.Size = UDim2.new(1, -44, 1, 0)
	RenameSeedInput.BackgroundColor3 = THEME.WindowTop
	RenameSeedInput.ClearTextOnFocus = false
	RenameSeedInput.PlaceholderText = "Nouveau nom..."
	RenameSeedInput.PlaceholderColor3 = THEME.TextMuted
	RenameSeedInput.Font = Enum.Font.GothamBold
	RenameSeedInput.TextSize = 11
	RenameSeedInput.TextXAlignment = Enum.TextXAlignment.Left
	RenameSeedInput.TextColor3 = THEME.TextDark
	RenameSeedInput.Text = ""
	RenameSeedInput.ZIndex = 26
	RenameSeedInput.Parent = RenameInlineBar
	addCorner(RenameSeedInput, 8)
	addStroke(RenameSeedInput, THEME.InsetBorder, 1.8, 0)
	addPadding(RenameSeedInput, 0, 6, 0, 6)

	local RenameConfirmBtn = Instance.new("TextButton")
	RenameConfirmBtn.Name = "RenameConfirmBtn"
	RenameConfirmBtn.AnchorPoint = Vector2.new(1, 0)
	RenameConfirmBtn.Position = UDim2.fromScale(1, 0)
	RenameConfirmBtn.Size = UDim2.new(0, 40, 1, 0)
	RenameConfirmBtn.BackgroundColor3 = THEME.GreenAccent
	RenameConfirmBtn.Font = Enum.Font.GothamBlack
	RenameConfirmBtn.TextScaled = true
	RenameConfirmBtn.TextColor3 = WHITE_TEXT
	RenameConfirmBtn.Text = "OK"
	RenameConfirmBtn.ZIndex = 26
	RenameConfirmBtn.Parent = RenameInlineBar
	addTextSizeConstraint(RenameConfirmBtn, 9, 12)
	applyButtonVariant(
		RenameConfirmBtn,
		"Green",
		{ cornerRadius = 8, strokeThickness = 2.0, minTextSize = 9, maxTextSize = 12 }
	)

	-- Mini barre d'actions basse (hauteur 32 px, visible uniquement sur une graine custom)
	local CustomSeedActionsBar = Instance.new("Frame")
	CustomSeedActionsBar.Name = "CustomSeedActionsBar"
	CustomSeedActionsBar.AnchorPoint = Vector2.new(0, 1)
	CustomSeedActionsBar.Position = UDim2.fromScale(0, 1)
	CustomSeedActionsBar.Size = UDim2.new(1, 0, 0, 32)
	CustomSeedActionsBar.BackgroundTransparency = 1
	CustomSeedActionsBar.Visible = false
	CustomSeedActionsBar.ZIndex = 25
	CustomSeedActionsBar.Parent = LeftColContent

	local FavoriteSeedBtn = Instance.new("TextButton")
	FavoriteSeedBtn.Name = "FavoriteSeedBtn"
	FavoriteSeedBtn.Position = UDim2.fromScale(0, 0)
	FavoriteSeedBtn.Size = UDim2.new(0.22, -2, 1, 0)
	FavoriteSeedBtn.BackgroundColor3 = THEME.InsetBg
	FavoriteSeedBtn.Font = Enum.Font.GothamBlack
	FavoriteSeedBtn.TextScaled = true
	FavoriteSeedBtn.TextColor3 = THEME.TextDark
	FavoriteSeedBtn.Text = "Fav"
	FavoriteSeedBtn.ZIndex = 26
	FavoriteSeedBtn.Parent = CustomSeedActionsBar
	addTextSizeConstraint(FavoriteSeedBtn, 10, 14)
	applyButtonVariant(
		FavoriteSeedBtn,
		"InactiveTab",
		{ cornerRadius = 8, strokeThickness = 2.0, minTextSize = 10, maxTextSize = 14 }
	)

	local RenameToggleBtn = Instance.new("TextButton")
	RenameToggleBtn.Name = "RenameToggleBtn"
	RenameToggleBtn.AnchorPoint = Vector2.new(0, 0)
	RenameToggleBtn.Position = UDim2.fromScale(0.23, 0)
	RenameToggleBtn.Size = UDim2.new(0.22, -2, 1, 0)
	RenameToggleBtn.BackgroundColor3 = THEME.InsetBg
	RenameToggleBtn.Font = Enum.Font.GothamBlack
	RenameToggleBtn.TextScaled = true
	RenameToggleBtn.TextColor3 = THEME.TextDark
	RenameToggleBtn.Text = "Nom"
	RenameToggleBtn.ZIndex = 26
	RenameToggleBtn.Parent = CustomSeedActionsBar
	addTextSizeConstraint(RenameToggleBtn, 10, 14)
	applyButtonVariant(
		RenameToggleBtn,
		"InactiveTab",
		{ cornerRadius = 8, strokeThickness = 2.0, minTextSize = 10, maxTextSize = 14 }
	)

	local RecycleSeedBtn = Instance.new("TextButton")
	RecycleSeedBtn.Name = "RecycleSeedBtn"
	RecycleSeedBtn.AnchorPoint = Vector2.new(1, 0)
	RecycleSeedBtn.Position = UDim2.fromScale(1, 0)
	RecycleSeedBtn.Size = UDim2.new(0.54, -2, 1, 0)
	RecycleSeedBtn.BackgroundColor3 = Color3.fromRGB(255, 96, 106)
	RecycleSeedBtn.Font = Enum.Font.GothamBlack
	RecycleSeedBtn.TextScaled = true
	RecycleSeedBtn.TextColor3 = WHITE_TEXT
	RecycleSeedBtn.Text = "Recycler +35 $"
	RecycleSeedBtn.ZIndex = 26
	RecycleSeedBtn.Parent = CustomSeedActionsBar
	addTextSizeConstraint(RecycleSeedBtn, 7, 12)
	applyButtonVariant(
		RecycleSeedBtn,
		"Red",
		{ cornerRadius = 8, strokeThickness = 2.0, minTextSize = 7, maxTextSize = 12 }
	)

	-- ------------------------------------------------------------------------
	-- 3B. HÔTE SCÈNE DROITE (72 % largeur, gap 12 px) — Onglets Greffer / Gènes / Fusion
	-- ------------------------------------------------------------------------

	local RightStageHost = Instance.new("Frame")
	RightStageHost.Name = "RightStageHost"
	RightStageHost.Position = UDim2.new(0.28, 12, 0, 0)
	RightStageHost.Size = UDim2.new(0.72, -12, 1, 0)
	RightStageHost.BackgroundTransparency = 1
	RightStageHost.ZIndex = 22
	RightStageHost.Parent = BodyContainer

	-- ========================================================================
	-- 4. ONGLET 1 : SCÈNE DROITE 3D RADIALE (`RightStage` / `Greffer`)
	-- ========================================================================

	local RightStage = Instance.new("Frame")
	RightStage.Name = "RightStage"
	RightStage.Size = UDim2.fromScale(1, 1)
	RightStage.BackgroundColor3 = THEME.SkyTop
	RightStage.BackgroundTransparency = 1
	RightStage.BorderSizePixel = 0
	RightStage.ClipsDescendants = true
	RightStage.Visible = true
	RightStage.ZIndex = 22
	RightStage.Parent = RightStageHost
	addCorner(RightStage, 14)
	addStroke(RightStage, Color3.fromRGB(82, 162, 232), 2.2, 0)

	-- Fond ciel dégradé + rayons sunburst doux derrière la scène 3D
	PetSimMenuTheme.AttachSkySunburst(RightStage, {
		cornerRadius = 14,
		zIndex = 23,
	})

	local RightStageContent, RightStagePadding = createPaddedContent(RightStage, 8, 12, 8, 12)
	RightStageContent.ZIndex = 25

	-- Voile flash de confirmation lors d'une greffe ou naissance hybride réussie (Or/Vert lumineux)
	local GraftSuccessFlash = Instance.new("Frame")
	GraftSuccessFlash.Name = "GraftSuccessFlash"
	GraftSuccessFlash.Size = UDim2.fromScale(1, 1)
	GraftSuccessFlash.BackgroundColor3 = THEME.GreenAccent
	GraftSuccessFlash.BackgroundTransparency = 1
	GraftSuccessFlash.BorderSizePixel = 0
	GraftSuccessFlash.Visible = false
	GraftSuccessFlash.ZIndex = 33
	GraftSuccessFlash.Parent = RightStage
	addCorner(GraftSuccessFlash, 14)

	-- Bordures lumineuses synchronisées sur les séquences du Labo (sans toucher ModalAnimScale)
	local LabBorderGlow = Instance.new("Frame")
	LabBorderGlow.Name = "LabBorderGlow"
	LabBorderGlow.Size = UDim2.fromScale(1, 1)
	LabBorderGlow.BackgroundTransparency = 1
	LabBorderGlow.BorderSizePixel = 0
	LabBorderGlow.Visible = false
	LabBorderGlow.ZIndex = 34
	LabBorderGlow.Parent = RightStage
	addCorner(LabBorderGlow, 14)
	local LabBorderStroke = addStroke(LabBorderGlow, THEME.GoldAccent, 0, 1)

	local MachineBorderGlow = Instance.new("Frame")
	MachineBorderGlow.Name = "MachineBorderGlow"
	MachineBorderGlow.Size = UDim2.fromScale(1, 1)
	MachineBorderGlow.BackgroundTransparency = 1
	MachineBorderGlow.BorderSizePixel = 0
	MachineBorderGlow.Visible = false
	MachineBorderGlow.ZIndex = 34
	MachineBorderGlow.Parent = MachinePanel
	addCorner(MachineBorderGlow, 18)
	local MachineBorderStroke = addStroke(MachineBorderGlow, THEME.GoldAccent, 0, 1)

	-- En-tête scène (48 px nominal, 26 px compact mobile) : Titre + Bannière Thème + Éclater + 360°
	local StageHeader = Instance.new("Frame")
	StageHeader.Name = "StageHeader"
	StageHeader.Position = UDim2.fromOffset(0, 0)
	StageHeader.Size = UDim2.new(1, 0, 0, 48)
	StageHeader.BackgroundTransparency = 1
	StageHeader.ZIndex = 29
	StageHeader.Parent = RightStageContent

	local ViewportSeedTitle = Instance.new("TextLabel")
	ViewportSeedTitle.Name = "ViewportSeedTitle"
	ViewportSeedTitle.BackgroundTransparency = 1
	ViewportSeedTitle.AnchorPoint = Vector2.new(0, 0)
	ViewportSeedTitle.Position = UDim2.fromOffset(0, 0)
	ViewportSeedTitle.Size = UDim2.new(1, -154, 0, 24)
	ViewportSeedTitle.Font = Enum.Font.GothamBlack
	ViewportSeedTitle.TextScaled = true
	ViewportSeedTitle.TextXAlignment = Enum.TextXAlignment.Center
	ViewportSeedTitle.TextTruncate = Enum.TextTruncate.AtEnd
	ViewportSeedTitle.TextColor3 = THEME.TextWhite
	ViewportSeedTitle.Text = "-"
	ViewportSeedTitle.ZIndex = 30
	ViewportSeedTitle.Parent = StageHeader
	addTextSizeConstraint(ViewportSeedTitle, 11, 21)
	PetSimMenuTheme.AddTextStroke(ViewportSeedTitle, THEME.InkBorder, 2.2, 0.04)

	local ExplodeToggleBtn = Instance.new("TextButton")
	ExplodeToggleBtn.Name = "ExplodeToggleBtn"
	ExplodeToggleBtn.AnchorPoint = Vector2.new(1, 0)
	ExplodeToggleBtn.Position = UDim2.new(1, -54, 0, 2)
	ExplodeToggleBtn.Size = UDim2.fromOffset(92, 24)
	ExplodeToggleBtn.BackgroundColor3 = THEME.InsetBg
	ExplodeToggleBtn.Font = Enum.Font.GothamBlack
	ExplodeToggleBtn.TextScaled = true
	ExplodeToggleBtn.TextColor3 = THEME.TextDark
	ExplodeToggleBtn.Text = "Éclater"
	ExplodeToggleBtn.ZIndex = 30
	ExplodeToggleBtn.Parent = StageHeader
	addTextSizeConstraint(ExplodeToggleBtn, 8, 11)
	applyButtonVariant(
		ExplodeToggleBtn,
		"InactiveTab",
		{ cornerRadius = 9, strokeThickness = 2.2, minTextSize = 8, maxTextSize = 11 }
	)

	local SpinToggleBtn = Instance.new("TextButton")
	SpinToggleBtn.Name = "SpinToggleBtn"
	SpinToggleBtn.AnchorPoint = Vector2.new(1, 0)
	SpinToggleBtn.Position = UDim2.new(1, 0, 0, 2)
	SpinToggleBtn.Size = UDim2.fromOffset(48, 24)
	SpinToggleBtn.BackgroundColor3 = Color3.fromRGB(56, 202, 255)
	SpinToggleBtn.Font = Enum.Font.GothamBlack
	SpinToggleBtn.TextScaled = true
	SpinToggleBtn.TextColor3 = THEME.TextWhite
	SpinToggleBtn.Text = "360°"
	SpinToggleBtn.ZIndex = 30
	SpinToggleBtn.Parent = StageHeader
	addTextSizeConstraint(SpinToggleBtn, 9, 12)
	applyButtonVariant(
		SpinToggleBtn,
		"Cyan",
		{ cornerRadius = 9, strokeThickness = 2.2, minTextSize = 9, maxTextSize = 12 }
	)

	local CenterBadgesRow = Instance.new("Frame")
	CenterBadgesRow.Name = "CenterBadgesRow"
	CenterBadgesRow.Position = UDim2.fromOffset(0, 26)
	CenterBadgesRow.Size = UDim2.new(1, 0, 0, 20)
	CenterBadgesRow.BackgroundTransparency = 1
	CenterBadgesRow.ZIndex = 29
	CenterBadgesRow.Parent = StageHeader

	local CenterBadgesLayout = Instance.new("UIListLayout")
	CenterBadgesLayout.FillDirection = Enum.FillDirection.Horizontal
	CenterBadgesLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	CenterBadgesLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	CenterBadgesLayout.SortOrder = Enum.SortOrder.LayoutOrder
	CenterBadgesLayout.Padding = UDim.new(0, 6)
	CenterBadgesLayout.Parent = CenterBadgesRow

	local ThemeBannerFrame = Instance.new("Frame")
	ThemeBannerFrame.Name = "ThemeBannerFrame"
	ThemeBannerFrame.LayoutOrder = 1
	ThemeBannerFrame.Size = UDim2.fromOffset(112, 20)
	ThemeBannerFrame.BackgroundTransparency = 1
	ThemeBannerFrame.ZIndex = 30
	ThemeBannerFrame.Parent = CenterBadgesRow

	local ElementBadgeHost = Instance.new("Frame")
	ElementBadgeHost.Name = "ElementBadgeHost"
	ElementBadgeHost.LayoutOrder = 2
	ElementBadgeHost.Size = UDim2.fromOffset(20, 20)
	ElementBadgeHost.BackgroundTransparency = 1
	ElementBadgeHost.Visible = false
	ElementBadgeHost.ZIndex = 30
	ElementBadgeHost.Parent = CenterBadgesRow

	local CenterRarityHost = Instance.new("Frame")
	CenterRarityHost.Name = "CenterRarityHost"
	CenterRarityHost.LayoutOrder = 3
	CenterRarityHost.Size = UDim2.fromOffset(16, 16)
	CenterRarityHost.BackgroundTransparency = 1
	CenterRarityHost.ZIndex = 30
	CenterRarityHost.Parent = CenterBadgesRow

	-- Pilule dorée lumineuse affichant le nombre et le nom des synergies actives
	local SynergyBadgePill = Instance.new("Frame")
	SynergyBadgePill.Name = "SynergyBadgePill"
	SynergyBadgePill.LayoutOrder = 4
	SynergyBadgePill.Size = UDim2.fromOffset(0, 18)
	SynergyBadgePill.AutomaticSize = Enum.AutomaticSize.X
	SynergyBadgePill.BackgroundColor3 = THEME.GoldPillBg
	SynergyBadgePill.BorderSizePixel = 0
	SynergyBadgePill.Visible = false
	SynergyBadgePill.ZIndex = 30
	SynergyBadgePill.Parent = CenterBadgesRow
	addCorner(SynergyBadgePill, 999)
	addStroke(SynergyBadgePill, THEME.GoldPillBorder, 1.6, 0)
	addPadding(SynergyBadgePill, 0, 7, 0, 7)

	local SynergyBadgeLabel = Instance.new("TextLabel")
	SynergyBadgeLabel.Name = "Label"
	SynergyBadgeLabel.BackgroundTransparency = 1
	SynergyBadgeLabel.Size = UDim2.fromOffset(0, 18)
	SynergyBadgeLabel.AutomaticSize = Enum.AutomaticSize.X
	SynergyBadgeLabel.Font = Enum.Font.GothamBlack
	SynergyBadgeLabel.TextSize = 10
	SynergyBadgeLabel.TextColor3 = THEME.TextDark
	SynergyBadgeLabel.Text = ""
	SynergyBadgeLabel.ZIndex = 31
	SynergyBadgeLabel.Parent = SynergyBadgePill

	-- Zone centrale : 3 slots gauche + Viewport 3D transparent sur ciel sunburst + 3 slots droite
	local StageMiddle = Instance.new("Frame")
	StageMiddle.Name = "StageMiddle"
	StageMiddle.Position = UDim2.fromOffset(0, 50)
	StageMiddle.Size = UDim2.new(1, 0, 1, -138)
	StageMiddle.BackgroundTransparency = 1
	StageMiddle.ZIndex = 25
	StageMiddle.Parent = RightStageContent

	-- Calque des 6 connecteurs pointillés blancs (ou or sur le slot actif)
	local ConnectorsLayer = Instance.new("Frame")
	ConnectorsLayer.Name = "ConnectorsLayer"
	ConnectorsLayer.Size = UDim2.fromScale(1, 1)
	ConnectorsLayer.BackgroundTransparency = 1
	ConnectorsLayer.ZIndex = 25
	ConnectorsLayer.Parent = StageMiddle

	local LeftSlotsCol = Instance.new("Frame")
	LeftSlotsCol.Name = "LeftSlotsCol"
	LeftSlotsCol.Position = UDim2.fromScale(0.01, 0)
	LeftSlotsCol.Size = UDim2.fromScale(0.22, 1)
	LeftSlotsCol.BackgroundTransparency = 1
	LeftSlotsCol.ZIndex = 27
	LeftSlotsCol.Parent = StageMiddle

	local RightSlotsCol = Instance.new("Frame")
	RightSlotsCol.Name = "RightSlotsCol"
	RightSlotsCol.AnchorPoint = Vector2.new(1, 0)
	RightSlotsCol.Position = UDim2.fromScale(0.99, 0)
	RightSlotsCol.Size = UDim2.fromScale(0.22, 1)
	RightSlotsCol.BackgroundTransparency = 1
	RightSlotsCol.ZIndex = 27
	RightSlotsCol.Parent = StageMiddle

	-- Scène 3D centrale transparente sur le ciel + sunburst (sans socle sombre GW2)
	local CenterStage = Instance.new("Frame")
	CenterStage.Name = "CenterStage"
	CenterStage.AnchorPoint = Vector2.new(0.5, 0.5)
	CenterStage.Position = UDim2.fromScale(0.5, 0.5)
	CenterStage.Size = UDim2.fromScale(0.56, 1)
	CenterStage.BackgroundTransparency = 1
	CenterStage.ZIndex = 26
	CenterStage.Parent = StageMiddle

	local ViewportCard = Instance.new("Frame")
	ViewportCard.Name = "ViewportCard"
	ViewportCard.AnchorPoint = Vector2.new(0.5, 0.5)
	ViewportCard.Position = UDim2.fromScale(0.5, 0.5)
	ViewportCard.Size = UDim2.fromScale(1, 0.96)
	ViewportCard.BackgroundTransparency = 1
	ViewportCard.BorderSizePixel = 0
	ViewportCard.ZIndex = 27
	ViewportCard.Parent = CenterStage

	local ViewportCardPulseScale = Instance.new("UIScale")
	ViewportCardPulseScale.Name = "ViewportCardPulseScale"
	ViewportCardPulseScale.Scale = 1
	ViewportCardPulseScale.Parent = ViewportCard

	local viewportPreview = OrganViewportPreview.Create(ViewportCard, PetSimMenuTheme.GetViewportStyleOptions())
	panelTrove:Add(function()
		if viewportPreview and typeof(viewportPreview.Destroy) == "function" then
			viewportPreview.Destroy()
		end
	end)

	if viewportPreview and viewportPreview.Viewport then
		viewportPreview.Viewport.ZIndex = 28
		local previewCam = viewportPreview.Viewport:FindFirstChild("PreviewCamera")
		if previewCam and previewCam:IsA("Camera") then
			previewCam.FieldOfView = 30
		end
	end

	-- Synchronise l'état visuel du bouton Vue Explosée (`🧩 Éclater` / `🧩 Assembler`)
	local function syncExplodeButton()
		local isExp = typeof(viewportPreview.IsExploded) == "function" and viewportPreview.IsExploded()
		ExplodeToggleBtn.Text = if isExp then "Assembler" else "Éclater"
		applyButtonVariant(ExplodeToggleBtn, if isExp then "Gold" else "InactiveTab", {
			cornerRadius = 9,
			strokeThickness = 2.2,
			minTextSize = 8,
			maxTextSize = 11,
		})
	end

	panelTrove:Connect(ExplodeToggleBtn.MouseButton1Click, function()
		if typeof(viewportPreview.IsAnimating) == "function" and viewportPreview.IsAnimating() then
			return
		end
		AudioManager.PlayUI("Click")
		local currentlyExploded = typeof(viewportPreview.IsExploded) == "function" and viewportPreview.IsExploded()
		if typeof(viewportPreview.SetExploded) == "function" then
			viewportPreview.SetExploded(not currentlyExploded, false)
		end
		syncExplodeButton()
	end)

	panelTrove:Connect(SpinToggleBtn.MouseButton1Click, function()
		AudioManager.PlayUI("Click")
		local nextSpin = not viewportPreview.IsSpinEnabled()
		viewportPreview.SetSpinEnabled(nextSpin)
		applyButtonVariant(SpinToggleBtn, if nextSpin then "Cyan" else "Muted", {
			cornerRadius = 9,
			strokeThickness = 2.2,
			minTextSize = 9,
			maxTextSize = 12,
		})
	end)

	-- Pied de scène INTÉGRÉ À L'INTÉRIEUR DU CADRE (84 px nominal, 42 px compact mobile)
	local StageFooter = Instance.new("Frame")
	StageFooter.Name = "StageFooter"
	StageFooter.AnchorPoint = Vector2.new(0, 1)
	StageFooter.Position = UDim2.fromScale(0, 1)
	StageFooter.Size = UDim2.new(1, 0, 0, 84)
	StageFooter.BackgroundTransparency = 1
	StageFooter.ZIndex = 29
	StageFooter.Parent = RightStageContent

	-- Pilule claire pastel crème-ciel `Avant → Après` (au-dessus de `GraftConfirmBtn`)
	local GraftPreviewBar = Instance.new("Frame")
	GraftPreviewBar.Name = "GraftPreviewBar"
	GraftPreviewBar.Position = UDim2.fromOffset(0, 0)
	GraftPreviewBar.Size = UDim2.new(1, 0, 0, 34)
	GraftPreviewBar.BackgroundColor3 = Color3.fromRGB(239, 247, 255)
	GraftPreviewBar.BackgroundTransparency = 0
	GraftPreviewBar.BorderSizePixel = 0
	GraftPreviewBar.ZIndex = 29
	GraftPreviewBar.Parent = StageFooter
	addCorner(GraftPreviewBar, 10)
	addStroke(GraftPreviewBar, Color3.fromRGB(152, 194, 236), 2.0, 0)

	local GraftPreviewContent = createPaddedContent(GraftPreviewBar, 2, 10, 2, 10)

	local GraftPreviewLabel = Instance.new("TextLabel")
	GraftPreviewLabel.Name = "GraftPreviewLabel"
	GraftPreviewLabel.BackgroundTransparency = 1
	GraftPreviewLabel.Size = UDim2.fromScale(1, 1)
	GraftPreviewLabel.Font = Enum.Font.GothamBold
	GraftPreviewLabel.RichText = true
	GraftPreviewLabel.TextScaled = true
	GraftPreviewLabel.TextXAlignment = Enum.TextXAlignment.Center
	GraftPreviewLabel.TextYAlignment = Enum.TextYAlignment.Center
	GraftPreviewLabel.TextColor3 = THEME.TextDark
	GraftPreviewLabel.Text = "Clique sur un organe pour comparer Avant → Après"
	GraftPreviewLabel.ZIndex = 30
	GraftPreviewLabel.Parent = GraftPreviewContent
	addTextSizeConstraint(GraftPreviewLabel, 8, 12)

	local GraftActionRow = Instance.new("Frame")
	GraftActionRow.Name = "GraftActionRow"
	GraftActionRow.AnchorPoint = Vector2.new(0.5, 1)
	GraftActionRow.Position = UDim2.new(0.5, 0, 1, -2)
	GraftActionRow.Size = UDim2.new(1, 0, 0, 42)
	GraftActionRow.BackgroundTransparency = 1
	GraftActionRow.ZIndex = 29
	GraftActionRow.Parent = StageFooter

	-- Badge Bon ADN -50 % Cash (issu de `weedProgress.dnaVouchers` / `labDiscountVouchers`)
	local DnaVoucherBadge = Instance.new("Frame")
	DnaVoucherBadge.Name = "DnaVoucherBadge"
	DnaVoucherBadge.AnchorPoint = Vector2.new(0, 0.5)
	DnaVoucherBadge.Position = UDim2.fromScale(0, 0.5)
	DnaVoucherBadge.Size = UDim2.fromOffset(112, 34)
	DnaVoucherBadge.BackgroundColor3 = THEME.GoldPillBg
	DnaVoucherBadge.BorderSizePixel = 0
	DnaVoucherBadge.Visible = false
	DnaVoucherBadge.ZIndex = 30
	DnaVoucherBadge.Parent = GraftActionRow
	addCorner(DnaVoucherBadge, 9)
	addStroke(DnaVoucherBadge, THEME.GoldPillBorder, 1.8, 0)

	local DnaVoucherLabel = Instance.new("TextLabel")
	DnaVoucherLabel.Name = "Label"
	DnaVoucherLabel.BackgroundTransparency = 1
	DnaVoucherLabel.AnchorPoint = Vector2.new(0.5, 0.5)
	DnaVoucherLabel.Position = UDim2.fromScale(0.5, 0.5)
	DnaVoucherLabel.Size = UDim2.fromScale(0.92, 0.84)
	DnaVoucherLabel.Font = Enum.Font.GothamBlack
	DnaVoucherLabel.TextScaled = true
	DnaVoucherLabel.TextColor3 = THEME.TextDark
	DnaVoucherLabel.Text = "BON -50% CASH"
	DnaVoucherLabel.ZIndex = 31
	DnaVoucherLabel.Parent = DnaVoucherBadge
	addTextSizeConstraint(DnaVoucherLabel, 7, 11)

	local GraftConfirmBtn = Instance.new("TextButton")
	GraftConfirmBtn.Name = "GraftConfirmBtn"
	GraftConfirmBtn.AnchorPoint = Vector2.new(0.5, 0.5)
	GraftConfirmBtn.Position = UDim2.fromScale(0.5, 0.5)
	GraftConfirmBtn.Size = UDim2.new(0.76, 0, 0, 42)
	GraftConfirmBtn.BackgroundColor3 = Color3.fromRGB(56, 202, 255)
	GraftConfirmBtn.Font = Enum.Font.GothamBlack
	GraftConfirmBtn.TextScaled = true
	GraftConfirmBtn.TextColor3 = THEME.TextWhite
	GraftConfirmBtn.Text = "Sélectionne un organe à greffer"
	GraftConfirmBtn.ZIndex = 30
	GraftConfirmBtn.Parent = GraftActionRow
	addTextSizeConstraint(GraftConfirmBtn, 9, 16)
	applyButtonVariant(
		GraftConfirmBtn,
		"Cyan",
		{ cornerRadius = 12, strokeThickness = 2.6, minTextSize = 9, maxTextSize = 16 }
	)

	local GraftBtnConstraint = Instance.new("UISizeConstraint")
	GraftBtnConstraint.MinSize = Vector2.new(140, 24)
	GraftBtnConstraint.MaxSize = Vector2.new(440, 44)
	GraftBtnConstraint.Parent = GraftConfirmBtn

	local GraftBtnScale = Instance.new("UIScale")
	GraftBtnScale.Name = "GraftBtnScale"
	GraftBtnScale.Scale = 1
	GraftBtnScale.Parent = GraftConfirmBtn

	local activeTweens: { [Instance]: Tween } = {}
	local function playScaleBounce(scaleObj: UIScale, startScale: number, duration: number)
		local prev = activeTweens[scaleObj]
		if prev then
			prev:Cancel()
			activeTweens[scaleObj] = nil
		end
		if type(PetSimMenuTheme.SpringStop) == "function" then
			PetSimMenuTheme.SpringStop(scaleObj, "Scale")
		end
		if type(PetSimMenuTheme.IsReducedMotion) == "function" and PetSimMenuTheme.IsReducedMotion() then
			scaleObj.Scale = 1
			return
		end
		scaleObj.Scale = startScale
		if type(PetSimMenuTheme.SpringTarget) == "function" then
			PetSimMenuTheme.SpringTarget(scaleObj, 0.72, 6.2, { Scale = 1 })
			return
		end
		local tw = TweenService:Create(
			scaleObj,
			TweenInfo.new(duration, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ Scale = 1 }
		)
		activeTweens[scaleObj] = tw
		tw.Completed:Connect(function()
			if activeTweens[scaleObj] == tw then
				activeTweens[scaleObj] = nil
			end
		end)
		tw:Play()
	end

	local function pulseLabBorderAndCard(isHybrid: boolean, intensity: number)
		if type(PetSimMenuTheme.IsReducedMotion) == "function" and PetSimMenuTheme.IsReducedMotion() then
			return
		end
		local pulseCol = if isHybrid then THEME.GoldAccent else THEME.GreenAccent
		local dur = if intensity >= 1.4 then 0.48 else 0.36
		local cardPeak = 1 + 0.045 * math.clamp(intensity, 0.25, 1.8)
		playScaleBounce(ViewportCardPulseScale, cardPeak, dur * 0.72)

		local peakThick = if intensity >= 1.4 then 4.0 elseif intensity >= 0.6 then 3.0 else 1.8
		local peakTrans = if intensity >= 1.4 then 0.12 elseif intensity >= 0.6 then 0.22 else 0.52

		local function animBorder(frame: Frame, stroke: UIStroke)
			local prev = activeTweens[stroke]
			if prev then
				prev:Cancel()
				activeTweens[stroke] = nil
			end
			stroke.Color = pulseCol
			stroke.Thickness = peakThick
			stroke.Transparency = peakTrans
			frame.Visible = true
			local tw = TweenService:Create(
				stroke,
				TweenInfo.new(dur, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ Thickness = 0, Transparency = 1 }
			)
			activeTweens[stroke] = tw
			tw.Completed:Connect(function()
				if activeTweens[stroke] == tw then
					activeTweens[stroke] = nil
					stroke.Thickness = 0
					stroke.Transparency = 1
					frame.Visible = false
				end
			end)
			tw:Play()
		end

		animBorder(LabBorderGlow, LabBorderStroke)
		animBorder(MachineBorderGlow, MachineBorderStroke)
	end

	local function resetLabJuiceOverlays()
		for _, target in ipairs({
			GraftSuccessFlash :: Instance,
			LabBorderStroke :: Instance,
			MachineBorderStroke :: Instance,
			ViewportCardPulseScale :: Instance,
		}) do
			local tw = activeTweens[target]
			if tw then
				tw:Cancel()
				activeTweens[target] = nil
			end
		end
		GraftSuccessFlash.BackgroundTransparency = 1
		GraftSuccessFlash.Visible = false
		LabBorderStroke.Thickness = 0
		LabBorderStroke.Transparency = 1
		LabBorderGlow.Visible = false
		MachineBorderStroke.Thickness = 0
		MachineBorderStroke.Transparency = 1
		MachineBorderGlow.Visible = false
		if type(PetSimMenuTheme.SpringStop) == "function" then
			PetSimMenuTheme.SpringStop(ViewportCardPulseScale, "Scale")
			PetSimMenuTheme.SpringStop(GraftBtnScale, "Scale")
		end
		ViewportCardPulseScale.Scale = 1
		GraftBtnScale.Scale = 1
	end

	local function flashGraftSuccess(isHybrid: boolean)
		if type(PetSimMenuTheme.IsReducedMotion) == "function" and PetSimMenuTheme.IsReducedMotion() then
			resetLabJuiceOverlays()
			return
		end
		local profile = JuiceConfig.GetEffectiveProfile(nil, "Eleve")
		local intensity = tonumber(profile.labSquashAndBurst) or 1.0

		local prev = activeTweens[GraftSuccessFlash]
		if prev then
			prev:Cancel()
			activeTweens[GraftSuccessFlash] = nil
		end
		-- Flash Or / Vert lumineux (jamais de flash blanc aveuglant)
		GraftSuccessFlash.BackgroundColor3 = if isHybrid then THEME.GoldAccent else THEME.GreenAccent
		GraftSuccessFlash.BackgroundTransparency = if intensity >= 1.4
			then (if isHybrid then 0.42 else 0.48)
			elseif intensity >= 0.6 then (if isHybrid then 0.52 else 0.58)
			else 0.74
		GraftSuccessFlash.Visible = true
		local dur = if intensity >= 1.4 then 0.48 else 0.38
		local tw = TweenService:Create(
			GraftSuccessFlash,
			TweenInfo.new(dur, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ BackgroundTransparency = 1 }
		)
		activeTweens[GraftSuccessFlash] = tw
		tw.Completed:Connect(function()
			if activeTweens[GraftSuccessFlash] == tw then
				activeTweens[GraftSuccessFlash] = nil
				GraftSuccessFlash.Visible = false
			end
		end)
		tw:Play()
		pulseLabBorderAndCard(isHybrid, intensity)
	end

	-- Table persistante des 6 slots radiaux unifiés ardoise/or (déclarée avant le layout responsive)
	local radialSlotRefs: { [string]: RadialSlotRef } = {}

	-- Déclarations anticipées pour les tweens Popover & layout responsive (Gènes / Fusion)
	local DonorPopoverBackdrop: TextButton
	local DonorPopoverPanel: Frame
	local DonorPopoverConstraint: UISizeConstraint
	local GenesPadding: UIPadding?
	local MachinePreviewCardRef: Frame?
	local GenesAndBankScrollRef: ScrollingFrame?
	local FusionPadding: UIPadding?
	local FusionDescCardRef: Frame?
	local FusionParentsRowRef: Frame?
	local HybridRecipeHintCardRef: Frame?
	local AbsorbToggleBtnRef: TextButton?
	local HybridizeButtonRef: TextButton?
	local HybridBtnConstraintRef: UISizeConstraint?
	local fusionParentCardRefs: {
		{
			portrait: Frame,
			nameLbl: TextLabel,
			hintLbl: TextLabel,
			useBtn: TextButton,
		}
	} =
		{}

	-- Compactage responsive mobile (`800×360` où `ScreenGui = 705×280`) et fallback compact `RightStage < 280 px`
	local lastResponsiveCompact: boolean? = nil
	local function applyResponsiveStageLayout()
		local cam = Workspace.CurrentCamera
		local vpY = if cam and cam.ViewportSize.Y > 0 then cam.ViewportSize.Y else ctx.ScreenGui.AbsoluteSize.Y
		local guiH = ctx.ScreenGui.AbsoluteSize.Y
		local isUltraCompact = (vpY > 0 and vpY < 390) or (guiH > 0 and guiH <= 290)
		local isSmallViewport = (vpY > 0 and vpY < 450) or (guiH > 0 and guiH <= 320)
		local isLargeDesktop = vpY >= 1300
		local closeSz = if isUltraCompact then 36 elseif isSmallViewport then 44 else 40

		if lastResponsiveCompact ~= isSmallViewport then
			lastResponsiveCompact = isSmallViewport
			PetSimMenuTheme.ApplyPanelFrame(MachinePanel, { isCompact = isSmallViewport })
			PetSimMenuTheme.ApplyHeaderRibbon(HeaderRibbon, HeaderTitle, "Cyan", {
				attachLeaves = true,
				titleText = "ORGAN LAB",
				isCompact = isSmallViewport,
			})
			PetSimMenuTheme.ApplyCloseButton(CloseButton, isSmallViewport)
		end

		if isSmallViewport then
			MachinePanel.Size = UDim2.fromScale(0.95, 0.96)
			MachineSizeConstraint.MinSize = Vector2.new(300, 268)
			MachineSizeConstraint.MaxSize = Vector2.new(940, 610)
			HeaderRibbon.AnchorPoint = Vector2.new(0.5, 0)
			HeaderRibbon.Position = UDim2.new(0.5, 0, 0, 4)
			HeaderRibbon.Size = UDim2.new(0.42, 0, 0, if isUltraCompact then 28 else 32)
			HeaderRibbonConstraint.MinSize = Vector2.new(136, if isUltraCompact then 26 else 30)
			CloseButton.Size = UDim2.fromOffset(closeSz, closeSz)
			CloseButton.Position = UDim2.new(1, -10, 0, 4)
			local subY = if isUltraCompact then 42 else 50
			local subH = if isUltraCompact then 26 else 30
			SubHeaderBar.Position = UDim2.fromOffset(12, subY)
			SubHeaderBar.Size = UDim2.new(1, -24, 0, subH)
			ResourcesRow.Size = UDim2.new(0.36, -4, 0, subH)
			CashPill.Size = UDim2.fromOffset(0, subH)
			CashPillConstraint.MinSize = Vector2.new(58, subH - 2)
			cashPillHandle.icon.Size = UDim2.fromOffset(15, 15)
			CashValueLabel.TextSize = 12
			cashPillHandle.pad.PaddingLeft = UDim.new(0, 6)
			cashPillHandle.pad.PaddingRight = UDim.new(0, 8)
			PartsPill.Size = UDim2.fromOffset(0, subH)
			PartsPillConstraint.MinSize = Vector2.new(44, subH - 2)
			partsPillHandle.icon.Size = UDim2.fromOffset(15, 15)
			PartsValueLabel.TextSize = 12
			partsPillHandle.pad.PaddingLeft = UDim.new(0, 6)
			partsPillHandle.pad.PaddingRight = UDim.new(0, 8)
			TabBar.Size = UDim2.new(0.63, 0, 0, subH)
			local bodyY = subY + subH + 4
			BodyContainer.Position = UDim2.fromOffset(12, bodyY)
			BodyContainer.Size = UDim2.new(1, -24, 1, -(bodyY + 10))

			RightStagePadding.PaddingTop = UDim.new(0, 4)
			RightStagePadding.PaddingBottom = UDim.new(0, 4)
			RightStagePadding.PaddingLeft = UDim.new(0, 8)
			RightStagePadding.PaddingRight = UDim.new(0, 8)

			-- En-tête compact 1 ligne (titre + badges élément/rareté + Éclater + 360°) sans collision avec StageMiddle
			StageHeader.Size = UDim2.new(1, 0, 0, 26)
			ViewportSeedTitle.Position = UDim2.fromOffset(0, 2)
			ViewportSeedTitle.Size = UDim2.new(1, -172, 0, 22)
			ViewportSeedTitle.TextXAlignment = Enum.TextXAlignment.Left
			ThemeBannerFrame.Visible = false
			CenterBadgesRow.AnchorPoint = Vector2.new(1, 0.5)
			CenterBadgesRow.Position = UDim2.new(1, -126, 0.5, 0)
			CenterBadgesRow.Size = UDim2.fromOffset(42, 20)
			ExplodeToggleBtn.Size = UDim2.fromOffset(78, 20)
			ExplodeToggleBtn.Position = UDim2.new(1, -44, 0, 3)
			SpinToggleBtn.Size = UDim2.fromOffset(40, 20)
			SpinToggleBtn.Position = UDim2.new(1, 0, 0, 3)

			StageFooter.Size = UDim2.new(1, 0, 0, 52)
			GraftPreviewBar.Size = UDim2.new(1, 0, 0, 17)
			GraftActionRow.Size = UDim2.new(1, 0, 0, 32)
			DnaVoucherBadge.Size = UDim2.fromOffset(78, 26)
			GraftBtnConstraint.MinSize = Vector2.new(120, 32)
			if DnaVoucherBadge.Visible then
				GraftConfirmBtn.AnchorPoint = Vector2.new(1, 0.5)
				GraftConfirmBtn.Position = UDim2.fromScale(1, 0.5)
				GraftConfirmBtn.Size = UDim2.new(1, -84, 0, 32)
			else
				GraftConfirmBtn.AnchorPoint = Vector2.new(0.5, 0.5)
				GraftConfirmBtn.Position = UDim2.fromScale(0.5, 0.5)
				GraftConfirmBtn.Size = UDim2.new(0.80, 0, 0, 32)
			end

			-- Libère la zone centrale pour les 3 lignes de slots sans collision
			StageMiddle.Position = UDim2.fromOffset(0, 28)
			StageMiddle.Size = UDim2.new(1, 0, 1, -82)

			LeftSlotsCol.Size = UDim2.fromScale(0.25, 1)
			RightSlotsCol.Size = UDim2.fromScale(0.25, 1)
			CenterStage.Size = UDim2.fromScale(0.48, 1)

			if DonorPopoverPanel and DonorPopoverConstraint then
				DonorPopoverPanel.Size = UDim2.fromScale(0.88, 0.90)
				DonorPopoverConstraint.MinSize = Vector2.new(280, 236)
			end
			for _, ref in pairs(radialSlotRefs) do
				local ratioObj = ref.button:FindFirstChildOfClass("UIAspectRatioConstraint")
				if ratioObj then
					ratioObj.AspectRatio = 1.32
				end
				ref.slotConstraint.MinSize = Vector2.new(44, 32)
				ref.slotConstraint.MaxSize = Vector2.new(54, 38)
				ref.button.Size = UDim2.fromOffset(52, 37)
				ref.slotPadding.PaddingTop = UDim.new(0, 2)
				ref.slotPadding.PaddingBottom = UDim.new(0, 2)
				ref.slotPadding.PaddingLeft = UDim.new(0, 2)
				ref.slotPadding.PaddingRight = UDim.new(0, 2)
				ref.slotLabelConstraint.MinTextSize = 10
				ref.slotLabelConstraint.MaxTextSize = 11
			end

			if GenesPadding and MachinePreviewCardRef and GenesAndBankScrollRef then
				GenesPadding.PaddingTop = UDim.new(0, 6)
				GenesPadding.PaddingBottom = UDim.new(0, 6)
				GenesPadding.PaddingLeft = UDim.new(0, 8)
				GenesPadding.PaddingRight = UDim.new(0, 8)
				MachinePreviewCardRef.Size = UDim2.new(1, 0, 0, 72)
				GenesAndBankScrollRef.Position = UDim2.fromOffset(0, 78)
				GenesAndBankScrollRef.Size = UDim2.new(1, 0, 1, -78)
			end

			if
				FusionPadding
				and FusionDescCardRef
				and FusionParentsRowRef
				and HybridRecipeHintCardRef
				and AbsorbToggleBtnRef
				and HybridizeButtonRef
				and HybridBtnConstraintRef
			then
				FusionPadding.PaddingTop = UDim.new(0, 5)
				FusionPadding.PaddingBottom = UDim.new(0, 5)
				FusionPadding.PaddingLeft = UDim.new(0, 8)
				FusionPadding.PaddingRight = UDim.new(0, 8)
				FusionDescCardRef.Size = UDim2.new(1, 0, 0, 22)
				FusionParentsRowRef.Position = UDim2.fromOffset(0, 26)
				FusionParentsRowRef.Size = UDim2.new(1, 0, 0, 62)
				HybridRecipeHintCardRef.Position = UDim2.fromOffset(0, 92)
				HybridRecipeHintCardRef.Size = UDim2.new(1, 0, 0, 28)
				AbsorbToggleBtnRef.Position = UDim2.fromOffset(0, 124)
				AbsorbToggleBtnRef.Size = UDim2.new(1, 0, 0, 26)
				HybridizeButtonRef.Position = UDim2.fromScale(0.5, 1)
				HybridizeButtonRef.Size = UDim2.new(0.76, 0, 0, 32)
				HybridBtnConstraintRef.MinSize = Vector2.new(150, 26)
				for _, cardRef in ipairs(fusionParentCardRefs) do
					cardRef.portrait.Size = UDim2.fromOffset(38, 38)
					cardRef.nameLbl.Position = UDim2.fromOffset(44, 16)
					cardRef.nameLbl.Size = UDim2.new(1, -46, 0, 22)
					cardRef.hintLbl.Position = UDim2.new(0, 44, 1, 0)
					cardRef.hintLbl.Size = UDim2.new(1, -46, 0, 12)
					cardRef.useBtn.Size = UDim2.fromOffset(44, 18)
				end
			end
		else
			MachinePanel.Size = UDim2.fromScale(0.84, 0.80)
			MachineSizeConstraint.MinSize = Vector2.new(320, 300)
			MachineSizeConstraint.MaxSize = if isLargeDesktop then Vector2.new(1140, 760) else Vector2.new(940, 610)
			HeaderRibbon.AnchorPoint = Vector2.new(0.5, 0)
			HeaderRibbon.Size = UDim2.new(0.42, 0, 0, 44)
			HeaderRibbon.Position = UDim2.new(0.5, 0, 0, -6)
			HeaderRibbonConstraint.MinSize = Vector2.new(150, 36)
			CloseButton.Size = UDim2.fromOffset(closeSz, closeSz)
			CloseButton.Position = UDim2.new(1, -14, 0, 10)
			SubHeaderBar.Position = UDim2.fromOffset(20, 56)
			SubHeaderBar.Size = UDim2.new(1, -40, 0, 40)
			ResourcesRow.Size = UDim2.new(0.35, -6, 0, 34)
			CashPill.Size = UDim2.fromOffset(0, 34)
			CashPillConstraint.MinSize = Vector2.new(76, 30)
			cashPillHandle.icon.Size = UDim2.fromOffset(20, 20)
			CashValueLabel.TextSize = 14
			cashPillHandle.pad.PaddingLeft = UDim.new(0, 8)
			cashPillHandle.pad.PaddingRight = UDim.new(0, 10)
			PartsPill.Size = UDim2.fromOffset(0, 34)
			PartsPillConstraint.MinSize = Vector2.new(54, 30)
			partsPillHandle.icon.Size = UDim2.fromOffset(20, 20)
			PartsValueLabel.TextSize = 14
			partsPillHandle.pad.PaddingLeft = UDim.new(0, 8)
			partsPillHandle.pad.PaddingRight = UDim.new(0, 10)
			TabBar.Size = UDim2.new(0.64, 0, 0, 34)
			BodyContainer.Position = UDim2.fromOffset(20, 102)
			BodyContainer.Size = UDim2.new(1, -40, 1, -118)

			RightStagePadding.PaddingTop = UDim.new(0, 8)
			RightStagePadding.PaddingBottom = UDim.new(0, 8)
			RightStagePadding.PaddingLeft = UDim.new(0, 12)
			RightStagePadding.PaddingRight = UDim.new(0, 12)

			ViewportSeedTitle.Position = UDim2.fromOffset(0, 0)
			ViewportSeedTitle.TextXAlignment = Enum.TextXAlignment.Center
			ThemeBannerFrame.Visible = true
			CenterBadgesRow.AnchorPoint = Vector2.new(0, 0)

			LeftSlotsCol.Size = UDim2.fromScale(0.22, 1)
			RightSlotsCol.Size = UDim2.fromScale(0.22, 1)
			CenterStage.Size = UDim2.fromScale(0.56, 1)
			GraftBtnConstraint.MinSize = Vector2.new(150, 38)

			if DonorPopoverPanel and DonorPopoverConstraint then
				DonorPopoverPanel.Size = UDim2.fromScale(0.76, 0.80)
				DonorPopoverConstraint.MinSize = Vector2.new(290, 260)
			end
			for _, ref in pairs(radialSlotRefs) do
				local ratioObj = ref.button:FindFirstChildOfClass("UIAspectRatioConstraint")
				if ratioObj then
					ratioObj.AspectRatio = 1
				end
				ref.slotConstraint.MinSize = Vector2.new(22, 22)
				ref.slotConstraint.MaxSize = Vector2.new(76, 76)
				ref.button.Size = UDim2.fromScale(0.92, 0.90)
				ref.slotPadding.PaddingTop = UDim.new(0, 5)
				ref.slotPadding.PaddingBottom = UDim.new(0, 5)
				ref.slotPadding.PaddingLeft = UDim.new(0, 5)
				ref.slotPadding.PaddingRight = UDim.new(0, 5)
				ref.slotLabelConstraint.MinTextSize = 10
				ref.slotLabelConstraint.MaxTextSize = 12
			end

			if GenesPadding and MachinePreviewCardRef and GenesAndBankScrollRef then
				GenesPadding.PaddingTop = UDim.new(0, 10)
				GenesPadding.PaddingBottom = UDim.new(0, 10)
				GenesPadding.PaddingLeft = UDim.new(0, 12)
				GenesPadding.PaddingRight = UDim.new(0, 12)
				MachinePreviewCardRef.Size = UDim2.new(1, 0, 0, 92)
				GenesAndBankScrollRef.Position = UDim2.fromOffset(0, 100)
				GenesAndBankScrollRef.Size = UDim2.new(1, 0, 1, -100)
			end

			if
				FusionPadding
				and FusionDescCardRef
				and FusionParentsRowRef
				and HybridRecipeHintCardRef
				and AbsorbToggleBtnRef
				and HybridizeButtonRef
				and HybridBtnConstraintRef
			then
				FusionPadding.PaddingTop = UDim.new(0, 10)
				FusionPadding.PaddingBottom = UDim.new(0, 10)
				FusionPadding.PaddingLeft = UDim.new(0, 12)
				FusionPadding.PaddingRight = UDim.new(0, 12)
				FusionDescCardRef.Size = UDim2.new(1, 0, 0, 40)
				FusionParentsRowRef.Position = UDim2.fromOffset(0, 48)
				FusionParentsRowRef.Size = UDim2.new(1, 0, 0, 96)
				HybridRecipeHintCardRef.Position = UDim2.fromOffset(0, 152)
				HybridRecipeHintCardRef.Size = UDim2.new(1, 0, 0, 48)
				AbsorbToggleBtnRef.Position = UDim2.fromOffset(0, 208)
				AbsorbToggleBtnRef.Size = UDim2.new(1, 0, 0, 38)
				HybridizeButtonRef.Position = UDim2.new(0.5, 0, 1, -2)
				HybridizeButtonRef.Size = UDim2.new(0.72, 0, 0, 42)
				HybridBtnConstraintRef.MinSize = Vector2.new(180, 36)
				for _, cardRef in ipairs(fusionParentCardRefs) do
					cardRef.portrait.Size = UDim2.fromOffset(52, 52)
					cardRef.nameLbl.Position = UDim2.fromOffset(58, 20)
					cardRef.nameLbl.Size = UDim2.new(1, -62, 0, 36)
					cardRef.hintLbl.Position = UDim2.new(0, 58, 1, 0)
					cardRef.hintLbl.Size = UDim2.new(1, -62, 0, 14)
					cardRef.useBtn.Size = UDim2.fromOffset(52, 22)
				end
			end

			local stageH = RightStage.AbsoluteSize.Y
			local isCompact = stageH > 0 and stageH < 280
			if isCompact then
				StageHeader.Size = UDim2.new(1, 0, 0, 40)
				ViewportSeedTitle.Size = UDim2.new(1, -148, 0, 20)
				ExplodeToggleBtn.Size = UDim2.fromOffset(88, 20)
				ExplodeToggleBtn.Position = UDim2.new(1, -50, 0, 1)
				SpinToggleBtn.Size = UDim2.fromOffset(44, 20)
				SpinToggleBtn.Position = UDim2.new(1, 0, 0, 1)
				CenterBadgesRow.Position = UDim2.fromOffset(0, 21)
				CenterBadgesRow.Size = UDim2.new(1, 0, 0, 18)
				StageMiddle.Position = UDim2.fromOffset(0, 42)
				StageMiddle.Size = UDim2.new(1, 0, 1, -108)
				StageFooter.Size = UDim2.new(1, 0, 0, 64)
				GraftPreviewBar.Size = UDim2.new(1, 0, 0, 24)
				GraftActionRow.Size = UDim2.new(1, 0, 0, 34)
				DnaVoucherBadge.Size = UDim2.fromOffset(104, 30)
				GraftBtnConstraint.MinSize = Vector2.new(140, 26)
				if DnaVoucherBadge.Visible then
					GraftConfirmBtn.AnchorPoint = Vector2.new(1, 0.5)
					GraftConfirmBtn.Position = UDim2.fromScale(1, 0.5)
					GraftConfirmBtn.Size = UDim2.new(1, -110, 0, 34)
				else
					GraftConfirmBtn.AnchorPoint = Vector2.new(0.5, 0.5)
					GraftConfirmBtn.Position = UDim2.fromScale(0.5, 0.5)
					GraftConfirmBtn.Size = UDim2.new(0.78, 0, 0, 34)
				end
			else
				StageHeader.Size = UDim2.new(1, 0, 0, 48)
				ViewportSeedTitle.Size = UDim2.new(1, -154, 0, 24)
				ExplodeToggleBtn.Size = UDim2.fromOffset(92, 24)
				ExplodeToggleBtn.Position = UDim2.new(1, -54, 0, 2)
				SpinToggleBtn.Size = UDim2.fromOffset(48, 24)
				SpinToggleBtn.Position = UDim2.new(1, 0, 0, 2)
				CenterBadgesRow.Position = UDim2.fromOffset(0, 26)
				CenterBadgesRow.Size = UDim2.new(1, 0, 0, 20)
				StageMiddle.Position = UDim2.fromOffset(0, 50)
				StageMiddle.Size = UDim2.new(1, 0, 1, -138)
				StageFooter.Size = UDim2.new(1, 0, 0, 84)
				GraftPreviewBar.Size = UDim2.new(1, 0, 0, 34)
				GraftActionRow.Size = UDim2.new(1, 0, 0, 42)
				DnaVoucherBadge.Size = UDim2.fromOffset(112, 34)
				GraftBtnConstraint.MinSize = Vector2.new(150, 26)
				if DnaVoucherBadge.Visible then
					GraftConfirmBtn.AnchorPoint = Vector2.new(1, 0.5)
					GraftConfirmBtn.Position = UDim2.fromScale(1, 0.5)
					GraftConfirmBtn.Size = UDim2.new(1, -118, 0, 42)
				else
					GraftConfirmBtn.AnchorPoint = Vector2.new(0.5, 0.5)
					GraftConfirmBtn.Position = UDim2.fromScale(0.5, 0.5)
					GraftConfirmBtn.Size = UDim2.new(0.76, 0, 0, 42)
				end
			end
		end
	end

	panelTrove:Connect(RightStage:GetPropertyChangedSignal("AbsoluteSize"), applyResponsiveStageLayout)
	panelTrove:Connect(ctx.ScreenGui:GetPropertyChangedSignal("AbsoluteSize"), applyResponsiveStageLayout)
	local camInitStage = Workspace.CurrentCamera
	if camInitStage then
		panelTrove:Connect(camInitStage:GetPropertyChangedSignal("ViewportSize"), applyResponsiveStageLayout)
	end

	-- ========================================================================
	-- 5. POP-OVER SÉLECTEUR D'ESPÈCE DONNEUSE (MODULE `MachineUIDonorPopover`)
	-- ========================================================================
	local refreshOrganSection: (state: any) -> ()
	local update3DPreview: (state: any) -> ()
	local updatePreviewCard: (state: any, seedKey: string?) -> ()
	local bindMachinePortrait: (speciesId: string, img: ImageLabel, fb: Frame, fbTxt: TextLabel) -> ()

	local donorPopover = MachineUIDonorPopover.Create({
		ctx = ctx,
		MachinePanel = MachinePanel,
		panelTrove = panelTrove,
		UIHelpers = UIHelpers,
		Skin = Skin,
		H = H,
		addCorner = addCorner,
		addStroke = addStroke,
		activeTweens = activeTweens,
		stApi = {
			getSelectedSeedKey = function()
				return selectedMachineSeedKey
			end,
			getSelectedOrganSlot = function()
				return selectedOrganSlot
			end,
			getPreviewCandidate = function()
				return previewCandidateSpecies
			end,
			getPreviewFromInventory = function()
				return previewFromInventory
			end,
			setPreviewCandidate = function(sp: string?, fromInv: boolean)
				previewCandidateSpecies = sp
				previewFromInventory = fromInv
			end,
			clearCounterSpec = function()
				activeCounterSpec = nil
			end,
			bounceGraftBtn = function()
				playScaleBounce(GraftBtnScale, 1.06, 0.18)
			end,
			playScaleBounce = playScaleBounce,
			refreshOrganSection = function(st: any)
				if refreshOrganSection then
					refreshOrganSection(st)
				end
			end,
			update3DPreview = function(st: any)
				if update3DPreview then
					update3DPreview(st)
				end
			end,
			updatePreviewCard = function(st: any, sk: string?)
				if updatePreviewCard then
					updatePreviewCard(st, sk)
				end
			end,
			bindMachinePortrait = function(sp: string, img: ImageLabel, fb: Frame, fbTxt: TextLabel)
				if bindMachinePortrait then
					bindMachinePortrait(sp, img, fb, fbTxt)
				end
			end,
		},
	})
	DonorPopoverBackdrop = donorPopover.Backdrop
	DonorPopoverPanel = donorPopover.Panel
	DonorPopoverConstraint = donorPopover.Constraint
	local openDonorPopover = donorPopover.Open
	local closeDonorPopover = donorPopover.Close
	local populateDonorPopover = donorPopover.Populate

	-- ========================================================================
	-- 6–7. ONGLETS GÈNES & FUSION (MODULE `MachineUIGenesFusionTabs`)
	-- ========================================================================
	local tabsWidgets = MachineUIGenesFusionTabs.Build({
		ctx = ctx,
		UIHelpers = UIHelpers,
		RightStageHost = RightStageHost,
		Skin = Skin,
		H = H,
		fusionParentCardRefs = fusionParentCardRefs,
	})
	local GenesTab = tabsWidgets.GenesTab
	GenesPadding = tabsWidgets.GenesPadding
	MachinePreviewCardRef = tabsWidgets.MachinePreviewCardRef
	local PreviewOrganIconHost = tabsWidgets.PreviewOrganIconHost
	local PreviewOrganLabel = tabsWidgets.PreviewOrganLabel
	local PreviewStatsLabel = tabsWidgets.PreviewStatsLabel
	local PreviewRarityLabel = tabsWidgets.PreviewRarityLabel
	local PreviewConfirmBtn = tabsWidgets.PreviewConfirmBtn
	local GenesAndBankScroll = tabsWidgets.GenesAndBankScroll
	GenesAndBankScrollRef = tabsWidgets.GenesAndBankScrollRef
	local FusionTab = tabsWidgets.FusionTab
	FusionPadding = tabsWidgets.FusionPadding
	FusionDescCardRef = tabsWidgets.FusionDescCardRef
	FusionParentsRowRef = tabsWidgets.FusionParentsRowRef
	local HybridParentABtn = tabsWidgets.HybridParentABtn
	local HybridParentBBtn = tabsWidgets.HybridParentBBtn
	local ParentAPortraitHost = tabsWidgets.ParentAPortraitHost
	local ParentANameLabel = tabsWidgets.ParentANameLabel
	local ParentBPortraitHost = tabsWidgets.ParentBPortraitHost
	local ParentBNameLabel = tabsWidgets.ParentBNameLabel
	local UseActiveABtn = tabsWidgets.UseActiveABtn
	local UseActiveBBtn = tabsWidgets.UseActiveBBtn
	local HybridRecipeHintCard = tabsWidgets.HybridRecipeHintCard
	HybridRecipeHintCardRef = tabsWidgets.HybridRecipeHintCardRef
	local HybridRecipeHintLabel = tabsWidgets.HybridRecipeHintLabel
	local AbsorbToggleBtn = tabsWidgets.AbsorbToggleBtn
	AbsorbToggleBtnRef = tabsWidgets.AbsorbToggleBtnRef
	local HybridizeButton = tabsWidgets.HybridizeButton
	HybridizeButtonRef = tabsWidgets.HybridizeButtonRef
	HybridBtnConstraintRef = tabsWidgets.HybridBtnConstraintRef

	-- ========================================================================
	-- 8. LOGIQUE MÉTIER & SYNCHRONISATION 3D / ÉTAT
	-- ========================================================================

	local geneRowRefs: { [string]: GeneRowRef } = {}
	local dirtyTabs: { Graft: boolean, Genes: boolean, Fusion: boolean } = {
		Graft = true,
		Genes = true,
		Fusion = true,
	}
	local lastPopulatedCustomKey: string? = nil
	local lastPopulatedCustomName: string = ""
	local lastAppliedThemeKey: string = ""
	local lastAppliedElement: string = ""
	local lastAppliedRarity: string = ""
	local lastPreviewOrganKey: string = ""

	-- Résout les métadonnées d'une graine (base ou custom) : primaryId, secondaryId, dna, rarity, organs, category
	local function updateSeedScrollBounds()
		if not CustomSeedActionsBar.Visible then
			RenameInlineBar.Visible = false
			SeedListScroll.Size = UDim2.fromScale(1, 1)
		elseif renameBarOpen then
			RenameInlineBar.Visible = true
			SeedListScroll.Size = UDim2.new(1, 0, 1, -74)
		else
			RenameInlineBar.Visible = false
			SeedListScroll.Size = UDim2.new(1, 0, 1, -38)
		end
	end

	-- 3 onglets alignés : actif en `Gold` (jaune-or chaud), inactifs en `InactiveTab` (bleu ciel calme)
	local function updateTabButtons()
		local tabOpts = { cornerRadius = 10, strokeThickness = 2.4, minTextSize = 9, maxTextSize = 14 }
		applyButtonVariant(TabGraftBtn, if activeRightTab == "Graft" then "Gold" else "InactiveTab", tabOpts)
		applyButtonVariant(TabGenesBtn, if activeRightTab == "Genes" then "Gold" else "InactiveTab", tabOpts)
		applyButtonVariant(TabFusionBtn, if activeRightTab == "Fusion" then "Gold" else "InactiveTab", tabOpts)
		RightStage.Visible = (activeRightTab == "Graft")
		GenesTab.Visible = (activeRightTab == "Genes")
		FusionTab.Visible = (activeRightTab == "Fusion")
	end

	-- Appelle `GeneticsSystem.PreviewOrganGraft` de façon sûre sur graine custom ou espèce de base
	update3DPreview = function(state: any)
		if not selectedMachineSeedKey then
			ViewportSeedTitle.Text = "Aucune graine"
			return
		end

		local pId, sId, genes, rarity, organs, category = resolveSeedMeta(state, selectedMachineSeedKey)
		local displayOrgans = getNormalizedOrgans(pId, organs)
		local currentSource = displayOrgans[selectedOrganSlot] or pId
		local isPreviewing = (activeRightTab == "Graft")
			and (previewCandidateSpecies ~= nil)
			and (previewCandidateSpecies ~= currentSource)

		if isPreviewing and previewCandidateSpecies then
			displayOrgans[selectedOrganSlot] = previewCandidateSpecies
		end

		ViewportSeedTitle.Text = UIHelpers.getSeedDisplayName(state, ctx.GameConfig, selectedMachineSeedKey)

		-- Bannière de Thème Lot 4
		local themeKey = resolveThemeKey(category)
		if themeKey ~= lastAppliedThemeKey then
			lastAppliedThemeKey = themeKey
			Skin.ApplyThemeBanner(ThemeBannerFrame, themeKey, {
				textSize = 10,
				useNineSlice = true,
			})
		end

		-- Badge rond Élément effectif (lit stats.element incluant l'organe Head au lieu du seul genes.Element)
		local elemId = if typeof(genes) == "table" and type(genes.Element) == "string" then genes.Element else "Neutre"
		if typeof(ctx.GeneticsSystem) == "table" and typeof(ctx.GeneticsSystem.ComputeStats) == "function" then
			local okStats, computedStats =
				pcall(ctx.GeneticsSystem.ComputeStats, pId, sId, genes, rarity, nil, displayOrgans)
			if okStats and typeof(computedStats) == "table" and type(computedStats.element) == "string" then
				elemId = computedStats.element
			end
		end
		if elemId ~= lastAppliedElement then
			lastAppliedElement = elemId
			clearGuiChildren(ElementBadgeHost)
			local circle = createElementCircleSafe(elemId, {
				name = "ActiveElementCircle",
				size = UDim2.fromScale(1, 1),
				position = UDim2.fromScale(0.5, 0.5),
				anchorPoint = Vector2.new(0.5, 0.5),
				zIndex = 31,
				parent = ElementBadgeHost,
			})
			ElementBadgeHost.Visible = (circle ~= nil)
		end

		-- Losange Rareté
		local rarityStr = tostring(rarity or "Commun")
		if rarityStr ~= lastAppliedRarity then
			lastAppliedRarity = rarityStr
			clearGuiChildren(CenterRarityHost)
			createRarityDiamondSafe(rarityStr, {
				name = "CenterRarityDiamond",
				size = UDim2.fromScale(1, 1),
				position = UDim2.fromScale(0.5, 0.5),
				anchorPoint = Vector2.new(0.5, 0.5),
				zIndex = 31,
				parent = CenterRarityHost,
			})
		end

		-- Met à jour la pilule Synergies actives dans l'en-tête 3D
		local activeSyns = evaluateSynergiesSafe(displayOrgans, genes)
		if #activeSyns > 0 then
			local synNames: { string } = {}
			for _, syn in ipairs(activeSyns) do
				table.insert(synNames, tostring(syn.icon or "✨") .. " " .. tostring(syn.name))
			end
			SynergyBadgeLabel.Text = if #synNames == 1
				then synNames[1]
				else string.format("✨ %d Synergies", #synNames)
			SynergyBadgePill.Visible = true
		else
			SynergyBadgePill.Visible = false
		end

		-- Met à jour la plante 3D et le socle MaterialVariant associé à sa catégorie
		viewportPreview.SetPlant(pId, displayOrgans, selectedOrganSlot, themeKey)
	end

	-- Met à jour les portraits et noms des Parents A & B dans l'onglet Fusion
	local function updateFusionParentCards(state: any)
		local function renderParent(seedKey: string?, portraitHost: Frame, nameLbl: TextLabel)
			clearGuiChildren(portraitHost)
			if not seedKey then
				nameLbl.Text = "-"
				return
			end
			local pId = resolveSeedMeta(state, seedKey)
			createSpeciesPortrait(
				pId,
				portraitHost,
				UDim2.fromScale(1, 1),
				UDim2.fromScale(0.5, 0.5),
				Vector2.new(0.5, 0.5),
				25
			)
			nameLbl.Text = UIHelpers.getSeedDisplayName(state, ctx.GameConfig, seedKey)
		end
		renderParent(hybridParentA, ParentAPortraitHost, ParentANameLabel)
		renderParent(hybridParentB, ParentBPortraitHost, ParentBNameLabel)
	end

	local function updateHybridRecipeHint(state: any)
		updateFusionParentCards(state)
		if not hybridParentA or not hybridParentB then
			HybridRecipeHintLabel.Text = "Choisis deux parents pour hybrider."
			HybridRecipeHintLabel.TextColor3 = THEME.TextMuted
			PetSimMenuTheme.ApplyCardStyle(
				HybridRecipeHintCard,
				{ isSelected = false, cornerRadius = 12, strokeThickness = 2.2, enableHover = true }
			)
			return
		end

		local pA = resolveSeedMeta(state, hybridParentA)
		local pB = resolveSeedMeta(state, hybridParentB)
		local recipe = if typeof(ctx.GeneticsSystem) == "table"
				and typeof(ctx.GeneticsSystem.FindSpecialRecipe) == "function"
			then ctx.GeneticsSystem.FindSpecialRecipe(pA, pB)
			else nil

		if recipe then
			PetSimMenuTheme.ApplyCardStyle(
				HybridRecipeHintCard,
				{ isSelected = true, cornerRadius = 12, strokeThickness = 2.6, enableHover = true }
			)
			local discoveredMap = if typeof(state) == "table" and typeof(state.discoveredRecipes) == "table"
				then state.discoveredRecipes
				else {}
			if discoveredMap[recipe.id] == true then
				HybridRecipeHintLabel.Text =
					string.format("🌟 %s : %s", tostring(recipe.name), tostring(recipe.bonusLabel or ""))
			else
				HybridRecipeHintLabel.Text = "❓ Combinaison mystère détectée !"
			end
			HybridRecipeHintLabel.TextColor3 = THEME.TextDark
		else
			PetSimMenuTheme.ApplyCardStyle(
				HybridRecipeHintCard,
				{ isSelected = false, cornerRadius = 12, strokeThickness = 2.2, enableHover = true }
			)
			HybridRecipeHintLabel.Text = "Hybride standard (hérite des 6 organes)"
			HybridRecipeHintLabel.TextColor3 = THEME.TextBody
		end

		local customSeeds = if typeof(state) == "table" then state.customSeeds else nil
		local isCustomA = typeof(customSeeds) == "table" and customSeeds[hybridParentA] ~= nil
		local absorbOpts = { cornerRadius = 10, strokeThickness = 2.2, minTextSize = 9, maxTextSize = 12 }
		if isCustomA and absorbHybridIntoA then
			AbsorbToggleBtn.Text = "☑️ Absorber B dans A sur place (0 doublon)"
			applyButtonVariant(AbsorbToggleBtn, "Gold", absorbOpts)
		elseif isCustomA then
			AbsorbToggleBtn.Text = "⬜ Créer nouvelle graine (clique pour absorber)"
			applyButtonVariant(AbsorbToggleBtn, "InactiveTab", absorbOpts)
		else
			AbsorbToggleBtn.Text = "ℹ️ Parent A = base : créera une nouvelle graine hybride"
			applyButtonVariant(AbsorbToggleBtn, "Muted", absorbOpts)
		end
	end

	-- Affiche ou masque la mini barre basse d'actions custom dans la colonne gauche
	local function updateCustomSeedActionsBar(state: any, seedKey: string?)
		local customSeeds = if typeof(state) == "table" then state.customSeeds else nil
		local custom = if seedKey and typeof(customSeeds) == "table" then customSeeds[seedKey] else nil

		if not seedKey or typeof(custom) ~= "table" then
			CustomSeedActionsBar.Visible = false
			renameBarOpen = false
			lastPopulatedCustomKey = nil
			lastPopulatedCustomName = ""
			updateSeedScrollBounds()
			return
		end

		CustomSeedActionsBar.Visible = true
		updateSeedScrollBounds()

		local isFav = custom.isFavorite == true
		FavoriteSeedBtn.Text = if isFav then "FAV" else "Fav"
		applyButtonVariant(FavoriteSeedBtn, if isFav then "Gold" else "InactiveTab", {
			cornerRadius = 8,
			strokeThickness = 2.0,
			minTextSize = 10,
			maxTextSize = 14,
		})

		local serverCustomName = if type(custom.customName) == "string" then custom.customName else ""
		if
			(seedKey ~= lastPopulatedCustomKey or serverCustomName ~= lastPopulatedCustomName)
			and not RenameSeedInput:IsFocused()
		then
			RenameSeedInput.Text = serverCustomName
			lastPopulatedCustomKey = seedKey
			lastPopulatedCustomName = serverCustomName
		end

		local refund = tonumber(custom.recycleRefund) or 35
		local recOpts = { cornerRadius = 8, strokeThickness = 2.0, minTextSize = 7, maxTextSize = 12 }
		if isFav then
			recycleConfirmSeedKey = nil
			RecycleSeedBtn.Text = "🔒 Favori"
			applyButtonVariant(RecycleSeedBtn, "Muted", recOpts)
		elseif recycleConfirmSeedKey == seedKey and os.clock() < recycleConfirmDeadline then
			RecycleSeedBtn.Text = "CONFIRMER ?"
			applyButtonVariant(RecycleSeedBtn, "Red", recOpts)
		else
			-- Indique explicitement le double remboursement (+Cash & +1 ⚙️ Organe)
			RecycleSeedBtn.Text = string.format("Recycler +%d $", refund)
			applyButtonVariant(RecycleSeedBtn, "Red", recOpts)
		end
	end

	-- Met à jour la surbrillance dorée + contraste des textes sur les 6 lignes de gènes
	local function updateGeneRowsHighlight()
		for slotKey, ref in pairs(geneRowRefs) do
			local isSel = (slotKey == selectedGeneSlot)
			PetSimMenuTheme.ApplyCardStyle(ref.row, { isSelected = isSel, cornerRadius = 11, enableHover = true })
			ref.nameLbl.TextColor3 = THEME.TextDark
			ref.valLbl.TextColor3 = if isSel then THEME.OrangeText else THEME.GreenText
		end
	end

	updatePreviewCard = function(state: any, seedKey: string?)
		updateGeneRowsHighlight()
		local confirmOpts = { cornerRadius = 10, strokeThickness = 2.4, minTextSize = 10, maxTextSize = 13 }
		if not seedKey then
			PreviewOrganLabel.Text = "Organe : Aucune graine"
			PreviewStatsLabel.Text = "Sélectionne une plante dans la liste à gauche."
			PreviewRarityLabel.Text = ""
			PreviewConfirmBtn.Text = "Confirmer"
			applyButtonVariant(PreviewConfirmBtn, "Muted", confirmOpts)
			PreviewConfirmBtn.Active = false
			return
		end

		local pId, sId, dna, rarity, organs = resolveSeedMeta(state, seedKey)
		if typeof(ctx.GeneticsSystem) ~= "table" or typeof(ctx.GeneticsSystem.PreviewGeneUpgrade) ~= "function" then
			return
		end

		local preview = ctx.GeneticsSystem.PreviewGeneUpgrade(pId, sId, dna, selectedGeneSlot, rarity, organs)
		local organInfo = preview.organ
		local organKey = if organInfo then tostring(organInfo.organKey) else "Core"
		if organKey ~= lastPreviewOrganKey then
			lastPreviewOrganKey = organKey
			clearGuiChildren(PreviewOrganIconHost)
			Skin.CreateIcon("Organs", organKey, {
				name = "PreviewOrganIcon",
				size = UDim2.fromScale(0.84, 0.84),
				position = UDim2.fromScale(0.5, 0.5),
				anchorPoint = Vector2.new(0.5, 0.5),
				zIndex = 25,
				parent = PreviewOrganIconHost,
			})
		end

		local sourceSpecies = if type(organs) == "table"
				and type(organs[organKey]) == "string"
				and organs[organKey] ~= ""
			then organs[organKey]
			else pId
		local sourceName = getShortSpeciesName(sourceSpecies)

		if organInfo then
			PreviewOrganLabel.Text = string.format("%s • Équipé : %s", tostring(organInfo.label), sourceName)
		end

		PreviewStatsLabel.Text = buildPreviewDiffText(preview)

		local cash = if typeof(state) == "table" and typeof(state.cash) == "number" then state.cash else 0
		local cost = tonumber(preview.cost) or 0
		local beforeRarity = tostring(preview.beforeStats and preview.beforeStats.rarity or rarity or "Commun")
		local nextRarity = tostring(preview.nextRarity or beforeRarity)

		if preview.isMaxed then
			PreviewRarityLabel.Text = string.format("%s • MAX", beforeRarity)
			PreviewConfirmBtn.Text = "✅ MAX"
			applyButtonVariant(PreviewConfirmBtn, "Muted", confirmOpts)
			PreviewConfirmBtn.Active = false
		elseif preview.isRandomRoll then
			PreviewRarityLabel.Text = string.format("%s • Tirage", beforeRarity)
			PreviewConfirmBtn.Text = string.format("Tirer (%s)", UIHelpers.formatCash(cost))
			applyButtonVariant(PreviewConfirmBtn, if cash >= cost then "Green" else "Red", confirmOpts)
			PreviewConfirmBtn.Active = true
		else
			PreviewRarityLabel.Text = if nextRarity ~= beforeRarity
				then string.format("%s → %s", beforeRarity, nextRarity)
				else string.format("Rareté : %s", beforeRarity)
			PreviewConfirmBtn.Text = string.format("Confirmer (%s)", UIHelpers.formatCash(cost))
			applyButtonVariant(PreviewConfirmBtn, if cash >= cost then "Green" else "Red", confirmOpts)
			PreviewConfirmBtn.Active = true
		end
	end

	-- Helper de portrait réutilisable pour les pools virtualisés (obéit à USE_SKIN_ASSETS sans recréer de Trove)
	bindMachinePortrait = function(speciesId: string, img: ImageLabel, fb: Frame, fbTxt: TextLabel)
		local spec = if typeof(ThemeAssets.GetIconSpec) == "function"
			then ThemeAssets.GetIconSpec("Portraits", speciesId)
			else nil
		local fallbackKey = if spec then speciesId else selectedOrganSlot
		local fallbackCat = if spec then "Portraits" else "Organs"
		local fallbackSpec = if spec
			then spec
			elseif typeof(ThemeAssets.GetIconSpec) == "function" then ThemeAssets.GetIconSpec(
				"Organs",
				selectedOrganSlot
			)
			else nil
		local skinEnabled = if typeof(ThemeAssets.IsSkinEnabled) == "function"
			then ThemeAssets.IsSkinEnabled()
			else ThemeAssets.USE_SKIN_ASSETS == true
		local rawId = if skinEnabled and typeof(ThemeAssets.GetRawAssetId) == "function"
			then ThemeAssets.GetRawAssetId(fallbackCat, fallbackKey)
			else ""
		local showImg = skinEnabled and rawId ~= ""
		img.Image = rawId
		img.Visible = showImg
		fb.Visible = not showImg
		fb.BackgroundColor3 = if fallbackSpec then fallbackSpec.fallbackColor else Color3.fromRGB(110, 152, 206)
		fbTxt.Text = if fallbackSpec then fallbackSpec.fallbackText else string.upper(string.sub(speciesId, 1, 4))
	end

	-- Construction persistante des 6 slots organes lumineux Pet Sim 99 (cartes claires + libellés français)
	for _, spec in ipairs(RADIAL_SLOT_SPECS) do
		local isInitSelected = (spec.organKey == selectedOrganSlot)

		local connector = createDottedConnectorSafe(ConnectorsLayer, spec.connectorFrom, spec.connectorTo, {
			name = "Connector_" .. spec.organKey,
			dotCount = 7,
			dotSizePx = 5,
			color = if isInitSelected then CONNECTOR_GOLD else CONNECTOR_WHITE,
			transparency = if isInitSelected then 0.04 else 0.15,
			zIndex = 25,
		})

		local parentCol = if spec.column == "Left" then LeftSlotsCol else RightSlotsCol
		local rowY = (spec.rowIndex - 1) / 3

		local slotWrap = Instance.new("Frame")
		slotWrap.Name = "RadialWrap_" .. spec.organKey
		slotWrap.Position = UDim2.fromScale(0, rowY)
		slotWrap.Size = UDim2.fromScale(1, 1 / 3)
		slotWrap.BackgroundTransparency = 1
		slotWrap.ZIndex = 27
		slotWrap.Parent = parentCol

		local slotBtn = Instance.new("TextButton")
		slotBtn.Name = "OrganSlot_" .. spec.organKey
		slotBtn.AnchorPoint = Vector2.new(0.5, 0.5)
		slotBtn.Position = UDim2.fromScale(0.5, 0.5)
		slotBtn.Size = UDim2.fromScale(0.92, 0.90)
		slotBtn.BackgroundColor3 = THEME.CardTop
		slotBtn.Text = ""
		slotBtn.AutoButtonColor = false
		slotBtn.ZIndex = 28
		slotBtn.Parent = slotWrap
		PetSimMenuTheme.ApplyCardStyle(slotBtn, {
			isSelected = isInitSelected,
			accentColor = Color3.fromRGB(118, 162, 212),
			cornerRadius = 12,
			strokeThickness = if isInitSelected then 3.0 else 2.4,
			enableHover = true,
		})

		local ratio = Instance.new("UIAspectRatioConstraint")
		ratio.AspectRatio = 1
		ratio.AspectType = Enum.AspectType.FitWithinMaxSize
		ratio.Parent = slotBtn

		local slotSizeConstraint = Instance.new("UISizeConstraint")
		slotSizeConstraint.MinSize = Vector2.new(22, 22)
		slotSizeConstraint.MaxSize = Vector2.new(76, 76)
		slotSizeConstraint.Parent = slotBtn

		local slotScale = Instance.new("UIScale")
		slotScale.Name = "SlotScale"
		slotScale.Scale = 1
		slotScale.Parent = slotBtn

		-- Contenu interne (ne jamais placer UIPadding directement sur le bouton habillé)
		local slotContent, slotPadding = createPaddedContent(slotBtn, 5, 5, 5, 5)
		slotContent.ZIndex = 29

		-- Icône d'organe `Organs/<key>` (`~36×36` dans un slot `72×72`)
		local organIcon = Skin.CreateIcon("Organs", spec.organKey, {
			name = "OrganIcon_" .. spec.organKey,
			size = UDim2.fromScale(0.54, 0.54),
			position = UDim2.fromScale(0.5, 0.35),
			anchorPoint = Vector2.new(0.5, 0.5),
			zIndex = 30,
			parent = slotContent,
		})
		local iconMax = Instance.new("UISizeConstraint")
		iconMax.MaxSize = Vector2.new(38, 38)
		iconMax.Parent = organIcon

		-- Libellé français clair en bas (`Coiffe`, `Pétales`, `Tige`, `Bras`, `Cœur`, `Racines`)
		local slotLabel = Instance.new("TextLabel")
		slotLabel.Name = "SlotLabel"
		slotLabel.BackgroundTransparency = 1
		slotLabel.AnchorPoint = Vector2.new(0.5, 1)
		slotLabel.Position = UDim2.fromScale(0.5, 1)
		slotLabel.Size = UDim2.fromScale(0.98, 0.36)
		slotLabel.Font = Enum.Font.GothamBlack
		slotLabel.TextScaled = true
		slotLabel.TextTruncate = Enum.TextTruncate.AtEnd
		slotLabel.TextColor3 = THEME.TextDark
		slotLabel.Text = spec.frLabel
		slotLabel.ZIndex = 31
		slotLabel.Parent = slotContent
		local slotLabelConstraint = addTextSizeConstraint(slotLabel, 7, 11)
		local slotLabelStroke = PetSimMenuTheme.AddTextStroke(slotLabel, THEME.InkBorder, 1.2, 0.15)
		slotLabelStroke.Enabled = false

		-- Pastille discrète en coin haut-droit si l'organe est greffé ou en aperçu
		local graftDot = Instance.new("Frame")
		graftDot.Name = "GraftDot"
		graftDot.AnchorPoint = Vector2.new(1, 0)
		graftDot.Position = UDim2.new(1, -2, 0, 2)
		graftDot.Size = UDim2.fromOffset(8, 8)
		graftDot.BackgroundColor3 = THEME.GreenAccent
		graftDot.BorderSizePixel = 0
		graftDot.Visible = false
		graftDot.ZIndex = 32
		graftDot.Parent = slotContent
		addCorner(graftDot, 999)
		addStroke(graftDot, THEME.InkBorder, 1.2, 0.1)

		radialSlotRefs[spec.organKey] = {
			spec = spec,
			button = slotBtn,
			slotLabel = slotLabel,
			slotLabelStroke = slotLabelStroke,
			slotScale = slotScale,
			slotConstraint = slotSizeConstraint,
			slotPadding = slotPadding,
			slotLabelConstraint = slotLabelConstraint,
			graftDot = graftDot,
			connector = connector,
		}

		panelTrove:Connect(slotBtn.MouseButton1Click, function()
			AudioManager.PlayLab("SelectOrgan")
			local info = getOrganUiInfo(spec.organKey)
			local changedSlot = (selectedOrganSlot ~= spec.organKey)
			selectedOrganSlot = spec.organKey
			selectedGeneSlot = tostring(info.geneSlot or "Degats")
			if changedSlot then
				previewCandidateSpecies = nil
				previewFromInventory = false
			end
			playScaleBounce(slotScale, 0.90, 0.18)
			local st = ctx.GetState()
			refreshOrganSection(st)
			updatePreviewCard(st, selectedMachineSeedKey)
			update3DPreview(st)
			populateDonorPopover(st)
			openDonorPopover()
		end)
	end

	-- Applique l'adaptation responsive initiale une fois les 6 slots et le Pop-over construits
	applyResponsiveStageLayout()

	-- Met à jour la barre `GraftPreviewBar` (`Avant → Après` ou rôle/bonus du slot actif)
	local function updateGraftPreviewBar(state: any)
		if not selectedMachineSeedKey then
			GraftPreviewLabel.Text = "Sélectionne une plante pour prévisualiser l'impact des organes"
			return
		end

		local pId, sId, dna, rarity, organs = resolveSeedMeta(state, selectedMachineSeedKey)
		local normalizedOrgans = getNormalizedOrgans(pId, organs)
		local currentEquipped = tostring(normalizedOrgans[selectedOrganSlot] or pId)
		local info = getOrganUiInfo(selectedOrganSlot)
		local customSeeds = if typeof(state) == "table" then state.customSeeds else nil
		local isCustomSeed = typeof(customSeeds) == "table" and customSeeds[selectedMachineSeedKey] ~= nil
		local modeNote = if isCustomSeed then "Sur place • 0 doublon" else "Crée 1 graine greffée"

		if previewCandidateSpecies and previewCandidateSpecies ~= currentEquipped then
			local graftPreview = previewGraftSafe(
				state,
				selectedMachineSeedKey,
				selectedOrganSlot,
				previewCandidateSpecies,
				previewFromInventory
			)
			if graftPreview and graftPreview.beforeStats and graftPreview.afterStats then
				local cmpText = formatGraftComparisonRichText(
					graftPreview.beforeStats,
					graftPreview.afterStats,
					graftPreview.unlockedRecipeName,
					false
				)
				if cmpText ~= "" then
					GraftPreviewLabel.Text = string.format(
						'<font color="#0B66B2">%s→%s :</font> %s <font color="#3A4E6A">(%s)</font>',
						getShortSpeciesName(currentEquipped),
						getShortSpeciesName(previewCandidateSpecies),
						cmpText,
						modeNote
					)
					return
				end
			end
			GraftPreviewLabel.Text = string.format(
				'<font color="#C46208">Aperçu %s :</font> %s (%s → %s • %s)',
				tostring(info.label),
				tostring(info.effect),
				getShortSpeciesName(currentEquipped),
				getShortSpeciesName(previewCandidateSpecies),
				modeNote
			)
			return
		end

		-- Si GameOver -> OpenWithCounter a ciblé une espèce non encore débloquée, affiche la recommandation
		if activeCounterSpec and activeCounterSpec.organSlot == selectedOrganSlot then
			local recName = getShortSpeciesName(activeCounterSpec.speciesId)
			local reasonStr = if type(activeCounterSpec.reasonText) == "string"
					and activeCounterSpec.reasonText ~= ""
				then activeCounterSpec.reasonText
				else ("Débloque " .. recName .. " en Boutique ou choisis un donneur")
			GraftPreviewLabel.Text =
				string.format('<font color="#0B66B2">Contre conseillé (%s) :</font> %s', recName, reasonStr)
			return
		end

		-- Aucun donneur sélectionné : affiche le rôle actuel du slot + bonus courant + synergies actives
		local eqName = getShortSpeciesName(currentEquipped)
		local currentStatNote = tostring(info.effect)
		local activeSyns = evaluateSynergiesSafe(normalizedOrgans, dna)
		if typeof(ctx.GeneticsSystem) == "table" and typeof(ctx.GeneticsSystem.ComputeStats) == "function" then
			local okStats, curStats =
				pcall(ctx.GeneticsSystem.ComputeStats, pId, sId, dna, rarity, nil, normalizedOrgans)
			if okStats and typeof(curStats) == "table" then
				if selectedOrganSlot == "Core" then
					currentStatNote = string.format("⚔️ %d Dégâts", math.round(tonumber(curStats.damage) or 0))
				elseif selectedOrganSlot == "Limbs" then
					local shots = math.max(1, math.round(tonumber(curStats.shotsPerVolley) or 1))
					currentStatNote = string.format("⏱️ %.2fs (%dx)", tonumber(curStats.fireRate) or 0, shots)
				elseif selectedOrganSlot == "Stem" then
					currentStatNote = string.format("❤️ %d PV", math.round(tonumber(curStats.maxHp) or 0))
				elseif selectedOrganSlot == "Base" then
					local sunVal = math.round(tonumber(curStats.sunProduction) or 0)
					currentStatNote = if sunVal > 0
						then string.format("☀️ +%d$ Soleil", sunVal)
						else string.format("🌱 Récolte x%.2f", tonumber(curStats.harvestBonusMultiplier) or 1)
				elseif selectedOrganSlot == "Head" then
					currentStatNote = string.format("✨ %s", tostring(curStats.element or "Neutre"))
				elseif selectedOrganSlot == "Hat" then
					currentStatNote = tostring(curStats.traitSpecial or "Aucun")
				end
			end
		end

		local synSuffix = ""
		if #activeSyns > 0 then
			local synNames: { string } = {}
			for _, syn in ipairs(activeSyns) do
				table.insert(synNames, tostring(syn.icon or "✨") .. " " .. tostring(syn.name))
			end
			synSuffix = string.format(' • <font color="#7C36D6">%s</font>', table.concat(synNames, ", "))
		end

		GraftPreviewLabel.Text = string.format(
			'<font color="#0B66B2">%s</font> • %s • <font color="#16862C">%s</font>%s',
			tostring(info.label),
			eqName,
			currentStatNote,
			synSuffix
		)
	end

	-- Met à jour uniquement le bouton de confirmation de greffe (et l'abordabilité du pop-over si ouvert)
	local function updateGraftConfirmButtonOnly(state: any)
		local vouchers = getDnaVoucherCount(state)
		local shouldShowBadge = vouchers > 0 and selectedMachineSeedKey ~= nil
		if DnaVoucherBadge.Visible ~= shouldShowBadge then
			DnaVoucherBadge.Visible = shouldShowBadge
			applyResponsiveStageLayout()
		end
		if vouchers > 0 then
			DnaVoucherLabel.Text = string.format("BON -50%% CASH (x%d)", vouchers)
		end

		local btnOpts = { cornerRadius = 12, strokeThickness = 2.6, minTextSize = 9, maxTextSize = 16 }
		if not selectedMachineSeedKey then
			GraftConfirmBtn.Text = "Sélectionne une plante"
			applyButtonVariant(GraftConfirmBtn, "Muted", btnOpts)
			GraftConfirmBtn.Active = false
			return
		end

		local pId, _, _, _, organs = resolveSeedMeta(state, selectedMachineSeedKey)
		local normalizedOrgans = getNormalizedOrgans(pId, organs)
		local currentEquipped = tostring(normalizedOrgans[selectedOrganSlot] or pId)
		local targetSp = previewCandidateSpecies or currentEquipped
		local cash = if typeof(state) == "table" and typeof(state.cash) == "number" then state.cash else 0
		local organParts = if typeof(state) == "table" and typeof(state.organParts) == "number"
			then math.max(0, math.floor(state.organParts))
			else 0
		local activeCostInfo = if typeof(ctx.GeneticsSystem) == "table"
				and typeof(ctx.GeneticsSystem.GetOrganGraftCost) == "function"
			then ctx.GeneticsSystem.GetOrganGraftCost(selectedOrganSlot, targetSp, previewFromInventory)
			else { cash = 65, organParts = if previewFromInventory then 0 else 1 }
		local rawCashCost = tonumber(activeCostInfo.cash) or 65
		local activeCashCost = if vouchers > 0 then math.max(1, math.floor(rawCashCost * 0.5)) else rawCashCost
		local activePartsCost = math.max(0, math.floor(tonumber(activeCostInfo.organParts) or 0))
		local discountNote = if vouchers > 0 then " (-50%)" else ""

		if targetSp == currentEquipped then
			GraftConfirmBtn.Text = "Choisis un donneur à greffer"
			applyButtonVariant(GraftConfirmBtn, "Cyan", btnOpts)
			GraftConfirmBtn.Active = true
		elseif organParts < activePartsCost then
			GraftConfirmBtn.Text = string.format("ORGANES REQUIS (%d/%d)", organParts, activePartsCost)
			applyButtonVariant(GraftConfirmBtn, "Red", btnOpts)
			GraftConfirmBtn.Active = true
		elseif cash < activeCashCost then
			GraftConfirmBtn.Text = string.format("CASH REQUIS  (%d $%s)", activeCashCost, discountNote)
			applyButtonVariant(GraftConfirmBtn, "Red", btnOpts)
			GraftConfirmBtn.Active = true
		else
			if activePartsCost > 0 then
				GraftConfirmBtn.Text =
					string.format("GREFFER / FUSER (%d $ + %d Org.%s)", activeCashCost, activePartsCost, discountNote)
			else
				GraftConfirmBtn.Text =
					string.format("GREFFER / FUSER  (%d $ • Stock%s)", activeCashCost, discountNote)
			end
			applyButtonVariant(GraftConfirmBtn, "Green", btnOpts)
			GraftConfirmBtn.Active = true
		end

		if DonorPopoverBackdrop.Visible then
			donorPopover.RefreshOrganPartsTint(organParts)
		end
	end

	-- Rafraîchit les 6 slots organes lumineux + connecteurs blanc/or + barre Avant → Après + Bon ADN -50 %
	refreshOrganSection = function(state: any)
		local vouchers = getDnaVoucherCount(state)
		DnaVoucherBadge.Visible = vouchers > 0 and selectedMachineSeedKey ~= nil
		if vouchers > 0 then
			DnaVoucherLabel.Text = string.format("BON -50%% CASH (x%d)", vouchers)
		end

		applyResponsiveStageLayout()
		updateGraftPreviewBar(state)
		if not selectedMachineSeedKey then
			updateGraftConfirmButtonOnly(state)
			return
		end

		local pId, _, _, _, organs = resolveSeedMeta(state, selectedMachineSeedKey)
		local normalizedOrgans = getNormalizedOrgans(pId, organs)

		for organKey, ref in pairs(radialSlotRefs) do
			local equippedSpecies = tostring(normalizedOrgans[organKey] or pId)
			local isSelected = (organKey == selectedOrganSlot)
			local isPreviewSlot = isSelected
				and (previewCandidateSpecies ~= nil)
				and (previewCandidateSpecies ~= equippedSpecies)
			local isGolden = isSelected or isPreviewSlot
			local isGrafted = (equippedSpecies ~= pId)

			PetSimMenuTheme.ApplyCardStyle(ref.button, {
				isSelected = isGolden,
				accentColor = if isGrafted then THEME.GreenAccent else Color3.fromRGB(118, 162, 212),
				cornerRadius = 12,
				strokeThickness = if isGolden then 3.0 else 2.4,
				enableHover = true,
			})
			setConnectorStyle(
				ref.connector,
				if isGolden then CONNECTOR_GOLD else CONNECTOR_WHITE,
				if isGolden then 0.04 else 0.15
			)

			ref.slotLabelStroke.Enabled = false
			if isPreviewSlot and previewCandidateSpecies then
				ref.slotLabel.Text = getShortSpeciesName(previewCandidateSpecies)
				ref.slotLabel.TextColor3 = THEME.TextDark
				ref.graftDot.BackgroundColor3 = THEME.GoldAccent
				ref.graftDot.Visible = true
			elseif isGrafted then
				ref.slotLabel.Text = "+ " .. getShortSpeciesName(equippedSpecies)
				ref.slotLabel.TextColor3 = if isGolden then THEME.TextDark else THEME.GreenText
				ref.graftDot.BackgroundColor3 = THEME.GreenAccent
				ref.graftDot.Visible = true
			else
				ref.slotLabel.Text = ref.spec.frLabel
				ref.slotLabel.TextColor3 = THEME.TextDark
				ref.graftDot.Visible = false
			end
		end

		updateGraftConfirmButtonOnly(state)

		if DonorPopoverBackdrop.Visible then
			populateDonorPopover(state, true)
		end
	end

	-- ========================================================================
	-- 9. CONNEXIONS DES BOUTONS D'ACTION & REMOTES
	-- ========================================================================

	local refreshGenesTab: (state: any) -> ()

	panelTrove:Connect(TabGraftBtn.MouseButton1Click, function()
		AudioManager.PlayUI("Tab")
		activeRightTab = "Graft"
		closeDonorPopover()
		updateTabButtons()
		if MachinePanel.Visible and dirtyTabs.Graft then
			local st = ctx.GetState()
			refreshOrganSection(st)
			update3DPreview(st)
			syncExplodeButton()
			dirtyTabs.Graft = false
		end
	end)

	panelTrove:Connect(TabGenesBtn.MouseButton1Click, function()
		AudioManager.PlayUI("Tab")
		activeRightTab = "Genes"
		previewCandidateSpecies = nil
		previewFromInventory = false
		activeCounterSpec = nil
		closeDonorPopover()
		updateTabButtons()
		if MachinePanel.Visible and dirtyTabs.Genes then
			refreshGenesTab(ctx.GetState())
			dirtyTabs.Genes = false
		end
	end)

	panelTrove:Connect(TabFusionBtn.MouseButton1Click, function()
		AudioManager.PlayUI("Tab")
		activeRightTab = "Fusion"
		previewCandidateSpecies = nil
		previewFromInventory = false
		activeCounterSpec = nil
		closeDonorPopover()
		updateTabButtons()
		if MachinePanel.Visible and dirtyTabs.Fusion then
			local st = ctx.GetState()
			local cashVal = if typeof(st) == "table" and typeof(st.cash) == "number" then math.floor(st.cash) else 0
			local hybridCost = UIHelpers.getHybridCost(ctx.GameConfig)
			HybridizeButton.Text = string.format("FUSIONNER  (%d $)", hybridCost)
			applyButtonVariant(HybridizeButton, if cashVal >= hybridCost then "Green" else "Red", {
				cornerRadius = 12,
				strokeThickness = 2.8,
				minTextSize = 11,
				maxTextSize = 17,
			})
			updateHybridRecipeHint(st)
			dirtyTabs.Fusion = false
		end
	end)

	panelTrove:Connect(GraftConfirmBtn.MouseButton1Click, function()
		if not selectedMachineSeedKey then
			AudioManager.PlayLab("Error")
			ctx.ShowToast("Sélectionne d'abord une plante dans la liste.", COLORS.AccentBlue, 1.8)
			return
		end
		local state = ctx.GetState()
		local pId, _, _, _, organs = resolveSeedMeta(state, selectedMachineSeedKey)
		local cur = if type(organs) == "table" and type(organs[selectedOrganSlot]) == "string"
			then organs[selectedOrganSlot]
			else pId
		-- Si aucun donneur différent n'est encore choisi, ouvre le sélecteur pour ce slot
		if not previewCandidateSpecies or previewCandidateSpecies == cur then
			AudioManager.PlayUI("Click")
			populateDonorPopover(state)
			openDonorPopover()
			return
		end

		local cash = if typeof(state) == "table" and typeof(state.cash) == "number" then state.cash else 0
		local organParts = if typeof(state) == "table" and typeof(state.organParts) == "number"
			then math.max(0, math.floor(state.organParts))
			else 0
		local vouchers = getDnaVoucherCount(state)
		local costInfo = if typeof(ctx.GeneticsSystem) == "table"
				and typeof(ctx.GeneticsSystem.GetOrganGraftCost) == "function"
			then ctx.GeneticsSystem.GetOrganGraftCost(selectedOrganSlot, previewCandidateSpecies, previewFromInventory)
			else { cash = 65, organParts = if previewFromInventory then 0 else 1 }
		local rawCashCost = tonumber(costInfo.cash) or 65
		local cashCost = if vouchers > 0 then math.max(1, math.floor(rawCashCost * 0.5)) else rawCashCost
		local partsCost = math.max(0, math.floor(tonumber(costInfo.organParts) or 0))
		if organParts < partsCost then
			AudioManager.PlayLab("Error")
			ctx.ShowToast(
				string.format("⚙️ %d Pièce(s) d'Organe requise(s) (tu en as %d) !", partsCost, organParts),
				COLORS.AccentRed,
				2.2
			)
			return
		end
		if cash < cashCost then
			AudioManager.PlayLab("Error")
			ctx.ShowToast(
				string.format("💸 %s requis pour cette greffe !", UIHelpers.formatCash(cashCost)),
				COLORS.AccentRed,
				2.0
			)
			return
		end
		local graftRemote = if ctx.Remotes then ctx.Remotes.GraftOrgan else nil
		if graftRemote then
			AudioManager.PlayUI("Click")
			activeCounterSpec = nil
			playScaleBounce(GraftBtnScale, 0.94, 0.16)
			graftRemote:FireServer(
				selectedMachineSeedKey,
				selectedOrganSlot,
				previewCandidateSpecies,
				previewFromInventory
			)
		else
			AudioManager.PlayLab("Error")
			ctx.ShowToast("⚠️ Remote GraftOrgan introuvable.", COLORS.AccentRed)
		end
	end)

	local function submitRename()
		if not selectedMachineSeedKey then
			return
		end
		AudioManager.PlayUI("Click")
		local manageRemote = if ctx.Remotes then ctx.Remotes.ManageCustomSeed else nil
		if manageRemote then
			manageRemote:FireServer("Rename", selectedMachineSeedKey, RenameSeedInput.Text)
		end
		renameBarOpen = false
		updateSeedScrollBounds()
	end

	panelTrove:Connect(FavoriteSeedBtn.MouseButton1Click, function()
		if not selectedMachineSeedKey then
			return
		end
		AudioManager.PlayUI("Click")
		local manageRemote = if ctx.Remotes then ctx.Remotes.ManageCustomSeed else nil
		if manageRemote then
			manageRemote:FireServer("ToggleFavorite", selectedMachineSeedKey)
		end
	end)

	panelTrove:Connect(RenameToggleBtn.MouseButton1Click, function()
		if not selectedMachineSeedKey then
			return
		end
		AudioManager.PlayUI("Click")
		renameBarOpen = not renameBarOpen
		updateSeedScrollBounds()
		if renameBarOpen then
			RenameSeedInput:CaptureFocus()
		end
	end)

	panelTrove:Connect(RenameConfirmBtn.MouseButton1Click, submitRename)
	panelTrove:Connect(RenameSeedInput.FocusLost, function(enterPressed: boolean)
		if enterPressed then
			submitRename()
		end
	end)

	panelTrove:Connect(RecycleSeedBtn.MouseButton1Click, function()
		if not selectedMachineSeedKey then
			return
		end
		local state = ctx.GetState()
		local customSeeds = if typeof(state) == "table" then state.customSeeds else nil
		local custom = if typeof(customSeeds) == "table" then customSeeds[selectedMachineSeedKey] else nil
		if typeof(custom) == "table" and custom.isFavorite == true then
			AudioManager.PlayLab("Error")
			ctx.ShowToast("⭐ Retire le Favori avant de recycler cette graine.", COLORS.AccentOrange, 2.0)
			return
		end

		local now = os.clock()
		if recycleConfirmSeedKey ~= selectedMachineSeedKey or now >= recycleConfirmDeadline then
			recycleConfirmSeedKey = selectedMachineSeedKey
			recycleConfirmDeadline = now + 4.0
			AudioManager.PlayUI("Click")
			local refund = if typeof(custom) == "table" then (tonumber(custom.recycleRefund) or 35) else 35
			ctx.ShowToast(
				string.format("Clique encore pour recycler (+%d $ & +1 ⚙️) !", refund),
				COLORS.AccentOrange,
				2.2
			)
			updateCustomSeedActionsBar(state, selectedMachineSeedKey)
			return
		end

		recycleConfirmSeedKey = nil
		recycleConfirmDeadline = 0
		AudioManager.PlayUI("Click")
		local manageRemote = if ctx.Remotes then ctx.Remotes.ManageCustomSeed else nil
		if manageRemote then
			manageRemote:FireServer("Recycle", selectedMachineSeedKey)
		end
	end)

	panelTrove:Connect(PreviewConfirmBtn.MouseButton1Click, function()
		if not selectedMachineSeedKey then
			return
		end
		local state = ctx.GetState()
		local pId, sId, dna, rarity, organs = resolveSeedMeta(state, selectedMachineSeedKey)
		if typeof(ctx.GeneticsSystem) == "table" and typeof(ctx.GeneticsSystem.PreviewGeneUpgrade) == "function" then
			local preview = ctx.GeneticsSystem.PreviewGeneUpgrade(pId, sId, dna, selectedGeneSlot, rarity, organs)
			if preview.isMaxed then
				AudioManager.PlayLab("Error")
				ctx.ShowToast("✅ Ce gène est déjà au niveau maximum (5/5) !", COLORS.AccentGreen, 1.8)
				return
			end
			local cost = tonumber(preview.cost) or 0
			local cash = if typeof(state) == "table" and typeof(state.cash) == "number" then state.cash else 0
			if cash < cost then
				AudioManager.PlayLab("Error")
				ctx.ShowToast(
					string.format("💸 %s requis pour cette mutation !", UIHelpers.formatCash(cost)),
					COLORS.AccentRed,
					1.8
				)
				return
			end
		end
		AudioManager.PlayUI("Click")
		local mutateRemote = if ctx.Remotes then ctx.Remotes.MutateGene else nil
		if mutateRemote then
			mutateRemote:FireServer(selectedMachineSeedKey, selectedGeneSlot, "Upgrade")
		end
	end)

	local function cycleHybridParent(which: "A" | "B")
		local state = ctx.GetState()
		local keys = UIHelpers.getAllOwnedSeedKeys(state, ctx.GameConfig)
		if #keys == 0 then
			return
		end
		local currentKey = if which == "A" then hybridParentA else hybridParentB
		local nextIndex = 1
		if currentKey then
			for i, key in ipairs(keys) do
				if key == currentKey then
					nextIndex = (i % #keys) + 1
					break
				end
			end
		end
		if which == "A" then
			hybridParentA = keys[nextIndex]
		else
			hybridParentB = keys[nextIndex]
		end
		updateHybridRecipeHint(state)
	end

	panelTrove:Connect(HybridParentABtn.MouseButton1Click, function()
		AudioManager.PlayUI("Click")
		cycleHybridParent("A")
	end)
	panelTrove:Connect(HybridParentBBtn.MouseButton1Click, function()
		AudioManager.PlayUI("Click")
		cycleHybridParent("B")
	end)
	panelTrove:Connect(UseActiveABtn.MouseButton1Click, function()
		if selectedMachineSeedKey then
			AudioManager.PlayUI("Click")
			hybridParentA = selectedMachineSeedKey
			updateHybridRecipeHint(ctx.GetState())
		end
	end)
	panelTrove:Connect(UseActiveBBtn.MouseButton1Click, function()
		if selectedMachineSeedKey then
			AudioManager.PlayUI("Click")
			hybridParentB = selectedMachineSeedKey
			updateHybridRecipeHint(ctx.GetState())
		end
	end)

	panelTrove:Connect(AbsorbToggleBtn.MouseButton1Click, function()
		AudioManager.PlayUI("Click")
		absorbHybridIntoA = not absorbHybridIntoA
		updateHybridRecipeHint(ctx.GetState())
	end)

	panelTrove:Connect(HybridizeButton.MouseButton1Click, function()
		if not hybridParentA or not hybridParentB then
			AudioManager.PlayLab("Error")
			ctx.ShowToast("⚠️ Choisis Parent A et Parent B !", COLORS.AccentOrange)
			return
		end
		local hybridizeRemote = if ctx.Remotes then ctx.Remotes.HybridizeSeeds else nil
		if not hybridizeRemote then
			AudioManager.PlayLab("Error")
			ctx.ShowToast("⚠️ Remote HybridizeSeeds introuvable.", COLORS.AccentRed)
			return
		end
		AudioManager.PlayUI("Click")
		local state = ctx.GetState()
		local customSeeds = if typeof(state) == "table" then state.customSeeds else nil
		local isCustomA = typeof(customSeeds) == "table" and customSeeds[hybridParentA] ~= nil
		hybridizeRemote:FireServer(hybridParentA, hybridParentB, isCustomA and absorbHybridIntoA)
	end)

	panelTrove:Connect(MachinePanel:GetPropertyChangedSignal("Visible"), function()
		if MachinePanel.Visible then
			AudioManager.PlayLab("Open")
			applyResponsiveStageLayout()
			syncExplodeButton()
		else
			previewCandidateSpecies = nil
			previewFromInventory = false
			activeCounterSpec = nil
			recycleConfirmSeedKey = nil
			recycleConfirmDeadline = 0
			renameBarOpen = false
			closeDonorPopover()
			if viewportPreview and typeof(viewportPreview.CancelSequences) == "function" then
				viewportPreview.CancelSequences()
			end
			resetLabJuiceOverlays()
			updateSeedScrollBounds()
		end
	end)

	MachinePanel.Destroying:Connect(function()
		resetLabJuiceOverlays()
		for _, tw in pairs(activeTweens) do
			tw:Cancel()
		end
		table.clear(activeTweens)
		panelTrove:Clean()
	end)

	-- ========================================================================
	-- 10. POOL VIRTUALISÉ COLONNE GAUCHE (`SeedListScroll`) & RAFRAÎCHISSEMENT
	-- ========================================================================

	type SeedItem = {
		seedKey: string,
		baseSpeciesId: string,
		displayName: string,
		subText: string,
		rarity: string,
		isCustom: boolean,
		isSelected: boolean,
		yTop: number,
	}
	type SeedRowWidget = {
		btn: TextButton,
		arrowLbl: TextLabel,
		img: ImageLabel,
		fb: Frame,
		fbTxt: TextLabel,
		nameLbl: TextLabel,
		typeLbl: TextLabel,
		rarityInner: Frame,
		boundIdx: number?,
		boundKey: string?,
	}

	local seedItems: { SeedItem } = {}
	local seedRowPool: { SeedRowWidget } = {}
	local activeSeedRows: { [number]: SeedRowWidget } = {}
	local refreshMachinePanel: () -> ()

	local function acquireSeedRow(): SeedRowWidget
		local recycled = table.remove(seedRowPool)
		if recycled then
			recycled.btn.Visible = true
			return recycled
		end
		local rowBtn = Instance.new("TextButton")
		rowBtn.Name = "VirtualSeedRow"
		rowBtn.Size = UDim2.new(1, -4, 0, 48)
		rowBtn.BackgroundColor3 = THEME.CardTop
		rowBtn.Text = ""
		rowBtn.AutoButtonColor = false
		rowBtn.ZIndex = 24
		rowBtn.Parent = SeedListScroll
		PetSimMenuTheme.ApplyCardStyle(rowBtn, { cornerRadius = 11, enableHover = true })
		local rowContent = createPaddedContent(rowBtn, 4, 8, 4, 6)

		local arrowLbl = Instance.new("TextLabel")
		arrowLbl.Name = "SelectedArrow"
		arrowLbl.BackgroundTransparency = 1
		arrowLbl.AnchorPoint = Vector2.new(0, 0.5)
		arrowLbl.Position = UDim2.fromScale(0, 0.5)
		arrowLbl.Size = UDim2.fromOffset(10, 18)
		arrowLbl.Font = Enum.Font.GothamBlack
		arrowLbl.TextSize = 13
		arrowLbl.TextColor3 = THEME.OrangeText
		arrowLbl.Text = ">"
		arrowLbl.Visible = false
		arrowLbl.ZIndex = 26
		arrowLbl.Parent = rowContent

		local portraitBox = Instance.new("Frame")
		portraitBox.Name = "PortraitBox"
		portraitBox.AnchorPoint = Vector2.new(0, 0.5)
		portraitBox.Position = UDim2.fromScale(0, 0.5)
		portraitBox.Size = UDim2.fromOffset(36, 36)
		portraitBox.BackgroundColor3 = Color3.fromRGB(214, 238, 255)
		portraitBox.BackgroundTransparency = 0
		portraitBox.BorderSizePixel = 0
		portraitBox.ZIndex = 25
		portraitBox.Parent = rowContent
		addCorner(portraitBox, 9)
		addStroke(portraitBox, Color3.fromRGB(142, 188, 232), 1.4, 0)

		local img = Instance.new("ImageLabel")
		img.BackgroundTransparency = 1
		img.BorderSizePixel = 0
		img.AnchorPoint = Vector2.new(0.5, 0.5)
		img.Position = UDim2.fromScale(0.5, 0.5)
		img.Size = UDim2.fromScale(0.88, 0.88)
		img.ScaleType = Enum.ScaleType.Fit
		img.ZIndex = 26
		img.Parent = portraitBox

		local fb = Instance.new("Frame")
		fb.AnchorPoint = Vector2.new(0.5, 0.5)
		fb.Position = UDim2.fromScale(0.5, 0.5)
		fb.Size = UDim2.fromScale(0.88, 0.88)
		fb.BorderSizePixel = 0
		fb.Visible = false
		fb.ZIndex = 26
		fb.Parent = portraitBox
		addCorner(fb, 8)
		addStroke(fb, Color3.fromRGB(240, 246, 255), 1.2, 0.25)

		local fbTxt = Instance.new("TextLabel")
		fbTxt.BackgroundTransparency = 1
		fbTxt.AnchorPoint = Vector2.new(0.5, 0.5)
		fbTxt.Position = UDim2.fromScale(0.5, 0.5)
		fbTxt.Size = UDim2.fromScale(0.9, 0.72)
		fbTxt.Font = Enum.Font.GothamBlack
		fbTxt.TextScaled = true
		fbTxt.TextColor3 = WHITE_TEXT
		fbTxt.ZIndex = 27
		fbTxt.Parent = fb

		local nameLbl = Instance.new("TextLabel")
		nameLbl.Name = "SeedName"
		nameLbl.BackgroundTransparency = 1
		nameLbl.Position = UDim2.fromOffset(42, 2)
		nameLbl.Size = UDim2.new(1, -56, 0, 19)
		nameLbl.Font = Enum.Font.GothamBlack
		nameLbl.TextScaled = true
		nameLbl.TextXAlignment = Enum.TextXAlignment.Left
		nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
		nameLbl.TextColor3 = THEME.TextDark
		nameLbl.ZIndex = 26
		nameLbl.Parent = rowContent
		addTextSizeConstraint(nameLbl, 8, 12)

		local typeLbl = Instance.new("TextLabel")
		typeLbl.Name = "SeedSub"
		typeLbl.BackgroundTransparency = 1
		typeLbl.Position = UDim2.fromOffset(42, 22)
		typeLbl.Size = UDim2.new(1, -58, 0, 14)
		typeLbl.Font = Enum.Font.GothamBold
		typeLbl.TextSize = 9
		typeLbl.TextXAlignment = Enum.TextXAlignment.Left
		typeLbl.TextTruncate = Enum.TextTruncate.AtEnd
		typeLbl.TextColor3 = THEME.TextBody
		typeLbl.ZIndex = 26
		typeLbl.Parent = rowContent

		local diamond = Instance.new("Frame")
		diamond.Name = "SeedRarityDiamond"
		diamond.BackgroundTransparency = 1
		diamond.AnchorPoint = Vector2.new(1, 0.5)
		diamond.Position = UDim2.new(1, -2, 0.5, 0)
		diamond.Size = UDim2.fromOffset(11, 11)
		diamond.ZIndex = 27
		diamond.Parent = rowContent
		local diamondInner = Instance.new("Frame")
		diamondInner.AnchorPoint = Vector2.new(0.5, 0.5)
		diamondInner.Position = UDim2.fromScale(0.5, 0.5)
		diamondInner.Size = UDim2.fromScale(0.68, 0.68)
		diamondInner.Rotation = 45
		diamondInner.BorderSizePixel = 0
		diamondInner.ZIndex = 28
		diamondInner.Parent = diamond
		addCorner(diamondInner, 2)
		addStroke(diamondInner, THEME.InkBorder, 1.1, 0.15)

		local widget: SeedRowWidget = {
			btn = rowBtn,
			arrowLbl = arrowLbl,
			img = img,
			fb = fb,
			fbTxt = fbTxt,
			nameLbl = nameLbl,
			typeLbl = typeLbl,
			rarityInner = diamondInner,
			boundIdx = nil,
			boundKey = nil,
		}

		panelTrove:Connect(rowBtn.MouseButton1Click, function()
			if not widget.boundKey then
				return
			end
			AudioManager.PlayUI("Click")
			selectedMachineSeedKey = widget.boundKey
			previewCandidateSpecies = nil
			previewFromInventory = false
			recycleConfirmSeedKey = nil
			recycleConfirmDeadline = 0
			renameBarOpen = false
			closeDonorPopover()
			refreshMachinePanel()
		end)

		return widget
	end

	local function bindSeedRow(w: SeedRowWidget, idx: number, item: SeedItem)
		w.boundIdx = idx
		w.boundKey = item.seedKey
		w.btn.Name = "SeedRow_" .. item.seedKey
		w.btn.Position = UDim2.fromOffset(0, item.yTop)
		PetSimMenuTheme.ApplyCardStyle(w.btn, {
			rarity = item.rarity,
			isSelected = item.isSelected,
			cornerRadius = 11,
			enableHover = true,
		})
		w.arrowLbl.Visible = false
		bindMachinePortrait(item.baseSpeciesId, w.img, w.fb, w.fbTxt)
		w.nameLbl.TextColor3 = THEME.TextDark
		w.nameLbl.Text = item.displayName
		w.typeLbl.TextColor3 = if item.isSelected
			then Color3.fromRGB(78, 48, 12)
			elseif item.isCustom then THEME.GreenText
			else THEME.TextBody
		w.typeLbl.Text = item.subText
		w.rarityInner.BackgroundColor3 = UIHelpers.getRarityBadgeColor(ctx.GameConfig, item.rarity)
	end

	local function renderVisibleSeeds()
		local canvasY = SeedListScroll.CanvasPosition.Y
		local viewH = math.max(180, SeedListScroll.AbsoluteSize.Y)
		local minY = canvasY - 64
		local maxY = canvasY + viewH + 80
		local needed: { [number]: boolean } = {}
		for idx, item in ipairs(seedItems) do
			if (item.yTop + 48) >= minY and item.yTop <= maxY then
				needed[idx] = true
			end
		end
		for idx, w in pairs(activeSeedRows) do
			if not needed[idx] then
				activeSeedRows[idx] = nil
				w.boundIdx = nil
				w.boundKey = nil
				w.btn.Visible = false
				table.insert(seedRowPool, w)
			end
		end
		for idx in pairs(needed) do
			if not activeSeedRows[idx] then
				local w = acquireSeedRow()
				bindSeedRow(w, idx, seedItems[idx])
				activeSeedRows[idx] = w
			end
		end
	end

	panelTrove:Connect(SeedListScroll:GetPropertyChangedSignal("CanvasPosition"), renderVisibleSeeds)
	panelTrove:Connect(SeedListScroll:GetPropertyChangedSignal("AbsoluteSize"), renderVisibleSeeds)

	if typeof(ThemeAssets.OnSkinToggleChanged) == "function" then
		local unsubSkin = ThemeAssets.OnSkinToggleChanged(function()
			for idx, w in pairs(activeSeedRows) do
				if seedItems[idx] then
					bindSeedRow(w, idx, seedItems[idx])
				end
			end
			donorPopover.RebindVisibleRows()
		end)
		panelTrove:Add(unsubSkin)
	end

	-- Rafraîchit la colonne gauche et UNIQUEMENT l'onglet actif ; marque les onglets cachés dirty
	refreshMachinePanel = function()
		local state = ctx.GetState()
		local cash = if typeof(state) == "table" and typeof(state.cash) == "number" then math.floor(state.cash) else 0
		local organParts = if typeof(state) == "table" and typeof(state.organParts) == "number"
			then math.max(0, math.floor(state.organParts))
			else 0
		CashValueLabel.Text = UIHelpers.formatCash(cash)
		PartsValueLabel.Text = tostring(organParts)

		dirtyTabs.Graft = true
		dirtyTabs.Genes = true
		dirtyTabs.Fusion = true

		if not MachinePanel.Visible then
			return
		end

		updateTabButtons()

		local ownedKeys = UIHelpers.getAllOwnedSeedKeys(state, ctx.GameConfig)
		if not selectedMachineSeedKey or not table.find(ownedKeys, selectedMachineSeedKey) then
			selectedMachineSeedKey = ownedKeys[1]
			previewCandidateSpecies = nil
			previewFromInventory = false
			renameBarOpen = false
		end
		if not hybridParentA or not table.find(ownedKeys, hybridParentA) then
			hybridParentA = ownedKeys[1]
		end
		if not hybridParentB or not table.find(ownedKeys, hybridParentB) then
			hybridParentB = ownedKeys[2] or ownedKeys[1]
		end

		-- 1) Colonne gauche : Liste virtualisée de plantes style GW2 *Promotions*
		local customSeeds = if typeof(state) == "table" then state.customSeeds else nil
		for idx, w in pairs(activeSeedRows) do
			activeSeedRows[idx] = nil
			w.boundIdx = nil
			w.boundKey = nil
			w.btn.Visible = false
			table.insert(seedRowPool, w)
		end
		table.clear(seedItems)

		local yCursor = 0
		for _, seedKey in ipairs(ownedKeys) do
			local customEntry = if typeof(customSeeds) == "table" then customSeeds[seedKey] else nil
			local isCustom = typeof(customEntry) == "table"
			local isFav = isCustom and customEntry.isFavorite == true
			local isSelected = (seedKey == selectedMachineSeedKey)
			local baseSpeciesId, _, _, seedRarity = resolveSeedMeta(state, seedKey)
			local baseDef = UIHelpers.getPlantDef(ctx.GameConfig, baseSpeciesId)
			local effectiveRarity = if isCustom
				then tostring(seedRarity or "Commun")
				elseif baseDef and type(baseDef.rarity) == "string" and baseDef.rarity ~= "" then baseDef.rarity
				else tostring(seedRarity or "Commun")
			local subPrefix = if isFav then "⭐ " elseif isCustom then "🧬 " else ""
			local subText = if isCustom then (subPrefix .. effectiveRarity) else "Base"

			table.insert(seedItems, {
				seedKey = seedKey,
				baseSpeciesId = baseSpeciesId,
				displayName = UIHelpers.getSeedDisplayName(state, ctx.GameConfig, seedKey),
				subText = subText,
				rarity = effectiveRarity,
				isCustom = isCustom,
				isSelected = isSelected,
				yTop = yCursor,
			})
			yCursor += 54
		end

		SeedListScroll.CanvasSize = UDim2.fromOffset(0, math.max(0, yCursor))
		renderVisibleSeeds()
		updateCustomSeedActionsBar(state, selectedMachineSeedKey)

		-- 2) Rafraîchit uniquement l'onglet actif à l'écran
		if activeRightTab == "Graft" then
			refreshOrganSection(state)
			update3DPreview(state)
			syncExplodeButton()
			dirtyTabs.Graft = false
		elseif activeRightTab == "Genes" then
			refreshGenesTab(state)
			dirtyTabs.Genes = false
		else
			local hybridCost = UIHelpers.getHybridCost(ctx.GameConfig)
			HybridizeButton.Text = string.format("FUSIONNER  (%d $)", hybridCost)
			applyButtonVariant(HybridizeButton, if cash >= hybridCost then "Green" else "Red", {
				cornerRadius = 12,
				strokeThickness = 2.8,
				minTextSize = 11,
				maxTextSize = 17,
			})
			updateHybridRecipeHint(state)
			dirtyTabs.Fusion = false
		end
	end

	-- Rafraîchit uniquement l'onglet Gènes + File de Loot + Banque génétique (appelé à la demande)
	refreshGenesTab = function(state: any)
		table.clear(geneRowRefs)
		clearGuiChildren(GenesAndBankScroll)

		local cashVal = if typeof(state) == "table" and typeof(state.cash) == "number"
			then math.floor(state.cash)
			else 0
		local orderCursor = 1
		if selectedMachineSeedKey then
			local activeSeedKey = selectedMachineSeedKey
			local _, _, genes, _, organs = resolveSeedMeta(state, activeSeedKey)

			for _, slotInfo in ipairs(GENE_SLOTS) do
				local geneVal = genes[slotInfo.key]
				local organInfo = if typeof(ctx.GeneticsSystem) == "table"
						and typeof(ctx.GeneticsSystem.GetOrganMapping) == "function"
					then ctx.GeneticsSystem.GetOrganMapping(slotInfo.key)
					else nil
				local organKey = if organInfo then tostring(organInfo.organKey) else "Core"
				local upgradeCost = if typeof(ctx.GeneticsSystem) == "table"
						and typeof(ctx.GeneticsSystem.GetUpgradeCost) == "function"
					then ctx.GeneticsSystem.GetUpgradeCost(slotInfo.key, geneVal)
					else nil
				local isGeneSel = (slotInfo.key == selectedGeneSlot)

				local row = Instance.new("Frame")
				row.Name = "GeneRow_" .. slotInfo.key
				row.LayoutOrder = orderCursor
				orderCursor += 1
				row.Size = UDim2.new(1, -6, 0, 56)
				row.BackgroundColor3 = THEME.CardTop
				row.ZIndex = 24
				row.Parent = GenesAndBankScroll
				PetSimMenuTheme.ApplyCardStyle(row, { isSelected = isGeneSel, cornerRadius = 11, enableHover = true })
				local geneRowContent = createPaddedContent(row, 6, 8, 6, 8)

				Skin.CreateIcon("Organs", organKey, {
					name = "GeneOrganIcon",
					size = UDim2.fromOffset(34, 34),
					position = UDim2.fromScale(0, 0.5),
					anchorPoint = Vector2.new(0, 0.5),
					zIndex = 25,
					parent = geneRowContent,
				})

				local selectGeneBtn = Instance.new("TextButton")
				selectGeneBtn.Name = "SelectGeneBtn"
				selectGeneBtn.BackgroundTransparency = 1
				selectGeneBtn.Size = UDim2.new(1, -156, 1, 0)
				selectGeneBtn.Text = ""
				selectGeneBtn.ZIndex = 26
				selectGeneBtn.Parent = geneRowContent
				selectGeneBtn.MouseButton1Click:Connect(function()
					AudioManager.PlayLab("SelectOrgan")
					selectedGeneSlot = slotInfo.key
					selectedOrganSlot = organKey
					dirtyTabs.Graft = true
					updatePreviewCard(ctx.GetState(), activeSeedKey)
				end)

				local organSuffix = if organInfo then (" • " .. tostring(organInfo.label)) else ""
				local nameLbl = Instance.new("TextLabel")
				nameLbl.BackgroundTransparency = 1
				nameLbl.Position = UDim2.fromOffset(42, 2)
				nameLbl.Size = UDim2.new(1, -198, 0, 20)
				nameLbl.Font = Enum.Font.GothamBlack
				nameLbl.TextSize = 12
				nameLbl.TextXAlignment = Enum.TextXAlignment.Left
				nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
				nameLbl.TextColor3 = THEME.TextDark
				nameLbl.Text = slotInfo.label .. organSuffix
				nameLbl.ZIndex = 25
				nameLbl.Parent = geneRowContent

				local originNote = ""
				if type(organs) == "table" and type(organs[organKey]) == "string" then
					originNote = " • " .. getShortSpeciesName(organs[organKey])
				end

				local valLbl = Instance.new("TextLabel")
				valLbl.BackgroundTransparency = 1
				valLbl.Position = UDim2.fromOffset(42, 23)
				valLbl.Size = UDim2.new(1, -198, 0, 18)
				valLbl.Font = Enum.Font.GothamBold
				valLbl.TextSize = 11
				valLbl.TextXAlignment = Enum.TextXAlignment.Left
				valLbl.TextTruncate = Enum.TextTruncate.AtEnd
				valLbl.TextColor3 = if isGeneSel then THEME.OrangeText else THEME.GreenText
				valLbl.Text = UIHelpers.formatGeneValue(ctx.GeneticsSystem, slotInfo.key, geneVal) .. originNote
				valLbl.ZIndex = 25
				valLbl.Parent = geneRowContent

				local mutateBtn = Instance.new("TextButton")
				mutateBtn.Name = "MutateBtn"
				mutateBtn.AnchorPoint = Vector2.new(1, 0.5)
				mutateBtn.Position = UDim2.new(1, -74, 0.5, 0)
				mutateBtn.Size = UDim2.fromOffset(72, 36)
				mutateBtn.BackgroundColor3 = THEME.GreenAccent
				mutateBtn.Font = Enum.Font.GothamBlack
				mutateBtn.TextScaled = true
				mutateBtn.TextColor3 = WHITE_TEXT
				if not upgradeCost then
					mutateBtn.Text = "✅ MAX"
					mutateBtn.Active = false
				elseif slotInfo.key == "Element" or slotInfo.key == "TraitSpecial" then
					mutateBtn.Text = string.format("%s", UIHelpers.formatCash(upgradeCost))
				else
					mutateBtn.Text = UIHelpers.formatCash(upgradeCost)
				end
				mutateBtn.ZIndex = 25
				mutateBtn.Parent = geneRowContent
				addTextSizeConstraint(mutateBtn, 9, 12)
				local mutateVariant = if not upgradeCost
					then "Muted"
					elseif cashVal >= (upgradeCost :: number) then "Green"
					else "Red"
				applyButtonVariant(mutateBtn, mutateVariant, {
					cornerRadius = 9,
					strokeThickness = 2.2,
					minTextSize = 9,
					maxTextSize = 12,
				})

				geneRowRefs[slotInfo.key] = {
					row = row,
					nameLbl = nameLbl,
					valLbl = valLbl,
					mutateBtn = mutateBtn,
					upgradeCost = if typeof(upgradeCost) == "number" then upgradeCost else nil,
				}

				mutateBtn.MouseButton1Click:Connect(function()
					selectedGeneSlot = slotInfo.key
					updatePreviewCard(ctx.GetState(), activeSeedKey)
					if not upgradeCost then
						AudioManager.PlayLab("Error")
						ctx.ShowToast("✅ Ce gène est déjà au maximum (5/5).", COLORS.AccentGreen, 1.8)
						return
					end
					AudioManager.PlayUI("Click")
					local mutateRemote = if ctx.Remotes then ctx.Remotes.MutateGene else nil
					if mutateRemote then
						mutateRemote:FireServer(activeSeedKey, slotInfo.key, "Upgrade")
					end
				end)

				local extractBtn = Instance.new("TextButton")
				extractBtn.Name = "ExtractBtn"
				extractBtn.AnchorPoint = Vector2.new(1, 0.5)
				extractBtn.Position = UDim2.fromScale(1, 0.5)
				extractBtn.Size = UDim2.fromOffset(68, 36)
				extractBtn.BackgroundColor3 = THEME.InsetBg
				extractBtn.Font = Enum.Font.GothamBlack
				extractBtn.TextScaled = true
				extractBtn.TextColor3 = THEME.TextDark
				extractBtn.Text = "Extraire"
				extractBtn.ZIndex = 25
				extractBtn.Parent = geneRowContent
				addTextSizeConstraint(extractBtn, 9, 11)
				applyButtonVariant(extractBtn, "InactiveTab", {
					cornerRadius = 9,
					strokeThickness = 2.2,
					minTextSize = 9,
					maxTextSize = 11,
				})

				extractBtn.MouseButton1Click:Connect(function()
					AudioManager.PlayUI("Click")
					local extractRemote = if ctx.Remotes then ctx.Remotes.ExtractGene else nil
					if extractRemote then
						extractRemote:FireServer(activeSeedKey, slotInfo.key)
					end
				end)
			end
			updatePreviewCard(state, activeSeedKey)
		else
			updatePreviewCard(state, nil)
		end

		-- File de Loot en attente (cartes lumineuses Pet Sim 99)
		local pendingLoot = if typeof(state) == "table" and typeof(state.pendingSeedLoot) == "table"
			then state.pendingSeedLoot
			else {}
		local maxPending = if typeof(state) == "table" and typeof(state.maxPendingLoot) == "number"
			then state.maxPendingLoot
			else 6
		if #pendingLoot > 0 then
			local lootHdr = Instance.new("TextLabel")
			lootHdr.Name = "PendingLootHeader"
			lootHdr.LayoutOrder = orderCursor
			orderCursor += 1
			lootHdr.BackgroundTransparency = 1
			lootHdr.Size = UDim2.new(1, -6, 0, 22)
			lootHdr.Font = Enum.Font.GothamBlack
			lootHdr.TextSize = 12
			lootHdr.TextXAlignment = Enum.TextXAlignment.Left
			lootHdr.TextColor3 = THEME.OrangeText
			lootHdr.Text = string.format("📦 File de Loot (%d/%d)", #pendingLoot, maxPending)
			lootHdr.ZIndex = 24
			lootHdr.Parent = GenesAndBankScroll

			for _, entry in ipairs(pendingLoot) do
				local uid = tostring(entry.uid or "")
				local entryPrimaryId = tostring(entry.primaryId or "PistoSigma")
				local entryRarity = tostring(entry.rarity or "Rare")

				local pCard = Instance.new("Frame")
				pCard.Name = "PendingCard_" .. uid
				pCard.LayoutOrder = orderCursor
				orderCursor += 1
				pCard.Size = UDim2.new(1, -6, 0, 60)
				pCard.BackgroundColor3 = THEME.CardTop
				pCard.ZIndex = 24
				pCard.Parent = GenesAndBankScroll
				PetSimMenuTheme.ApplyCardStyle(pCard, { rarity = entryRarity, cornerRadius = 11, enableHover = true })
				local pCardContent = createPaddedContent(pCard, 6, 8, 6, 8)

				createSpeciesPortrait(
					entryPrimaryId,
					pCardContent,
					UDim2.fromOffset(40, 40),
					UDim2.fromScale(0, 0.5),
					Vector2.new(0, 0.5),
					25
				)

				createRarityDiamondSafe(entryRarity, {
					name = "LootRarityDiamond",
					size = UDim2.fromOffset(12, 12),
					position = UDim2.new(0, 2, 1, -2),
					anchorPoint = Vector2.new(0, 1),
					zIndex = 27,
					parent = pCardContent,
				})

				local pTitle = Instance.new("TextLabel")
				pTitle.BackgroundTransparency = 1
				pTitle.Position = UDim2.fromOffset(48, 0)
				pTitle.Size = UDim2.new(1, -50, 0, 18)
				pTitle.Font = Enum.Font.GothamBlack
				pTitle.TextSize = 11
				pTitle.TextTruncate = Enum.TextTruncate.AtEnd
				pTitle.TextXAlignment = Enum.TextXAlignment.Left
				pTitle.TextColor3 = THEME.TextDark
				pTitle.Text = string.format("%s [%s]", tostring(entry.displayName or entryPrimaryId), entryRarity)
				pTitle.ZIndex = 25
				pTitle.Parent = pCardContent

				local btnRow = Instance.new("Frame")
				btnRow.BackgroundTransparency = 1
				btnRow.Position = UDim2.fromOffset(48, 20)
				btnRow.Size = UDim2.new(1, -50, 0, 26)
				btnRow.ZIndex = 25
				btnRow.Parent = pCardContent

				local lootBtnOpts = { cornerRadius = 8, strokeThickness = 2.0, minTextSize = 9, maxTextSize = 11 }
				local claimBtn = Instance.new("TextButton")
				claimBtn.Position = UDim2.fromScale(0, 0)
				claimBtn.Size = UDim2.new(0.33, -3, 1, 0)
				claimBtn.BackgroundColor3 = THEME.GreenAccent
				claimBtn.Font = Enum.Font.GothamBlack
				claimBtn.TextScaled = true
				claimBtn.TextColor3 = WHITE_TEXT
				claimBtn.Text = "Garder"
				claimBtn.ZIndex = 25
				claimBtn.Parent = btnRow
				addTextSizeConstraint(claimBtn, 9, 11)
				applyButtonVariant(claimBtn, "Green", lootBtnOpts)
				claimBtn.MouseButton1Click:Connect(function()
					AudioManager.PlayUI("Click")
					local manageRemote = if ctx.Remotes then ctx.Remotes.ManageCustomSeed else nil
					if manageRemote then
						manageRemote:FireServer("ClaimPendingLoot", uid, "Claim")
					end
				end)

				local extractLootBtn = Instance.new("TextButton")
				extractLootBtn.Position = UDim2.fromScale(0.333, 0)
				extractLootBtn.Size = UDim2.new(0.333, -3, 1, 0)
				extractLootBtn.BackgroundColor3 = Color3.fromRGB(56, 202, 255)
				extractLootBtn.Font = Enum.Font.GothamBlack
				extractLootBtn.TextScaled = true
				extractLootBtn.TextColor3 = WHITE_TEXT
				extractLootBtn.Text = "Extraire"
				extractLootBtn.ZIndex = 25
				extractLootBtn.Parent = btnRow
				addTextSizeConstraint(extractLootBtn, 9, 11)
				applyButtonVariant(extractLootBtn, "Cyan", lootBtnOpts)
				extractLootBtn.MouseButton1Click:Connect(function()
					AudioManager.PlayUI("Click")
					local manageRemote = if ctx.Remotes then ctx.Remotes.ManageCustomSeed else nil
					if manageRemote then
						manageRemote:FireServer("ClaimPendingLoot", uid, "ExtractGene")
					end
				end)

				local recycleLootBtn = Instance.new("TextButton")
				recycleLootBtn.Position = UDim2.fromScale(0.667, 0)
				recycleLootBtn.Size = UDim2.fromScale(0.333, 1)
				recycleLootBtn.BackgroundColor3 = Color3.fromRGB(255, 96, 106)
				recycleLootBtn.Font = Enum.Font.GothamBlack
				recycleLootBtn.TextScaled = true
				recycleLootBtn.TextColor3 = WHITE_TEXT
				recycleLootBtn.Text = string.format("+%d $", tonumber(entry.recycleRefund) or 35)
				recycleLootBtn.ZIndex = 25
				recycleLootBtn.Parent = btnRow
				addTextSizeConstraint(recycleLootBtn, 9, 11)
				applyButtonVariant(recycleLootBtn, "Red", lootBtnOpts)
				recycleLootBtn.MouseButton1Click:Connect(function()
					AudioManager.PlayUI("Click")
					local manageRemote = if ctx.Remotes then ctx.Remotes.ManageCustomSeed else nil
					if manageRemote then
						manageRemote:FireServer("ClaimPendingLoot", uid, "ConvertCash")
					end
				end)
			end
		end

		-- Banque de Gènes (cartes lumineuses Pet Sim 99)
		local bank = if typeof(state) == "table" then state.geneBank else nil
		local bankCount = if typeof(bank) == "table" then #bank else 0
		local bankHdr = Instance.new("TextLabel")
		bankHdr.Name = "BankSectionHeader"
		bankHdr.LayoutOrder = orderCursor
		orderCursor += 1
		bankHdr.BackgroundTransparency = 1
		bankHdr.Size = UDim2.new(1, -6, 0, 22)
		bankHdr.Font = Enum.Font.GothamBlack
		bankHdr.TextSize = 12
		bankHdr.TextXAlignment = Enum.TextXAlignment.Left
		bankHdr.TextColor3 = THEME.CyanText
		bankHdr.Text = string.format("Banque de Gènes (%d/20)", bankCount)
		bankHdr.ZIndex = 24
		bankHdr.Parent = GenesAndBankScroll

		if typeof(bank) == "table" and #bank > 0 then
			for bankIndex, entry in ipairs(bank) do
				local slotName = tostring(entry.slot or entry.geneSlot or "Degats")
				local valText = if entry.label
					then tostring(entry.label)
					else UIHelpers.formatGeneValue(ctx.GeneticsSystem, slotName, entry.value)
				local organMap = if typeof(ctx.GeneticsSystem) == "table"
						and typeof(ctx.GeneticsSystem.GetOrganMapping) == "function"
					then ctx.GeneticsSystem.GetOrganMapping(slotName)
					else nil
				local bankOrganKey = if organMap then tostring(organMap.organKey) else "Core"

				local bankBtn = Instance.new("TextButton")
				bankBtn.Name = "BankEntry_" .. tostring(bankIndex)
				bankBtn.LayoutOrder = orderCursor
				orderCursor += 1
				bankBtn.Size = UDim2.new(1, -6, 0, 44)
				bankBtn.BackgroundColor3 = THEME.CardTop
				bankBtn.Text = ""
				bankBtn.AutoButtonColor = false
				bankBtn.ZIndex = 24
				bankBtn.Parent = GenesAndBankScroll
				PetSimMenuTheme.ApplyCardStyle(bankBtn, { cornerRadius = 11, enableHover = true })
				local bankContent = createPaddedContent(bankBtn, 4, 10, 4, 8)

				Skin.CreateIcon("Organs", bankOrganKey, {
					name = "BankOrganIcon",
					size = UDim2.fromOffset(28, 28),
					position = UDim2.fromScale(0, 0.5),
					anchorPoint = Vector2.new(0, 0.5),
					zIndex = 25,
					parent = bankContent,
				})

				local bankText = Instance.new("TextLabel")
				bankText.BackgroundTransparency = 1
				bankText.Position = UDim2.fromOffset(36, 0)
				bankText.Size = UDim2.new(1, -118, 1, 0)
				bankText.Font = Enum.Font.GothamBold
				bankText.TextSize = 11
				bankText.TextXAlignment = Enum.TextXAlignment.Left
				bankText.TextTruncate = Enum.TextTruncate.AtEnd
				bankText.TextColor3 = THEME.TextDark
				bankText.Text = string.format("[%s] %s", slotName, valText)
				bankText.ZIndex = 25
				bankText.Parent = bankContent

				local injectTag = Instance.new("TextLabel")
				injectTag.BackgroundTransparency = 1
				injectTag.AnchorPoint = Vector2.new(1, 0.5)
				injectTag.Position = UDim2.fromScale(1, 0.5)
				injectTag.Size = UDim2.fromOffset(76, 24)
				injectTag.Font = Enum.Font.GothamBlack
				injectTag.TextSize = 11
				injectTag.TextXAlignment = Enum.TextXAlignment.Right
				injectTag.TextColor3 = THEME.GreenText
				injectTag.Text = "💉 Injecter"
				injectTag.ZIndex = 25
				injectTag.Parent = bankContent

				bankBtn.MouseButton1Click:Connect(function()
					if not selectedMachineSeedKey then
						AudioManager.PlayLab("Error")
						ctx.ShowToast("⚠️ Sélectionne une plante cible d'abord !", COLORS.AccentOrange)
						return
					end
					AudioManager.PlayUI("Click")
					local mutateRemote = if ctx.Remotes then ctx.Remotes.MutateGene else nil
					if mutateRemote then
						mutateRemote:FireServer(selectedMachineSeedKey, slotName, "Inject", bankIndex)
					end
				end)
			end
		end
	end

	-- Joue une séquence animée 3D côté client dans le ViewportFrame (`Graft` ou `Hybrid`)
	local function playLabAnimation(payload: { [string]: any })
		if typeof(payload) ~= "table" or not MachinePanel.Visible then
			return
		end
		local action = tostring(payload.action or "")
		if action ~= "Graft" and action ~= "Hybrid" then
			return
		end

		activeRightTab = "Graft"
		previewCandidateSpecies = nil
		previewFromInventory = false
		closeDonorPopover()
		updateTabButtons()

		if type(payload.seedUid) == "string" and payload.seedUid ~= "" then
			selectedMachineSeedKey = payload.seedUid
		end

		local state = ctx.GetState()
		local pId = if type(payload.primaryId) == "string" and payload.primaryId ~= ""
			then payload.primaryId
			elseif selectedMachineSeedKey then (resolveSeedMeta(state, selectedMachineSeedKey))
			else "PistoSigma"
		local cat = if type(payload.category) == "string" and payload.category ~= ""
			then payload.category
			else "BrainrotCore"
		local themeKey = resolveThemeKey(cat)

		local changedSlot = if type(payload.organSlot) == "string" and payload.organSlot ~= ""
			then payload.organSlot
			else selectedOrganSlot

		local profile = JuiceConfig.GetEffectiveProfile(nil, "Eleve")
		local intensity = tonumber(profile.labSquashAndBurst) or 1.0
		if intensity >= 0.6 then
			-- Pré-pulse synchronisé à l'entrée de la séquence 3D du Labo
			playScaleBounce(ViewportCardPulseScale, 0.955, 0.22)
		end

		local function onAnimDone()
			if not MachinePanel.Visible then
				return
			end
			refreshMachinePanel()
			syncExplodeButton()
			flashGraftSuccess(action == "Hybrid")
			local shakePreset = if action == "Hybrid" then "Explosion" else "SmallHit"
			if VFXCore and type(VFXCore.TriggerPresetShake) == "function" then
				VFXCore.TriggerPresetShake(shakePreset)
			end
			if ClientUIStore and type(ClientUIStore.SetLastShakePreset) == "function" then
				ClientUIStore.SetLastShakePreset(shakePreset)
			end
			local mult = math.clamp(intensity, 0.45, 1.55)
			playScaleBounce(GraftBtnScale, 1 + 0.07 * mult, 0.22)
			local slotRef = radialSlotRefs[changedSlot]
			if slotRef then
				playScaleBounce(slotRef.slotScale, 1 + 0.12 * mult, 0.24)
			end
		end

		if action == "Graft" then
			local beforeOrgans = if typeof(payload.beforeOrgans) == "table"
				then payload.beforeOrgans
				else getNormalizedOrgans(pId, nil)
			local afterOrgans = if typeof(payload.afterOrgans) == "table"
				then payload.afterOrgans
				else getNormalizedOrgans(pId, nil)
			if typeof(viewportPreview.PlayGraftSequence) == "function" then
				viewportPreview.PlayGraftSequence(pId, beforeOrgans, afterOrgans, changedSlot, themeKey, onAnimDone)
			else
				onAnimDone()
			end
		elseif action == "Hybrid" then
			local finalOrgans = if typeof(payload.afterOrgans) == "table"
				then payload.afterOrgans
				else getNormalizedOrgans(pId, nil)
			if typeof(viewportPreview.PlayHybridBirthSequence) == "function" then
				viewportPreview.PlayHybridBirthSequence(pId, finalOrgans, themeKey, onAnimDone)
			else
				onAnimDone()
			end
		end
	end

	-- Applique l'habillage initial des 3 onglets dès l'initialisation
	updateTabButtons()
	syncExplodeButton()

	-- Exports publics conservés + PlayLabAnimation (Étape 33A)
	return {
		Panel = MachinePanel,
		Refresh = refreshMachinePanel,
		UpdateCash = function(cash: number, organParts: number?)
			if not MachinePanel.Visible then
				dirtyTabs.Graft = true
				dirtyTabs.Genes = true
				dirtyTabs.Fusion = true
				return
			end
			local st = ctx.GetState() or {}
			local cashVal = math.floor(tonumber(cash) or tonumber(st.cash) or 0)
			local partsVal =
				math.max(0, math.floor(tonumber(if organParts ~= nil then organParts else st.organParts) or 0))
			CashValueLabel.Text = UIHelpers.formatCash(cashVal)
			PartsValueLabel.Text = tostring(partsVal)

			if activeRightTab ~= "Graft" then
				dirtyTabs.Graft = true
			end
			if activeRightTab ~= "Genes" then
				dirtyTabs.Genes = true
			end
			if activeRightTab ~= "Fusion" then
				dirtyTabs.Fusion = true
			end

			if activeRightTab == "Graft" then
				updateGraftConfirmButtonOnly(st)
			elseif activeRightTab == "Genes" then
				updatePreviewCard(st, selectedMachineSeedKey)
				for _, ref in pairs(geneRowRefs) do
					if ref.upgradeCost then
						local nextVar = if cashVal >= ref.upgradeCost then "Green" else "Red"
						applyButtonVariant(ref.mutateBtn, nextVar, {
							cornerRadius = 9,
							strokeThickness = 2.2,
							minTextSize = 9,
							maxTextSize = 12,
						})
					end
				end
			else
				local hybridCost = UIHelpers.getHybridCost(ctx.GameConfig)
				HybridizeButton.Text = string.format("FUSIONNER  (%d $)", hybridCost)
				applyButtonVariant(HybridizeButton, if cashVal >= hybridCost then "Green" else "Red", {
					cornerRadius = 12,
					strokeThickness = 2.8,
					minTextSize = 11,
					maxTextSize = 17,
				})
			end
		end,
		SelectSeed = function(seedKey: string)
			if type(seedKey) == "string" and seedKey ~= "" then
				selectedMachineSeedKey = seedKey
				previewCandidateSpecies = nil
				previewFromInventory = false
				recycleConfirmSeedKey = nil
				recycleConfirmDeadline = 0
				renameBarOpen = false
				closeDonorPopover()
				dirtyTabs.Graft = true
				dirtyTabs.Genes = true
				dirtyTabs.Fusion = true
				if MachinePanel.Visible then
					refreshMachinePanel()
				end
			end
		end,
		-- Ouvre directement l'onglet Greffer pré-ciblé sur l'espèce/organe conseillé par GameOverUI
		OpenWithCounter = function(counterSpec: CounterSpec?)
			activeRightTab = "Graft"
			closeDonorPopover()
			renameBarOpen = false
			recycleConfirmSeedKey = nil
			recycleConfirmDeadline = 0

			local state = ctx.GetState()
			local ownedKeys = UIHelpers.getAllOwnedSeedKeys(state, ctx.GameConfig)
			if not selectedMachineSeedKey or not table.find(ownedKeys, selectedMachineSeedKey) then
				selectedMachineSeedKey = ownedKeys[1]
			end

			if typeof(counterSpec) == "table" then
				activeCounterSpec = counterSpec
				local targetSlot = tostring(counterSpec.organSlot or "Core")
				if DEFAULT_ORGAN_INFO[targetSlot] ~= nil then
					selectedOrganSlot = targetSlot
					local info = getOrganUiInfo(targetSlot)
					selectedGeneSlot = tostring(info.geneSlot or "Degats")
				end

				local sp = tostring(counterSpec.speciesId or "")
				if sp ~= "" then
					if UIHelpers.isPlantUnlocked(state, sp) then
						previewCandidateSpecies = sp
						previewFromInventory = false
					else
						local inv = if typeof(state) == "table" and typeof(state.organInventory) == "table"
							then state.organInventory
							else nil
						local hasStock = inv ~= nil
							and (
								(tonumber(inv[selectedOrganSlot .. ":" .. sp]) or 0) > 0
								or (tonumber(inv[sp]) or 0) > 0
							)
						if hasStock then
							previewCandidateSpecies = sp
							previewFromInventory = true
						else
							previewCandidateSpecies = nil
							previewFromInventory = false
						end
					end
				end
				if type(counterSpec.reasonText) == "string" and counterSpec.reasonText ~= "" then
					ctx.ShowToast("Contre conseillé : " .. counterSpec.reasonText, COLORS.AccentGold, 3.2)
				end
			else
				activeCounterSpec = nil
			end

			MachinePanel.Visible = true
			refreshMachinePanel()
		end,
		PlayLabAnimation = playLabAnimation,
	}
end

return MachineUI

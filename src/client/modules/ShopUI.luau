--!strict
--[[
	============================================================================
	ShopUI.luau — Panneau Boutique « Pet Simulator 99 / TDAH-Friendly » (Temps 3A)
	============================================================================
	Direction artistique validée (Mix A + touches B & C via `PetSimMenuTheme`) :
	  1. Découplage strict des 9-slices sombres GW2 et du HUD flottant v298 :
	     - Cadre principal lumineux crème-chaud vers ciel doux (`ApplyPanelFrame`),
	       contour épais cartoon bleu marine, néon/ombre douce, borné à l'écran.
	     - Ruban titre bombé `"OrangeGold"` (« BOUTIQUE ») avec petites feuilles
	       cartoon B au coin (`attachLeaves = true`) et icône `Hud.Boutique`.
	     - Bouton fermer `X` rouge dodu (`ApplyCloseButton`), strictement encastré
	       à l'intérieur du panneau (`>= 10-12 px` des bords).
	     - Barre sous-en-tête alignée : pilules `BrainCash` (or) et `OrganParts`
	       (cyan) à gauche sans troncature ; onglets `Stock Tournant` & `Permanent`
	       en boutons 3D dodus (`"Gold"` actif / `"InactiveTab"` inactif) à droite.
	  2. Onglet 1 « Stock Tournant » dans une cuve pastel (`ApplyInsetTray`) :
	     - En-tête lisible (touche B) : pilule minuteur `"Réassort MM:SS"` +
	       pilule compteur d'Engrais.
	     - Grille responsive (`3` colonnes PC, `2` colonnes mobile) de cartes
	       lumineuses `ApplyCardStyle` (bordure couleur de rareté, vitrine dorée
	       étoilée pour `Mythique`, losange rareté C, badge élément, portrait sur
	       fond ciel pastel `#E9F4FF` bordé `#8AB8E6`) et bouton prix 3D dodu
	       (`"Green"` achetable / `"Slate"` manque de cash / `"Muted"` épuisé).
	  3. Onglet 2 « Permanent » : Extension de Parcelle, Outils (Arrosoir/Engrais),
	     barre de recherche claire, pilules filtres, tri et grille des 21 plantes.
	  4. Contrats publics, noms d'instances, `Remotes` et cycle de vie `Trove`
	     100 % préservés.
	============================================================================
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local SharedFolder = ReplicatedStorage:WaitForChild("Shared")
local UIThemeAssets: any = (require :: any)(SharedFolder:WaitForChild("UIThemeAssets"))
local Trove: any = (require :: any)(SharedFolder:WaitForChild("Trove"))
local DefaultSkinHelper: any = (require :: any)(script.Parent:WaitForChild("UISkinHelper"))
local PetSimMenuTheme = (require :: any)(script.Parent:WaitForChild("PetSimMenuTheme"))
local AudioManager: any = (require :: any)(script.Parent:WaitForChild("AudioManager"))
local TimerPkg: any = nil
do
	local pkgs = SharedFolder:FindFirstChild("Packages")
	local timerMod = if pkgs then pkgs:FindFirstChild("Timer") else nil
	if timerMod and timerMod:IsA("ModuleScript") then
		local ok, loaded = pcall(require, timerMod)
		if ok then
			TimerPkg = loaded
		end
	end
end

export type ShopUIContext = {
	ScreenGui: ScreenGui,
	GameConfig: any,
	GeneticsSystem: any,
	UIHelpers: any,
	UISkinHelper: any?,
	UIThemeAssets: any?,
	Remotes: { [string]: RemoteEvent? }?,
	GetState: () -> any,
	CloseAllPanels: () -> (),
	ShowToast: (message: string, accentColor: Color3?, duration: number?) -> (),
}

type ButtonVariant = PetSimMenuTheme.ButtonVariant
type ChunkyButtonHandle = PetSimMenuTheme.ChunkyButtonHandle

local ShopUI = {}

-- Couleurs locales pastel pour les vignettes portraits (Mix A)
local PORTRAIT_SKY_BG = Color3.fromRGB(233, 244, 255) -- #E9F4FF
local PORTRAIT_SKY_BORDER = Color3.fromRGB(138, 184, 230) -- #8AB8E6
local FERT_PILL_BG = Color3.fromRGB(224, 249, 224)
local FERT_PILL_BORDER = Color3.fromRGB(72, 186, 86)

-- Ordre canonique des raretés pour le tri du catalogue Permanent (21 plantes)
local RARITY_SORT_RANK: { [string]: number } = {
	Commun = 1,
	Rare = 2,
	Epique = 3,
	["Épique"] = 3,
	Legendaire = 4,
	["Légendaire"] = 4,
	Mythique = 5,
	Brainrot = 6,
}

-- Dérive dynamiquement la rareté d'une plante permanente depuis sa config `GameConfig.PLANTS`
local function resolvePermanentPlantRarity(def: { [string]: any }?, computedRarity: string?): string
	if type(computedRarity) == "string" and computedRarity ~= "" then
		return computedRarity
	end
	if typeof(def) == "table" then
		if type(def.rarity) == "string" and def.rarity ~= "" then
			return def.rarity
		end
		if (tonumber(def.requiresRebirth) or 0) > 0 then
			return "Brainrot"
		end
		local unlockCost = tonumber(def.unlockCost or def.price or def.shopPrice) or 0
		if unlockCost >= 1500 then
			return "Legendaire"
		elseif unlockCost >= 450 then
			return "Epique"
		elseif unlockCost >= 150 then
			return "Rare"
		end
	end
	return "Commun"
end

-- Normalise une chaîne pour une recherche insensible à la casse et aux accents courants
local function normalizeSearchText(raw: string): string
	local s = string.lower(raw)
	s = string.gsub(s, "[éèêë]", "e")
	s = string.gsub(s, "[àâä]", "a")
	s = string.gsub(s, "[îï]", "i")
	s = string.gsub(s, "[ôö]", "o")
	s = string.gsub(s, "[ùûü]", "u")
	s = string.gsub(s, "ç", "c")
	return s
end

-- Nettoie les préfixes emojis envoyés par le serveur pour éviter les doublons avec les PNG
local LEADING_EMOJI_PREFIXES = {
	"✨ ",
	"🎁 ",
	"⚙️ ",
	"👑 ",
	"🌱 ",
	"🧬 ",
	"🌟 ",
	"🚿 ",
	"🌻 ",
	"🥥 ",
	"🌵 ",
	"🍄 ",
	"💣 ",
	"\u{1FAD8} ",
}

local function stripLeadingEmojiPrefix(rawText: string): string
	local text = rawText
	for _ = 1, 2 do
		local changed = false
		for _, prefix in ipairs(LEADING_EMOJI_PREFIXES) do
			if string.sub(text, 1, #prefix) == prefix then
				text = string.sub(text, #prefix + 1)
				changed = true
				break
			end
		end
		if not changed then
			break
		end
	end
	return text
end

-- Crée un losange de rareté (touche C) via `UISkinHelper.CreateRarityDiamond` ou repli natif propre
local function createRarityDiamondSafe(
	skinHelper: any,
	rarity: string,
	opts: {
		name: string?,
		size: UDim2?,
		position: UDim2?,
		anchorPoint: Vector2?,
		zIndex: number?,
		parent: Instance?,
	}
): Frame
	if type(skinHelper.CreateRarityDiamond) == "function" then
		return skinHelper.CreateRarityDiamond(rarity, opts)
	end

	local rarityColor = PetSimMenuTheme.RarityColors[rarity] or PetSimMenuTheme.RarityColors.Commun
	local container = Instance.new("Frame")
	container.Name = opts.name or ("RarityDiamond_" .. rarity)
	container.BackgroundTransparency = 1
	container.BorderSizePixel = 0
	container.Size = opts.size or UDim2.fromOffset(16, 16)
	container.Position = opts.position or UDim2.fromScale(0.5, 0.5)
	container.AnchorPoint = opts.anchorPoint or Vector2.new(0.5, 0.5)
	container.ZIndex = opts.zIndex or 29

	local ratio = Instance.new("UIAspectRatioConstraint")
	ratio.AspectRatio = 1
	ratio.Parent = container

	local diamond = Instance.new("Frame")
	diamond.Name = "Diamond"
	diamond.AnchorPoint = Vector2.new(0.5, 0.5)
	diamond.Position = UDim2.fromScale(0.5, 0.5)
	diamond.Size = UDim2.fromScale(0.7, 0.7)
	diamond.Rotation = 45
	diamond.BackgroundColor3 = rarityColor
	diamond.BorderSizePixel = 0
	diamond.ZIndex = container.ZIndex + 1
	diamond.Parent = container

	local dCorner = Instance.new("UICorner")
	dCorner.CornerRadius = UDim.new(0, 3)
	dCorner.Parent = diamond

	local dStroke = Instance.new("UIStroke")
	dStroke.Color = Color3.fromRGB(255, 255, 255)
	dStroke.Thickness = 1.6
	dStroke.Parent = diamond

	if opts.parent then
		container.Parent = opts.parent
	end
	return container
end

-- Crée un badge rond d'élément via `UISkinHelper.CreateElementCircle` ou repli natif
local function createElementCircleSafe(
	skinHelper: any,
	themeAssets: any,
	elementId: string?,
	opts: {
		name: string?,
		size: UDim2?,
		position: UDim2?,
		anchorPoint: Vector2?,
		zIndex: number?,
		parent: Instance?,
	}
): Frame?
	if type(elementId) ~= "string" or elementId == "" or elementId == "Neutre" then
		return nil
	end
	if type(skinHelper.CreateElementCircle) == "function" then
		return skinHelper.CreateElementCircle(elementId, opts)
	end
	local spec = if type(themeAssets.GetIconSpec) == "function"
		then themeAssets.GetIconSpec("Elements", elementId)
		else nil
	if not spec then
		return nil
	end

	local circle = Instance.new("Frame")
	circle.Name = opts.name or ("ElemCircle_" .. elementId)
	circle.Size = opts.size or UDim2.fromOffset(22, 22)
	circle.Position = opts.position or UDim2.fromScale(0.5, 0.5)
	circle.AnchorPoint = opts.anchorPoint or Vector2.new(0.5, 0.5)
	circle.BackgroundColor3 = Color3.fromRGB(255, 252, 240)
	circle.BackgroundTransparency = 0.04
	circle.BorderSizePixel = 0
	circle.ZIndex = opts.zIndex or 28

	local ratio = Instance.new("UIAspectRatioConstraint")
	ratio.AspectRatio = 1
	ratio.Parent = circle

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 999)
	corner.Parent = circle

	local stroke = Instance.new("UIStroke")
	stroke.Color = spec.fallbackColor or PetSimMenuTheme.Colors.InkBorder
	stroke.Thickness = 1.6
	stroke.Parent = circle

	skinHelper.CreateIcon("Elements", elementId, {
		size = UDim2.fromScale(0.78, 0.78),
		position = UDim2.fromScale(0.5, 0.5),
		anchorPoint = Vector2.new(0.5, 0.5),
		zIndex = circle.ZIndex + 1,
		parent = circle,
	})

	if opts.parent then
		circle.Parent = opts.parent
	end
	return circle
end

-- Vérifie si une catégorie correspond à une bannière de Thème Lot 4 connue
local function isValidThemeCategory(themeAssets: any, categoryId: string?): boolean
	if type(categoryId) ~= "string" or categoryId == "" then
		return false
	end
	if type(themeAssets.GetThemeSpec) == "function" then
		return themeAssets.GetThemeSpec(categoryId) ~= nil
	end
	return false
end

-- Ajuste dynamiquement la grille (3 colonnes sur PC, 2 colonnes sur mobile < 680 px)
local function bindResponsiveGridColumns(
	trove: any,
	screenGui: ScreenGui,
	host: GuiObject,
	grid: UIGridLayout,
	cardHeightDesktop: number,
	cardHeightMobile: number
): ()
	local function updateColumns()
		local screenWidth = screenGui.AbsoluteSize.X
		local hostWidth = host.AbsoluteSize.X
		local isMobile = (screenWidth > 0 and screenWidth < 680)
			or (screenWidth <= 0 and hostWidth > 0 and hostWidth < 510)
		if isMobile then
			grid.CellSize = UDim2.new(0.5, -5, 0, cardHeightMobile)
		else
			grid.CellSize = UDim2.new(0.333, -7, 0, cardHeightDesktop)
		end
	end
	updateColumns()
	trove:Connect(screenGui:GetPropertyChangedSignal("AbsoluteSize"), updateColumns)
	trove:Connect(host:GetPropertyChangedSignal("AbsoluteSize"), updateColumns)
end

-- Met à jour la taille max d'un UITextSizeConstraint existant sur un bouton
local function setMaxTextSizeConstraint(label: GuiObject, minPx: number, maxPx: number): ()
	local constraint = label:FindFirstChild("__PetSimTextConstraint")
	if constraint and constraint:IsA("UITextSizeConstraint") then
		constraint.MinTextSize = minPx
		constraint.MaxTextSize = maxPx
	end
end

function ShopUI.Init(ctx: ShopUIContext)
	local ScreenGui = ctx.ScreenGui
	local GameConfig = ctx.GameConfig
	local GeneticsSystem = ctx.GeneticsSystem
	local UIHelpers = ctx.UIHelpers
	local UISkinHelper: any = ctx.UISkinHelper or DefaultSkinHelper
	local ThemeAssets: any = ctx.UIThemeAssets or UIThemeAssets
	local COLORS = UIHelpers.COLORS
	local Palette = PetSimMenuTheme.GetPalette()
	local Remotes = ctx.Remotes or {}

	local BuyParcelTierRemote = Remotes.BuyParcelTier
	local UnlockPlantRemote = Remotes.UnlockPlant
	local BuyShopOfferRemote = Remotes.BuyShopOffer

	-- Gestionnaire Trove pour garantir zéro fuite de connexions ou de tâches
	local trove = Trove.new()

	-- ============================================================================
	-- PANNEAU PRINCIPAL BOUTIQUE (Crème -> Ciel doux, contour cartoon épais)
	-- ============================================================================

	local ShopPanel = Instance.new("Frame")
	ShopPanel.Name = "ShopPanel"
	ShopPanel.AnchorPoint = Vector2.new(0.5, 0.5)
	ShopPanel.Position = UDim2.fromScale(0.5, 0.52)
	ShopPanel.Size = UDim2.fromScale(0.84, 0.80)
	ShopPanel.BackgroundColor3 = Palette.WindowTop
	ShopPanel.BackgroundTransparency = 0
	ShopPanel.BorderSizePixel = 0
	ShopPanel.ClipsDescendants = false
	ShopPanel.Visible = false
	ShopPanel.ZIndex = 20
	ShopPanel.Parent = ScreenGui

	trove:AttachToInstance(ShopPanel)
	PetSimMenuTheme.ApplyPanelFrame(ShopPanel, { isCompact = false })

	local ShopSizeConstraint = Instance.new("UISizeConstraint")
	ShopSizeConstraint.MaxSize = Vector2.new(900, 600)
	ShopSizeConstraint.MinSize = Vector2.new(320, 300)
	ShopSizeConstraint.Parent = ShopPanel

	-- ============================================================================
	-- RUBAN TITRE BOMBÉ ORANGE-OR (« BOUTIQUE ») + FEUILLES B EN COIN
	-- ============================================================================

	local ShopHeaderRibbon = Instance.new("Frame")
	ShopHeaderRibbon.Name = "ShopHeader"
	ShopHeaderRibbon.AnchorPoint = Vector2.new(0.5, 0.5)
	ShopHeaderRibbon.Position = UDim2.new(0.5, 0, 0, -6)
	ShopHeaderRibbon.Size = UDim2.new(0.40, 0, 0, 48)
	ShopHeaderRibbon.BackgroundTransparency = 0
	ShopHeaderRibbon.BorderSizePixel = 0
	ShopHeaderRibbon.ZIndex = 29
	ShopHeaderRibbon.Parent = ShopPanel

	local RibbonConstraint = Instance.new("UISizeConstraint")
	RibbonConstraint.MinSize = Vector2.new(186, 42)
	RibbonConstraint.MaxSize = Vector2.new(310, 50)
	RibbonConstraint.Parent = ShopHeaderRibbon

	local RibbonContent = Instance.new("Frame")
	RibbonContent.Name = "Content"
	RibbonContent.Size = UDim2.fromScale(1, 1)
	RibbonContent.BackgroundTransparency = 1
	RibbonContent.ZIndex = 32
	RibbonContent.Parent = ShopHeaderRibbon

	local RibbonLayout = Instance.new("UIListLayout")
	RibbonLayout.FillDirection = Enum.FillDirection.Horizontal
	RibbonLayout.SortOrder = Enum.SortOrder.LayoutOrder
	RibbonLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	RibbonLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	RibbonLayout.Padding = UDim.new(0, 8)
	RibbonLayout.Parent = RibbonContent

	local ShopHeaderIcon = UISkinHelper.CreateIcon("Hud", "Boutique", {
		name = "ShopHeaderIcon",
		size = UDim2.fromOffset(26, 26),
		layoutOrder = 1,
		zIndex = 33,
		parent = RibbonContent,
	})

	local ShopTitle = Instance.new("TextLabel")
	ShopTitle.Name = "ShopTitle"
	ShopTitle.LayoutOrder = 2
	ShopTitle.BackgroundTransparency = 1
	ShopTitle.Size = UDim2.fromOffset(146, 34)
	ShopTitle.Font = Enum.Font.GothamBlack
	ShopTitle.TextSize = 22
	ShopTitle.TextXAlignment = Enum.TextXAlignment.Left
	ShopTitle.TextTruncate = Enum.TextTruncate.None
	ShopTitle.TextColor3 = Palette.TextWhite
	ShopTitle.Text = "BOUTIQUE"
	ShopTitle.ZIndex = 33
	ShopTitle.Parent = RibbonContent

	PetSimMenuTheme.ApplyHeaderRibbon(ShopHeaderRibbon, ShopTitle, "OrangeGold", {
		attachLeaves = true,
		isCompact = false,
		minTextSize = 15,
		maxTextSize = 24,
		leafOpts = {
			position = UDim2.fromOffset(4, 0),
			size = UDim2.fromOffset(34, 34),
			rotation = -16,
			zIndex = 34,
		},
	})

	-- ============================================================================
	-- BOUTON FERMER (`38×38` PC / `28×28` MOBILE) STRICTEMENT ENCASTRÉ
	-- ============================================================================

	local ShopCloseBtn = Instance.new("TextButton")
	ShopCloseBtn.Name = "CloseButton"
	ShopCloseBtn.AnchorPoint = Vector2.new(1, 0)
	ShopCloseBtn.Position = UDim2.new(1, -14, 0, 12)
	ShopCloseBtn.Size = UDim2.fromOffset(38, 38)
	ShopCloseBtn.BorderSizePixel = 0
	ShopCloseBtn.Text = "X"
	ShopCloseBtn.ZIndex = 32
	ShopCloseBtn.Parent = ShopPanel
	PetSimMenuTheme.ApplyCloseButton(ShopCloseBtn, false)

	-- ============================================================================
	-- BARRE SOUS-EN-TÊTE ALIGNÉE (Ressources à gauche | Onglets 3D dodus à droite)
	-- ============================================================================

	local SubHeaderBar = Instance.new("Frame")
	SubHeaderBar.Name = "SubHeaderBar"
	SubHeaderBar.Position = UDim2.fromOffset(20, 52)
	SubHeaderBar.Size = UDim2.new(1, -40, 0, 40)
	SubHeaderBar.BackgroundTransparency = 1
	SubHeaderBar.ZIndex = 22
	SubHeaderBar.Parent = ShopPanel

	local HeaderResourcesRow = Instance.new("Frame")
	HeaderResourcesRow.Name = "HeaderResourcesRow"
	HeaderResourcesRow.BackgroundTransparency = 1
	HeaderResourcesRow.AnchorPoint = Vector2.new(0, 0.5)
	HeaderResourcesRow.Position = UDim2.fromScale(0, 0.5)
	HeaderResourcesRow.AutomaticSize = Enum.AutomaticSize.X
	HeaderResourcesRow.Size = UDim2.fromOffset(0, 36)
	HeaderResourcesRow.ZIndex = 23
	HeaderResourcesRow.Parent = SubHeaderBar

	local HeaderResLayout = Instance.new("UIListLayout")
	HeaderResLayout.FillDirection = Enum.FillDirection.Horizontal
	HeaderResLayout.SortOrder = Enum.SortOrder.LayoutOrder
	HeaderResLayout.HorizontalAlignment = Enum.HorizontalAlignment.Left
	HeaderResLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	HeaderResLayout.Padding = UDim.new(0, 8)
	HeaderResLayout.Parent = HeaderResourcesRow

	local CashPill = PetSimMenuTheme.CreateResourcePill({
		name = "CashPlaque",
		parent = HeaderResourcesRow,
		kind = "BrainCash",
		initialText = "80 $",
		layoutOrder = 1,
		zIndex = 23,
		minWidth = 68,
		height = 34,
		iconSize = 20,
		textSize = 13,
	})
	CashPill.valueLabel.TextTruncate = Enum.TextTruncate.None
	local ShopCashValue = CashPill.valueLabel

	local PartsPill = PetSimMenuTheme.CreateResourcePill({
		name = "OrganPartsPlaque",
		parent = HeaderResourcesRow,
		kind = "OrganParts",
		initialText = "0",
		layoutOrder = 2,
		zIndex = 23,
		minWidth = 56,
		height = 34,
		iconSize = 20,
		textSize = 13,
	})
	PartsPill.valueLabel.TextTruncate = Enum.TextTruncate.None
	local ShopPartsValue = PartsPill.valueLabel

	local activeShopTab: "Rotating" | "Permanent" = "Rotating"
	local dirtyTabs: { Rotating: boolean, Permanent: boolean } = {
		Rotating = true,
		Permanent = true,
	}
	local shopLocalRestockDeadline: number? = nil
	local nextTierToBuy: number? = nil
	local cachedParcelPrice: number? = nil
	local cachedWaterPrice: number = 120
	local cachedFertPrice: number = 60
	local cachedOwnsWateringCan: boolean = false

	local ShopTabBar = Instance.new("Frame")
	ShopTabBar.Name = "ShopTabBar"
	ShopTabBar.AnchorPoint = Vector2.new(1, 0.5)
	ShopTabBar.Position = UDim2.fromScale(1, 0.5)
	ShopTabBar.AutomaticSize = Enum.AutomaticSize.X
	ShopTabBar.Size = UDim2.fromOffset(0, 36)
	ShopTabBar.BackgroundTransparency = 1
	ShopTabBar.ZIndex = 23
	ShopTabBar.Parent = SubHeaderBar

	local ShopTabLayout = Instance.new("UIListLayout")
	ShopTabLayout.FillDirection = Enum.FillDirection.Horizontal
	ShopTabLayout.SortOrder = Enum.SortOrder.LayoutOrder
	ShopTabLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	ShopTabLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	ShopTabLayout.Padding = UDim.new(0, 8)
	ShopTabLayout.Parent = ShopTabBar

	local TabShopRotatingHandle: ChunkyButtonHandle = PetSimMenuTheme.CreateChunkyButton({
		name = "TabShopRotatingBtn",
		parent = ShopTabBar,
		size = UDim2.fromOffset(148, 36),
		layoutOrder = 1,
		zIndex = 24,
		variant = "Gold",
		text = "Stock Tournant",
		minTextSize = 10,
		maxTextSize = 13,
		cornerRadius = 11,
		strokeThickness = 2.4,
	})
	TabShopRotatingHandle.label.TextTruncate = Enum.TextTruncate.None

	local TabShopPermanentHandle: ChunkyButtonHandle = PetSimMenuTheme.CreateChunkyButton({
		name = "TabShopPermanentBtn",
		parent = ShopTabBar,
		size = UDim2.fromOffset(132, 36),
		layoutOrder = 2,
		zIndex = 24,
		variant = "InactiveTab",
		text = "Permanent",
		minTextSize = 10,
		maxTextSize = 13,
		cornerRadius = 11,
		strokeThickness = 2.4,
	})
	TabShopPermanentHandle.label.TextTruncate = Enum.TextTruncate.None

	-- ============================================================================
	-- CUVE CONTENU PASTEL (`ApplyInsetTray`, `Y = 98` PC / `Y = 78` mobile)
	-- ============================================================================

	local ContentTub = Instance.new("Frame")
	ContentTub.Name = "ContentTub"
	ContentTub.Position = UDim2.fromOffset(20, 98)
	ContentTub.Size = UDim2.new(1, -40, 1, -114)
	ContentTub.BorderSizePixel = 0
	ContentTub.ZIndex = 21
	ContentTub.Parent = ShopPanel
	PetSimMenuTheme.ApplyInsetTray(ContentTub, { cornerRadius = 14 })

	-- Conteneur interne paddé (aucun UIPadding direct sur `ContentTub`)
	local TubContent = Instance.new("Frame")
	TubContent.Name = "Content"
	TubContent.Size = UDim2.fromScale(1, 1)
	TubContent.BackgroundTransparency = 1
	TubContent.ClipsDescendants = true
	TubContent.ZIndex = 22
	TubContent.Parent = ContentTub
	local tubPadding = UIHelpers.addPadding(TubContent, 10, 12, 10, 12)

	-- ============================================================================
	-- ONGLET 1 : STOCK TOURNANT (EN-TÊTE TOUCHE B + GRILLE PASTEL LUMINEUSE)
	-- ============================================================================

	local RotatingShopContainer = Instance.new("Frame")
	RotatingShopContainer.Name = "RotatingShopContainer"
	RotatingShopContainer.Size = UDim2.fromScale(1, 1)
	RotatingShopContainer.BackgroundTransparency = 1
	RotatingShopContainer.Visible = true
	RotatingShopContainer.ZIndex = 22
	RotatingShopContainer.Parent = TubContent

	local RotatingHeader = Instance.new("Frame")
	RotatingHeader.Name = "RotatingHeader"
	RotatingHeader.Size = UDim2.new(1, 0, 0, 30)
	RotatingHeader.BackgroundTransparency = 1
	RotatingHeader.ZIndex = 23
	RotatingHeader.Parent = RotatingShopContainer

	-- Pilule minuteur de réassort lisible (Touche B) contenant `ShopRestockTimerLabel`
	local TimerPill = PetSimMenuTheme.CreateResourcePill({
		name = "ShopRestockTimerPill",
		parent = RotatingHeader,
		kind = "Timer",
		initialText = "Réassort 03:00",
		zIndex = 24,
		minWidth = 112,
		height = 28,
		iconSize = 16,
		textSize = 12,
		padLeft = 8,
		padRight = 10,
	})
	TimerPill.frame.AnchorPoint = Vector2.new(0, 0.5)
	TimerPill.frame.Position = UDim2.fromScale(0, 0.5)
	local ShopRestockTimerLabel = TimerPill.valueLabel
	ShopRestockTimerLabel.Name = "ShopRestockTimerLabel"
	ShopRestockTimerLabel.TextTruncate = Enum.TextTruncate.None

	-- Pilule compteur Engrais à droite (`ShopFertRow` + `FertHeaderIcon` + `ShopFertilizerLabel`)
	local FertPill = PetSimMenuTheme.CreateResourcePill({
		name = "ShopFertRow",
		parent = RotatingHeader,
		kind = "BrainCash",
		iconCategory = "Tools",
		iconKey = "Engrais",
		initialText = "Engrais : 0",
		zIndex = 24,
		minWidth = 96,
		height = 28,
		iconSize = 16,
		textSize = 12,
		padLeft = 8,
		padRight = 10,
	})
	local ShopFertRow = FertPill.frame
	ShopFertRow.AnchorPoint = Vector2.new(1, 0.5)
	ShopFertRow.Position = UDim2.fromScale(1, 0.5)
	ShopFertRow.BackgroundColor3 = FERT_PILL_BG
	local fertPillStroke = ShopFertRow:FindFirstChild("__PetSimBorderStroke")
	if fertPillStroke and fertPillStroke:IsA("UIStroke") then
		fertPillStroke.Color = FERT_PILL_BORDER
	end
	FertPill.icon.Name = "FertHeaderIcon"
	local ShopFertilizerLabel = FertPill.valueLabel
	ShopFertilizerLabel.Name = "ShopFertilizerLabel"
	ShopFertilizerLabel.TextColor3 = Palette.GreenText
	ShopFertilizerLabel.TextTruncate = Enum.TextTruncate.None

	local RotatingEmptyLabel = Instance.new("TextLabel")
	RotatingEmptyLabel.Name = "RotatingEmptyLabel"
	RotatingEmptyLabel.BackgroundTransparency = 1
	RotatingEmptyLabel.Position = UDim2.fromOffset(0, 36)
	RotatingEmptyLabel.Size = UDim2.new(1, 0, 1, -36)
	RotatingEmptyLabel.Font = Enum.Font.GothamBold
	RotatingEmptyLabel.TextSize = 14
	RotatingEmptyLabel.TextColor3 = Palette.TextBody
	RotatingEmptyLabel.Text = "En attente du prochain stock du serveur..."
	RotatingEmptyLabel.Visible = false
	RotatingEmptyLabel.ZIndex = 24
	RotatingEmptyLabel.Parent = RotatingShopContainer

	local RotatingShopScroll = Instance.new("ScrollingFrame")
	RotatingShopScroll.Name = "RotatingShopScroll"
	RotatingShopScroll.Position = UDim2.fromOffset(0, 36)
	RotatingShopScroll.Size = UDim2.new(1, 0, 1, -36)
	RotatingShopScroll.BackgroundTransparency = 1
	RotatingShopScroll.BorderSizePixel = 0
	RotatingShopScroll.ScrollBarThickness = 5
	RotatingShopScroll.ScrollBarImageColor3 = Palette.InsetBorder
	RotatingShopScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	RotatingShopScroll.CanvasSize = UDim2.fromOffset(0, 0)
	RotatingShopScroll.ZIndex = 23
	RotatingShopScroll.Parent = RotatingShopContainer
	UIHelpers.addPadding(RotatingShopScroll, 3, 8, 6, 3)

	local RotatingShopGrid = Instance.new("UIGridLayout")
	RotatingShopGrid.Name = "RotatingShopGrid"
	RotatingShopGrid.SortOrder = Enum.SortOrder.LayoutOrder
	RotatingShopGrid.CellPadding = UDim2.fromOffset(8, 8)
	RotatingShopGrid.CellSize = UDim2.new(0.333, -7, 0, 202)
	RotatingShopGrid.Parent = RotatingShopScroll
	bindResponsiveGridColumns(trove, ScreenGui, RotatingShopScroll, RotatingShopGrid, 202, 192)

	-- ============================================================================
	-- ONGLET 2 : PERMANENT (EXTENSION PARCELLE + OUTILS + 21 PLANTES)
	-- ============================================================================

	local PermanentShopContainer = Instance.new("Frame")
	PermanentShopContainer.Name = "PermanentShopContainer"
	PermanentShopContainer.Size = UDim2.fromScale(1, 1)
	PermanentShopContainer.BackgroundTransparency = 1
	PermanentShopContainer.Visible = false
	PermanentShopContainer.ZIndex = 22
	PermanentShopContainer.Parent = TubContent

	local PermanentShopScroll = Instance.new("ScrollingFrame")
	PermanentShopScroll.Name = "PermanentShopScroll"
	PermanentShopScroll.Size = UDim2.fromScale(1, 1)
	PermanentShopScroll.BackgroundTransparency = 1
	PermanentShopScroll.BorderSizePixel = 0
	PermanentShopScroll.ScrollBarThickness = 5
	PermanentShopScroll.ScrollBarImageColor3 = Palette.InsetBorder
	PermanentShopScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	PermanentShopScroll.CanvasSize = UDim2.fromOffset(0, 0)
	PermanentShopScroll.ZIndex = 23
	PermanentShopScroll.Parent = PermanentShopContainer
	UIHelpers.addPadding(PermanentShopScroll, 3, 8, 6, 3)

	local PermanentShopLayout = Instance.new("UIListLayout")
	PermanentShopLayout.Name = "PermanentShopLayout"
	PermanentShopLayout.SortOrder = Enum.SortOrder.LayoutOrder
	PermanentShopLayout.Padding = UDim.new(0, 10)
	PermanentShopLayout.Parent = PermanentShopScroll

	-- Section 1 : Extension de Parcelle (carte lumineuse crème)
	local ParcelSection = Instance.new("Frame")
	ParcelSection.Name = "ParcelSection"
	ParcelSection.LayoutOrder = 1
	ParcelSection.Size = UDim2.new(1, -6, 0, 96)
	ParcelSection.BorderSizePixel = 0
	ParcelSection.ZIndex = 23
	ParcelSection.Parent = PermanentShopScroll
	PetSimMenuTheme.ApplyCardStyle(ParcelSection, {
		accentColor = Palette.SkyPillBorder,
		cornerRadius = 12,
		strokeThickness = 2.4,
		enableHover = true,
	})

	local ParcelContent = Instance.new("Frame")
	ParcelContent.Name = "Content"
	ParcelContent.Size = UDim2.fromScale(1, 1)
	ParcelContent.BackgroundTransparency = 1
	ParcelContent.ZIndex = 24
	ParcelContent.Parent = ParcelSection
	UIHelpers.addPadding(ParcelContent, 10, 14, 10, 14)

	local ParcelSectionTitle = Instance.new("TextLabel")
	ParcelSectionTitle.Name = "ParcelSectionTitle"
	ParcelSectionTitle.BackgroundTransparency = 1
	ParcelSectionTitle.Size = UDim2.new(0.60, -8, 0, 22)
	ParcelSectionTitle.Font = Enum.Font.GothamBlack
	ParcelSectionTitle.TextSize = 14
	ParcelSectionTitle.TextXAlignment = Enum.TextXAlignment.Left
	ParcelSectionTitle.TextColor3 = Palette.TextDark
	ParcelSectionTitle.Text = "Extensions de Parcelle"
	ParcelSectionTitle.ZIndex = 25
	ParcelSectionTitle.Parent = ParcelContent

	local ParcelInfoLabel = Instance.new("TextLabel")
	ParcelInfoLabel.Name = "ParcelInfoLabel"
	ParcelInfoLabel.BackgroundTransparency = 1
	ParcelInfoLabel.Position = UDim2.fromOffset(0, 24)
	ParcelInfoLabel.Size = UDim2.new(0.60, -8, 0, 48)
	ParcelInfoLabel.Font = Enum.Font.GothamBold
	ParcelInfoLabel.TextSize = 12
	ParcelInfoLabel.TextWrapped = true
	ParcelInfoLabel.TextXAlignment = Enum.TextXAlignment.Left
	ParcelInfoLabel.TextColor3 = Palette.TextBody
	ParcelInfoLabel.Text = "Palier actuel : 1"
	ParcelInfoLabel.ZIndex = 25
	ParcelInfoLabel.Parent = ParcelContent

	local BuyParcelHandle: ChunkyButtonHandle = PetSimMenuTheme.CreateChunkyButton({
		name = "BuyParcelButton",
		parent = ParcelContent,
		anchorPoint = Vector2.new(1, 0.5),
		position = UDim2.fromScale(1, 0.5),
		size = UDim2.new(0.36, 0, 0, 38),
		zIndex = 26,
		variant = "Green",
		text = "0 $",
		textSize = 13,
		withCoinIcon = true,
		showCoin = true,
		cornerRadius = 11,
		strokeThickness = 2.4,
	})

	-- Section 2 : Outils & Engrais en 2 cartes lumineuses côte à côte
	local ToolsShopSection = Instance.new("Frame")
	ToolsShopSection.Name = "ToolsShopSection"
	ToolsShopSection.LayoutOrder = 2
	ToolsShopSection.Size = UDim2.new(1, -6, 0, 210)
	ToolsShopSection.BackgroundTransparency = 1
	ToolsShopSection.ZIndex = 23
	ToolsShopSection.Parent = PermanentShopScroll

	local ToolsShopTitle = Instance.new("TextLabel")
	ToolsShopTitle.Name = "ToolsShopTitle"
	ToolsShopTitle.BackgroundTransparency = 1
	ToolsShopTitle.Size = UDim2.new(1, 0, 0, 22)
	ToolsShopTitle.Font = Enum.Font.GothamBlack
	ToolsShopTitle.TextSize = 14
	ToolsShopTitle.TextXAlignment = Enum.TextXAlignment.Left
	ToolsShopTitle.TextColor3 = Palette.TextDark
	ToolsShopTitle.Text = "Outils & Engrais"
	ToolsShopTitle.ZIndex = 24
	ToolsShopTitle.Parent = ToolsShopSection

	local ToolsGridHost = Instance.new("Frame")
	ToolsGridHost.Name = "ToolsGridHost"
	ToolsGridHost.Position = UDim2.fromOffset(0, 26)
	ToolsGridHost.Size = UDim2.new(1, 0, 0, 182)
	ToolsGridHost.BackgroundTransparency = 1
	ToolsGridHost.ZIndex = 24
	ToolsGridHost.Parent = ToolsShopSection

	local ToolsGrid = Instance.new("UIGridLayout")
	ToolsGrid.SortOrder = Enum.SortOrder.LayoutOrder
	ToolsGrid.CellPadding = UDim2.fromOffset(8, 8)
	ToolsGrid.CellSize = UDim2.new(0.5, -5, 1, 0)
	ToolsGrid.Parent = ToolsGridHost

	-- Carte Arrosoir Brainrot
	local ToolCardWatering = Instance.new("Frame")
	ToolCardWatering.Name = "ToolCard_WateringCan"
	ToolCardWatering.LayoutOrder = 1
	ToolCardWatering.BorderSizePixel = 0
	ToolCardWatering.ZIndex = 24
	ToolCardWatering.Parent = ToolsGridHost
	PetSimMenuTheme.ApplyCardStyle(ToolCardWatering, {
		rarity = "Rare",
		cornerRadius = 12,
		strokeThickness = 2.4,
		enableHover = true,
	})

	local WateringContent = Instance.new("Frame")
	WateringContent.Name = "Content"
	WateringContent.Size = UDim2.fromScale(1, 1)
	WateringContent.BackgroundTransparency = 1
	WateringContent.ZIndex = 25
	WateringContent.Parent = ToolCardWatering
	UIHelpers.addPadding(WateringContent, 8, 9, 8, 9)

	local WateringTag = Instance.new("TextLabel")
	WateringTag.BackgroundTransparency = 1
	WateringTag.Size = UDim2.new(1, 0, 0, 16)
	WateringTag.Font = Enum.Font.GothamBlack
	WateringTag.TextSize = 10
	WateringTag.TextColor3 = Palette.CyanText
	WateringTag.Text = "OUTIL PERMANENT • -35 % RÉCOLTE"
	WateringTag.TextTruncate = Enum.TextTruncate.AtEnd
	WateringTag.ZIndex = 26
	WateringTag.Parent = WateringContent

	local WateringIconBox = Instance.new("Frame")
	WateringIconBox.AnchorPoint = Vector2.new(0.5, 0)
	WateringIconBox.Position = UDim2.new(0.5, 0, 0, 20)
	WateringIconBox.Size = UDim2.fromOffset(72, 72)
	WateringIconBox.BackgroundColor3 = PORTRAIT_SKY_BG
	WateringIconBox.BorderSizePixel = 0
	WateringIconBox.ZIndex = 26
	WateringIconBox.Parent = WateringContent
	UIHelpers.addCorner(WateringIconBox, 10)
	UIHelpers.addStroke(WateringIconBox, PORTRAIT_SKY_BORDER, 1.6)

	UISkinHelper.CreateIcon("Tools", "Arrosoir", {
		name = "ToolIcon",
		size = UDim2.fromOffset(62, 62),
		position = UDim2.fromScale(0.5, 0.5),
		anchorPoint = Vector2.new(0.5, 0.5),
		zIndex = 27,
		parent = WateringIconBox,
	})

	local WateringTitle = Instance.new("TextLabel")
	WateringTitle.BackgroundTransparency = 1
	WateringTitle.Position = UDim2.fromOffset(0, 96)
	WateringTitle.Size = UDim2.new(1, 0, 0, 22)
	WateringTitle.Font = Enum.Font.GothamBlack
	WateringTitle.TextSize = 13
	WateringTitle.TextTruncate = Enum.TextTruncate.AtEnd
	WateringTitle.TextColor3 = Palette.TextDark
	WateringTitle.Text = "Arrosoir Brainrot"
	WateringTitle.ZIndex = 26
	WateringTitle.Parent = WateringContent

	local BuyWateringCanHandle: ChunkyButtonHandle = PetSimMenuTheme.CreateChunkyButton({
		name = "BuyWateringCanBtn",
		parent = WateringContent,
		anchorPoint = Vector2.new(0.5, 1),
		position = UDim2.fromScale(0.5, 1),
		size = UDim2.new(1, 0, 0, 36),
		zIndex = 27,
		variant = "Green",
		text = "120 $",
		textSize = 13,
		withCoinIcon = true,
		showCoin = true,
		cornerRadius = 10,
		strokeThickness = 2.4,
	})

	-- Carte Engrais Brainrot
	local ToolCardFertilizer = Instance.new("Frame")
	ToolCardFertilizer.Name = "ToolCard_Fertilizer"
	ToolCardFertilizer.LayoutOrder = 2
	ToolCardFertilizer.BorderSizePixel = 0
	ToolCardFertilizer.ZIndex = 24
	ToolCardFertilizer.Parent = ToolsGridHost
	PetSimMenuTheme.ApplyCardStyle(ToolCardFertilizer, {
		accentColor = Palette.GreenAccent,
		cornerRadius = 12,
		strokeThickness = 2.4,
		enableHover = true,
	})

	local FertContent = Instance.new("Frame")
	FertContent.Name = "Content"
	FertContent.Size = UDim2.fromScale(1, 1)
	FertContent.BackgroundTransparency = 1
	FertContent.ZIndex = 25
	FertContent.Parent = ToolCardFertilizer
	UIHelpers.addPadding(FertContent, 8, 9, 8, 9)

	local FertilizerStockLbl = Instance.new("TextLabel")
	FertilizerStockLbl.Name = "FertilizerStockLabel"
	FertilizerStockLbl.BackgroundTransparency = 1
	FertilizerStockLbl.Size = UDim2.new(1, 0, 0, 16)
	FertilizerStockLbl.Font = Enum.Font.GothamBlack
	FertilizerStockLbl.TextSize = 10
	FertilizerStockLbl.TextColor3 = Palette.GreenText
	FertilizerStockLbl.Text = "En stock : 0 • +25 % DORÉE"
	FertilizerStockLbl.TextTruncate = Enum.TextTruncate.AtEnd
	FertilizerStockLbl.ZIndex = 26
	FertilizerStockLbl.Parent = FertContent

	local FertIconBox = Instance.new("Frame")
	FertIconBox.AnchorPoint = Vector2.new(0.5, 0)
	FertIconBox.Position = UDim2.new(0.5, 0, 0, 20)
	FertIconBox.Size = UDim2.fromOffset(72, 72)
	FertIconBox.BackgroundColor3 = PORTRAIT_SKY_BG
	FertIconBox.BorderSizePixel = 0
	FertIconBox.ZIndex = 26
	FertIconBox.Parent = FertContent
	UIHelpers.addCorner(FertIconBox, 10)
	UIHelpers.addStroke(FertIconBox, PORTRAIT_SKY_BORDER, 1.6)

	UISkinHelper.CreateIcon("Tools", "Engrais", {
		name = "ToolIcon",
		size = UDim2.fromOffset(62, 62),
		position = UDim2.fromScale(0.5, 0.5),
		anchorPoint = Vector2.new(0.5, 0.5),
		zIndex = 27,
		parent = FertIconBox,
	})

	local FertTitle = Instance.new("TextLabel")
	FertTitle.BackgroundTransparency = 1
	FertTitle.Position = UDim2.fromOffset(0, 96)
	FertTitle.Size = UDim2.new(1, 0, 0, 22)
	FertTitle.Font = Enum.Font.GothamBlack
	FertTitle.TextSize = 13
	FertTitle.TextTruncate = Enum.TextTruncate.AtEnd
	FertTitle.TextColor3 = Palette.TextDark
	FertTitle.Text = "Engrais Brainrot"
	FertTitle.ZIndex = 26
	FertTitle.Parent = FertContent

	local BuyFertilizerHandle: ChunkyButtonHandle = PetSimMenuTheme.CreateChunkyButton({
		name = "BuyFertilizerBtn",
		parent = FertContent,
		anchorPoint = Vector2.new(0.5, 1),
		position = UDim2.fromScale(0.5, 1),
		size = UDim2.new(1, 0, 0, 36),
		zIndex = 27,
		variant = "Green",
		text = "60 $",
		textSize = 13,
		withCoinIcon = true,
		showCoin = true,
		cornerRadius = 10,
		strokeThickness = 2.4,
	})

	-- Section 3 : Plantes Permanentes (21 espèces) avec Recherche, Filtres & Tri
	type ShopFilterKind = "All" | "Role" | "Element" | "Rarity" | "Theme"
	type ShopFilterDef = {
		id: string,
		label: string,
		kind: ShopFilterKind,
		value: string,
	}
	type ShopSortMode = "Default" | "PriceAsc" | "PriceDesc" | "Rarity" | "Name"

	local SHOP_FILTERS: { ShopFilterDef } = {
		{ id = "All", label = "Tout (21)", kind = "All", value = "All" },
		{ id = "Role_SHOOTER", label = "Tireur", kind = "Role", value = "SHOOTER" },
		{ id = "Role_FARM", label = "Ferme", kind = "Role", value = "FARM" },
		{ id = "Role_TANK", label = "Tank", kind = "Role", value = "TANK" },
		{ id = "Role_SUPPORT", label = "Soutien", kind = "Role", value = "SUPPORT" },
		{ id = "Elem_Feu", label = "🔥 Feu", kind = "Element", value = "Feu" },
		{ id = "Elem_Gel", label = "❄️ Gel", kind = "Element", value = "Gel" },
		{ id = "Elem_Acide", label = "🧪 Acide", kind = "Element", value = "Acide" },
		{ id = "Elem_Brainrot", label = "🟣 Brainrot", kind = "Element", value = "Brainrot" },
		{ id = "Rar_Commun", label = "Commun", kind = "Rarity", value = "Commun" },
		{ id = "Rar_Rare", label = "Rare", kind = "Rarity", value = "Rare" },
		{ id = "Rar_Epique", label = "Épique", kind = "Rarity", value = "Epique" },
		{ id = "Rar_Legendaire", label = "Légendaire", kind = "Rarity", value = "Legendaire" },
		{ id = "Rar_Brainrot", label = "Brainrot", kind = "Rarity", value = "Brainrot" },
		{ id = "Cat_BrainrotCore", label = "Brainrot Core", kind = "Theme", value = "BrainrotCore" },
		{ id = "Cat_FrutigerAero", label = "Frutiger Aero", kind = "Theme", value = "FrutigerAero" },
		{ id = "Cat_Cyberpunk", label = "Cyberpunk", kind = "Theme", value = "Cyberpunk" },
		{ id = "Cat_Cristal", label = "Cristal", kind = "Theme", value = "Cristal" },
	}

	local SORT_CYCLE: { { mode: ShopSortMode, label: string } } = {
		{ mode = "Default", label = "Tri : Défaut" },
		{ mode = "PriceAsc", label = "Tri : Prix ↑" },
		{ mode = "PriceDesc", label = "Tri : Prix ↓" },
		{ mode = "Rarity", label = "Tri : Rareté" },
		{ mode = "Name", label = "Tri : Nom A–Z" },
	}

	local activeFilterId = "All"
	local activeSortIndex = 1
	local searchQuery = ""
	local filterPillButtons: { [string]: { button: TextButton, def: ShopFilterDef } } = {}

	local SeedsShopSection = Instance.new("Frame")
	SeedsShopSection.Name = "SeedsShopSection"
	SeedsShopSection.LayoutOrder = 3
	SeedsShopSection.Size = UDim2.new(1, -6, 0, 0)
	SeedsShopSection.AutomaticSize = Enum.AutomaticSize.Y
	SeedsShopSection.BackgroundTransparency = 1
	SeedsShopSection.ZIndex = 23
	SeedsShopSection.Parent = PermanentShopScroll

	local SeedsHeaderRow = Instance.new("Frame")
	SeedsHeaderRow.Name = "SeedsHeaderRow"
	SeedsHeaderRow.Size = UDim2.new(1, 0, 0, 30)
	SeedsHeaderRow.BackgroundTransparency = 1
	SeedsHeaderRow.ZIndex = 24
	SeedsHeaderRow.Parent = SeedsShopSection

	local SeedsShopTitle = Instance.new("TextLabel")
	SeedsShopTitle.Name = "SeedsShopTitle"
	SeedsShopTitle.BackgroundTransparency = 1
	SeedsShopTitle.Size = UDim2.new(1, -142, 1, 0)
	SeedsShopTitle.Font = Enum.Font.GothamBlack
	SeedsShopTitle.TextSize = 14
	SeedsShopTitle.TextXAlignment = Enum.TextXAlignment.Left
	SeedsShopTitle.TextTruncate = Enum.TextTruncate.AtEnd
	SeedsShopTitle.TextColor3 = Palette.TextDark
	SeedsShopTitle.Text = "Plantes Permanentes (21)"
	SeedsShopTitle.ZIndex = 24
	SeedsShopTitle.Parent = SeedsHeaderRow

	local SortToggleHandle: ChunkyButtonHandle = PetSimMenuTheme.CreateChunkyButton({
		name = "ShopSortToggleBtn",
		parent = SeedsHeaderRow,
		anchorPoint = Vector2.new(1, 0.5),
		position = UDim2.fromScale(1, 0.5),
		size = UDim2.fromOffset(134, 30),
		zIndex = 25,
		variant = "InactiveTab",
		text = SORT_CYCLE[1].label,
		minTextSize = 10,
		maxTextSize = 12,
		cornerRadius = 9,
		strokeThickness = 2.0,
	})

	-- Barre de recherche crème lumineuse avec texte foncé
	local SearchBarFrame = Instance.new("Frame")
	SearchBarFrame.Name = "ShopSearchBar"
	SearchBarFrame.Position = UDim2.fromOffset(0, 35)
	SearchBarFrame.Size = UDim2.new(1, 0, 0, 32)
	SearchBarFrame.BackgroundColor3 = Palette.CardTop
	SearchBarFrame.BorderSizePixel = 0
	SearchBarFrame.ZIndex = 24
	SearchBarFrame.Parent = SeedsShopSection
	UIHelpers.addCorner(SearchBarFrame, 10)
	UIHelpers.addStroke(SearchBarFrame, PORTRAIT_SKY_BORDER, 1.8)

	local SearchBox = Instance.new("TextBox")
	SearchBox.Name = "SearchInput"
	SearchBox.BackgroundTransparency = 1
	SearchBox.Position = UDim2.fromOffset(10, 0)
	SearchBox.Size = UDim2.new(1, -44, 1, 0)
	SearchBox.ClearTextOnFocus = false
	SearchBox.Font = Enum.Font.GothamBold
	SearchBox.TextSize = 12
	SearchBox.TextXAlignment = Enum.TextXAlignment.Left
	SearchBox.TextColor3 = Palette.TextDark
	SearchBox.PlaceholderColor3 = Palette.TextMuted
	SearchBox.PlaceholderText = "🔍 Rechercher une plante, élément ou rôle..."
	SearchBox.Text = ""
	SearchBox.ZIndex = 25
	SearchBox.Parent = SearchBarFrame

	local ClearSearchBtn = Instance.new("TextButton")
	ClearSearchBtn.Name = "ClearSearchBtn"
	ClearSearchBtn.AnchorPoint = Vector2.new(1, 0.5)
	ClearSearchBtn.Position = UDim2.new(1, -6, 0.5, 0)
	ClearSearchBtn.Size = UDim2.fromOffset(22, 22)
	ClearSearchBtn.BackgroundColor3 = Palette.InsetBg
	ClearSearchBtn.BorderSizePixel = 0
	ClearSearchBtn.Font = Enum.Font.GothamBlack
	ClearSearchBtn.TextSize = 13
	ClearSearchBtn.TextColor3 = Palette.TextDark
	ClearSearchBtn.Text = "×"
	ClearSearchBtn.Visible = false
	ClearSearchBtn.ZIndex = 26
	ClearSearchBtn.Parent = SearchBarFrame
	UIHelpers.addCorner(ClearSearchBtn, 7)
	UIHelpers.addStroke(ClearSearchBtn, Palette.InsetBorder, 1.2)

	-- Ruban scrollable horizontal de pilules de filtres
	local FilterScroll = Instance.new("ScrollingFrame")
	FilterScroll.Name = "ShopFilterScroll"
	FilterScroll.Position = UDim2.fromOffset(0, 72)
	FilterScroll.Size = UDim2.new(1, 0, 0, 32)
	FilterScroll.BackgroundTransparency = 1
	FilterScroll.BorderSizePixel = 0
	FilterScroll.ScrollingDirection = Enum.ScrollingDirection.X
	FilterScroll.AutomaticCanvasSize = Enum.AutomaticSize.X
	FilterScroll.CanvasSize = UDim2.fromOffset(0, 0)
	FilterScroll.ScrollBarThickness = 2
	FilterScroll.ScrollBarImageColor3 = Palette.InsetBorder
	FilterScroll.ZIndex = 24
	FilterScroll.Parent = SeedsShopSection

	local FilterLayout = Instance.new("UIListLayout")
	FilterLayout.FillDirection = Enum.FillDirection.Horizontal
	FilterLayout.SortOrder = Enum.SortOrder.LayoutOrder
	FilterLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	FilterLayout.Padding = UDim.new(0, 6)
	FilterLayout.Parent = FilterScroll

	local function refreshFilterPillStyles()
		for id, entry in pairs(filterPillButtons) do
			local isActive = (activeFilterId == id)
			PetSimMenuTheme.ApplyChunkyButton(entry.button, if isActive then "Gold" else "InactiveTab", {
				cornerRadius = 9,
				strokeThickness = 1.8,
				enableBounce = true,
			})
		end
	end

	local SeedsEmptyLabel = Instance.new("TextLabel")
	SeedsEmptyLabel.Name = "SeedsEmptyLabel"
	SeedsEmptyLabel.BackgroundTransparency = 1
	SeedsEmptyLabel.Position = UDim2.fromOffset(0, 110)
	SeedsEmptyLabel.Size = UDim2.new(1, 0, 0, 44)
	SeedsEmptyLabel.Font = Enum.Font.GothamBold
	SeedsEmptyLabel.TextSize = 13
	SeedsEmptyLabel.TextColor3 = Palette.TextBody
	SeedsEmptyLabel.Text = "Aucune plante ne correspond à ta recherche."
	SeedsEmptyLabel.Visible = false
	SeedsEmptyLabel.ZIndex = 24
	SeedsEmptyLabel.Parent = SeedsShopSection

	local SeedsShopScroll = Instance.new("Frame")
	SeedsShopScroll.Name = "SeedsShopScroll"
	SeedsShopScroll.Position = UDim2.fromOffset(0, 108)
	SeedsShopScroll.Size = UDim2.fromScale(1, 0)
	SeedsShopScroll.AutomaticSize = Enum.AutomaticSize.Y
	SeedsShopScroll.BackgroundTransparency = 1
	SeedsShopScroll.ZIndex = 24
	SeedsShopScroll.Parent = SeedsShopSection

	local SeedsShopGrid = Instance.new("UIGridLayout")
	SeedsShopGrid.Name = "SeedsShopGrid"
	SeedsShopGrid.SortOrder = Enum.SortOrder.LayoutOrder
	SeedsShopGrid.CellPadding = UDim2.fromOffset(8, 8)
	SeedsShopGrid.CellSize = UDim2.new(0.333, -7, 0, 206)
	SeedsShopGrid.Parent = SeedsShopScroll
	bindResponsiveGridColumns(trove, ScreenGui, SeedsShopScroll, SeedsShopGrid, 206, 194)

	-- ============================================================================
	-- MISE EN PAGE RESPONSIVE (`800×360` MOBILE & `1920×1080` PC)
	-- ============================================================================

	local lastCompactState: boolean? = nil
	local function updateShopResponsiveLayout()
		local cam = Workspace.CurrentCamera
		local vpY = if cam and cam.ViewportSize.Y > 0 then cam.ViewportSize.Y else ScreenGui.AbsoluteSize.Y
		local guiH = ScreenGui.AbsoluteSize.Y
		local isUltraCompact = (vpY > 0 and vpY < 390) or (guiH > 0 and guiH <= 290)
		local isCompactViewport = (vpY > 0 and vpY < 450) or (guiH > 0 and guiH <= 320)
		local isLargeDesktop = vpY >= 1300
		local closeSz = if isUltraCompact then 36 elseif isCompactViewport then 44 else 40

		if isCompactViewport then
			ShopPanel.Position = UDim2.fromScale(0.5, 0.5)
			ShopPanel.Size = UDim2.fromScale(0.95, 0.96)
			ShopSizeConstraint.MinSize = Vector2.new(300, 268)
			ShopSizeConstraint.MaxSize = Vector2.new(900, 600)

			ShopHeaderRibbon.AnchorPoint = Vector2.new(0.5, 0)
			ShopHeaderRibbon.Position = UDim2.new(0.5, 0, 0, 4)
			ShopHeaderRibbon.Size = UDim2.new(0.38, 0, 0, if isUltraCompact then 32 else 36)
			RibbonConstraint.MinSize = Vector2.new(142, if isUltraCompact then 30 else 34)
			ShopHeaderIcon.Size = UDim2.fromOffset(20, 20)
			ShopTitle.Size = UDim2.fromOffset(102, 24)
			RibbonLayout.Padding = UDim.new(0, 6)

			ShopCloseBtn.Size = UDim2.fromOffset(closeSz, closeSz)
			ShopCloseBtn.Position = UDim2.new(1, -10, 0, 4)

			local subY = if isUltraCompact then 44 else 52
			local subH = if isUltraCompact then 32 else 36
			SubHeaderBar.Position = UDim2.fromOffset(12, subY)
			SubHeaderBar.Size = UDim2.new(1, -24, 0, subH)
			HeaderResourcesRow.Size = UDim2.fromOffset(0, subH)
			ShopTabBar.Size = UDim2.fromOffset(0, subH)

			CashPill.frame.Size = UDim2.fromOffset(0, subH)
			PartsPill.frame.Size = UDim2.fromOffset(0, subH)
			CashPill.valueLabel.TextSize = 12
			PartsPill.valueLabel.TextSize = 12

			local tubY = subY + subH + 4
			ContentTub.Position = UDim2.fromOffset(12, tubY)
			ContentTub.Size = UDim2.new(1, -24, 1, -(tubY + 10))
			tubPadding.PaddingTop = UDim.new(0, 8)
			tubPadding.PaddingBottom = UDim.new(0, 8)
			tubPadding.PaddingLeft = UDim.new(0, 10)
			tubPadding.PaddingRight = UDim.new(0, 10)

			RotatingHeader.Size = UDim2.new(1, 0, 0, 26)
			TimerPill.frame.Size = UDim2.fromOffset(0, 24)
			ShopFertRow.Size = UDim2.fromOffset(0, 24)
			ShopRestockTimerLabel.TextSize = 12
			ShopFertilizerLabel.TextSize = 12
			RotatingEmptyLabel.Position = UDim2.fromOffset(0, 30)
			RotatingEmptyLabel.Size = UDim2.new(1, 0, 1, -30)
			RotatingShopScroll.Position = UDim2.fromOffset(0, 30)
			RotatingShopScroll.Size = UDim2.new(1, 0, 1, -30)
		else
			ShopPanel.Position = UDim2.fromScale(0.5, 0.52)
			ShopPanel.Size = UDim2.fromScale(0.84, 0.80)
			ShopSizeConstraint.MinSize = Vector2.new(320, 300)
			ShopSizeConstraint.MaxSize = if isLargeDesktop then Vector2.new(1100, 740) else Vector2.new(900, 600)

			ShopHeaderRibbon.AnchorPoint = Vector2.new(0.5, 0.5)
			ShopHeaderRibbon.Position = UDim2.new(0.5, 0, 0, -6)
			ShopHeaderRibbon.Size = UDim2.new(0.40, 0, 0, 48)
			RibbonConstraint.MinSize = Vector2.new(186, 42)
			ShopHeaderIcon.Size = UDim2.fromOffset(26, 26)
			ShopTitle.Size = UDim2.fromOffset(146, 34)
			RibbonLayout.Padding = UDim.new(0, 8)

			ShopCloseBtn.Size = UDim2.fromOffset(closeSz, closeSz)
			ShopCloseBtn.Position = UDim2.new(1, -14, 0, 12)

			SubHeaderBar.Position = UDim2.fromOffset(20, 56)
			SubHeaderBar.Size = UDim2.new(1, -40, 0, 40)
			HeaderResourcesRow.Size = UDim2.fromOffset(0, 36)
			ShopTabBar.Size = UDim2.fromOffset(0, 36)

			CashPill.frame.Size = UDim2.fromOffset(0, 34)
			PartsPill.frame.Size = UDim2.fromOffset(0, 34)
			CashPill.valueLabel.TextSize = 14
			PartsPill.valueLabel.TextSize = 14

			ContentTub.Position = UDim2.fromOffset(20, 102)
			ContentTub.Size = UDim2.new(1, -40, 1, -118)
			tubPadding.PaddingTop = UDim.new(0, 10)
			tubPadding.PaddingBottom = UDim.new(0, 10)
			tubPadding.PaddingLeft = UDim.new(0, 12)
			tubPadding.PaddingRight = UDim.new(0, 12)

			RotatingHeader.Size = UDim2.new(1, 0, 0, 30)
			TimerPill.frame.Size = UDim2.fromOffset(0, 28)
			ShopFertRow.Size = UDim2.fromOffset(0, 28)
			ShopRestockTimerLabel.TextSize = 12
			ShopFertilizerLabel.TextSize = 12
			RotatingEmptyLabel.Position = UDim2.fromOffset(0, 36)
			RotatingEmptyLabel.Size = UDim2.new(1, 0, 1, -36)
			RotatingShopScroll.Position = UDim2.fromOffset(0, 36)
			RotatingShopScroll.Size = UDim2.new(1, 0, 1, -36)
		end

		if lastCompactState ~= isCompactViewport then
			lastCompactState = isCompactViewport
			PetSimMenuTheme.ApplyPanelFrame(ShopPanel, { isCompact = isCompactViewport })
			PetSimMenuTheme.ApplyHeaderRibbon(ShopHeaderRibbon, ShopTitle, "OrangeGold", {
				attachLeaves = true,
				isCompact = isCompactViewport,
				minTextSize = if isCompactViewport then 13 else 15,
				maxTextSize = if isCompactViewport then 18 else 24,
				leafOpts = {
					position = if isCompactViewport then UDim2.fromOffset(4, 2) else UDim2.fromOffset(4, 0),
					size = if isCompactViewport then UDim2.fromOffset(26, 26) else UDim2.fromOffset(34, 34),
					rotation = -16,
					zIndex = 34,
				},
			})
			PetSimMenuTheme.ApplyCloseButton(ShopCloseBtn, isCompactViewport)
		end

		local barWidth = SubHeaderBar.AbsoluteSize.X
		local tabHeight = if isUltraCompact then 32 elseif isCompactViewport then 36 else 38
		if barWidth > 0 and barWidth < 460 then
			TabShopRotatingHandle.button.Size = UDim2.fromOffset(106, tabHeight)
			TabShopPermanentHandle.button.Size = UDim2.fromOffset(90, tabHeight)
			setMaxTextSizeConstraint(TabShopRotatingHandle.label, 11, 12)
			setMaxTextSizeConstraint(TabShopPermanentHandle.label, 11, 12)
			ShopTabLayout.Padding = UDim.new(0, 5)
			HeaderResLayout.Padding = UDim.new(0, 5)
		elseif barWidth > 0 and barWidth < 600 then
			TabShopRotatingHandle.button.Size = UDim2.fromOffset(128, tabHeight)
			TabShopPermanentHandle.button.Size = UDim2.fromOffset(112, tabHeight)
			setMaxTextSizeConstraint(TabShopRotatingHandle.label, 11, 13)
			setMaxTextSizeConstraint(TabShopPermanentHandle.label, 11, 13)
			ShopTabLayout.Padding = UDim.new(0, 6)
			HeaderResLayout.Padding = UDim.new(0, 6)
		else
			TabShopRotatingHandle.button.Size = UDim2.fromOffset(148, tabHeight)
			TabShopPermanentHandle.button.Size = UDim2.fromOffset(132, tabHeight)
			setMaxTextSizeConstraint(TabShopRotatingHandle.label, 10, 13)
			setMaxTextSizeConstraint(TabShopPermanentHandle.label, 10, 13)
			ShopTabLayout.Padding = UDim.new(0, 8)
			HeaderResLayout.Padding = UDim.new(0, 8)
		end
	end
	updateShopResponsiveLayout()
	trove:Connect(SubHeaderBar:GetPropertyChangedSignal("AbsoluteSize"), updateShopResponsiveLayout)
	trove:Connect(ScreenGui:GetPropertyChangedSignal("AbsoluteSize"), updateShopResponsiveLayout)
	local camInit = Workspace.CurrentCamera
	if camInit then
		trove:Connect(camInit:GetPropertyChangedSignal("ViewportSize"), updateShopResponsiveLayout)
	end

	-- ============================================================================
	-- LOGIQUE & RAFRAÎCHISSEMENT
	-- ============================================================================

	local function updateHeaderResources(cashVal: number, partsVal: number)
		ShopCashValue.Text = UIHelpers.formatCash(cashVal)
		ShopPartsValue.Text = tostring(partsVal)
	end

	-- Met à jour l'onglet actif en `"Gold"` et l'inactif en `"InactiveTab"`
	local function updateShopTabUI()
		local isRotating = (activeShopTab == "Rotating")
		RotatingShopContainer.Visible = isRotating
		PermanentShopContainer.Visible = not isRotating

		TabShopRotatingHandle.setStyle(if isRotating then "Gold" else "InactiveTab", "Stock Tournant", false)
		TabShopPermanentHandle.setStyle(if not isRotating then "Gold" else "InactiveTab", "Permanent", false)
	end

	local function updateRestockTimerText()
		local currentState = ctx.GetState()
		local remaining = 0
		if shopLocalRestockDeadline then
			remaining = math.max(0, math.ceil(shopLocalRestockDeadline - os.clock()))
		elseif typeof(currentState) == "table" and typeof(currentState.shopRestockRemaining) == "number" then
			remaining = math.max(0, math.floor(currentState.shopRestockRemaining))
		end
		local mins = math.floor(remaining / 60)
		local secs = remaining % 60
		ShopRestockTimerLabel.Text = string.format("Réassort %02d:%02d", mins, secs)
	end

	local function setRestockRemaining(seconds: number)
		shopLocalRestockDeadline = os.clock() + math.max(0, seconds)
		updateRestockTimerText()
	end

	-- Résout la catégorie + clé d'icône PNG exacte pour une offre tournante
	local function resolveOfferIconSpec(offer: { [string]: any }): (string, string)
		local offerKind = tostring(offer.kind or "")
		if offerKind == "PreMutatedSeed" and type(offer.plantId) == "string" and offer.plantId ~= "" then
			return "Portraits", offer.plantId
		elseif offerKind == "OrganParts" then
			return "Hud", "OrganParts"
		elseif offerKind == "Fertilizer" then
			return "Tools", "Engrais"
		elseif offerKind == "WateringCan" then
			return "Tools", "Arrosoir"
		end
		return "Hud", "BrainCash"
	end

	type OfferCardHandle = {
		key: string,
		offerId: string,
		structSig: string,
		card: Frame,
		stockLbl: TextLabel,
		titleLbl: TextLabel,
		buyHandle: ChunkyButtonHandle,
		isMythic: boolean,
		price: number,
		remainingStock: number,
		isSoldOutPreview: boolean,
	}

	type SeedCardHandle = {
		plantId: string,
		card: Frame,
		rebirthPill: TextLabel,
		themeOrTag: GuiObject,
		poseLbl: TextLabel,
		portraitStroke: UIStroke,
		titleLbl: TextLabel,
		actionHandle: ChunkyButtonHandle,
		displayName: string,
		unlocked: boolean,
		missingRebirth: boolean,
		reqRebirth: number,
		unlockCost: number,
		effectiveRarity: string,
		lastGoldRebirthCard: boolean?,
	}

	local offerCardHandles: { [string]: OfferCardHandle } = {}
	local seedCardHandles: { [string]: SeedCardHandle } = {}
	local searchDebounceThread: thread? = nil

	-- Crée une carte persistante d'offre tournante (réutilisée tant que sa structure ne change pas)
	local function createOfferCardHandle(offerKey: string, offer: { [string]: any }, structSig: string): OfferCardHandle
		local offerId = tostring(offer.id or "")
		local offerKind = tostring(offer.kind or "")
		local rarityStr = tostring(offer.rarity or "Commun")
		local isMythic = (rarityStr == "Mythique") or (offer.isMythicShowcase == true and rarityStr == "Mythique")
		local raritySpec = PetSimMenuTheme.GetRaritySpec(rarityStr)
		local catId = tostring(offer.category or "")
		local quantity = math.max(1, math.floor(tonumber(offer.quantity) or 1))

		-- Carte lumineuse Pet Sim 99 bordée par rareté (vitrine dorée étoilée si Mythique)
		local card = Instance.new("Frame")
		card.Name = "OfferCard_" .. offerId
		card.BorderSizePixel = 0
		card.ZIndex = 24
		card.Parent = RotatingShopScroll
		PetSimMenuTheme.ApplyCardStyle(card, {
			rarity = rarityStr,
			isMythic = isMythic,
			showSparkles = isMythic,
			cornerRadius = 12,
			enableHover = true,
		})

		-- Conteneur interne paddé (protège les étoiles/dégradés de la carte)
		local cardContent = Instance.new("Frame")
		cardContent.Name = "Content"
		cardContent.Size = UDim2.fromScale(1, 1)
		cardContent.BackgroundTransparency = 1
		cardContent.ZIndex = 25
		cardContent.Parent = card
		UIHelpers.addPadding(cardContent, 8, 9, 8, 9)

		-- HAUT : mini-bannière Thème Lot 4 (ou pilule rareté colorée) + stock court (`2/2`)
		local topRow = Instance.new("Frame")
		topRow.Name = "TopRow"
		topRow.Size = UDim2.new(1, 0, 0, 20)
		topRow.BackgroundTransparency = 1
		topRow.ZIndex = 26
		topRow.Parent = cardContent

		if isValidThemeCategory(ThemeAssets, catId) then
			local themeBanner = Instance.new("Frame")
			themeBanner.Name = "ThemeBanner"
			themeBanner.Size = UDim2.fromOffset(88, 20)
			themeBanner.BackgroundTransparency = 1
			themeBanner.BorderSizePixel = 0
			themeBanner.ZIndex = 27
			themeBanner.Parent = topRow
			UISkinHelper.ApplyThemeBanner(themeBanner, catId, {
				useNineSlice = false,
				textSize = 9,
			})
		else
			local badgePill = Instance.new("TextLabel")
			badgePill.Name = "RarityPill"
			badgePill.AutomaticSize = Enum.AutomaticSize.X
			badgePill.Size = UDim2.fromOffset(0, 18)
			badgePill.BackgroundColor3 = if offerKind == "OrganParts" then Palette.CyanPillBg else raritySpec.badgeBg
			badgePill.Font = Enum.Font.GothamBlack
			badgePill.TextSize = 9
			badgePill.TextColor3 = if offerKind == "OrganParts" then Palette.CyanText else raritySpec.badgeText
			badgePill.Text = if isMythic
				then "MYTHIQUE"
				elseif offerKind == "OrganParts" then string.format("ORGANES x%d", quantity)
				else string.upper(rarityStr)
			badgePill.ZIndex = 27
			badgePill.Parent = topRow
			UIHelpers.addCorner(badgePill, 6)
			UIHelpers.addStroke(
				badgePill,
				if offerKind == "OrganParts" then Palette.CyanPillBorder else raritySpec.border,
				1.2
			)
			UIHelpers.addPadding(badgePill, 0, 6, 0, 6)
		end

		local stockLbl = Instance.new("TextLabel")
		stockLbl.Name = "Stock"
		stockLbl.BackgroundTransparency = 1
		stockLbl.AnchorPoint = Vector2.new(1, 0.5)
		stockLbl.Position = UDim2.fromScale(1, 0.5)
		stockLbl.AutomaticSize = Enum.AutomaticSize.X
		stockLbl.Size = UDim2.fromScale(0, 1)
		stockLbl.Font = Enum.Font.GothamBlack
		stockLbl.TextSize = 11
		stockLbl.TextTruncate = Enum.TextTruncate.None
		stockLbl.TextXAlignment = Enum.TextXAlignment.Right
		stockLbl.ZIndex = 27
		stockLbl.Parent = topRow

		-- CENTRE : vignette ciel pastel (`#E9F4FF`, bord `#8AB8E6`) + portrait 3D + losange rareté & élément
		local iconFrame = Instance.new("Frame")
		iconFrame.Name = "IconBox"
		iconFrame.AnchorPoint = Vector2.new(0.5, 0)
		iconFrame.Position = UDim2.new(0.5, 0, 0, 23)
		iconFrame.Size = UDim2.fromOffset(76, 76)
		iconFrame.BackgroundColor3 = PORTRAIT_SKY_BG
		iconFrame.BorderSizePixel = 0
		iconFrame.ZIndex = 26
		iconFrame.Parent = cardContent
		UIHelpers.addCorner(iconFrame, 10)
		UIHelpers.addStroke(iconFrame, PORTRAIT_SKY_BORDER, 1.6)

		local iconCat, iconKey = resolveOfferIconSpec(offer)
		UISkinHelper.CreateIcon(iconCat, iconKey, {
			name = "OfferIcon",
			size = UDim2.fromOffset(66, 66),
			position = UDim2.fromScale(0.5, 0.5),
			anchorPoint = Vector2.new(0.5, 0.5),
			zIndex = 27,
			parent = iconFrame,
		})

		if rarityStr ~= "" then
			createRarityDiamondSafe(UISkinHelper, rarityStr, {
				name = "RarityDiamond",
				size = UDim2.fromOffset(16, 16),
				position = UDim2.new(0, 7, 1, -7),
				anchorPoint = Vector2.new(0.5, 0.5),
				zIndex = 29,
				parent = iconFrame,
			})
		end

		local offerElem: string? = if typeof(offer.dna) == "table" and type(offer.dna.Element) == "string"
			then offer.dna.Element
			else nil
		if offerElem and offerElem ~= "Neutre" then
			createElementCircleSafe(UISkinHelper, ThemeAssets, offerElem, {
				name = "ElementBadge",
				size = UDim2.fromOffset(20, 20),
				position = UDim2.new(1, -7, 0, 7),
				anchorPoint = Vector2.new(0.5, 0.5),
				zIndex = 29,
				parent = iconFrame,
			})
		end

		-- TITRE COURT (2 lignes max bien centré, haute lisibilité sur carte crème/or)
		local titleLbl = Instance.new("TextLabel")
		titleLbl.Name = "Title"
		titleLbl.BackgroundTransparency = 1
		titleLbl.Position = UDim2.fromOffset(0, 102)
		titleLbl.Size = UDim2.new(1, 0, 0, 34)
		titleLbl.Font = Enum.Font.GothamBlack
		titleLbl.TextSize = 12
		titleLbl.TextScaled = true
		titleLbl.TextWrapped = true
		titleLbl.TextXAlignment = Enum.TextXAlignment.Center
		titleLbl.TextYAlignment = Enum.TextYAlignment.Center
		titleLbl.TextTruncate = Enum.TextTruncate.AtEnd
		titleLbl.TextColor3 = Palette.TextDark
		titleLbl.ZIndex = 27
		titleLbl.Parent = cardContent
		PetSimMenuTheme.AddTextConstraint(titleLbl, 10, 13)

		-- BAS : bouton prix 3D dodu (`"Green"` achetable, `"Slate"` manque de cash, `"Muted"` épuisé)
		local buyOfferHandle: ChunkyButtonHandle = PetSimMenuTheme.CreateChunkyButton({
			name = "BuyOfferBtn",
			parent = cardContent,
			anchorPoint = Vector2.new(0.5, 1),
			position = UDim2.fromScale(0.5, 1),
			size = UDim2.new(1, 0, 0, 34),
			zIndex = 27,
			variant = "Green",
			text = "0 $",
			textSize = 13,
			withCoinIcon = true,
			showCoin = true,
			cornerRadius = 10,
			strokeThickness = 2.4,
		})

		local handle: OfferCardHandle = {
			key = offerKey,
			offerId = offerId,
			structSig = structSig,
			card = card,
			stockLbl = stockLbl,
			titleLbl = titleLbl,
			buyHandle = buyOfferHandle,
			isMythic = isMythic,
			price = 0,
			remainingStock = 0,
			isSoldOutPreview = false,
		}

		-- Connexion unique par carte : lit dynamiquement l'état de `handle` au clic
		trove:Connect(buyOfferHandle.button.MouseButton1Click, function()
			if handle.isSoldOutPreview or handle.remainingStock <= 0 then
				return
			end
			local latestState = ctx.GetState() or {}
			local latestCash = tonumber(latestState.cash) or 0
			if latestCash < handle.price then
				AudioManager.PlayUI("Error")
				ctx.ShowToast("Pas assez de BrainCash !", COLORS.AccentRed, 1.8)
				return
			end
			AudioManager.PlayUI("Click")
			if BuyShopOfferRemote then
				BuyShopOfferRemote:FireServer(handle.offerId)
			end
		end)

		offerCardHandles[offerKey] = handle
		return handle
	end

	-- Crée une carte persistante d'espèce permanente (max 21 cartes créées une seule fois)
	local function createSeedCardHandle(
		plantId: string,
		shortTag: string,
		effectiveCategory: string?,
		effectiveRarity: string,
		defaultElement: string
	): SeedCardHandle
		local isMythic = (effectiveRarity == "Mythique")
		local card = Instance.new("Frame")
		card.Name = "SeedRow_" .. plantId
		card.BorderSizePixel = 0
		card.ZIndex = 24
		card.Parent = SeedsShopScroll
		PetSimMenuTheme.ApplyCardStyle(card, {
			rarity = effectiveRarity,
			isMythic = isMythic,
			showSparkles = isMythic,
			cornerRadius = 12,
			enableHover = true,
		})

		local cardContent = Instance.new("Frame")
		cardContent.Name = "Content"
		cardContent.Size = UDim2.fromScale(1, 1)
		cardContent.BackgroundTransparency = 1
		cardContent.ZIndex = 25
		cardContent.Parent = card
		UIHelpers.addPadding(cardContent, 8, 9, 8, 9)

		-- HAUT : mini-bannière Thème Lot 4 (ou tag rôle / Rebirth) + coût de pose court
		local topRow = Instance.new("Frame")
		topRow.Name = "TopRow"
		topRow.Size = UDim2.new(1, 0, 0, 20)
		topRow.BackgroundTransparency = 1
		topRow.ClipsDescendants = true
		topRow.ZIndex = 26
		topRow.Parent = cardContent

		local rebirthPill = Instance.new("TextLabel")
		rebirthPill.Name = "RebirthPill"
		rebirthPill.AutomaticSize = Enum.AutomaticSize.X
		rebirthPill.Size = UDim2.fromOffset(0, 18)
		rebirthPill.BackgroundColor3 = Palette.GoldPillBg
		rebirthPill.Font = Enum.Font.GothamBlack
		rebirthPill.TextSize = 9
		rebirthPill.TextColor3 = Palette.OrangeText
		rebirthPill.Text = "🔒 REBIRTH 1"
		rebirthPill.Visible = false
		rebirthPill.ZIndex = 27
		rebirthPill.Parent = topRow
		UIHelpers.addCorner(rebirthPill, 6)
		UIHelpers.addStroke(rebirthPill, Palette.GoldPillBorder, 1.2)
		UIHelpers.addPadding(rebirthPill, 0, 6, 0, 6)

		local themeOrTag: GuiObject
		if isValidThemeCategory(ThemeAssets, effectiveCategory) and effectiveCategory then
			local seedThemeBanner = Instance.new("Frame")
			seedThemeBanner.Name = "ThemeBanner"
			seedThemeBanner.Size = UDim2.fromOffset(86, 20)
			seedThemeBanner.BackgroundTransparency = 1
			seedThemeBanner.BorderSizePixel = 0
			seedThemeBanner.ZIndex = 27
			seedThemeBanner.Parent = topRow
			UISkinHelper.ApplyThemeBanner(seedThemeBanner, effectiveCategory, {
				useNineSlice = false,
				textSize = 9,
			})
			themeOrTag = seedThemeBanner
		else
			local tagPill = Instance.new("TextLabel")
			tagPill.Name = "RoleTag"
			tagPill.AutomaticSize = Enum.AutomaticSize.X
			tagPill.Size = UDim2.fromOffset(0, 18)
			tagPill.BackgroundColor3 = Palette.InsetBg
			tagPill.Font = Enum.Font.GothamBlack
			tagPill.TextSize = 9
			tagPill.TextColor3 = Palette.TextBody
			tagPill.Text = string.upper(shortTag)
			tagPill.ZIndex = 27
			tagPill.Parent = topRow
			UIHelpers.addCorner(tagPill, 6)
			UIHelpers.addStroke(tagPill, Palette.InsetBorder, 1.1)
			UIHelpers.addPadding(tagPill, 0, 6, 0, 6)
			themeOrTag = tagPill
		end

		local poseLbl = Instance.new("TextLabel")
		poseLbl.Name = "PoseCost"
		poseLbl.BackgroundTransparency = 1
		poseLbl.AnchorPoint = Vector2.new(1, 0.5)
		poseLbl.Position = UDim2.fromScale(1, 0.5)
		poseLbl.AutomaticSize = Enum.AutomaticSize.X
		poseLbl.Size = UDim2.fromScale(0, 1)
		poseLbl.Font = Enum.Font.GothamBold
		poseLbl.TextSize = 10
		poseLbl.TextTruncate = Enum.TextTruncate.None
		poseLbl.TextXAlignment = Enum.TextXAlignment.Right
		poseLbl.TextColor3 = Palette.TextBody
		poseLbl.ZIndex = 27
		poseLbl.Parent = topRow

		-- CENTRE : vignette ciel pastel (`#E9F4FF`, bord `#8AB8E6`) + portrait 3D + Élément & Rareté
		local portraitBox = Instance.new("Frame")
		portraitBox.Name = "PortraitBox"
		portraitBox.AnchorPoint = Vector2.new(0.5, 0)
		portraitBox.Position = UDim2.new(0.5, 0, 0, 23)
		portraitBox.Size = UDim2.fromOffset(76, 76)
		portraitBox.BackgroundColor3 = PORTRAIT_SKY_BG
		portraitBox.BorderSizePixel = 0
		portraitBox.ZIndex = 26
		portraitBox.Parent = cardContent
		UIHelpers.addCorner(portraitBox, 10)
		local portraitStroke = UIHelpers.addStroke(portraitBox, PORTRAIT_SKY_BORDER, 1.6)

		UISkinHelper.CreateIcon("Portraits", plantId, {
			name = "PlantPortrait",
			size = UDim2.fromOffset(66, 66),
			position = UDim2.fromScale(0.5, 0.5),
			anchorPoint = Vector2.new(0.5, 0.5),
			zIndex = 27,
			parent = portraitBox,
		})

		if effectiveRarity ~= "" then
			createRarityDiamondSafe(UISkinHelper, effectiveRarity, {
				name = "RarityDiamond",
				size = UDim2.fromOffset(16, 16),
				position = UDim2.new(0, 7, 1, -7),
				anchorPoint = Vector2.new(0.5, 0.5),
				zIndex = 29,
				parent = portraitBox,
			})
		end

		if defaultElement ~= "" and defaultElement ~= "Neutre" then
			createElementCircleSafe(UISkinHelper, ThemeAssets, defaultElement, {
				name = "ElementBadge",
				size = UDim2.fromOffset(20, 20),
				position = UDim2.new(1, -7, 0, 7),
				anchorPoint = Vector2.new(0.5, 0.5),
				zIndex = 29,
				parent = portraitBox,
			})
		end

		-- TITRE COURT (2 lignes max bien centré, haute lisibilité sur carte crème)
		local titleLbl = Instance.new("TextLabel")
		titleLbl.Name = "Title"
		titleLbl.BackgroundTransparency = 1
		titleLbl.Position = UDim2.fromOffset(0, 102)
		titleLbl.Size = UDim2.new(1, 0, 0, 34)
		titleLbl.Font = Enum.Font.GothamBlack
		titleLbl.TextSize = 12
		titleLbl.TextScaled = true
		titleLbl.TextWrapped = true
		titleLbl.TextXAlignment = Enum.TextXAlignment.Center
		titleLbl.TextYAlignment = Enum.TextYAlignment.Center
		titleLbl.TextTruncate = Enum.TextTruncate.AtEnd
		titleLbl.TextColor3 = Palette.TextDark
		titleLbl.ZIndex = 27
		titleLbl.Parent = cardContent
		PetSimMenuTheme.AddTextConstraint(titleLbl, 10, 13)

		-- BAS : bouton prix 3D dodu (`"Green"` achetable, `"Slate"` manque cash, `"Muted"` débloqué / Rebirth)
		local actionHandle: ChunkyButtonHandle = PetSimMenuTheme.CreateChunkyButton({
			name = "UnlockBtn",
			parent = cardContent,
			anchorPoint = Vector2.new(0.5, 1),
			position = UDim2.fromScale(0.5, 1),
			size = UDim2.new(1, 0, 0, 34),
			zIndex = 27,
			variant = "Green",
			text = "0 $",
			textSize = 12,
			withCoinIcon = true,
			showCoin = true,
			cornerRadius = 10,
			strokeThickness = 2.4,
		})

		local handle: SeedCardHandle = {
			plantId = plantId,
			card = card,
			rebirthPill = rebirthPill,
			themeOrTag = themeOrTag,
			poseLbl = poseLbl,
			portraitStroke = portraitStroke,
			titleLbl = titleLbl,
			actionHandle = actionHandle,
			displayName = plantId,
			unlocked = false,
			missingRebirth = false,
			reqRebirth = 0,
			unlockCost = 0,
			effectiveRarity = effectiveRarity,
			lastGoldRebirthCard = nil,
		}

		-- Connexion unique par espèce : lit dynamiquement `handle` au clic
		trove:Connect(actionHandle.button.MouseButton1Click, function()
			if handle.unlocked then
				return
			end
			if handle.missingRebirth then
				AudioManager.PlayUI("Error")
				ctx.ShowToast(
					string.format(
						"Rebirth %d requis pour débloquer %s (%s) !",
						handle.reqRebirth,
						handle.displayName,
						UIHelpers.formatCash(handle.unlockCost)
					),
					COLORS.AccentGold,
					2.4
				)
				return
			end
			local stNow = ctx.GetState() or {}
			local nowCash = tonumber(stNow.cash) or 0
			if nowCash < handle.unlockCost then
				AudioManager.PlayUI("Error")
				ctx.ShowToast(
					string.format(
						"%s requis pour débloquer %s !",
						UIHelpers.formatCash(handle.unlockCost),
						handle.displayName
					),
					COLORS.AccentRed,
					1.8
				)
				return
			end
			AudioManager.PlayUI("Click")
			if UnlockPlantRemote then
				UnlockPlantRemote:FireServer(handle.plantId)
			end
		end)

		seedCardHandles[plantId] = handle
		return handle
	end

	-- Rafraîchit uniquement l'onglet « Stock Tournant » en réutilisant les cartes existantes
	local function refreshRotatingTab(currentState: { [string]: any }, cashAmount: number)
		updateRestockTimerText()

		local fertCount = if typeof(currentState.inventory) == "table"
			then tonumber(currentState.inventory.fertilizer) or 0
			else 0
		ShopFertilizerLabel.Text = string.format("Engrais : %d", fertCount)

		local offers = if typeof(currentState.shopOffers) == "table" then currentState.shopOffers else {}
		RotatingEmptyLabel.Visible = (#offers == 0)

		local activeKeys: { [string]: boolean } = {}
		for idx, offer in ipairs(offers) do
			if typeof(offer) == "table" then
				local offerId = tostring(offer.id or "")
				local offerKey = if offerId ~= "" then offerId else ("idx_" .. tostring(idx))
				local offerKind = tostring(offer.kind or "")
				local plantIdStr = tostring(offer.plantId or "")
				local rawTitle = tostring(offer.title or "Offre Limitée")
				local titleStr = stripLeadingEmojiPrefix(rawTitle)
				local rarityStr = tostring(offer.rarity or "Commun")
				local catId = tostring(offer.category or "")
				local offerElem = if typeof(offer.dna) == "table" and type(offer.dna.Element) == "string"
					then offer.dna.Element
					else ""
				local price = tonumber(offer.price) or 0
				local quantity = math.max(1, math.floor(tonumber(offer.quantity) or 1))
				local maxStock = if offer.maxStock ~= nil
					then math.max(0, math.floor(tonumber(offer.maxStock) or 0))
					else 1
				local remainingNum = tonumber(offer.remainingStock)
				local remainingStock: number = if remainingNum ~= nil then remainingNum else maxStock
				local isSoldOutPreview = (maxStock == 0) or (offer.soldOutPreview == true)

				local structSig = table.concat({
					offerKind,
					plantIdStr,
					rarityStr,
					catId,
					offerElem,
					tostring(quantity),
				}, "|")

				local existing = offerCardHandles[offerKey]
				if existing and existing.structSig ~= structSig then
					existing.card:Destroy()
					offerCardHandles[offerKey] = nil
					existing = nil
				end

				local handle = existing or createOfferCardHandle(offerKey, offer, structSig)
				activeKeys[offerKey] = true

				handle.card.LayoutOrder = idx
				handle.card.Visible = true
				handle.offerId = offerId
				handle.price = price
				handle.remainingStock = remainingStock
				handle.isSoldOutPreview = isSoldOutPreview
				handle.titleLbl.Text = titleStr

				if isSoldOutPreview then
					handle.stockLbl.TextColor3 = Palette.OrangeText
					handle.stockLbl.Text = "VITRINE"
				else
					handle.stockLbl.TextColor3 = if remainingStock > 0 then Palette.TextBody else Palette.RedText
					handle.stockLbl.Text = string.format("%d/%d", remainingStock, maxStock)
				end

				if isSoldOutPreview then
					handle.buyHandle.button.Active = false
					handle.buyHandle.setStyle("Muted", "RUPTURE", false, Palette.TextBody)
				elseif remainingStock <= 0 then
					handle.buyHandle.button.Active = false
					handle.buyHandle.setStyle("Muted", "ÉPUISÉ", false, Palette.TextBody)
				else
					local priceText = UIHelpers.formatCash(price)
					local canAfford = cashAmount >= price
					handle.buyHandle.setStyle(if canAfford then "Green" else "Slate", priceText, true)
					handle.buyHandle.button.Active = true
				end
			end
		end

		for key, handle in pairs(offerCardHandles) do
			if not activeKeys[key] then
				handle.card:Destroy()
				offerCardHandles[key] = nil
			end
		end
	end

	-- Rafraîchit uniquement l'onglet « Permanent » en réutilisant les cartes des 21 espèces
	local function refreshPermanentTab(currentState: { [string]: any }, cashAmount: number)
		local fertCount = if typeof(currentState.inventory) == "table"
			then tonumber(currentState.inventory.fertilizer) or 0
			else 0

		-- SECTION 1 : EXTENSIONS DE PARCELLE
		local currentTier = currentState.parcelTier or currentState.unlockedTier or 1
		local maxTiers = UIHelpers.getParcelTierCount(GameConfig)
		local candidateTier = currentTier + 1
		local tierDef = UIHelpers.getParcelTierDef(GameConfig, candidateTier)

		if tierDef and candidateTier <= maxTiers then
			nextTierToBuy = candidateTier
			local tierName = tostring(tierDef.name or tierDef.label or ("Extension Palier " .. tostring(candidateTier)))
			local price = UIHelpers.getTierPrice(GameConfig, candidateTier) or 0
			cachedParcelPrice = price
			ParcelInfoLabel.Text = string.format("Palier %d / %d • Prochain : %s", currentTier, maxTiers, tierName)
			BuyParcelHandle.button.Active = true
			BuyParcelHandle.setStyle(
				if cashAmount >= price then "Green" else "Slate",
				UIHelpers.formatCash(price),
				true
			)
		else
			nextTierToBuy = nil
			cachedParcelPrice = nil
			ParcelInfoLabel.Text = string.format("Palier %d / %d • Parcelle complète !", currentTier, maxTiers)
			BuyParcelHandle.button.Active = false
			BuyParcelHandle.setStyle("Muted", "Niveau Max", false, Palette.GreenText)
		end

		-- SECTION 2 : OUTILS & ENGRAIS PERMANENTS
		local toolsCfg = (GameConfig :: any).GARDEN_TOOLS
		local waterCfg = if type(toolsCfg) == "table" then toolsCfg.WateringCan else nil
		local fertCfg = if type(toolsCfg) == "table" then toolsCfg.Fertilizer else nil
		local waterPrice = tonumber(waterCfg and waterCfg.price) or 120
		local fertPrice = tonumber(fertCfg and fertCfg.price) or 60
		local ownsWateringCan = typeof(currentState.tools) == "table" and currentState.tools.WateringCan == true
		cachedWaterPrice = waterPrice
		cachedFertPrice = fertPrice
		cachedOwnsWateringCan = ownsWateringCan

		if ownsWateringCan then
			BuyWateringCanHandle.button.Active = false
			BuyWateringCanHandle.setStyle("Muted", "Possédé", false, Palette.GreenText)
		else
			BuyWateringCanHandle.button.Active = true
			BuyWateringCanHandle.setStyle(
				if cashAmount >= waterPrice then "Green" else "Slate",
				UIHelpers.formatCash(waterPrice),
				true
			)
		end

		FertilizerStockLbl.Text = string.format("En stock : %d • +25 %% DORÉE", fertCount)
		BuyFertilizerHandle.button.Active = true
		BuyFertilizerHandle.setStyle(
			if cashAmount >= fertPrice then "Green" else "Slate",
			UIHelpers.formatCash(fertPrice),
			true
		)

		-- SECTION 3 : GRILLE DES 21 PLANTES PERMANENTES (FILTRÉE, TRIÉE & RECHERCHABLE)
		local allOrder = UIHelpers.getPlantOrder(GameConfig)
		local totalSpeciesCount = #allOrder
		local currentRebirth = math.max(0, math.floor(tonumber(currentState.rebirthCount) or 0))
		local normalizedQuery = normalizeSearchText(searchQuery)

		local activeFilterDef: ShopFilterDef = SHOP_FILTERS[1]
		for _, fDef in ipairs(SHOP_FILTERS) do
			if fDef.id == activeFilterId then
				activeFilterDef = fDef
				break
			end
		end

		type ShopPlantItem = {
			plantId: string,
			orderIdx: number,
			def: { [string]: any }?,
			unlocked: boolean,
			displayName: string,
			shortTag: string,
			unlockCost: number,
			plantCost: number,
			effectiveCategory: string?,
			effectiveRarity: string,
			defaultElement: string,
			roleStr: string,
			reqRebirth: number,
		}

		local matchedItems: { ShopPlantItem } = {}
		local unlockedTotalCount = 0

		for idx, plantId in ipairs(allOrder) do
			local def = UIHelpers.getPlantDef(GameConfig, plantId)
			local unlocked = UIHelpers.isPlantUnlocked(currentState, plantId)
			if unlocked then
				unlockedTotalCount += 1
			end
			local displayName = UIHelpers.getSeedDisplayName(currentState, GameConfig, plantId)
			local shortTag = if def and def.shortTag then tostring(def.shortTag) else "PLANTE"
			local unlockCost = if def then (tonumber(def.unlockCost or def.price or def.shopPrice) or 0) else 0
			local plantCost = UIHelpers.getSeedPlantCost(currentState, GameConfig, plantId)
			local _, _, _, seedRarity, seedCategory =
				UIHelpers.computeSeedStatsSafe(currentState, GameConfig, GeneticsSystem, plantId)
			local effectiveCategory: string? = seedCategory
				or (if def and type(def.category) == "string" then def.category else nil)
			local effectiveRarity = resolvePermanentPlantRarity(def, seedRarity)
			local defaultElement = if def and type(def.defaultElement) == "string"
				then def.defaultElement
				elseif def and type(def.element) == "string" then def.element
				else "Neutre"
			local roleStr = if def and type(def.role) == "string" then string.upper(def.role) else "SHOOTER"
			local reqRebirth = if def and tonumber(def.requiresRebirth)
				then math.max(0, math.floor(tonumber(def.requiresRebirth) :: number))
				else 0

			local passesFilter = true
			if activeFilterDef.kind == "Role" then
				if activeFilterDef.value == "SHOOTER" then
					passesFilter = (roleStr == "SHOOTER" or roleStr == "RAPID")
				elseif activeFilterDef.value == "SUPPORT" then
					passesFilter = (roleStr == "SUPPORT" or roleStr == "AURA")
				else
					passesFilter = (roleStr == activeFilterDef.value)
				end
			elseif activeFilterDef.kind == "Element" then
				passesFilter = (defaultElement == activeFilterDef.value)
			elseif activeFilterDef.kind == "Rarity" then
				passesFilter = (effectiveRarity == activeFilterDef.value)
			elseif activeFilterDef.kind == "Theme" then
				passesFilter = (effectiveCategory == activeFilterDef.value)
			end

			local passesSearch = true
			if normalizedQuery ~= "" then
				local hay = normalizeSearchText(table.concat({
					displayName,
					plantId,
					shortTag,
					defaultElement,
					effectiveRarity,
					tostring(effectiveCategory or ""),
					if def and def.description then tostring(def.description) else "",
				}, " "))
				passesSearch = string.find(hay, normalizedQuery, 1, true) ~= nil
			end

			if passesFilter and passesSearch then
				table.insert(matchedItems, {
					plantId = plantId,
					orderIdx = idx,
					def = def,
					unlocked = unlocked,
					displayName = displayName,
					shortTag = shortTag,
					unlockCost = unlockCost,
					plantCost = plantCost,
					effectiveCategory = effectiveCategory,
					effectiveRarity = effectiveRarity,
					defaultElement = defaultElement,
					roleStr = roleStr,
					reqRebirth = reqRebirth,
				})
			end
		end

		local sortMode: ShopSortMode = (SORT_CYCLE[activeSortIndex] or SORT_CYCLE[1]).mode
		if sortMode == "PriceAsc" then
			table.sort(matchedItems, function(a, b)
				if a.unlockCost ~= b.unlockCost then
					return a.unlockCost < b.unlockCost
				end
				return a.orderIdx < b.orderIdx
			end)
		elseif sortMode == "PriceDesc" then
			table.sort(matchedItems, function(a, b)
				if a.unlockCost ~= b.unlockCost then
					return a.unlockCost > b.unlockCost
				end
				return a.orderIdx < b.orderIdx
			end)
		elseif sortMode == "Rarity" then
			table.sort(matchedItems, function(a, b)
				local ra = RARITY_SORT_RANK[a.effectiveRarity] or 1
				local rb = RARITY_SORT_RANK[b.effectiveRarity] or 1
				if ra ~= rb then
					return ra > rb
				end
				return a.orderIdx < b.orderIdx
			end)
		elseif sortMode == "Name" then
			table.sort(matchedItems, function(a, b)
				return normalizeSearchText(a.displayName) < normalizeSearchText(b.displayName)
			end)
		end

		SeedsShopTitle.Text = string.format(
			"Plantes Permanentes (%d/%d • %d débloquées)",
			#matchedItems,
			totalSpeciesCount,
			unlockedTotalCount
		)
		SeedsEmptyLabel.Visible = (#matchedItems == 0)

		for _, handle in pairs(seedCardHandles) do
			handle.card.Visible = false
		end

		for idx, item in ipairs(matchedItems) do
			local plantId = item.plantId
			local unlocked = item.unlocked
			local displayName = item.displayName
			local unlockCost = item.unlockCost
			local plantCost = item.plantCost
			local reqRebirth = item.reqRebirth
			local missingRebirth = (not unlocked) and (reqRebirth > currentRebirth)
			local isGoldRebirthCard = reqRebirth > 0 and not unlocked

			local handle = seedCardHandles[plantId]
				or createSeedCardHandle(
					plantId,
					item.shortTag,
					item.effectiveCategory,
					item.effectiveRarity,
					item.defaultElement
				)

			handle.unlocked = unlocked
			handle.missingRebirth = missingRebirth
			handle.reqRebirth = reqRebirth
			handle.unlockCost = unlockCost
			handle.displayName = displayName

			handle.card.LayoutOrder = idx
			handle.card.Visible = true

			if handle.lastGoldRebirthCard ~= isGoldRebirthCard then
				handle.lastGoldRebirthCard = isGoldRebirthCard
				local isMythic = (handle.effectiveRarity == "Mythique")
				PetSimMenuTheme.ApplyCardStyle(handle.card, {
					rarity = handle.effectiveRarity,
					isMythic = isMythic,
					showSparkles = isMythic,
					accentColor = if isGoldRebirthCard and not isMythic then Palette.GoldPillBorder else nil,
					cornerRadius = 12,
					enableHover = true,
				})
				handle.portraitStroke.Color = if isGoldRebirthCard then Palette.GoldPillBorder else PORTRAIT_SKY_BORDER
			end

			if missingRebirth then
				handle.rebirthPill.Text = string.format("🔒 REBIRTH %d", reqRebirth)
				handle.rebirthPill.Visible = true
				handle.themeOrTag.Visible = false
			else
				handle.rebirthPill.Visible = false
				handle.themeOrTag.Visible = true
			end

			handle.poseLbl.Text = string.format("Pose %s", UIHelpers.formatCash(plantCost))
			handle.titleLbl.Text = displayName

			if unlocked then
				handle.actionHandle.button.Active = false
				handle.actionHandle.setStyle("Muted", "Débloqué", false, Palette.GreenText)
			elseif missingRebirth then
				handle.actionHandle.button.Active = true
				handle.actionHandle.setStyle(
					"Muted",
					string.format("Rebirth %d requis", reqRebirth),
					false,
					Palette.OrangeText
				)
			else
				handle.actionHandle.button.Active = true
				handle.actionHandle.setStyle(
					if cashAmount >= unlockCost then "Green" else "Slate",
					UIHelpers.formatCash(unlockCost),
					true
				)
			end
		end
	end

	-- Rafraîchit uniquement l'onglet actif ; marque l'onglet caché dirty (lazy refresh au switch)
	local function refreshShopPanel()
		local currentState = ctx.GetState() or {}
		local cashAmount = math.floor(tonumber(currentState.cash) or 0)
		local organPartsAmount = math.max(0, math.floor(tonumber(currentState.organParts) or 0))
		updateHeaderResources(cashAmount, organPartsAmount)

		dirtyTabs.Rotating = true
		dirtyTabs.Permanent = true

		if not ShopPanel.Visible then
			return
		end

		updateShopTabUI()
		if activeShopTab == "Rotating" then
			refreshRotatingTab(currentState, cashAmount)
			dirtyTabs.Rotating = false
		else
			refreshPermanentTab(currentState, cashAmount)
			dirtyTabs.Permanent = false
		end
	end

	-- Mise à jour rapide des soldes et couleurs d'abordabilité (0 Destroy, 0 Instance.new)
	local function updateAffordabilityOnly(cash: number, organParts: number?)
		local st = ctx.GetState() or {}
		local cashVal = math.floor(tonumber(cash) or tonumber(st.cash) or 0)
		local partsVal = math.max(0, math.floor(tonumber(if organParts ~= nil then organParts else st.organParts) or 0))
		updateHeaderResources(cashVal, partsVal)

		if not ShopPanel.Visible then
			dirtyTabs.Rotating = true
			dirtyTabs.Permanent = true
			return
		end

		if activeShopTab == "Rotating" then
			dirtyTabs.Permanent = true
			for _, handle in pairs(offerCardHandles) do
				if handle.card.Visible and not handle.isSoldOutPreview and handle.remainingStock > 0 then
					local canAfford = cashVal >= handle.price
					handle.buyHandle.setStyle(
						if canAfford then "Green" else "Slate",
						UIHelpers.formatCash(handle.price),
						true
					)
				end
			end
		else
			dirtyTabs.Rotating = true
			if nextTierToBuy ~= nil and cachedParcelPrice ~= nil then
				BuyParcelHandle.setStyle(
					if cashVal >= cachedParcelPrice then "Green" else "Slate",
					UIHelpers.formatCash(cachedParcelPrice),
					true
				)
			end
			if not cachedOwnsWateringCan then
				BuyWateringCanHandle.setStyle(
					if cashVal >= cachedWaterPrice then "Green" else "Slate",
					UIHelpers.formatCash(cachedWaterPrice),
					true
				)
			end
			BuyFertilizerHandle.setStyle(
				if cashVal >= cachedFertPrice then "Green" else "Slate",
				UIHelpers.formatCash(cachedFertPrice),
				true
			)
			for _, handle in pairs(seedCardHandles) do
				if handle.card.Visible and not handle.unlocked and not handle.missingRebirth then
					handle.actionHandle.setStyle(
						if cashVal >= handle.unlockCost then "Green" else "Slate",
						UIHelpers.formatCash(handle.unlockCost),
						true
					)
				end
			end
		end
	end

	-- Applique le filtre de recherche sur l'onglet Permanent uniquement (ou marque dirty)
	local function applySearchFilter(nextText: string)
		if searchDebounceThread then
			pcall(task.cancel, searchDebounceThread)
			searchDebounceThread = nil
		end
		ClearSearchBtn.Visible = (nextText ~= "")
		if searchQuery == nextText then
			return
		end
		searchQuery = nextText
		if ShopPanel.Visible and activeShopTab == "Permanent" then
			local st = ctx.GetState() or {}
			local cashVal = math.floor(tonumber(st.cash) or 0)
			refreshPermanentTab(st, cashVal)
			dirtyTabs.Permanent = false
		else
			dirtyTabs.Permanent = true
		end
	end

	trove:Add(function()
		if searchDebounceThread then
			pcall(task.cancel, searchDebounceThread)
			searchDebounceThread = nil
		end
	end)

	-- Création des pilules de filtres du catalogue Permanent (connectées une seule fois via Trove)
	for fIdx, fDef in ipairs(SHOP_FILTERS) do
		local pill = Instance.new("TextButton")
		pill.Name = "FilterPill_" .. fDef.id
		pill.LayoutOrder = fIdx
		pill.AutomaticSize = Enum.AutomaticSize.X
		pill.Size = UDim2.fromOffset(0, 26)
		pill.BorderSizePixel = 0
		pill.AutoButtonColor = false
		pill.Font = Enum.Font.GothamBlack
		pill.TextSize = 10
		pill.TextColor3 = Palette.TextDark
		pill.Text = fDef.label
		pill.ZIndex = 25
		pill.Parent = FilterScroll
		UIHelpers.addPadding(pill, 0, 10, 0, 10)

		filterPillButtons[fDef.id] = { button = pill, def = fDef }
		trove:Connect(pill.MouseButton1Click, function()
			if activeFilterId == fDef.id then
				return
			end
			AudioManager.PlayUI("Tab")
			activeFilterId = fDef.id
			refreshFilterPillStyles()
			if ShopPanel.Visible and activeShopTab == "Permanent" then
				local st = ctx.GetState() or {}
				refreshPermanentTab(st, math.floor(tonumber(st.cash) or 0))
				dirtyTabs.Permanent = false
			else
				dirtyTabs.Permanent = true
			end
		end)
	end
	refreshFilterPillStyles()

	trove:Connect(SortToggleHandle.button.MouseButton1Click, function()
		AudioManager.PlayUI("Tab")
		activeSortIndex = (activeSortIndex % #SORT_CYCLE) + 1
		SortToggleHandle.setStyle("InactiveTab", SORT_CYCLE[activeSortIndex].label, false)
		if ShopPanel.Visible and activeShopTab == "Permanent" then
			local st = ctx.GetState() or {}
			refreshPermanentTab(st, math.floor(tonumber(st.cash) or 0))
			dirtyTabs.Permanent = false
		else
			dirtyTabs.Permanent = true
		end
	end)

	trove:Connect(SearchBox:GetPropertyChangedSignal("Text"), function()
		local nextText = SearchBox.Text
		ClearSearchBtn.Visible = (nextText ~= "")
		if searchDebounceThread then
			pcall(task.cancel, searchDebounceThread)
			searchDebounceThread = nil
		end
		if nextText == "" then
			applySearchFilter("")
		else
			searchDebounceThread = task.delay(0.15, function()
				searchDebounceThread = nil
				applySearchFilter(SearchBox.Text)
			end)
		end
	end)

	trove:Connect(SearchBox.FocusLost, function()
		applySearchFilter(SearchBox.Text)
	end)

	trove:Connect(ClearSearchBtn.MouseButton1Click, function()
		AudioManager.PlayUI("Click")
		SearchBox.Text = ""
		applySearchFilter("")
	end)

	-- Initialisation visuelle des onglets
	updateShopTabUI()

	-- ============================================================================
	-- CONNEXIONS UI & MINUTERIE LOCALE DE RÉASSORT (GÉRÉES PAR TROVE)
	-- ============================================================================

	trove:Connect(ShopCloseBtn.MouseButton1Click, function()
		AudioManager.PlayUI("Close")
		ctx.CloseAllPanels()
	end)

	trove:Connect(TabShopRotatingHandle.button.MouseButton1Click, function()
		AudioManager.PlayUI("Tab")
		activeShopTab = "Rotating"
		updateShopTabUI()
		if ShopPanel.Visible and dirtyTabs.Rotating then
			local st = ctx.GetState() or {}
			refreshRotatingTab(st, math.floor(tonumber(st.cash) or 0))
			dirtyTabs.Rotating = false
		end
	end)

	trove:Connect(TabShopPermanentHandle.button.MouseButton1Click, function()
		AudioManager.PlayUI("Tab")
		activeShopTab = "Permanent"
		updateShopTabUI()
		if ShopPanel.Visible and dirtyTabs.Permanent then
			local st = ctx.GetState() or {}
			refreshPermanentTab(st, math.floor(tonumber(st.cash) or 0))
			dirtyTabs.Permanent = false
		end
	end)

	trove:Connect(BuyParcelHandle.button.MouseButton1Click, function()
		if not nextTierToBuy then
			AudioManager.PlayUI("Error")
			ctx.ShowToast("Ta parcelle est déjà au maximum !", COLORS.AccentGreen)
			return
		end
		local st = ctx.GetState() or {}
		local price = UIHelpers.getTierPrice(GameConfig, nextTierToBuy) or 0
		if (tonumber(st.cash) or 0) < price then
			AudioManager.PlayUI("Error")
			ctx.ShowToast(
				string.format("%s requis pour agrandir la parcelle !", UIHelpers.formatCash(price)),
				COLORS.AccentRed,
				1.8
			)
			return
		end
		AudioManager.PlayUI("Click")
		if BuyParcelTierRemote then
			BuyParcelTierRemote:FireServer(nextTierToBuy)
		end
	end)

	trove:Connect(BuyWateringCanHandle.button.MouseButton1Click, function()
		local st = ctx.GetState() or {}
		local owns = typeof(st.tools) == "table" and st.tools.WateringCan == true
		if owns then
			AudioManager.PlayUI("Error")
			ctx.ShowToast("Tu possèdes déjà l'Arrosoir Brainrot !", COLORS.AccentBlue, 1.8)
			return
		end
		local toolsCfg = (GameConfig :: any).GARDEN_TOOLS
		local waterCfg = if type(toolsCfg) == "table" then toolsCfg.WateringCan else nil
		local price = tonumber(waterCfg and waterCfg.price) or 120
		if (tonumber(st.cash) or 0) < price then
			AudioManager.PlayUI("Error")
			ctx.ShowToast(
				string.format("%s requis pour l'Arrosoir !", UIHelpers.formatCash(price)),
				COLORS.AccentRed,
				1.8
			)
			return
		end
		AudioManager.PlayUI("Click")
		if BuyShopOfferRemote then
			local offerId = if waterCfg and waterCfg.offerId then tostring(waterCfg.offerId) else "perm_watering_can"
			BuyShopOfferRemote:FireServer(offerId)
		end
	end)

	trove:Connect(BuyFertilizerHandle.button.MouseButton1Click, function()
		local st = ctx.GetState() or {}
		local toolsCfg = (GameConfig :: any).GARDEN_TOOLS
		local fertCfg = if type(toolsCfg) == "table" then toolsCfg.Fertilizer else nil
		local price = tonumber(fertCfg and fertCfg.price) or 60
		if (tonumber(st.cash) or 0) < price then
			AudioManager.PlayUI("Error")
			ctx.ShowToast(
				string.format("%s requis pour l'Engrais !", UIHelpers.formatCash(price)),
				COLORS.AccentRed,
				1.8
			)
			return
		end
		AudioManager.PlayUI("Click")
		if BuyShopOfferRemote then
			local offerId = if fertCfg and fertCfg.offerId then tostring(fertCfg.offerId) else "perm_fertilizer_1"
			BuyShopOfferRemote:FireServer(offerId)
		end
	end)

	-- Timer de réassort via Packages/Timer (0.5 s quand l'onglet est visible, fallback task.spawn)
	if TimerPkg and type(TimerPkg.new) == "function" then
		local restockTimer = TimerPkg.new(0.5)
		restockTimer.Tick:Connect(function()
			if ShopPanel.Parent and ShopPanel.Visible and activeShopTab == "Rotating" then
				updateRestockTimerText()
			end
		end)
		restockTimer:Start()
		trove:Add(function()
			restockTimer:Destroy()
		end)
	else
		trove:Add(task.spawn(function()
			while ShopPanel.Parent do
				task.wait(0.5)
				if ShopPanel.Visible and activeShopTab == "Rotating" then
					updateRestockTimerText()
				end
			end
		end))
	end

	return {
		Panel = ShopPanel,
		Refresh = refreshShopPanel,
		UpdateCash = updateAffordabilityOnly,
		SetRestockRemaining = setRestockRemaining,
	}
end

return ShopUI

--!strict
--[[
	================================================================================
	CodexUI.luau — Panneau Codex du Jardinier « PvZ GW2 Moderne 2026 »
	================================================================================
	Rôle de ce module :
	  1. Afficher la progression globale du Codex Botanique dans une cuve encastrée
	     sombre (`Panel_GW2_Inset`) : barre de paliers verte `GW2.GreenBg`, bonus
	     passif de BrainCash (+3% / +5% / +10% / +15%) et bouton titre
	     `Grand Botaniste`.
	  2. Proposer 7 onglets alignés 100 % dynamiques (aucune limite codée en dur) :
	     - Plantes   : les 21 espèces de base + graines mutées/hybrides custom,
	                   avec fiche détail 3D interactive + bascule Vue Explosée
	                   (`🧩 Éclater` / `🧩 Assembler`) via `OrganViewportPreview`.
	     - Herbier   : les 10 Mauvaises Herbes Criardes évolutives (`PLAN_10`)
	                   avec rareté, probabilités ⚙️/Rosée/Compost/ADN/Capsule & portraits.
	     - Zombies   : les 25 archétypes de zombies (portraits PNG + emblèmes)
	                   et les 6 mutations adaptatives.
	     - Synergies : les 8 synergies d'organes déterministes
	                   (`GeneticsSystem.ORGAN_SYNERGY_ORDER`) & conditions de craft.
	     - Recettes  : recettes secrètes d'hybrides spéciaux (silhouettes ??? ou
	                   double portrait une fois découvertes).
	     - Gènes     : 5 éléments, traits spéciaux et 6 emplacements ADN.
	     - Thèmes    : 4 catégories esthétiques V1.0 + titres + aperçu V1.1.
	  3. Virtualisation & pooling de lignes (`CodexScroll`) : recycle un petit pool
	     de cartes et d'en-têtes à la volée lors du défilement et des changements
	     d'onglet pour maintenir 60 FPS sur mobile `800×360` sans gel ni rognage.
	================================================================================
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local SharedFolder = ReplicatedStorage:WaitForChild("Shared")
local Trove = (require :: any)(SharedFolder:WaitForChild("Trove"))
local DefaultUIThemeAssets = (require :: any)(SharedFolder:WaitForChild("UIThemeAssets"))

local ScriptModules = script.Parent
local DefaultUISkinHelper = (require :: any)(ScriptModules:WaitForChild("UISkinHelper"))
local GW2Components = (require :: any)(ScriptModules:WaitForChild("GW2Components"))
local OrganViewportPreview = (require :: any)(ScriptModules:WaitForChild("OrganViewportPreview"))
local PetSimMenuTheme: any = (require :: any)(ScriptModules:WaitForChild("PetSimMenuTheme"))
local AudioManager = (require :: any)(ScriptModules:WaitForChild("AudioManager"))

local CodexUI = {}

export type ClientContext = {
	LocalPlayer: Player,
	ScreenGui: ScreenGui,
	HpBadge: GuiObject?,
	GameConfig: any,
	GeneticsSystem: any,
	UIHelpers: any,
	UISkinHelper: any?,
	UIThemeAssets: any?,
	Remotes: { [string]: RemoteEvent? },
	GetState: () -> any,
	GetSelectedSeedKey: () -> string?,
	IsAnyModalOpen: () -> boolean,
	CloseAllPanels: () -> (),
	ShowToast: (text: string, color: Color3?) -> (),
	ShowBanner: (text: string, color: Color3?, duration: number?) -> (),
}

export type CodexController = {
	Panel: Frame,
	Refresh: () -> (),
}

type CodexTab = "Plants" | "Herbs" | "Zombies" | "Synergies" | "Recipes" | "Genes" | "Themes"

type CodexData = {
	discoveredTotal: number,
	totalEntries: number,
	completionPct: number,
	cashBonusPct: number,
	nextMilestonePct: number?,
	categorySpecies: { [string]: boolean },
	categoryCounts: { [string]: number },
	elements: { [string]: boolean },
	traits: { [string]: boolean },
	unlockedTitles: { [string]: boolean },
	titleLabels: { [string]: string },
	activeTitle: string?,
	activeTitleId: string?,
}

type PlantDetailPayload = {
	key: string,
	primaryId: string,
	organs: { [string]: string }?,
	category: string?,
	title: string,
	badge: string,
	badgeColor: Color3,
	description: string,
	statsLine: string,
	tipLine: string?,
	elementId: string?,
	rarity: string?,
	isCustom: boolean,
	synergies: { any }?,
	discoveredThemesMap: { [string]: boolean }?,
}

type VirtualItem = {
	kind: "Header" | "Card" | "ThemeFilter" | "ThemeSummary" | "V1_1Preview",
	yTop: number,
	height: number,
	title: string?,
	accentColor: Color3?,
	-- Champs carte
	cardName: string?,
	badge: string?,
	badgeColor: Color3?,
	description: string?,
	extraLine: string?,
	extraColor: Color3?,
	tipLine: string?,
	isActive: boolean?,
	portraitId: string?,
	portraitDimmed: boolean?,
	portraitCornerTag: string?,
	dualPortraits: { parentA: string, parentB: string }?,
	mysterySilhouette: boolean?,
	elementVisualId: string?,
	zombieEmblemTag: string?,
	themeKey: string?,
	discoveredThemesMap: { [string]: boolean }?,
	rarity: string?,
	elementBadge: string?,
	detailPayload: PlantDetailPayload?,
}

type GW2Palette = GW2Components.GW2Palette

local SLOT_SLATE_TINT = GW2Components.SLOT_SLATE_TINT
local GOLD_CARD_BODY_INK = GW2Components.GOLD_CARD_BODY_INK
local GOLD_CARD_BADGE_INK = GW2Components.GOLD_CARD_BADGE_INK
local GOLD_CARD_GREEN_INK = GW2Components.GOLD_CARD_GREEN_INK
local GOLD_CARD_CYAN_INK = GW2Components.GOLD_CARD_CYAN_INK
local COLOR_GREEN_STROKE = GW2Components.COLOR_GREEN_STROKE
local COLOR_MYSTERY_BG = Color3.fromRGB(44, 32, 76)
local COLOR_MYSTERY_STROKE = Color3.fromRGB(154, 116, 228)

local CATEGORY_ORDER: { string } = { "BrainrotCore", "FrutigerAero", "Cyberpunk", "Cristal" }

local CATEGORY_FILTER_DEFS: { { id: string, btnName: string, shortLabel: string } } = {
	{ id = "BrainrotCore", btnName = "FilterCat_BrainrotCore", shortLabel = "Brainrot" },
	{ id = "FrutigerAero", btnName = "FilterCat_FrutigerAero", shortLabel = "Frutiger" },
	{ id = "Cyberpunk", btnName = "FilterCat_Cyberpunk", shortLabel = "Cyber" },
	{ id = "Cristal", btnName = "FilterCat_Cristal", shortLabel = "Cristal" },
}

local V1_1_PREVIEW_THEMES: { string } = { "Vaporwave", "Y2K", "Kawaii", "Steampunk" }

-- Ordre canonique des 25 zombies (les clés supplémentaires éventuelles sont ajoutées dynamiquement)
local CANONICAL_ZOMBIE_ORDER: { string } = {
	"ZombieBasique",
	"ZombieCone",
	"ZombieConeTriple",
	"ZombieSprinter",
	"ZombieBouclier",
	"ZombieVRGlitch",
	"ZombieInvoqueur",
	"ZombieTresor",
	"ZombieMini",
	"ZombieInfirmier",
	"ZombieParkour",
	"ZombieRoller",
	"ZombieCryo",
	"ZombieAspiCash",
	"ZombieCatapulte",
	"ZombieChefMetal",
	"ZombieBelier",
	"ZombieFumee",
	"ZombieBarilTox",
	"ZombieTambour",
	"ZombieRuche",
	"ZombieGigogne",
	"ZombieMiroir",
	"ZombieTitanChantier",
	"ZombieBoss",
}

-- Ordre canonique des 10 Herbes Criardes évolutives (`PLAN_10`)
local CANONICAL_WEED_ORDER: { string } = {
	"Paniquille",
	"PitiePousse",
	"RonflHerbe",
	"RougiPousse",
	"RigolHerbe",
	"RonceRage",
	"CramponPousse",
	"ChocRacine",
	"DivaFleur",
	"TruffeRoi",
}

-- Emblèmes de secours pour les 10 zombies historiques sans portrait PNG dédié
local ZOMBIE_EMBLEM_TAGS: { [string]: string } = {
	ZombieBasique = "BASE",
	ZombieCone = "CÔNE",
	ZombieConeTriple = "C×3",
	ZombieSprinter = "RUSH",
	ZombieBouclier = "SHLD",
	ZombieVRGlitch = "VR",
	ZombieInvoqueur = "INV",
	ZombieTresor = "OR",
	ZombieMini = "MINI",
	ZombieBoss = "BOSS",
	ZombieInfirmier = "MED",
	ZombieParkour = "JUMP",
	ZombieCatapulte = "PIZZA",
	ZombieChefMetal = "CHEF",
	ZombieBelier = "FRIGO",
	ZombieBarilTox = "TOX",
	ZombieCryo = "CRYO",
	ZombieRoller = "SKATE",
	ZombieAspiCash = "ASPI",
	ZombieTambour = "DRUM",
	ZombieRuche = "DRONE",
	ZombieMiroir = "DISC",
	ZombieFumee = "SMOKE",
	ZombieGigogne = "SPLIT",
	ZombieTitanChantier = "TITAN",
}

-- Conseils tactiques complémentaires pour les 15 nouvelles espèces de plantes
local EXPANSION_PLANT_TIPS: { [string]: string } = {
	MentheChill = "💡 Conseil : Ses éclats de Gel freinent les Zombies Parkour, Bélier et Roller sur toute la ligne.",
	AloeDocteur = "💡 Conseil : Place-la au cœur de ta défense pour régénérer tes Tanks (+20 PV / 4 s).",
	PimentTurbo = "💡 Conseil : Dopage +25 % cadence sur tes plantes voisines et brûle les Zombies Cryo.",
	BambouSniper = "💡 Conseil : Cible prioritairement Soigneurs et Boucliers à longue portée en perçant 2 cibles.",
	TrefleStonks = "💡 Conseil : Génère du BrainCash + +6 $/kill et +18 % Récolte Dorée sur toute sa rangée.",
	OignonPleureur = "💡 Conseil : Onde sonique de recul (CD 5,5 s) idéale pour repousser les charges rapides.",
	DioneeCroqueuse = "💡 Conseil : Gobe instantanément un ennemi blindé au corps-à-corps (mâche 4,5 s).",
	CitrouilleBunker = "💡 Conseil : Protège la plante juste derrière elle avec un bouclier énergétique (140 PV).",
	OrchideeAimant = "💡 Conseil : Aspire les orbes jusqu'à 30 st et arrache marmites, boucliers et miroirs.",
	MaisPopcorn = "💡 Conseil : Un tir sur quatre éclate en zone étourdissante (1,5 s) sur les paquets serrés.",
	AnanasBass = "💡 Conseil : Onde de basses sur 3 lignes qui repousse et interrompt les téléports VR.",
	LotusCristal = "💡 Conseil : Zone de prisme Gel qui ralentit et amplifie tous les dégâts subis (+20 %).",
	BananeGlissade = "💡 Conseil : Dépose une peau devant elle pour faire déraper Béliers Frigo et Perchistes.",
	RafflesiaToxique = "💡 Conseil : Applique Anti-Soin (4 s) pour neutraliser Zombies Infirmiers et Régénérants.",
	DragonfruitOmega = "💡 Conseil : Élite Rebirth 1 à double rafale Brainrot + aura +15 % dégâts sur la case devant.",
}

-- Conditions lisibles des 8 synergies d'organes (affichées dans l'onglet Synergies)
local SYNERGY_RECIPES_HINT: { [string]: string } = {
	PyroCryo = "Condition : Élément ou Pétales Gel + Piment Turbo ou Bomba Brainrot (>= 2 espèces)",
	BioToxique = "Condition : Aloe Docteur + Champi Acide ou Rafflesia Toxique (>= 2 espèces)",
	SniperCrit = "Condition : Bambou Sniper (Pétales/Bras) + Pisto-Sigma ou Cactus TungTung (>= 2 espèces)",
	BunkerEpineux = "Condition : Noix GigaChad + Citrouille Bunker (>= 2 espèces)",
	EcoJackpot = "Condition : Tournesol Skibidi + Trèfle Stonks (>= 2 espèces)",
	ControleSonique = "Condition : Ananas Bass + Oignon Pleureur ou Banane Glissade (>= 2 espèces)",
	AimantCristal = "Condition : Orchidée Aimant + Lotus Cristal (>= 2 espèces)",
	ChaosBrainrot = "Condition : Bomba Brainrot + Dragonfruit Oméga (>= 2 espèces)",
}

local activeCodexTab: CodexTab = "Plants"
local activeThemeCategory: string = "BrainrotCore"

local function sanitizeText(raw: string): string
	local cleaned = string.gsub(raw, "\u{1FAD8}", "")
	cleaned = string.gsub(cleaned, "^%s+", "")
	return cleaned
end

local function isValidThemeCategory(catId: string): boolean
	for _, id in ipairs(CATEGORY_ORDER) do
		if id == catId then
			return true
		end
	end
	return false
end

-- Calcule dynamiquement le nombre total d'entrées attendues si `state.codex.totalEntries` manque
local function computeFallbackTotalEntries(GameConfig: any, GeneticsSystem: any): number
	local plantsCount = if typeof(GameConfig) == "table" and typeof(GameConfig.PLANT_ORDER) == "table"
		then #(GameConfig.PLANT_ORDER :: { any })
		else 21
	local catsCount = if typeof(GameConfig) == "table"
			and typeof(GameConfig.AESTHETIC_CATEGORIES_V1) == "table"
		then #(GameConfig.AESTHETIC_CATEGORIES_V1 :: { any })
		else 4
	local recipeCount = if typeof(GeneticsSystem) == "table"
			and typeof(GeneticsSystem.GetAllSpecialRecipes) == "function"
		then #GeneticsSystem.GetAllSpecialRecipes()
		else 6
	return (catsCount * plantsCount) + 4 + 4 + recipeCount
end

local function readCodexData(state: any, fallbackTotal: number): CodexData
	local rawCodex = if typeof(state) == "table" then state.codex else nil
	local c: { [string]: any } = if typeof(rawCodex) == "table" then rawCodex :: { [string]: any } else {}
	return {
		discoveredTotal = if typeof(c.discoveredTotal) == "number" then c.discoveredTotal :: number else 0,
		totalEntries = if typeof(c.totalEntries) == "number" then c.totalEntries :: number else fallbackTotal,
		completionPct = if typeof(c.completionPct) == "number" then c.completionPct :: number else 0,
		cashBonusPct = if typeof(c.cashBonusPct) == "number" then c.cashBonusPct :: number else 0,
		nextMilestonePct = if typeof(c.nextMilestonePct) == "number" then c.nextMilestonePct :: number else nil,
		categorySpecies = if typeof(c.categorySpecies) == "table"
			then c.categorySpecies :: { [string]: boolean }
			else {},
		categoryCounts = if typeof(c.categoryCounts) == "table" then c.categoryCounts :: { [string]: number } else {},
		elements = if typeof(c.elements) == "table" then c.elements :: { [string]: boolean } else {},
		traits = if typeof(c.traits) == "table" then c.traits :: { [string]: boolean } else {},
		unlockedTitles = if typeof(c.unlockedTitles) == "table" then c.unlockedTitles :: { [string]: boolean } else {},
		titleLabels = if typeof(c.titleLabels) == "table" then c.titleLabels :: { [string]: string } else {},
		activeTitle = if typeof(c.activeTitle) == "string" and (c.activeTitle :: string) ~= ""
			then c.activeTitle :: string
			else nil,
		activeTitleId = if typeof(c.activeTitleId) == "string" and (c.activeTitleId :: string) ~= ""
			then c.activeTitleId :: string
			else nil,
	}
end

-- Construit la liste ordonnée dynamique des zombies depuis `GameConfig.ZOMBIES`
local function getOrderedZombieIds(GameConfig: any): { string }
	local zombiesTable: { [string]: any } = if typeof(GameConfig) == "table"
			and typeof(GameConfig.ZOMBIES) == "table"
		then GameConfig.ZOMBIES
		else {}
	local out: { string } = {}
	local seen: { [string]: boolean } = {}

	local customOrder = if typeof(GameConfig) == "table" and typeof(GameConfig.ZOMBIE_ORDER) == "table"
		then GameConfig.ZOMBIE_ORDER :: { string }
		else CANONICAL_ZOMBIE_ORDER

	for _, zId in ipairs(customOrder) do
		if zombiesTable[zId] ~= nil and not seen[zId] then
			seen[zId] = true
			table.insert(out, zId)
		end
	end

	local extras: { string } = {}
	for zId in pairs(zombiesTable) do
		if type(zId) == "string" and not seen[zId] then
			seen[zId] = true
			table.insert(extras, zId)
		end
	end
	table.sort(extras)
	for _, zId in ipairs(extras) do
		table.insert(out, zId)
	end
	return out
end

-- Construit la liste ordonnée dynamique des herbes depuis `GameConfig.WEED_TYPES`
local function getOrderedWeedIds(GameConfig: any): { string }
	local weedsTable: { [string]: any } = if typeof(GameConfig) == "table"
			and typeof(GameConfig.WEED_TYPES) == "table"
		then GameConfig.WEED_TYPES
		else {}
	local out: { string } = {}
	local seen: { [string]: boolean } = {}

	local customOrder = if typeof(GameConfig) == "table" and typeof(GameConfig.WEED_ORDER) == "table"
		then GameConfig.WEED_ORDER :: { string }
		else CANONICAL_WEED_ORDER

	for _, wId in ipairs(customOrder) do
		if weedsTable[wId] ~= nil and not seen[wId] then
			seen[wId] = true
			table.insert(out, wId)
		end
	end

	local extras: { string } = {}
	for wId in pairs(weedsTable) do
		if type(wId) == "string" and not seen[wId] then
			seen[wId] = true
			table.insert(extras, wId)
		end
	end
	table.sort(extras)
	for _, wId in ipairs(extras) do
		table.insert(out, wId)
	end
	return out
end

-- Décrit les récompenses spéciales d'une herbe criarde (`PLAN_10`)
local function formatWeedMechanicsLine(cfg: { [string]: any }): string
	local parts: { string } = {}
	local reward = math.round(tonumber(cfg.cashReward or cfg.reward) or 5)
	local organPct = math.round((tonumber(cfg.organPartChance or cfg.organChance) or 0) * 100)
	local holdSec = tonumber(cfg.holdDuration) or 0.35
	table.insert(parts, string.format("💰 +%d $ • ⚙️ %d%% • ⏱️ %.2fs", reward, organPct, holdSec))

	if (tonumber(cfg.guaranteedDew) or 0) > 0 then
		table.insert(parts, "💧 Rosée garantie")
	elseif (tonumber(cfg.dewChance) or 0) > 0 then
		table.insert(parts, string.format("💧 %d%% Rosée", math.round((tonumber(cfg.dewChance) or 0) * 100)))
	end
	if (tonumber(cfg.compostChance) or 0) > 0 then
		table.insert(parts, string.format("🌱 %d%% Compost", math.round((tonumber(cfg.compostChance) or 0) * 100)))
	end
	if (tonumber(cfg.fertilizerChance) or 0) > 0 then
		table.insert(parts, string.format("✨ %d%% Engrais", math.round((tonumber(cfg.fertilizerChance) or 0) * 100)))
	end
	if (tonumber(cfg.dnaFragments) or 0) > 0 then
		table.insert(parts, string.format("🧬 +%d Frag. ADN", math.floor(tonumber(cfg.dnaFragments) or 1)))
	end
	if (tonumber(cfg.capsuleFragments) or 0) > 0 then
		table.insert(parts, string.format("🎁 +%d Frag. Capsule", math.floor(tonumber(cfg.capsuleFragments) or 1)))
	end
	if (tonumber(cfg.speedBuffPct) or 0) > 0 then
		table.insert(
			parts,
			string.format("😂 +%d%% Vitesse Hub", math.round((tonumber(cfg.speedBuffPct) or 0) * 100))
		)
	end
	if (tonumber(cfg.fireRateBuffPct) or 0) > 0 then
		table.insert(
			parts,
			string.format("😡 +%d%% Cadence (vague suiv.)", math.round((tonumber(cfg.fireRateBuffPct) or 0) * 100))
		)
	end
	if (tonumber(cfg.questPullCount) or 1) > 1 then
		table.insert(parts, string.format("📜 ×%d Quête", math.floor(tonumber(cfg.questPullCount) or 2)))
	end
	return table.concat(parts, " • ")
end

function CodexUI.Init(ctx: ClientContext): CodexController
	activeCodexTab = "Plants"
	activeThemeCategory = "BrainrotCore"

	local UIHelpers = ctx.UIHelpers
	local UISkinHelper = ctx.UISkinHelper or DefaultUISkinHelper
	local UIThemeAssets = ctx.UIThemeAssets or DefaultUIThemeAssets
	local ThemePalette = PetSimMenuTheme.GetPalette()
	local GW2: GW2Palette = GW2Components.GetPalette(UIThemeAssets)
	local _ = GW2
	local _ = SLOT_SLATE_TINT
	local _ = GOLD_CARD_BODY_INK
	local _ = GOLD_CARD_BADGE_INK
	local _ = GOLD_CARD_GREEN_INK
	local _ = GOLD_CARD_CYAN_INK
	local _ = COLOR_GREEN_STROKE
	local PLANT_TIPS = UIHelpers.PLANT_TIPS
	local ZOMBIE_MUTATION_COUNTERS = UIHelpers.ZOMBIE_MUTATION_COUNTERS
	local ELEMENT_CODEX_INFO = UIHelpers.ELEMENT_CODEX_INFO
	local TRAIT_CODEX_INFO = UIHelpers.TRAIT_CODEX_INFO
	local GENE_CODEX_INFO = UIHelpers.GENE_CODEX_INFO
	local addCorner = UIHelpers.addCorner
	local addStroke = UIHelpers.addStroke
	local addPadding = UIHelpers.addPadding

	local panelTrove = Trove.new()
	local isSmallViewport = false

	local function addTextStroke(label: TextLabel, color: Color3, thickness: number, transparency: number): UIStroke
		return PetSimMenuTheme.AddTextStroke(label, color, thickness, transparency)
	end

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
		lbl.Size = UDim2.fromScale(0.90, 0.74)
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
	local CodexPanel = Instance.new("Frame")
	CodexPanel.Name = "CodexPanel"
	CodexPanel.AnchorPoint = Vector2.new(0.5, 0.5)
	CodexPanel.Position = UDim2.fromScale(0.5, 0.5)
	CodexPanel.Size = UDim2.fromScale(0.84, 0.80)
	CodexPanel.BackgroundColor3 = ThemePalette.WindowTop
	CodexPanel.BackgroundTransparency = 0
	CodexPanel.ClipsDescendants = false
	CodexPanel.Visible = false
	CodexPanel.ZIndex = 20
	CodexPanel.Parent = ctx.ScreenGui
	PetSimMenuTheme.ApplyPanelFrame(CodexPanel, { isCompact = false, cornerRadius = 18, strokeThickness = 3.5 })

	local CodexSizeConstraint = Instance.new("UISizeConstraint")
	CodexSizeConstraint.MaxSize = Vector2.new(920, 610)
	CodexSizeConstraint.MinSize = Vector2.new(300, 256)
	CodexSizeConstraint.Parent = CodexPanel

	-- ========================================================================
	-- SECTION 2 : RUBAN TITRE BOMBÉ « PURPLE » & BOUTON `X` ENCASTRÉ
	-- ========================================================================
	local CodexHeader = Instance.new("Frame")
	CodexHeader.Name = "CodexHeader"
	CodexHeader.AnchorPoint = Vector2.new(0.5, 0)
	CodexHeader.Position = UDim2.new(0.5, 0, 0, -6)
	CodexHeader.Size = UDim2.new(0.42, 0, 0, 48)
	CodexHeader.BackgroundColor3 = ThemePalette.WindowTop
	CodexHeader.ZIndex = 24
	CodexHeader.Parent = CodexPanel

	local HeaderSizeConstraint = Instance.new("UISizeConstraint")
	HeaderSizeConstraint.MinSize = Vector2.new(140, 24)
	HeaderSizeConstraint.MaxSize = Vector2.new(300, 50)
	HeaderSizeConstraint.Parent = CodexHeader

	local CodexTitle = Instance.new("TextLabel")
	CodexTitle.Name = "CodexTitle"
	CodexTitle.BackgroundTransparency = 1
	CodexTitle.AnchorPoint = Vector2.new(0.5, 0.5)
	CodexTitle.Position = UDim2.fromScale(0.5, 0.5)
	CodexTitle.Size = UDim2.fromScale(0.84, 0.68)
	CodexTitle.Font = Enum.Font.GothamBlack
	CodexTitle.TextScaled = true
	CodexTitle.TextXAlignment = Enum.TextXAlignment.Center
	CodexTitle.TextColor3 = ThemePalette.TextWhite
	CodexTitle.Text = "CODEX"
	CodexTitle.ZIndex = 26
	CodexTitle.Parent = CodexHeader

	PetSimMenuTheme.ApplyHeaderRibbon(CodexHeader, CodexTitle, "Purple", {
		isCompact = false,
		attachLeaves = true,
		minTextSize = 12,
		maxTextSize = 23,
	})

	local CodexCloseBtn = Instance.new("TextButton")
	CodexCloseBtn.Name = "CodexCloseBtn"
	CodexCloseBtn.AnchorPoint = Vector2.new(1, 0)
	CodexCloseBtn.Position = UDim2.new(1, -14, 0, 12)
	CodexCloseBtn.Size = UDim2.fromOffset(38, 38)
	CodexCloseBtn.ZIndex = 26
	CodexCloseBtn.Parent = CodexPanel
	PetSimMenuTheme.ApplyCloseButton(CodexCloseBtn, false)

	panelTrove:Connect(CodexCloseBtn.MouseButton1Click, function()
		AudioManager.PlayUI("Close")
		ctx.CloseAllPanels()
	end)

	-- ========================================================================
	-- SECTION 3 : BLOC PROGRESSION COLLECTION (Pet Sim 99 pastel)
	-- ========================================================================
	local CodexProgressBar = Instance.new("Frame")
	CodexProgressBar.Name = "CodexProgressBar"
	CodexProgressBar.Position = UDim2.fromOffset(20, 50)
	CodexProgressBar.Size = UDim2.new(1, -40, 0, 68)
	CodexProgressBar.BackgroundColor3 = ThemePalette.InsetBg
	CodexProgressBar.ZIndex = 21
	CodexProgressBar.Parent = CodexPanel
	PetSimMenuTheme.ApplyInsetTray(CodexProgressBar, { cornerRadius = 14, strokeThickness = 2.2 })

	local ProgressContent = Instance.new("Frame")
	ProgressContent.Name = "Content"
	ProgressContent.BackgroundTransparency = 1
	ProgressContent.Size = UDim2.fromScale(1, 1)
	ProgressContent.ZIndex = 22
	ProgressContent.Parent = CodexProgressBar
	local progressPad = addPadding(ProgressContent, 7, 14, 9, 14)

	local ProgressLabel = Instance.new("TextLabel")
	ProgressLabel.Name = "ProgressLabel"
	ProgressLabel.BackgroundTransparency = 1
	ProgressLabel.Position = UDim2.fromOffset(0, 0)
	ProgressLabel.Size = UDim2.new(1, 0, 0, 17)
	ProgressLabel.Font = Enum.Font.GothamBlack
	ProgressLabel.TextSize = 12
	ProgressLabel.TextTruncate = Enum.TextTruncate.AtEnd
	ProgressLabel.TextXAlignment = Enum.TextXAlignment.Left
	ProgressLabel.TextColor3 = ThemePalette.TextDark
	ProgressLabel.Text = "Collection : 0/0 (0%) • Bonus passif : +0% gains"
	ProgressLabel.ZIndex = 23
	ProgressLabel.Parent = ProgressContent

	local EquipGrandTitleBtn = Instance.new("TextButton")
	EquipGrandTitleBtn.Name = "EquipGrandTitleBtn"
	EquipGrandTitleBtn.AnchorPoint = Vector2.new(1, 0)
	EquipGrandTitleBtn.Position = UDim2.new(1, 0, 0, -2)
	EquipGrandTitleBtn.Size = UDim2.fromOffset(146, 20)
	EquipGrandTitleBtn.Visible = false
	EquipGrandTitleBtn.ZIndex = 24
	EquipGrandTitleBtn.Parent = ProgressContent
	local EquipGrandLabel, EquipGrandStroke = attachButtonLabel(EquipGrandTitleBtn, "👑 Grand Botaniste", 9, 11, 27)
	PetSimMenuTheme.ApplyChunkyButton(EquipGrandTitleBtn, "Gold", {
		label = EquipGrandLabel,
		cornerRadius = 8,
		strokeThickness = 2.0,
		enableBounce = true,
	})
	EquipGrandStroke.Enabled = false

	panelTrove:Connect(EquipGrandTitleBtn.MouseButton1Click, function()
		local fallbackTotal = computeFallbackTotalEntries(ctx.GameConfig, ctx.GeneticsSystem)
		local codex = readCodexData(ctx.GetState(), fallbackTotal)
		if codex.unlockedTitles.GrandBotaniste == true and codex.activeTitleId ~= "GrandBotaniste" then
			AudioManager.PlayUI("Click")
			local manageRemote = if ctx.Remotes then ctx.Remotes.ManageCustomSeed else nil
			if manageRemote then
				manageRemote:FireServer("SetCodexTitle", "GrandBotaniste")
			end
		end
	end)

	local ProgressTrack = Instance.new("Frame")
	ProgressTrack.Name = "ProgressTrack"
	ProgressTrack.Position = UDim2.fromOffset(0, 21)
	ProgressTrack.Size = UDim2.new(1, 0, 0, 10)
	ProgressTrack.BackgroundColor3 = ThemePalette.WindowBottom
	ProgressTrack.BorderSizePixel = 0
	ProgressTrack.ClipsDescendants = true
	ProgressTrack.ZIndex = 23
	ProgressTrack.Parent = ProgressContent
	addCorner(ProgressTrack, 6)
	addStroke(ProgressTrack, ThemePalette.InsetBorder, 1.6, 0)

	local ProgressFill = Instance.new("Frame")
	ProgressFill.Name = "ProgressFill"
	ProgressFill.Size = UDim2.fromScale(0, 1)
	ProgressFill.BackgroundColor3 = ThemePalette.GreenAccent
	ProgressFill.BorderSizePixel = 0
	ProgressFill.ZIndex = 24
	ProgressFill.Parent = ProgressTrack
	addCorner(ProgressFill, 6)

	local MilestonesLabel = Instance.new("TextLabel")
	MilestonesLabel.Name = "MilestonesLabel"
	MilestonesLabel.BackgroundTransparency = 1
	MilestonesLabel.Position = UDim2.fromOffset(0, 35)
	MilestonesLabel.Size = UDim2.new(1, 0, 0, 16)
	MilestonesLabel.Font = Enum.Font.GothamBold
	MilestonesLabel.TextSize = 10
	MilestonesLabel.TextTruncate = Enum.TextTruncate.AtEnd
	MilestonesLabel.TextXAlignment = Enum.TextXAlignment.Left
	MilestonesLabel.TextColor3 = ThemePalette.TextBody
	MilestonesLabel.Text = "Paliers : 25% (+3%) • 50% (+5%) • 75% (+10%) • 100% (+15%)"
	MilestonesLabel.ZIndex = 23
	MilestonesLabel.Parent = ProgressContent

	-- ========================================================================
	-- SECTION 4 : BARRE DES 7 ONGLETS GW2 (`Gold` actif / `Slate` inactif)
	-- ========================================================================
	local CodexTabsBar = Instance.new("Frame")
	CodexTabsBar.Name = "CodexTabsBar"
	CodexTabsBar.Position = UDim2.fromOffset(20, 124)
	CodexTabsBar.Size = UDim2.new(1, -40, 0, 36)
	CodexTabsBar.BackgroundTransparency = 1
	CodexTabsBar.ZIndex = 21
	CodexTabsBar.Parent = CodexPanel

	local CodexTabsLayout = Instance.new("UIListLayout")
	CodexTabsLayout.FillDirection = Enum.FillDirection.Horizontal
	CodexTabsLayout.SortOrder = Enum.SortOrder.LayoutOrder
	CodexTabsLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	CodexTabsLayout.Padding = UDim.new(0, 4)
	CodexTabsLayout.Parent = CodexTabsBar

	type TabWidget = {
		key: CodexTab,
		btn: TextButton,
		label: TextLabel,
		stroke: UIStroke,
	}

	local function createCodexTabButton(key: CodexTab, name: string, order: number, text: string): TabWidget
		local btn = Instance.new("TextButton")
		btn.Name = name
		btn.LayoutOrder = order
		btn.Size = UDim2.new(1 / 7, -4, 1, 0)
		btn.BackgroundColor3 = GW2.SlateCard
		btn.AutoButtonColor = false
		btn.ZIndex = 22
		btn.Parent = CodexTabsBar

		local lbl, stroke = attachButtonLabel(btn, text, 8, 12, 25)
		return {
			key = key,
			btn = btn,
			label = lbl,
			stroke = stroke,
		}
	end

	local TabPlants = createCodexTabButton("Plants", "TabPlantsBtn", 1, "Plantes")
	local TabHerbs = createCodexTabButton("Herbs", "TabHerbsBtn", 2, "Herbier")
	local TabZombies = createCodexTabButton("Zombies", "TabZombiesBtn", 3, "Zombies")
	local TabSynergies = createCodexTabButton("Synergies", "TabSynergiesBtn", 4, "Synergies")
	local TabRecipes = createCodexTabButton("Recipes", "TabRecipesBtn", 5, "Recettes")
	local TabGenes = createCodexTabButton("Genes", "TabGenesBtn", 6, "Gènes")
	local TabThemes = createCodexTabButton("Themes", "TabThemesBtn", 7, "Thèmes")
	local ALL_TABS: { TabWidget } = { TabPlants, TabHerbs, TabZombies, TabSynergies, TabRecipes, TabGenes, TabThemes }

	-- ========================================================================
	-- SECTION 5 : CUVE ENCASTRÉE PASTEL & LISTE VIRTUALISÉE + DÉTAIL 3D
	-- ========================================================================
	local CodexScrollTray = Instance.new("Frame")
	CodexScrollTray.Name = "CodexScrollTray"
	CodexScrollTray.Position = UDim2.fromOffset(20, 166)
	CodexScrollTray.Size = UDim2.new(1, -40, 1, -182)
	CodexScrollTray.BackgroundColor3 = ThemePalette.InsetBg
	CodexScrollTray.ZIndex = 21
	CodexScrollTray.Parent = CodexPanel
	PetSimMenuTheme.ApplyInsetTray(CodexScrollTray, { cornerRadius = 14, strokeThickness = 2.2 })

	local CodexScroll = Instance.new("ScrollingFrame")
	CodexScroll.Name = "CodexScroll"
	CodexScroll.Position = UDim2.fromOffset(6, 6)
	CodexScroll.Size = UDim2.new(1, -12, 1, -12)
	CodexScroll.BackgroundTransparency = 1
	CodexScroll.BorderSizePixel = 0
	CodexScroll.ScrollBarThickness = 6
	CodexScroll.ScrollBarImageColor3 = ThemePalette.InsetBorder
	CodexScroll.AutomaticCanvasSize = Enum.AutomaticSize.None
	CodexScroll.CanvasSize = UDim2.fromOffset(0, 0)
	CodexScroll.ZIndex = 22
	CodexScroll.Parent = CodexScrollTray

	-- ------------------------------------------------------------------------
	-- VUE DÉTAIL 3D D'UNE PLANTE (Complète <-> Éclatée via OrganViewportPreview)
	-- ------------------------------------------------------------------------
	local CodexPlantDetailView = Instance.new("Frame")
	CodexPlantDetailView.Name = "CodexPlantDetailView"
	CodexPlantDetailView.Position = UDim2.fromOffset(6, 6)
	CodexPlantDetailView.Size = UDim2.new(1, -12, 1, -12)
	CodexPlantDetailView.BackgroundColor3 = ThemePalette.InsetBg
	CodexPlantDetailView.BackgroundTransparency = 0
	CodexPlantDetailView.BorderSizePixel = 0
	CodexPlantDetailView.Visible = false
	CodexPlantDetailView.ZIndex = 30
	CodexPlantDetailView.Parent = CodexScrollTray
	addCorner(CodexPlantDetailView, 12)

	local DetailHeaderBar = Instance.new("Frame")
	DetailHeaderBar.Name = "DetailHeaderBar"
	DetailHeaderBar.Position = UDim2.fromOffset(0, 0)
	DetailHeaderBar.Size = UDim2.new(1, 0, 0, 32)
	DetailHeaderBar.BackgroundTransparency = 1
	DetailHeaderBar.ZIndex = 31
	DetailHeaderBar.Parent = CodexPlantDetailView

	local BackToPlantsBtn = Instance.new("TextButton")
	BackToPlantsBtn.Name = "BackToPlantsBtn"
	BackToPlantsBtn.Position = UDim2.fromOffset(2, 2)
	BackToPlantsBtn.Size = UDim2.fromOffset(88, 28)
	BackToPlantsBtn.AutoButtonColor = false
	BackToPlantsBtn.ZIndex = 32
	BackToPlantsBtn.Parent = DetailHeaderBar
	local backBtnLbl = attachButtonLabel(BackToPlantsBtn, "← Retour", 9, 12, 35)
	PetSimMenuTheme.ApplyChunkyButton(BackToPlantsBtn, "InactiveTab", {
		label = backBtnLbl,
		cornerRadius = 9,
		strokeThickness = 2.0,
		enableBounce = true,
	})

	local DetailTitleLabel = Instance.new("TextLabel")
	DetailTitleLabel.Name = "DetailTitleLabel"
	DetailTitleLabel.BackgroundTransparency = 1
	DetailTitleLabel.Position = UDim2.fromOffset(96, 2)
	DetailTitleLabel.Size = UDim2.new(1, -248, 0, 28)
	DetailTitleLabel.Font = Enum.Font.GothamBlack
	DetailTitleLabel.TextScaled = true
	DetailTitleLabel.TextXAlignment = Enum.TextXAlignment.Left
	DetailTitleLabel.TextTruncate = Enum.TextTruncate.AtEnd
	DetailTitleLabel.TextColor3 = ThemePalette.TextDark
	DetailTitleLabel.Text = ""
	DetailTitleLabel.ZIndex = 32
	DetailTitleLabel.Parent = DetailHeaderBar
	local detailTitleC = Instance.new("UITextSizeConstraint")
	detailTitleC.MinTextSize = 11
	detailTitleC.MaxTextSize = 17
	detailTitleC.Parent = DetailTitleLabel

	local DetailExplodeBtn = Instance.new("TextButton")
	DetailExplodeBtn.Name = "DetailExplodeBtn"
	DetailExplodeBtn.AnchorPoint = Vector2.new(1, 0)
	DetailExplodeBtn.Position = UDim2.new(1, -50, 0, 2)
	DetailExplodeBtn.Size = UDim2.fromOffset(96, 28)
	DetailExplodeBtn.AutoButtonColor = false
	DetailExplodeBtn.ZIndex = 32
	DetailExplodeBtn.Parent = DetailHeaderBar
	local detailExplodeLbl, detailExplodeStroke = attachButtonLabel(DetailExplodeBtn, "🧩 Éclater", 9, 12, 35)
	PetSimMenuTheme.ApplyChunkyButton(DetailExplodeBtn, "InactiveTab", {
		label = detailExplodeLbl,
		cornerRadius = 9,
		strokeThickness = 2.0,
		enableBounce = true,
	})

	local DetailSpinBtn = Instance.new("TextButton")
	DetailSpinBtn.Name = "DetailSpinBtn"
	DetailSpinBtn.AnchorPoint = Vector2.new(1, 0)
	DetailSpinBtn.Position = UDim2.new(1, -2, 0, 2)
	DetailSpinBtn.Size = UDim2.fromOffset(44, 28)
	DetailSpinBtn.AutoButtonColor = false
	DetailSpinBtn.ZIndex = 32
	DetailSpinBtn.Parent = DetailHeaderBar
	local detailSpinLbl = attachButtonLabel(DetailSpinBtn, "360°", 9, 11, 35)
	PetSimMenuTheme.ApplyChunkyButton(DetailSpinBtn, "Cyan", {
		label = detailSpinLbl,
		cornerRadius = 9,
		strokeThickness = 2.0,
		enableBounce = true,
	})

	local DetailBodyRow = Instance.new("Frame")
	DetailBodyRow.Name = "DetailBodyRow"
	DetailBodyRow.Position = UDim2.fromOffset(0, 36)
	DetailBodyRow.Size = UDim2.new(1, 0, 1, -36)
	DetailBodyRow.BackgroundTransparency = 1
	DetailBodyRow.ZIndex = 31
	DetailBodyRow.Parent = CodexPlantDetailView

	local DetailViewportHost = Instance.new("Frame")
	DetailViewportHost.Name = "DetailViewportHost"
	DetailViewportHost.Position = UDim2.fromScale(0, 0)
	DetailViewportHost.Size = UDim2.new(0.46, -4, 1, 0)
	DetailViewportHost.BackgroundColor3 = ThemePalette.SkyTop
	DetailViewportHost.BorderSizePixel = 0
	DetailViewportHost.ClipsDescendants = true
	DetailViewportHost.ZIndex = 32
	DetailViewportHost.Parent = DetailBodyRow
	addCorner(DetailViewportHost, 12)
	addStroke(DetailViewportHost, ThemePalette.CyanPillBorder, 2.4, 0)

	PetSimMenuTheme.AttachSkySunburst(DetailViewportHost, {
		name = "DetailSkyBackdrop",
		zIndex = 32,
		cornerRadius = 12,
	})

	local DetailInfoCard = Instance.new("Frame")
	DetailInfoCard.Name = "DetailInfoCard"
	DetailInfoCard.AnchorPoint = Vector2.new(1, 0)
	DetailInfoCard.Position = UDim2.fromScale(1, 0)
	DetailInfoCard.Size = UDim2.new(0.54, -4, 1, 0)
	DetailInfoCard.BackgroundColor3 = ThemePalette.CardTop
	DetailInfoCard.BorderSizePixel = 0
	DetailInfoCard.ZIndex = 32
	DetailInfoCard.Parent = DetailBodyRow
	PetSimMenuTheme.ApplyCardStyle(DetailInfoCard, { cornerRadius = 12, strokeThickness = 2.2 })

	local DetailInfoScroll = Instance.new("ScrollingFrame")
	DetailInfoScroll.Name = "DetailInfoScroll"
	DetailInfoScroll.Position = UDim2.fromOffset(8, 6)
	DetailInfoScroll.Size = UDim2.new(1, -16, 1, -12)
	DetailInfoScroll.BackgroundTransparency = 1
	DetailInfoScroll.BorderSizePixel = 0
	DetailInfoScroll.ScrollBarThickness = 4
	DetailInfoScroll.ScrollBarImageColor3 = ThemePalette.InsetBorder
	DetailInfoScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	DetailInfoScroll.CanvasSize = UDim2.fromOffset(0, 0)
	DetailInfoScroll.ZIndex = 33
	DetailInfoScroll.Parent = DetailInfoCard

	local DetailInfoLayout = Instance.new("UIListLayout")
	DetailInfoLayout.SortOrder = Enum.SortOrder.LayoutOrder
	DetailInfoLayout.Padding = UDim.new(0, 6)
	DetailInfoLayout.Parent = DetailInfoScroll

	local DetailBadgeLabel = Instance.new("TextLabel")
	DetailBadgeLabel.LayoutOrder = 1
	DetailBadgeLabel.BackgroundTransparency = 1
	DetailBadgeLabel.Size = UDim2.fromScale(1, 0)
	DetailBadgeLabel.AutomaticSize = Enum.AutomaticSize.Y
	DetailBadgeLabel.Font = Enum.Font.GothamBlack
	DetailBadgeLabel.TextSize = 12
	DetailBadgeLabel.TextWrapped = true
	DetailBadgeLabel.TextXAlignment = Enum.TextXAlignment.Left
	DetailBadgeLabel.TextColor3 = ThemePalette.OrangeText
	DetailBadgeLabel.ZIndex = 34
	DetailBadgeLabel.Parent = DetailInfoScroll

	local DetailDescLabel = Instance.new("TextLabel")
	DetailDescLabel.LayoutOrder = 2
	DetailDescLabel.BackgroundTransparency = 1
	DetailDescLabel.Size = UDim2.fromScale(1, 0)
	DetailDescLabel.AutomaticSize = Enum.AutomaticSize.Y
	DetailDescLabel.Font = Enum.Font.GothamMedium
	DetailDescLabel.TextSize = 12
	DetailDescLabel.TextWrapped = true
	DetailDescLabel.TextXAlignment = Enum.TextXAlignment.Left
	DetailDescLabel.TextColor3 = ThemePalette.TextBody
	DetailDescLabel.ZIndex = 34
	DetailDescLabel.Parent = DetailInfoScroll

	local DetailStatsLabel = Instance.new("TextLabel")
	DetailStatsLabel.LayoutOrder = 3
	DetailStatsLabel.BackgroundTransparency = 1
	DetailStatsLabel.Size = UDim2.fromScale(1, 0)
	DetailStatsLabel.AutomaticSize = Enum.AutomaticSize.Y
	DetailStatsLabel.Font = Enum.Font.GothamBold
	DetailStatsLabel.TextSize = 11
	DetailStatsLabel.TextWrapped = true
	DetailStatsLabel.TextXAlignment = Enum.TextXAlignment.Left
	DetailStatsLabel.TextColor3 = ThemePalette.GreenText
	DetailStatsLabel.ZIndex = 34
	DetailStatsLabel.Parent = DetailInfoScroll

	local DetailOrgansLabel = Instance.new("TextLabel")
	DetailOrgansLabel.LayoutOrder = 4
	DetailOrgansLabel.BackgroundTransparency = 1
	DetailOrgansLabel.Size = UDim2.fromScale(1, 0)
	DetailOrgansLabel.AutomaticSize = Enum.AutomaticSize.Y
	DetailOrgansLabel.Font = Enum.Font.GothamBold
	DetailOrgansLabel.TextSize = 11
	DetailOrgansLabel.TextWrapped = true
	DetailOrgansLabel.TextXAlignment = Enum.TextXAlignment.Left
	DetailOrgansLabel.TextColor3 = ThemePalette.OrangeText
	DetailOrgansLabel.ZIndex = 34
	DetailOrgansLabel.Parent = DetailInfoScroll

	local DetailTipLabel = Instance.new("TextLabel")
	DetailTipLabel.LayoutOrder = 5
	DetailTipLabel.BackgroundTransparency = 1
	DetailTipLabel.Size = UDim2.fromScale(1, 0)
	DetailTipLabel.AutomaticSize = Enum.AutomaticSize.Y
	DetailTipLabel.Font = Enum.Font.GothamBold
	DetailTipLabel.TextSize = 11
	DetailTipLabel.TextWrapped = true
	DetailTipLabel.TextXAlignment = Enum.TextXAlignment.Left
	DetailTipLabel.TextColor3 = ThemePalette.CyanText
	DetailTipLabel.ZIndex = 34
	DetailTipLabel.Parent = DetailInfoScroll

	-- Contrôleur OrganViewportPreview acquis à la demande depuis le pool partagé
	local detailPreview: any = nil

	-- Utilitaire pour synchroniser le style bouton 360°
	local function applyButtonVariantOrResetSpin(btn: TextButton, enabled: boolean)
		local lbl = btn:FindFirstChild("ButtonLabel") :: TextLabel?
		PetSimMenuTheme.ApplyChunkyButton(btn, if enabled then "Cyan" else "InactiveTab", {
			label = lbl,
			cornerRadius = 9,
			strokeThickness = 2.0,
			enableBounce = true,
		})
	end

	local function syncDetailExplodeBtn()
		local isExp = detailPreview ~= nil
			and typeof(detailPreview.IsExploded) == "function"
			and detailPreview.IsExploded()
		detailExplodeLbl.Text = if isExp then "🧩 Assembler" else "🧩 Éclater"
		PetSimMenuTheme.ApplyChunkyButton(DetailExplodeBtn, if isExp then "Gold" else "InactiveTab", {
			label = detailExplodeLbl,
			cornerRadius = 9,
			strokeThickness = 2.0,
			enableBounce = true,
		})
		detailExplodeStroke.Enabled = false
	end

	local function ensureDetailPreview(): any
		if detailPreview and (typeof(detailPreview.IsDestroyed) ~= "function" or not detailPreview.IsDestroyed()) then
			detailPreview.SetParent(DetailViewportHost)
			if typeof(detailPreview.SetStyle) == "function" then
				detailPreview.SetStyle(PetSimMenuTheme.GetViewportStyleOptions())
			end
			detailPreview.SetVisible(true)
			return detailPreview
		end
		local acquired = OrganViewportPreview.Acquire(DetailViewportHost, PetSimMenuTheme.GetViewportStyleOptions())
		if acquired and acquired.Viewport then
			acquired.Viewport.BackgroundTransparency = 1
			acquired.Viewport.ZIndex = 33
			local cam = acquired.Viewport:FindFirstChild("PreviewCamera")
			if cam and cam:IsA("Camera") then
				cam.FieldOfView = 32
			end
		end
		detailPreview = acquired
		return acquired
	end

	local function closePlantDetailView()
		CodexPlantDetailView.Visible = false
		CodexScroll.Visible = true
		if detailPreview then
			if typeof(detailPreview.SetExploded) == "function" then
				detailPreview.SetExploded(false, true)
			end
			if typeof(detailPreview.CancelSequences) == "function" then
				detailPreview.CancelSequences()
			end
			if typeof(detailPreview.Clear) == "function" then
				detailPreview.Clear()
			end
			if typeof(detailPreview.SetVisible) == "function" then
				detailPreview.SetVisible(false)
			end
		end
	end

	local function openPlantDetailView(payload: PlantDetailPayload)
		CodexScroll.Visible = false
		CodexPlantDetailView.Visible = true

		DetailTitleLabel.Text = sanitizeText(payload.title)
		DetailBadgeLabel.Text = sanitizeText(payload.badge)
		DetailBadgeLabel.TextColor3 = payload.badgeColor
		DetailDescLabel.Text = sanitizeText(payload.description)
		DetailStatsLabel.Text = sanitizeText(payload.statsLine)

		local organLines: { string } = {}
		if payload.organs then
			local slotNames = { "Core", "Limbs", "Stem", "Base", "Head", "Hat" }
			local parts: { string } = {}
			for _, slot in ipairs(slotNames) do
				local sp = payload.organs[slot] or payload.primaryId
				local def = UIHelpers.getPlantDef(ctx.GameConfig, sp)
				local shortName = if def and def.name then tostring(def.name) else sp
				table.insert(parts, slot .. ": " .. shortName)
			end
			table.insert(organLines, "🧩 6 Organes : " .. table.concat(parts, " • "))
		else
			table.insert(organLines, "🧩 6 Organes : Pure (" .. payload.primaryId .. ")")
		end

		if payload.synergies and #payload.synergies > 0 then
			local synTexts: { string } = {}
			for _, syn in ipairs(payload.synergies) do
				table.insert(
					synTexts,
					string.format(
						"%s %s (%s)",
						tostring(syn.icon or "✨"),
						tostring(syn.name),
						tostring(syn.bonusLabel or "")
					)
				)
			end
			table.insert(organLines, "✨ Synergies : " .. table.concat(synTexts, " | "))
		end

		if payload.discoveredThemesMap then
			local foundLabels: { string } = {}
			for _, catDef in ipairs(CATEGORY_FILTER_DEFS) do
				local mark = if payload.discoveredThemesMap[catDef.id] then "✅" else "🔒"
				table.insert(foundLabels, mark .. " " .. catDef.shortLabel)
			end
			table.insert(organLines, "🎨 Thèmes : " .. table.concat(foundLabels, " · "))
		end
		DetailOrgansLabel.Text = table.concat(organLines, "\n")

		if payload.tipLine and payload.tipLine ~= "" then
			DetailTipLabel.Visible = true
			DetailTipLabel.Text = sanitizeText(payload.tipLine)
		else
			DetailTipLabel.Visible = false
			DetailTipLabel.Text = ""
		end

		local ctrl = ensureDetailPreview()
		if ctrl then
			ctrl.SetExploded(false, true)
			ctrl.SetSpinEnabled(true)
			ctrl.SetPlant(payload.primaryId, payload.organs, nil, payload.category or "BrainrotCore")
		end
		syncDetailExplodeBtn()
		applyButtonVariantOrResetSpin(DetailSpinBtn, true)
	end

	panelTrove:Connect(BackToPlantsBtn.MouseButton1Click, function()
		AudioManager.PlayUI("Click")
		closePlantDetailView()
	end)

	panelTrove:Connect(DetailExplodeBtn.MouseButton1Click, function()
		local ctrl = ensureDetailPreview()
		if not ctrl or (typeof(ctrl.IsAnimating) == "function" and ctrl.IsAnimating()) then
			return
		end
		AudioManager.PlayUI("Click")
		local currentlyExploded = typeof(ctrl.IsExploded) == "function" and ctrl.IsExploded()
		ctrl.SetExploded(not currentlyExploded, false)
		syncDetailExplodeBtn()
	end)

	panelTrove:Connect(DetailSpinBtn.MouseButton1Click, function()
		local ctrl = ensureDetailPreview()
		if not ctrl then
			return
		end
		AudioManager.PlayUI("Click")
		local nextSpin = not ctrl.IsSpinEnabled()
		ctrl.SetSpinEnabled(nextSpin)
		applyButtonVariantOrResetSpin(DetailSpinBtn, nextSpin)
	end)

	-- ========================================================================
	-- SECTION 6 : POOL DE LIGNES VIRTUALISÉES (HEADER POOL & CARD POOL)
	-- ========================================================================
	type HeaderWidget = {
		frame: Frame,
		bar: Frame,
		title: TextLabel,
		boundIdx: number?,
	}

	type CardWidget = {
		frame: TextButton,
		content: Frame,
		visualSlot: Frame,
		portraitImg: ImageLabel,
		portraitFallback: Frame,
		portraitFallbackTxt: TextLabel,
		cornerTag: TextLabel,
		dualHost: Frame,
		dualAImg: ImageLabel,
		dualAFb: Frame,
		dualAFbTxt: TextLabel,
		dualBImg: ImageLabel,
		dualBFb: Frame,
		dualBFbTxt: TextLabel,
		mysteryBox: Frame,
		elemVisualCircle: Frame,
		elemVisualStroke: UIStroke,
		elemVisualImg: ImageLabel,
		elemVisualFb: Frame,
		elemVisualFbTxt: TextLabel,
		neutralBadge: TextLabel,
		zombieTag: TextLabel,
		textCol: Frame,
		titleLbl: TextLabel,
		badgeLbl: TextLabel,
		metaRow: Frame,
		themePill: Frame,
		elemPill: Frame,
		elemPillStroke: UIStroke,
		elemPillImg: ImageLabel,
		elemPillFb: Frame,
		elemPillFbTxt: TextLabel,
		rarityDiamond: Frame,
		rarityInner: Frame,
		themesRow: Frame,
		themeMinis: { { pill: Frame, lockLbl: TextLabel, defId: string, shortLabel: string } },
		descLbl: TextLabel,
		extraLbl: TextLabel,
		tipLbl: TextLabel,
		inspectHintLbl: TextLabel,
		boundIdx: number?,
		boundDetail: PlantDetailPayload?,
	}

	local headerPool: { HeaderWidget } = {}
	local activeHeaders: { [number]: HeaderWidget } = {}
	local cardPool: { CardWidget } = {}
	local activeCards: { [number]: CardWidget } = {}

	local virtualItems: { VirtualItem } = {}
	local renderVisibleWindow: () -> ()

	-- Met à jour une icône ImageLabel + FallbackBadge sans recréer d'instance (respecte USE_SKIN_ASSETS)
	local function bindIconSlot(
		category: string,
		key: string,
		img: ImageLabel,
		fb: Frame,
		fbTxt: TextLabel,
		dimmed: boolean
	)
		local spec = if typeof(UIThemeAssets.GetIconSpec) == "function"
			then UIThemeAssets.GetIconSpec(category, key)
			else nil
		local skinEnabled = if typeof(UIThemeAssets.IsSkinEnabled) == "function"
			then UIThemeAssets.IsSkinEnabled()
			else UIThemeAssets.USE_SKIN_ASSETS == true
		local rawId = if skinEnabled and typeof(UIThemeAssets.GetRawAssetId) == "function"
			then UIThemeAssets.GetRawAssetId(category, key)
			else ""
		local showImg = skinEnabled and rawId ~= ""

		img.Image = rawId
		img.Visible = showImg
		img.ImageTransparency = if dimmed then 0.45 else 0
		img.ImageColor3 = if dimmed then Color3.fromRGB(130, 148, 170) else Color3.new(1, 1, 1)

		fb.Visible = not showImg
		fb.BackgroundColor3 = if spec then spec.fallbackColor else GW2.SlateHover
		fb.BackgroundTransparency = if dimmed then 0.45 else 0
		fbTxt.Text = if spec then spec.fallbackText else string.upper(string.sub(key, 1, 4))
	end

	local function acquireHeaderWidget(): HeaderWidget
		local recycled = table.remove(headerPool)
		if recycled then
			recycled.frame.Visible = true
			return recycled
		end
		local row = Instance.new("Frame")
		row.Name = "VirtualHeader"
		row.BackgroundTransparency = 1
		row.Size = UDim2.new(1, -6, 0, 24)
		row.ZIndex = 23
		row.Parent = CodexScroll

		local bar = Instance.new("Frame")
		bar.Name = "AccentPill"
		bar.AnchorPoint = Vector2.new(0, 0.5)
		bar.Position = UDim2.fromScale(0, 0.5)
		bar.Size = UDim2.fromOffset(4, 16)
		bar.BorderSizePixel = 0
		bar.ZIndex = 24
		bar.Parent = row
		addCorner(bar, 999)

		local lbl = Instance.new("TextLabel")
		lbl.Name = "Title"
		lbl.BackgroundTransparency = 1
		lbl.Position = UDim2.fromOffset(11, 0)
		lbl.Size = UDim2.new(1, -11, 1, 0)
		lbl.Font = Enum.Font.GothamBlack
		lbl.TextSize = 13
		lbl.TextTruncate = Enum.TextTruncate.AtEnd
		lbl.TextXAlignment = Enum.TextXAlignment.Left
		lbl.ZIndex = 24
		lbl.Parent = row

		return {
			frame = row,
			bar = bar,
			title = lbl,
			boundIdx = nil,
		}
	end

	local function releaseHeaderWidget(w: HeaderWidget)
		w.boundIdx = nil
		w.frame.Visible = false
		table.insert(headerPool, w)
	end

	local function makeIconLayer(
		parent: GuiObject,
		size: UDim2,
		pos: UDim2,
		anchor: Vector2,
		zIdx: number
	): (ImageLabel, Frame, TextLabel)
		local img = Instance.new("ImageLabel")
		img.BackgroundTransparency = 1
		img.BorderSizePixel = 0
		img.AnchorPoint = anchor
		img.Position = pos
		img.Size = size
		img.ScaleType = Enum.ScaleType.Fit
		img.ZIndex = zIdx
		img.Visible = false
		img.Parent = parent

		local fb = Instance.new("Frame")
		fb.AnchorPoint = anchor
		fb.Position = pos
		fb.Size = size
		fb.BorderSizePixel = 0
		fb.ZIndex = zIdx
		fb.Visible = false
		fb.Parent = parent
		addCorner(fb, 8)
		addStroke(fb, Color3.fromRGB(240, 246, 255), 1.4, 0.25)

		local txt = Instance.new("TextLabel")
		txt.BackgroundTransparency = 1
		txt.AnchorPoint = Vector2.new(0.5, 0.5)
		txt.Position = UDim2.fromScale(0.5, 0.5)
		txt.Size = UDim2.fromScale(0.9, 0.72)
		txt.Font = Enum.Font.GothamBlack
		txt.TextScaled = true
		txt.TextColor3 = GW2.TextPrimary
		txt.ZIndex = zIdx + 1
		txt.Parent = fb

		return img, fb, txt
	end

	local function acquireCardWidget(): CardWidget
		local recycled = table.remove(cardPool)
		if recycled then
			recycled.frame.Visible = true
			return recycled
		end

		local card = Instance.new("TextButton")
		card.Name = "VirtualCodexCard"
		card.Size = UDim2.new(1, -6, 0, 100)
		card.BackgroundColor3 = ThemePalette.CardTop
		card.Text = ""
		card.AutoButtonColor = false
		card.ZIndex = 23
		card.Parent = CodexScroll
		PetSimMenuTheme.ApplyCardStyle(card, { cornerRadius = 12, strokeThickness = 2.4 })

		local content = Instance.new("Frame")
		content.Name = "Content"
		content.BackgroundTransparency = 1
		content.Size = UDim2.fromScale(1, 1)
		content.ZIndex = 24
		content.Parent = card
		addPadding(content, 8, 12, 8, 12)

		local visualSlot = Instance.new("Frame")
		visualSlot.Name = "VisualSlot"
		visualSlot.Position = UDim2.new(0, 0, 0, 0)
		visualSlot.Size = UDim2.fromOffset(68, 68)
		visualSlot.BackgroundColor3 = ThemePalette.InsetBg
		visualSlot.BackgroundTransparency = 0
		visualSlot.ZIndex = 25
		visualSlot.Parent = content
		addCorner(visualSlot, 12)
		addStroke(visualSlot, ThemePalette.InsetBorder, 1.8, 0)

		local portraitImg, portraitFallback, portraitFallbackTxt =
			makeIconLayer(visualSlot, UDim2.fromOffset(60, 60), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5), 26)

		local cornerTag = Instance.new("TextLabel")
		cornerTag.Name = "CornerTag"
		cornerTag.BackgroundTransparency = 1
		cornerTag.AnchorPoint = Vector2.new(1, 0)
		cornerTag.Position = UDim2.new(1, -2, 0, 1)
		cornerTag.Size = UDim2.fromOffset(18, 18)
		cornerTag.Font = Enum.Font.GothamBlack
		cornerTag.TextSize = 13
		cornerTag.TextColor3 = GW2.GoldText
		cornerTag.Visible = false
		cornerTag.ZIndex = 28
		cornerTag.Parent = visualSlot
		addTextStroke(cornerTag, GW2.InkOutline, 1.5, 0.1)

		local dualHost = Instance.new("Frame")
		dualHost.Name = "DualHost"
		dualHost.BackgroundTransparency = 1
		dualHost.Size = UDim2.fromScale(1, 1)
		dualHost.Visible = false
		dualHost.ZIndex = 26
		dualHost.Parent = visualSlot

		local dualAImg, dualAFb, dualAFbTxt =
			makeIconLayer(dualHost, UDim2.fromOffset(34, 34), UDim2.new(0, 20, 0.5, 0), Vector2.new(0.5, 0.5), 26)
		local dualBImg, dualBFb, dualBFbTxt =
			makeIconLayer(dualHost, UDim2.fromOffset(34, 34), UDim2.new(1, -20, 0.5, 0), Vector2.new(0.5, 0.5), 27)
		local crossLbl = Instance.new("TextLabel")
		crossLbl.BackgroundTransparency = 1
		crossLbl.AnchorPoint = Vector2.new(0.5, 0.5)
		crossLbl.Position = UDim2.fromScale(0.5, 0.5)
		crossLbl.Size = UDim2.fromOffset(16, 16)
		crossLbl.Font = Enum.Font.GothamBlack
		crossLbl.TextSize = 13
		crossLbl.TextColor3 = GW2.GoldText
		crossLbl.Text = "×"
		crossLbl.ZIndex = 28
		crossLbl.Parent = dualHost
		addTextStroke(crossLbl, GW2.InkOutline, 1.6, 0.1)

		local mysteryBox = Instance.new("Frame")
		mysteryBox.Name = "MysteryBox"
		mysteryBox.Size = UDim2.fromScale(1, 1)
		mysteryBox.BackgroundColor3 = COLOR_MYSTERY_BG
		mysteryBox.BorderSizePixel = 0
		mysteryBox.Visible = false
		mysteryBox.ZIndex = 26
		mysteryBox.Parent = visualSlot
		addCorner(mysteryBox, 10)
		addStroke(mysteryBox, COLOR_MYSTERY_STROKE, 1.6, 0.1)
		local qLbl = Instance.new("TextLabel")
		qLbl.BackgroundTransparency = 1
		qLbl.Size = UDim2.fromScale(1, 1)
		qLbl.Font = Enum.Font.GothamBlack
		qLbl.TextSize = 22
		qLbl.TextColor3 = GW2.TextPrimary
		qLbl.Text = "???"
		qLbl.ZIndex = 27
		qLbl.Parent = mysteryBox
		addTextStroke(qLbl, GW2.InkOutline, 1.8, 0.1)

		local elemVisualCircle = Instance.new("Frame")
		elemVisualCircle.AnchorPoint = Vector2.new(0.5, 0.5)
		elemVisualCircle.Position = UDim2.fromScale(0.5, 0.5)
		elemVisualCircle.Size = UDim2.fromOffset(50, 50)
		elemVisualCircle.BackgroundColor3 = Color3.fromRGB(16, 20, 32)
		elemVisualCircle.BackgroundTransparency = 0.14
		elemVisualCircle.Visible = false
		elemVisualCircle.ZIndex = 26
		elemVisualCircle.Parent = visualSlot
		addCorner(elemVisualCircle, 999)
		local elemVisualStroke = addStroke(elemVisualCircle, GW2.SteelMid, 1.8, 0.08)
		local elemVisualImg, elemVisualFb, elemVisualFbTxt = makeIconLayer(
			elemVisualCircle,
			UDim2.fromScale(0.76, 0.76),
			UDim2.fromScale(0.5, 0.5),
			Vector2.new(0.5, 0.5),
			27
		)

		local neutralBadge = Instance.new("TextLabel")
		neutralBadge.BackgroundTransparency = 1
		neutralBadge.Size = UDim2.fromScale(1, 1)
		neutralBadge.Font = Enum.Font.GothamBlack
		neutralBadge.TextSize = 13
		neutralBadge.TextColor3 = ThemePalette.TextBody
		neutralBadge.Text = "BASE"
		neutralBadge.Visible = false
		neutralBadge.ZIndex = 26
		neutralBadge.Parent = visualSlot

		local zombieTag = Instance.new("TextLabel")
		zombieTag.BackgroundTransparency = 1
		zombieTag.Size = UDim2.fromScale(0.86, 0.86)
		zombieTag.Position = UDim2.fromScale(0.5, 0.5)
		zombieTag.AnchorPoint = Vector2.new(0.5, 0.5)
		zombieTag.Font = Enum.Font.GothamBlack
		zombieTag.TextScaled = true
		zombieTag.TextColor3 = GW2.TextPrimary
		zombieTag.Visible = false
		zombieTag.ZIndex = 26
		zombieTag.Parent = visualSlot
		addTextStroke(zombieTag, GW2.InkOutline, 1.6, 0.12)
		local zc = Instance.new("UITextSizeConstraint")
		zc.MinTextSize = 10
		zc.MaxTextSize = 16
		zc.Parent = zombieTag

		local textCol = Instance.new("Frame")
		textCol.Name = "TextColumn"
		textCol.BackgroundTransparency = 1
		textCol.Position = UDim2.fromOffset(78, 0)
		textCol.Size = UDim2.new(1, -78, 1, 0)
		textCol.ZIndex = 25
		textCol.Parent = content

		local innerLayout = Instance.new("UIListLayout")
		innerLayout.SortOrder = Enum.SortOrder.LayoutOrder
		innerLayout.Padding = UDim.new(0, 3)
		innerLayout.Parent = textCol

		local topRow = Instance.new("Frame")
		topRow.LayoutOrder = 1
		topRow.BackgroundTransparency = 1
		topRow.Size = UDim2.new(1, 0, 0, 20)
		topRow.ZIndex = 26
		topRow.Parent = textCol

		local titleLbl = Instance.new("TextLabel")
		titleLbl.Name = "Title"
		titleLbl.BackgroundTransparency = 1
		titleLbl.Size = UDim2.new(0.56, -4, 1, 0)
		titleLbl.Font = Enum.Font.GothamBlack
		titleLbl.TextSize = 13
		titleLbl.TextXAlignment = Enum.TextXAlignment.Left
		titleLbl.TextTruncate = Enum.TextTruncate.AtEnd
		titleLbl.TextColor3 = ThemePalette.TextDark
		titleLbl.ZIndex = 26
		titleLbl.Parent = topRow

		local badgeLbl = Instance.new("TextLabel")
		badgeLbl.Name = "Badge"
		badgeLbl.BackgroundTransparency = 1
		badgeLbl.AnchorPoint = Vector2.new(1, 0)
		badgeLbl.Position = UDim2.fromScale(1, 0)
		badgeLbl.Size = UDim2.fromScale(0.44, 1)
		badgeLbl.Font = Enum.Font.GothamBlack
		badgeLbl.TextSize = 11
		badgeLbl.TextTruncate = Enum.TextTruncate.AtEnd
		badgeLbl.TextXAlignment = Enum.TextXAlignment.Right
		badgeLbl.TextColor3 = ThemePalette.OrangeText
		badgeLbl.ZIndex = 26
		badgeLbl.Parent = topRow

		local metaRow = Instance.new("Frame")
		metaRow.Name = "MetaRow"
		metaRow.LayoutOrder = 2
		metaRow.BackgroundTransparency = 1
		metaRow.Size = UDim2.new(1, 0, 0, 20)
		metaRow.Visible = false
		metaRow.ZIndex = 26
		metaRow.Parent = textCol

		local metaLayout = Instance.new("UIListLayout")
		metaLayout.FillDirection = Enum.FillDirection.Horizontal
		metaLayout.SortOrder = Enum.SortOrder.LayoutOrder
		metaLayout.VerticalAlignment = Enum.VerticalAlignment.Center
		metaLayout.Padding = UDim.new(0, 6)
		metaLayout.Parent = metaRow

		local themePill = Instance.new("Frame")
		themePill.Name = "ThemePill"
		themePill.LayoutOrder = 1
		themePill.Size = UDim2.fromOffset(112, 20)
		themePill.Visible = false
		themePill.ZIndex = 27
		themePill.Parent = metaRow

		local elemPill = Instance.new("Frame")
		elemPill.Name = "ElemPill"
		elemPill.LayoutOrder = 2
		elemPill.Size = UDim2.fromOffset(20, 20)
		elemPill.BackgroundColor3 = Color3.fromRGB(16, 20, 32)
		elemPill.BackgroundTransparency = 0.14
		elemPill.Visible = false
		elemPill.ZIndex = 27
		elemPill.Parent = metaRow
		addCorner(elemPill, 999)
		local elemPillStroke = addStroke(elemPill, GW2.SteelMid, 1.5, 0.08)
		local elemPillImg, elemPillFb, elemPillFbTxt =
			makeIconLayer(elemPill, UDim2.fromScale(0.76, 0.76), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5), 28)

		local rarityDiamond = Instance.new("Frame")
		rarityDiamond.Name = "RarityDiamond"
		rarityDiamond.LayoutOrder = 3
		rarityDiamond.BackgroundTransparency = 1
		rarityDiamond.Size = UDim2.fromOffset(14, 14)
		rarityDiamond.Visible = false
		rarityDiamond.ZIndex = 27
		rarityDiamond.Parent = metaRow
		local rarityInner = Instance.new("Frame")
		rarityInner.AnchorPoint = Vector2.new(0.5, 0.5)
		rarityInner.Position = UDim2.fromScale(0.5, 0.5)
		rarityInner.Size = UDim2.fromScale(0.68, 0.68)
		rarityInner.Rotation = 45
		rarityInner.BorderSizePixel = 0
		rarityInner.ZIndex = 28
		rarityInner.Parent = rarityDiamond
		addCorner(rarityInner, 2)
		addStroke(rarityInner, Color3.new(1, 1, 1), 1.1, 0.15)

		local inspectHintLbl = Instance.new("TextLabel")
		inspectHintLbl.Name = "InspectHint"
		inspectHintLbl.LayoutOrder = 4
		inspectHintLbl.BackgroundTransparency = 1
		inspectHintLbl.Size = UDim2.fromOffset(78, 18)
		inspectHintLbl.Font = Enum.Font.GothamBlack
		inspectHintLbl.TextSize = 10
		inspectHintLbl.TextColor3 = ThemePalette.CyanText
		inspectHintLbl.Text = "🧩 Vue 3D >"
		inspectHintLbl.Visible = false
		inspectHintLbl.ZIndex = 27
		inspectHintLbl.Parent = metaRow

		local themesRow = Instance.new("Frame")
		themesRow.Name = "ThemesRow"
		themesRow.LayoutOrder = 3
		themesRow.BackgroundTransparency = 1
		themesRow.Size = UDim2.new(1, 0, 0, 20)
		themesRow.Visible = false
		themesRow.ZIndex = 26
		themesRow.Parent = textCol

		local themesLayout = Instance.new("UIListLayout")
		themesLayout.FillDirection = Enum.FillDirection.Horizontal
		themesLayout.SortOrder = Enum.SortOrder.LayoutOrder
		themesLayout.VerticalAlignment = Enum.VerticalAlignment.Center
		themesLayout.Padding = UDim.new(0, 4)
		themesLayout.Parent = themesRow

		local themeMinis: { { pill: Frame, lockLbl: TextLabel, defId: string, shortLabel: string } } = {}
		for idx, def in ipairs(CATEGORY_FILTER_DEFS) do
			local pill = Instance.new("Frame")
			pill.Name = "ThemeMini_" .. def.id
			pill.LayoutOrder = idx
			pill.Size = UDim2.new(0.25, -3, 1, 0)
			pill.BackgroundColor3 = ThemePalette.InsetBg
			pill.ZIndex = 27
			pill.Parent = themesRow
			addCorner(pill, 999)
			addStroke(pill, ThemePalette.InsetBorder, 1.2, 0)

			local lockLbl = Instance.new("TextLabel")
			lockLbl.BackgroundTransparency = 1
			lockLbl.Size = UDim2.fromScale(0.92, 0.9)
			lockLbl.Position = UDim2.fromScale(0.5, 0.5)
			lockLbl.AnchorPoint = Vector2.new(0.5, 0.5)
			lockLbl.Font = Enum.Font.GothamBold
			lockLbl.TextScaled = true
			lockLbl.TextColor3 = ThemePalette.TextMuted
			lockLbl.Text = "🔒 " .. def.shortLabel
			lockLbl.ZIndex = 28
			lockLbl.Parent = pill
			local lc = Instance.new("UITextSizeConstraint")
			lc.MinTextSize = 8
			lc.MaxTextSize = 10
			lc.Parent = lockLbl

			table.insert(themeMinis, {
				pill = pill,
				lockLbl = lockLbl,
				defId = def.id,
				shortLabel = def.shortLabel,
			})
		end

		local descLbl = Instance.new("TextLabel")
		descLbl.Name = "Description"
		descLbl.LayoutOrder = 4
		descLbl.BackgroundTransparency = 1
		descLbl.Size = UDim2.fromScale(1, 0)
		descLbl.AutomaticSize = Enum.AutomaticSize.Y
		descLbl.TextWrapped = true
		descLbl.Font = Enum.Font.GothamMedium
		descLbl.TextSize = 11
		descLbl.TextXAlignment = Enum.TextXAlignment.Left
		descLbl.TextColor3 = ThemePalette.TextBody
		descLbl.ZIndex = 26
		descLbl.Parent = textCol

		local extraLbl = Instance.new("TextLabel")
		extraLbl.Name = "ExtraLine"
		extraLbl.LayoutOrder = 5
		extraLbl.BackgroundTransparency = 1
		extraLbl.Size = UDim2.fromScale(1, 0)
		extraLbl.AutomaticSize = Enum.AutomaticSize.Y
		extraLbl.TextWrapped = true
		extraLbl.Font = Enum.Font.GothamBold
		extraLbl.TextSize = 10
		extraLbl.TextXAlignment = Enum.TextXAlignment.Left
		extraLbl.TextColor3 = ThemePalette.GreenText
		extraLbl.Visible = false
		extraLbl.ZIndex = 26
		extraLbl.Parent = textCol

		local tipLbl = Instance.new("TextLabel")
		tipLbl.Name = "TipLine"
		tipLbl.LayoutOrder = 6
		tipLbl.BackgroundTransparency = 1
		tipLbl.Size = UDim2.fromScale(1, 0)
		tipLbl.AutomaticSize = Enum.AutomaticSize.Y
		tipLbl.TextWrapped = true
		tipLbl.Font = Enum.Font.GothamMedium
		tipLbl.TextSize = 10
		tipLbl.TextXAlignment = Enum.TextXAlignment.Left
		tipLbl.TextColor3 = ThemePalette.CyanText
		tipLbl.Visible = false
		tipLbl.ZIndex = 26
		tipLbl.Parent = textCol

		local widget: CardWidget = {
			frame = card,
			content = content,
			visualSlot = visualSlot,
			portraitImg = portraitImg,
			portraitFallback = portraitFallback,
			portraitFallbackTxt = portraitFallbackTxt,
			cornerTag = cornerTag,
			dualHost = dualHost,
			dualAImg = dualAImg,
			dualAFb = dualAFb,
			dualAFbTxt = dualAFbTxt,
			dualBImg = dualBImg,
			dualBFb = dualBFb,
			dualBFbTxt = dualBFbTxt,
			mysteryBox = mysteryBox,
			elemVisualCircle = elemVisualCircle,
			elemVisualStroke = elemVisualStroke,
			elemVisualImg = elemVisualImg,
			elemVisualFb = elemVisualFb,
			elemVisualFbTxt = elemVisualFbTxt,
			neutralBadge = neutralBadge,
			zombieTag = zombieTag,
			textCol = textCol,
			titleLbl = titleLbl,
			badgeLbl = badgeLbl,
			metaRow = metaRow,
			themePill = themePill,
			elemPill = elemPill,
			elemPillStroke = elemPillStroke,
			elemPillImg = elemPillImg,
			elemPillFb = elemPillFb,
			elemPillFbTxt = elemPillFbTxt,
			rarityDiamond = rarityDiamond,
			rarityInner = rarityInner,
			themesRow = themesRow,
			themeMinis = themeMinis,
			descLbl = descLbl,
			extraLbl = extraLbl,
			tipLbl = tipLbl,
			inspectHintLbl = inspectHintLbl,
			boundIdx = nil,
			boundDetail = nil,
		}

		panelTrove:Connect(card.MouseButton1Click, function()
			if widget.boundDetail then
				AudioManager.PlayUI("Click")
				openPlantDetailView(widget.boundDetail)
			end
		end)

		return widget
	end

	local function releaseCardWidget(w: CardWidget)
		w.boundIdx = nil
		w.boundDetail = nil
		w.frame.Visible = false
		table.insert(cardPool, w)
	end

	-- Widgets persistants dédiés à l'onglet Thèmes (zéro Destroy au changement d'onglet)
	local ThemeFilterBar = Instance.new("Frame")
	ThemeFilterBar.Name = "CategoryFilterBar"
	ThemeFilterBar.Size = UDim2.new(1, -6, 0, 36)
	ThemeFilterBar.BackgroundTransparency = 1
	ThemeFilterBar.Visible = false
	ThemeFilterBar.ZIndex = 23
	ThemeFilterBar.Parent = CodexScroll

	local filterLayout = Instance.new("UIListLayout")
	filterLayout.FillDirection = Enum.FillDirection.Horizontal
	filterLayout.SortOrder = Enum.SortOrder.LayoutOrder
	filterLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	filterLayout.Padding = UDim.new(0, 6)
	filterLayout.Parent = ThemeFilterBar

	local themeFilterButtons: { { def: { id: string, btnName: string, shortLabel: string }, btn: TextButton, bar: Frame } } =
		{}
	for idx, def in ipairs(CATEGORY_FILTER_DEFS) do
		local btn = Instance.new("TextButton")
		btn.Name = def.btnName
		btn.LayoutOrder = idx
		btn.Size = UDim2.new(0.25, -5, 1, 0)
		btn.Text = ""
		btn.ZIndex = 24
		btn.Parent = ThemeFilterBar

		local activeBar = Instance.new("Frame")
		activeBar.Name = "SelectedIndicator"
		activeBar.AnchorPoint = Vector2.new(0.5, 1)
		activeBar.Position = UDim2.new(0.5, 0, 1, 2)
		activeBar.Size = UDim2.new(0.76, 0, 0, 4)
		activeBar.BackgroundColor3 = GW2.GoldBg
		activeBar.BorderSizePixel = 0
		activeBar.Visible = false
		activeBar.ZIndex = 27
		activeBar.Parent = btn
		addCorner(activeBar, 999)
		addStroke(activeBar, GW2.InkOutline, 1.2, 0.1)

		table.insert(themeFilterButtons, { def = def, btn = btn, bar = activeBar })
	end

	local ThemeSummaryCard = Instance.new("Frame")
	ThemeSummaryCard.Name = "CategorySummaryCard"
	ThemeSummaryCard.Size = UDim2.new(1, -6, 0, 90)
	ThemeSummaryCard.BackgroundColor3 = ThemePalette.CardTop
	ThemeSummaryCard.Visible = false
	ThemeSummaryCard.ZIndex = 23
	ThemeSummaryCard.Parent = CodexScroll
	PetSimMenuTheme.ApplyCardStyle(ThemeSummaryCard, { cornerRadius = 12, strokeThickness = 2.4 })

	local summaryContent = Instance.new("Frame")
	summaryContent.Name = "Content"
	summaryContent.BackgroundTransparency = 1
	summaryContent.Size = UDim2.fromScale(1, 1)
	summaryContent.ZIndex = 24
	summaryContent.Parent = ThemeSummaryCard
	addPadding(summaryContent, 10, 12, 10, 12)

	local summaryBanner = Instance.new("Frame")
	summaryBanner.Name = "ThemeBannerHeader"
	summaryBanner.Size = UDim2.fromOffset(146, 30)
	summaryBanner.ZIndex = 26
	summaryBanner.Parent = summaryContent

	local summaryTitle = Instance.new("TextLabel")
	summaryTitle.Name = "SummaryText"
	summaryTitle.BackgroundTransparency = 1
	summaryTitle.Position = UDim2.fromOffset(156, 0)
	summaryTitle.Size = UDim2.new(1, -156, 0, 30)
	summaryTitle.Font = Enum.Font.GothamBlack
	summaryTitle.TextSize = 12
	summaryTitle.TextTruncate = Enum.TextTruncate.AtEnd
	summaryTitle.TextXAlignment = Enum.TextXAlignment.Left
	summaryTitle.TextColor3 = ThemePalette.TextDark
	summaryTitle.ZIndex = 26
	summaryTitle.Parent = summaryContent

	local EquipTitleBtn = Instance.new("TextButton")
	EquipTitleBtn.Name = "EquipTitleBtn"
	EquipTitleBtn.Position = UDim2.fromOffset(0, 38)
	EquipTitleBtn.Size = UDim2.new(1, 0, 0, 34)
	EquipTitleBtn.AutoButtonColor = false
	EquipTitleBtn.ZIndex = 25
	EquipTitleBtn.Parent = summaryContent
	local equipTitleLbl, equipTitleStroke = attachButtonLabel(EquipTitleBtn, "", 10, 13, 26)
	local equipTitleCanClick = false

	panelTrove:Connect(EquipTitleBtn.MouseButton1Click, function()
		if not equipTitleCanClick then
			return
		end
		AudioManager.PlayUI("Click")
		local manageRemote = if ctx.Remotes then ctx.Remotes.ManageCustomSeed else nil
		if manageRemote then
			manageRemote:FireServer("SetCodexTitle", activeThemeCategory)
		end
	end)

	local V1_1PreviewCard = Instance.new("Frame")
	V1_1PreviewCard.Name = "V1_1ThemesPreviewCard"
	V1_1PreviewCard.Size = UDim2.new(1, -6, 0, 88)
	V1_1PreviewCard.BackgroundColor3 = ThemePalette.CardTop
	V1_1PreviewCard.Visible = false
	V1_1PreviewCard.ZIndex = 23
	V1_1PreviewCard.Parent = CodexScroll
	PetSimMenuTheme.ApplyCardStyle(V1_1PreviewCard, { cornerRadius = 12, strokeThickness = 2.4 })

	local v11Content = Instance.new("Frame")
	v11Content.Name = "Content"
	v11Content.BackgroundTransparency = 1
	v11Content.Size = UDim2.fromScale(1, 1)
	v11Content.ZIndex = 24
	v11Content.Parent = V1_1PreviewCard
	addPadding(v11Content, 10, 12, 10, 12)

	local v11Row = Instance.new("Frame")
	v11Row.BackgroundTransparency = 1
	v11Row.Size = UDim2.new(1, 0, 0, 32)
	v11Row.ZIndex = 25
	v11Row.Parent = v11Content
	local v11RowLayout = Instance.new("UIListLayout")
	v11RowLayout.FillDirection = Enum.FillDirection.Horizontal
	v11RowLayout.SortOrder = Enum.SortOrder.LayoutOrder
	v11RowLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	v11RowLayout.Padding = UDim.new(0, 6)
	v11RowLayout.Parent = v11Row
	for idx, themeKey in ipairs(V1_1_PREVIEW_THEMES) do
		if UIThemeAssets.GetThemeSpec(themeKey) ~= nil then
			local banner = Instance.new("Frame")
			banner.Name = "PreviewBanner_" .. themeKey
			banner.LayoutOrder = idx
			banner.Size = UDim2.new(0.25, -5, 1, 0)
			banner.ZIndex = 26
			banner.Parent = v11Row
			UISkinHelper.ApplyThemeBanner(banner, themeKey, {
				showLabel = true,
				textSize = 11,
			})
		end
	end
	local v11Hint = Instance.new("TextLabel")
	v11Hint.BackgroundTransparency = 1
	v11Hint.Position = UDim2.fromOffset(0, 38)
	v11Hint.Size = UDim2.new(1, 0, 0, 30)
	v11Hint.TextWrapped = true
	v11Hint.Font = Enum.Font.GothamMedium
	v11Hint.TextSize = 11
	v11Hint.TextXAlignment = Enum.TextXAlignment.Left
	v11Hint.TextColor3 = ThemePalette.TextBody
	v11Hint.Text =
		"Ces 4 catégories esthétiques (Vaporwave, Y2K, Kawaii, Steampunk) arriveront en mise à jour V1.1 avec de nouveaux titres exclusifs."
	v11Hint.ZIndex = 25
	v11Hint.Parent = v11Content

	-- ========================================================================
	-- SECTION 7 : LIAISON D'UNE CARTE VIRTUALISÉE
	-- ========================================================================
	local function bindCardToItem(w: CardWidget, idx: number, item: VirtualItem)
		w.boundIdx = idx
		w.boundDetail = item.detailPayload
		w.frame.Name = item.cardName or ("CodexCard_" .. tostring(idx))
		w.frame.Position = UDim2.fromOffset(0, item.yTop)
		w.frame.Size = UDim2.new(1, -6, 0, item.height)

		local isActive = item.isActive == true
		PetSimMenuTheme.ApplyCardStyle(w.frame, {
			isSelected = isActive,
			rarity = item.rarity,
			accentColor = if not isActive and item.accentColor then item.accentColor else nil,
			cornerRadius = 12,
			strokeThickness = if isActive then 3.0 else 2.4,
			showSparkles = false,
		})

		local titleColor = ThemePalette.TextDark
		local descColor = ThemePalette.TextBody
		local badgeColor = if isActive then ThemePalette.OrangeText else (item.badgeColor or ThemePalette.OrangeText)
		local extraColor = item.extraColor or ThemePalette.GreenText
		local tipColor = ThemePalette.CyanText

		-- Réinitialise tous les modes de la vignette gauche
		w.portraitImg.Visible = false
		w.portraitFallback.Visible = false
		w.cornerTag.Visible = false
		w.dualHost.Visible = false
		w.mysteryBox.Visible = false
		w.elemVisualCircle.Visible = false
		w.neutralBadge.Visible = false
		w.zombieTag.Visible = false

		local hasLeftVisual = item.portraitId ~= nil
			or item.dualPortraits ~= nil
			or item.mysterySilhouette == true
			or item.elementVisualId ~= nil
			or item.zombieEmblemTag ~= nil
		w.visualSlot.Visible = hasLeftVisual
		local leftW = if item.dualPortraits then 78 else 68
		w.visualSlot.Size = UDim2.fromOffset(leftW, 68)
		local textOffX = if hasLeftVisual then (leftW + 10) else 0
		w.textCol.Position = UDim2.fromOffset(textOffX, 0)
		w.textCol.Size = UDim2.new(1, -textOffX, 1, 0)

		if item.portraitId then
			bindIconSlot(
				"Portraits",
				item.portraitId,
				w.portraitImg,
				w.portraitFallback,
				w.portraitFallbackTxt,
				item.portraitDimmed == true
			)
			if item.portraitCornerTag and item.portraitCornerTag ~= "" then
				w.cornerTag.Text = item.portraitCornerTag
				w.cornerTag.Visible = true
			end
		elseif item.dualPortraits then
			w.dualHost.Visible = true
			bindIconSlot("Portraits", item.dualPortraits.parentA, w.dualAImg, w.dualAFb, w.dualAFbTxt, false)
			bindIconSlot("Portraits", item.dualPortraits.parentB, w.dualBImg, w.dualBFb, w.dualBFbTxt, false)
		elseif item.mysterySilhouette then
			w.mysteryBox.Visible = true
		elseif item.elementVisualId then
			if item.elementVisualId == "Neutre" then
				w.neutralBadge.Visible = true
			else
				w.elemVisualCircle.Visible = true
				local spec = if typeof(UIThemeAssets.GetIconSpec) == "function"
					then UIThemeAssets.GetIconSpec("Elements", item.elementVisualId)
					else nil
				w.elemVisualStroke.Color = if spec then spec.fallbackColor else GW2.SteelMid
				bindIconSlot(
					"Elements",
					item.elementVisualId,
					w.elemVisualImg,
					w.elemVisualFb,
					w.elemVisualFbTxt,
					false
				)
			end
		elseif item.zombieEmblemTag then
			w.zombieTag.Text = item.zombieEmblemTag
			w.zombieTag.Visible = true
		end

		local hasBadge = item.badge ~= nil and item.badge ~= ""
		w.titleLbl.Size = if hasBadge then UDim2.new(0.56, -4, 1, 0) else UDim2.fromScale(1, 1)
		w.titleLbl.TextColor3 = titleColor
		w.titleLbl.Text = sanitizeText(item.title or "")

		w.badgeLbl.Visible = hasBadge
		if hasBadge then
			w.badgeLbl.TextColor3 = badgeColor
			w.badgeLbl.Text = sanitizeText(item.badge :: string)
		end

		local showTheme = item.themeKey ~= nil and item.themeKey ~= ""
		local showElem = item.elementBadge ~= nil and item.elementBadge ~= "" and item.elementBadge ~= "Neutre"
		local showRarity = item.rarity ~= nil and item.rarity ~= ""
		local showInspect = item.detailPayload ~= nil
		w.metaRow.Visible = showTheme or showElem or showRarity or showInspect

		w.themePill.Visible = showTheme
		if showTheme then
			UISkinHelper.ApplyThemeBanner(w.themePill, item.themeKey :: string, {
				showLabel = true,
				textSize = 10,
			})
		end
		w.elemPill.Visible = showElem
		if showElem then
			local elemKey = item.elementBadge :: string
			local spec = if typeof(UIThemeAssets.GetIconSpec) == "function"
				then UIThemeAssets.GetIconSpec("Elements", elemKey)
				else nil
			w.elemPillStroke.Color = if spec then spec.fallbackColor else GW2.SteelMid
			bindIconSlot("Elements", elemKey, w.elemPillImg, w.elemPillFb, w.elemPillFbTxt, false)
		end
		w.rarityDiamond.Visible = showRarity
		if showRarity then
			w.rarityInner.BackgroundColor3 = UIHelpers.getRarityBadgeColor(ctx.GameConfig, item.rarity :: string)
		end
		w.inspectHintLbl.Visible = showInspect
		w.inspectHintLbl.TextColor3 = if isActive then ThemePalette.OrangeText else ThemePalette.CyanText

		if item.discoveredThemesMap then
			w.themesRow.Visible = true
			for _, mini in ipairs(w.themeMinis) do
				local found = item.discoveredThemesMap[mini.defId] == true
				if found then
					mini.lockLbl.Visible = false
					UISkinHelper.ApplyThemeBanner(mini.pill, mini.defId, {
						text = mini.shortLabel,
						showLabel = true,
						textSize = 10,
					})
				else
					local prevBg = mini.pill:FindFirstChild("__UISkinBg")
					if prevBg and prevBg:IsA("ImageLabel") then
						prevBg.Visible = false
					end
					local prevTxt = mini.pill:FindFirstChild("__UISkinText")
					if prevTxt and prevTxt:IsA("TextLabel") then
						prevTxt.Visible = false
					end
					mini.pill.BackgroundTransparency = 0
					mini.pill.BackgroundColor3 = ThemePalette.InsetBg
					mini.lockLbl.Visible = true
					mini.lockLbl.Text = "🔒 " .. mini.shortLabel
				end
			end
		else
			w.themesRow.Visible = false
		end

		w.descLbl.TextColor3 = descColor
		w.descLbl.Text = sanitizeText(item.description or "")

		if item.extraLine and item.extraLine ~= "" then
			w.extraLbl.Visible = true
			w.extraLbl.TextColor3 = extraColor
			w.extraLbl.Text = sanitizeText(item.extraLine)
		else
			w.extraLbl.Visible = false
		end

		if item.tipLine and item.tipLine ~= "" then
			w.tipLbl.Visible = true
			w.tipLbl.TextColor3 = tipColor
			w.tipLbl.Text = sanitizeText(item.tipLine)
		else
			w.tipLbl.Visible = false
		end
	end

	-- Recalcule et recycle uniquement les lignes visibles dans la fenêtre du ScrollingFrame
	renderVisibleWindow = function()
		local canvasY = CodexScroll.CanvasPosition.Y
		local viewH = math.max(180, CodexScroll.AbsoluteSize.Y)
		local minY = canvasY - 110
		local maxY = canvasY + viewH + 130

		local neededHeaders: { [number]: boolean } = {}
		local neededCards: { [number]: boolean } = {}
		local showThemeFilter = false
		local showThemeSummary = false
		local showV11Preview = false

		for idx, item in ipairs(virtualItems) do
			local itemBottom = item.yTop + item.height
			if itemBottom >= minY and item.yTop <= maxY then
				if item.kind == "Header" then
					neededHeaders[idx] = true
				elseif item.kind == "Card" then
					neededCards[idx] = true
				elseif item.kind == "ThemeFilter" then
					showThemeFilter = true
					ThemeFilterBar.Position = UDim2.fromOffset(0, item.yTop)
				elseif item.kind == "ThemeSummary" then
					showThemeSummary = true
					ThemeSummaryCard.Position = UDim2.fromOffset(0, item.yTop)
				elseif item.kind == "V1_1Preview" then
					showV11Preview = true
					V1_1PreviewCard.Position = UDim2.fromOffset(0, item.yTop)
				end
			end
		end

		ThemeFilterBar.Visible = showThemeFilter
		ThemeSummaryCard.Visible = showThemeSummary
		V1_1PreviewCard.Visible = showV11Preview

		for idx, hw in pairs(activeHeaders) do
			if not neededHeaders[idx] then
				activeHeaders[idx] = nil
				releaseHeaderWidget(hw)
			end
		end
		for idx, cw in pairs(activeCards) do
			if not neededCards[idx] then
				activeCards[idx] = nil
				releaseCardWidget(cw)
			end
		end

		for idx in pairs(neededHeaders) do
			if not activeHeaders[idx] then
				local item = virtualItems[idx]
				local hw = acquireHeaderWidget()
				hw.boundIdx = idx
				hw.frame.Position = UDim2.fromOffset(0, item.yTop)
				hw.bar.BackgroundColor3 = item.accentColor or ThemePalette.OrangeText
				hw.title.TextColor3 = item.accentColor or ThemePalette.OrangeText
				hw.title.Text = sanitizeText(item.title or "")
				activeHeaders[idx] = hw
			end
		end

		for idx in pairs(neededCards) do
			if not activeCards[idx] then
				local item = virtualItems[idx]
				local cw = acquireCardWidget()
				bindCardToItem(cw, idx, item)
				activeCards[idx] = cw
			end
		end
	end

	-- Estime une hauteur sûre sans coupure ni chevauchement pour la virtualisation
	local function estimateCardHeight(item: VirtualItem): number
		local availWidth = math.max(260, CodexScroll.AbsoluteSize.X - 96)
		local charsPerLine = math.max(24, math.floor(availWidth / 6.3))
		local h = 24 + 14 -- TopRow + padding haut/bas

		local hasMeta = (item.themeKey ~= nil and item.themeKey ~= "")
			or (item.elementBadge ~= nil and item.elementBadge ~= "" and item.elementBadge ~= "Neutre")
			or (item.rarity ~= nil and item.rarity ~= "")
			or (item.detailPayload ~= nil)
		if hasMeta then
			h += 23
		end
		if item.discoveredThemesMap then
			h += 23
		end

		local descLen = #(item.description or "")
		local descLines = math.max(1, math.ceil(descLen / charsPerLine))
		h += descLines * 14 + 4

		if item.extraLine and item.extraLine ~= "" then
			local extraLines = math.max(1, math.ceil(#item.extraLine / charsPerLine))
			h += extraLines * 13 + 3
		end
		if item.tipLine and item.tipLine ~= "" then
			local tipLines = math.max(1, math.ceil(#item.tipLine / charsPerLine))
			h += tipLines * 13 + 3
		end

		return math.max(92, h)
	end

	local function updateCodexTabStyles()
		for _, item in ipairs(ALL_TABS) do
			local selected = (item.key == activeCodexTab)
			PetSimMenuTheme.ApplyChunkyButton(item.btn, if selected then "Gold" else "InactiveTab", {
				label = item.label,
				cornerRadius = 10,
				strokeThickness = if selected then 2.4 else 2.0,
				enableBounce = true,
			})
			item.label.Font = if selected then Enum.Font.GothamBlack else Enum.Font.GothamBold
			item.stroke.Enabled = false
		end
	end

	local function applyResponsiveCodexLayout()
		local cam = Workspace.CurrentCamera
		local vpY = if cam and cam.ViewportSize.Y > 0 then cam.ViewportSize.Y else ctx.ScreenGui.AbsoluteSize.Y
		local guiH = ctx.ScreenGui.AbsoluteSize.Y
		local isUltraCompact = (vpY > 0 and vpY < 390) or (guiH > 0 and guiH <= 290)
		isSmallViewport = (vpY > 0 and vpY < 450) or (guiH > 0 and guiH <= 320)
		local isLargeDesktop = vpY >= 1300
		local closeSz = if isUltraCompact then 36 elseif isSmallViewport then 44 else 40

		if isSmallViewport then
			CodexPanel.Size = UDim2.fromScale(0.95, 0.96)
			CodexSizeConstraint.MinSize = Vector2.new(300, 256)
			CodexSizeConstraint.MaxSize = Vector2.new(920, 610)
			CodexHeader.Position = UDim2.new(0.5, 0, 0, 4)
			CodexHeader.Size = UDim2.new(0.40, 0, 0, if isUltraCompact then 30 else 34)
			CodexCloseBtn.Size = UDim2.fromOffset(closeSz, closeSz)
			CodexCloseBtn.Position = UDim2.new(1, -10, 0, 4)

			local progY = if isUltraCompact then 44 else 52
			local progH = if isUltraCompact then 36 else 38
			CodexProgressBar.Position = UDim2.fromOffset(12, progY)
			CodexProgressBar.Size = UDim2.new(1, -24, 0, progH)
			progressPad.PaddingTop = UDim.new(0, 4)
			progressPad.PaddingBottom = UDim.new(0, 4)
			progressPad.PaddingLeft = UDim.new(0, 10)
			progressPad.PaddingRight = UDim.new(0, 10)
			ProgressLabel.Size = UDim2.new(1, 0, 0, 16)
			ProgressLabel.TextSize = 12
			ProgressTrack.Position = UDim2.fromOffset(0, 19)
			ProgressTrack.Size = UDim2.new(1, 0, 0, 7)
			MilestonesLabel.Visible = false

			local tabsY = progY + progH + 4
			local tabsH = if isUltraCompact then 28 else 32
			CodexTabsBar.Position = UDim2.fromOffset(12, tabsY)
			CodexTabsBar.Size = UDim2.new(1, -24, 0, tabsH)
			local trayY = tabsY + tabsH + 4
			CodexScrollTray.Position = UDim2.fromOffset(12, trayY)
			CodexScrollTray.Size = UDim2.new(1, -24, 1, -(trayY + 10))

			DetailHeaderBar.Size = UDim2.new(1, 0, 0, 26)
			BackToPlantsBtn.Size = UDim2.fromOffset(72, 22)
			DetailTitleLabel.Position = UDim2.fromOffset(78, 2)
			DetailTitleLabel.Size = UDim2.new(1, -206, 0, 22)
			DetailExplodeBtn.Position = UDim2.new(1, -44, 0, 2)
			DetailExplodeBtn.Size = UDim2.fromOffset(80, 22)
			DetailSpinBtn.Position = UDim2.new(1, -2, 0, 2)
			DetailSpinBtn.Size = UDim2.fromOffset(38, 22)
			DetailBodyRow.Position = UDim2.fromOffset(0, 28)
			DetailBodyRow.Size = UDim2.new(1, 0, 1, -28)
		else
			CodexPanel.Size = UDim2.fromScale(0.84, 0.80)
			CodexSizeConstraint.MinSize = Vector2.new(320, 300)
			CodexSizeConstraint.MaxSize = if isLargeDesktop then Vector2.new(1100, 740) else Vector2.new(920, 610)
			CodexHeader.Position = UDim2.new(0.5, 0, 0, -6)
			CodexHeader.Size = UDim2.new(0.42, 0, 0, 48)
			CodexCloseBtn.Size = UDim2.fromOffset(closeSz, closeSz)
			CodexCloseBtn.Position = UDim2.new(1, -14, 0, 12)

			CodexProgressBar.Position = UDim2.fromOffset(20, 56)
			CodexProgressBar.Size = UDim2.new(1, -40, 0, 68)
			progressPad.PaddingTop = UDim.new(0, 7)
			progressPad.PaddingBottom = UDim.new(0, 9)
			progressPad.PaddingLeft = UDim.new(0, 14)
			progressPad.PaddingRight = UDim.new(0, 14)
			ProgressLabel.Size = UDim2.new(1, 0, 0, 17)
			ProgressLabel.TextSize = 12
			ProgressTrack.Position = UDim2.fromOffset(0, 21)
			ProgressTrack.Size = UDim2.new(1, 0, 0, 10)
			MilestonesLabel.Visible = true

			CodexTabsBar.Position = UDim2.fromOffset(20, 130)
			CodexTabsBar.Size = UDim2.new(1, -40, 0, 36)
			CodexScrollTray.Position = UDim2.fromOffset(20, 172)
			CodexScrollTray.Size = UDim2.new(1, -40, 1, -188)

			DetailHeaderBar.Size = UDim2.new(1, 0, 0, 32)
			BackToPlantsBtn.Size = UDim2.fromOffset(88, 28)
			DetailTitleLabel.Position = UDim2.fromOffset(96, 2)
			DetailTitleLabel.Size = UDim2.new(1, -248, 0, 28)
			DetailExplodeBtn.Position = UDim2.new(1, -50, 0, 2)
			DetailExplodeBtn.Size = UDim2.fromOffset(96, 28)
			DetailSpinBtn.Position = UDim2.new(1, -2, 0, 2)
			DetailSpinBtn.Size = UDim2.fromOffset(44, 28)
			DetailBodyRow.Position = UDim2.fromOffset(0, 36)
			DetailBodyRow.Size = UDim2.new(1, 0, 1, -36)
		end
	end

	-- ========================================================================
	-- SECTION 8 : CONSTRUCTION DES DONNÉES VIRTUALISÉES PAR ONGLET
	-- ========================================================================
	local function refreshCodexPanel()
		applyResponsiveCodexLayout()

		local state = ctx.GetState()
		local fallbackTotal = computeFallbackTotalEntries(ctx.GameConfig, ctx.GeneticsSystem)
		local codex = readCodexData(state, fallbackTotal)
		local plantOrder = UIHelpers.getPlantOrder(ctx.GameConfig)

		-- 1) Mise à jour de la barre de progression et du bonus passif
		local progressText = string.format(
			"Collection : %d/%d (%d%%) • Bonus passif : +%d%% gains",
			codex.discoveredTotal,
			codex.totalEntries,
			codex.completionPct,
			codex.cashBonusPct
		)
		if codex.activeTitle then
			progressText ..= " • 👑 " .. codex.activeTitle
		end
		ProgressLabel.Text = progressText

		local hasGrandTitle = (codex.unlockedTitles.GrandBotaniste == true)
		EquipGrandTitleBtn.Visible = hasGrandTitle
		ProgressLabel.Size = if hasGrandTitle
			then UDim2.new(1, -154, 0, if isSmallViewport then 14 else 17)
			else UDim2.new(1, 0, 0, if isSmallViewport then 14 else 17)
		if hasGrandTitle then
			local isGrandActive = (codex.activeTitleId == "GrandBotaniste")
			EquipGrandLabel.Text = if isGrandActive then "✅ Grand Botaniste" else "👑 Grand Botaniste"
			if isGrandActive then
				EquipGrandTitleBtn.Active = false
				PetSimMenuTheme.ApplyChunkyButton(EquipGrandTitleBtn, "Green", {
					label = EquipGrandLabel,
					cornerRadius = 8,
					strokeThickness = 2.0,
					enableBounce = false,
				})
				EquipGrandStroke.Enabled = true
			else
				EquipGrandTitleBtn.Active = true
				PetSimMenuTheme.ApplyChunkyButton(EquipGrandTitleBtn, "Gold", {
					label = EquipGrandLabel,
					cornerRadius = 8,
					strokeThickness = 2.0,
					enableBounce = true,
				})
				EquipGrandStroke.Enabled = false
			end
		end

		local fillRatio = math.clamp(codex.discoveredTotal / math.max(1, codex.totalEntries), 0, 1)
		ProgressFill.Size = UDim2.fromScale(fillRatio, 1)
		ProgressFill.BackgroundColor3 = if fillRatio >= 1 then ThemePalette.GoldAccent else ThemePalette.GreenAccent

		local milestonesText = "Paliers : 25% (+3%) • 50% (+5%) • 75% (+10%) • 100% (+15%)"
		if codex.nextMilestonePct then
			milestonesText ..= string.format(" • Prochain : %d%%", codex.nextMilestonePct)
		end
		MilestonesLabel.Text = milestonesText

		local allRecipes = if typeof(ctx.GeneticsSystem) == "table"
				and typeof(ctx.GeneticsSystem.GetAllSpecialRecipes) == "function"
			then ctx.GeneticsSystem.GetAllSpecialRecipes()
			else {}
		local discoveredMap = if typeof(state) == "table" and typeof(state.discoveredRecipes) == "table"
			then state.discoveredRecipes
			else {}
		local discoveredCount = 0
		for _, r in ipairs(allRecipes) do
			if discoveredMap[r.id] == true then
				discoveredCount += 1
			end
		end
		TabRecipes.label.Text = string.format("Recettes (%d/%d)", discoveredCount, #allRecipes)

		updateCodexTabStyles()

		-- Libère toutes les lignes actives vers les pools avant de reconstruire la table virtualisée
		for idx, hw in pairs(activeHeaders) do
			activeHeaders[idx] = nil
			releaseHeaderWidget(hw)
		end
		for idx, cw in pairs(activeCards) do
			activeCards[idx] = nil
			releaseCardWidget(cw)
		end
		table.clear(virtualItems)

		local yCursor = 4
		local function pushHeader(titleText: string, accentColor: Color3)
			table.insert(virtualItems, {
				kind = "Header",
				yTop = yCursor,
				height = 24,
				title = titleText,
				accentColor = accentColor,
			})
			yCursor += 30
		end
		local function pushCard(item: VirtualItem)
			item.kind = "Card"
			item.yTop = yCursor
			item.height = estimateCardHeight(item)
			table.insert(virtualItems, item)
			yCursor += item.height + 8
		end

		-- ====================================================================
		-- ONGLET 1 : PLANTES (21 espèces + hybrides + détail 3D Vue Explosée)
		-- ====================================================================
		if activeCodexTab == "Plants" then
			pushHeader(
				string.format("🌿 Espèces de Base (%d plantes) — Clique pour Vue 3D", #plantOrder),
				ThemePalette.GreenText
			)
			for _, plantId in ipairs(plantOrder) do
				local def = UIHelpers.getPlantDef(ctx.GameConfig, plantId)
				if def then
					local unlocked = UIHelpers.isPlantUnlocked(state, plantId)
					local unlockCost = tonumber(def.unlockCost) or 0
					local stats, baseDef =
						UIHelpers.computeSeedStatsSafe(state, ctx.GameConfig, ctx.GeneticsSystem, plantId)
					local plantCost = UIHelpers.getSeedPlantCost(state, ctx.GameConfig, plantId)
					local badge = if unlocked
						then string.format("✅ Débloquée • Pose %s", UIHelpers.formatCash(plantCost))
						else string.format(
							"🔒 %s • Pose %s",
							UIHelpers.formatCash(unlockCost),
							UIHelpers.formatCash(plantCost)
						)

					local discoveredThemesForPlant: { [string]: boolean } = {}
					local catFound = 0
					for _, catId in ipairs(CATEGORY_ORDER) do
						local hasCat = (codex.categorySpecies[catId .. ":" .. plantId] == true)
						discoveredThemesForPlant[catId] = hasCat
						if hasCat then
							catFound += 1
						end
					end

					local statsLine = if stats then UIHelpers.formatPlantStatsLine(stats, baseDef) else ""
					local catCounterLine = string.format("Thèmes V1.0 : %d/4", catFound)
					local extraLine = if statsLine ~= ""
						then (statsLine .. "  •  " .. catCounterLine)
						else catCounterLine
					local tipLine = PLANT_TIPS[plantId] or EXPANSION_PLANT_TIPS[plantId]
					local plantTitle =
						string.format("%s  [%s]", tostring(def.name or plantId), tostring(def.shortTag or "PLANTE"))
					local elemId = if typeof(def.defaultElement) == "string"
						then def.defaultElement
						elseif typeof(def.element) == "string" then def.element
						else nil

					pushCard({
						kind = "Card",
						yTop = 0,
						height = 0,
						cardName = "CodexPlantCard_" .. plantId,
						title = plantTitle,
						badge = badge,
						badgeColor = if unlocked then ThemePalette.GreenText else ThemePalette.OrangeText,
						description = tostring(def.description or ""),
						extraLine = extraLine,
						extraColor = ThemePalette.GreenText,
						tipLine = tipLine,
						accentColor = if typeof(def.accentColor) == "Color3"
							then def.accentColor
							else ThemePalette.GreenText,
						isActive = false,
						portraitId = plantId,
						portraitDimmed = not unlocked,
						elementBadge = elemId,
						rarity = if type(def.rarity) == "string" then def.rarity else nil,
						discoveredThemesMap = discoveredThemesForPlant,
						detailPayload = {
							key = plantId,
							primaryId = plantId,
							organs = nil,
							category = if type(def.category) == "string" then def.category else "BrainrotCore",
							title = plantTitle,
							badge = badge,
							badgeColor = if unlocked then ThemePalette.GreenText else ThemePalette.OrangeText,
							description = tostring(def.description or ""),
							statsLine = statsLine,
							tipLine = tipLine,
							elementId = elemId,
							rarity = if type(def.rarity) == "string" then def.rarity else "Commun",
							isCustom = false,
							synergies = nil,
							discoveredThemesMap = discoveredThemesForPlant,
						},
					})
				end
			end

			local customSeeds = if typeof(state) == "table" then state.customSeeds else nil
			if typeof(customSeeds) == "table" and next(customSeeds) ~= nil then
				pushHeader("🧬 Mes Graines Mutées & Hybrides", ThemePalette.CyanText)
				local customKeys: { string } = {}
				for key in pairs(customSeeds) do
					table.insert(customKeys, key)
				end
				table.sort(customKeys)
				for _, seedKey in ipairs(customKeys) do
					local customEntry = (customSeeds :: { [string]: any })[seedKey]
					local summary = UIHelpers.getSeedSummaryData(state, ctx.GameConfig, ctx.GeneticsSystem, seedKey)
					local stats, _, _, rarity, category =
						UIHelpers.computeSeedStatsSafe(state, ctx.GameConfig, ctx.GeneticsSystem, seedKey)
					local primaryId = if typeof(customEntry) == "table"
						then tostring(
							customEntry.primaryId or customEntry.basePlantId or customEntry.plantId or "PistoSigma"
						)
						else "PistoSigma"
					local isFavorite = typeof(customEntry) == "table" and customEntry.isFavorite == true
					local elemId = if stats and typeof(stats.element) == "string" then stats.element else nil
					local synList = if stats and typeof(stats.synergies) == "table" then stats.synergies else nil
					local synLine: string? = nil
					if synList and #synList > 0 then
						local names: { string } = {}
						for _, syn in ipairs(synList) do
							table.insert(names, tostring(syn.icon or "✨") .. " " .. tostring(syn.name))
						end
						synLine = "✨ Synergies : " .. table.concat(names, " • ")
					end

					pushCard({
						kind = "Card",
						yTop = 0,
						height = 0,
						cardName = "CodexCustomSeed_" .. seedKey,
						title = summary.title,
						badge = summary.costText,
						badgeColor = ThemePalette.OrangeText,
						description = summary.description,
						extraLine = summary.statsLine,
						extraColor = ThemePalette.GreenText,
						tipLine = synLine,
						accentColor = summary.accentColor,
						isActive = isFavorite,
						portraitId = primaryId,
						portraitCornerTag = if isFavorite then "⭐" else "🧬",
						themeKey = category,
						rarity = rarity,
						elementBadge = elemId,
						detailPayload = {
							key = seedKey,
							primaryId = primaryId,
							organs = if typeof(customEntry) == "table" then customEntry.organs else nil,
							category = category or "BrainrotCore",
							title = summary.title,
							badge = summary.costText,
							badgeColor = ThemePalette.OrangeText,
							description = summary.description,
							statsLine = summary.statsLine,
							tipLine = synLine,
							elementId = elemId,
							rarity = rarity,
							isCustom = true,
							synergies = synList,
							discoveredThemesMap = nil,
						},
					})
				end
			end

		-- ====================================================================
		-- ONGLET 2 : HERBIER (Les 10 Mauvaises Herbes Criardes évolutives)
		-- ====================================================================
		elseif activeCodexTab == "Herbs" then
			local weedIds = getOrderedWeedIds(ctx.GameConfig)
			local weedsTable: { [string]: any } = if typeof(ctx.GameConfig) == "table"
					and typeof(ctx.GameConfig.WEED_TYPES) == "table"
				then ctx.GameConfig.WEED_TYPES
				else {}
			pushHeader(string.format("🌾 Herbier — Herbes Criardes (%d)", #weedIds), ThemePalette.GreenText)
			for _, wId in ipairs(weedIds) do
				local w = weedsTable[wId]
				if w then
					local weightNum = tonumber(w.weight) or 0
					local rarityStr = tostring(w.rarity or "Commun")
					pushCard({
						kind = "Card",
						yTop = 0,
						height = 0,
						cardName = "CodexWeedCard_" .. wId,
						title = tostring(w.name or wId),
						badge = string.format("%s • %.1f%% app.", rarityStr, weightNum),
						badgeColor = UIHelpers.getRarityBadgeColor(ctx.GameConfig, rarityStr),
						description = tostring(w.description or ""),
						extraLine = formatWeedMechanicsLine(w),
						extraColor = ThemePalette.GreenText,
						tipLine = if type(w.unlocksTitle) == "string"
							then "👑 Débloque le titre Codex exclusif à l'arrachage !"
							else "💡 Pity garanti : 1 ⚙️ offerte toutes les 6 herbes sans drop.",
						accentColor = if typeof(w.color) == "Color3" then w.color else ThemePalette.GreenText,
						portraitId = wId,
						rarity = rarityStr,
					})
				end
			end

		-- ====================================================================
		-- ONGLET 3 : ZOMBIES (Les 25 archétypes + 6 mutations adaptatives)
		-- ====================================================================
		elseif activeCodexTab == "Zombies" then
			local zombieIds = getOrderedZombieIds(ctx.GameConfig)
			local zombiesTable: { [string]: any } = if typeof(ctx.GameConfig) == "table"
					and typeof(ctx.GameConfig.ZOMBIES) == "table"
				then ctx.GameConfig.ZOMBIES
				else {}
			pushHeader(string.format("🧟 Archétypes de Zombies (%d)", #zombieIds), ThemePalette.RedText)
			for _, zId in ipairs(zombieIds) do
				local z = zombiesTable[zId]
				if z then
					local hasPortrait = typeof(UIThemeAssets.GetIconSpec) == "function"
						and UIThemeAssets.GetIconSpec("Portraits", zId) ~= nil
					local minWaveTxt = if tonumber(z.minWave)
						then string.format("Vague %d+", math.floor(tonumber(z.minWave) or 1))
						else "Vague 1+"
					local weakTip: string? = nil
					if type(z.weakElement) == "string" and z.weakElement ~= "" then
						weakTip = "🛡️ Faible contre : Élément " .. z.weakElement
					end

					pushCard({
						kind = "Card",
						yTop = 0,
						height = 0,
						cardName = "CodexZombieCard_" .. zId,
						title = tostring(z.name or zId),
						badge = string.format(
							"Prime : +%s • %s",
							UIHelpers.formatCash(tonumber(z.reward) or 20),
							minWaveTxt
						),
						badgeColor = ThemePalette.OrangeText,
						description = tostring(z.description or ""),
						extraLine = string.format(
							"❤️ %d PV  •  🏃 Vitesse %.1f  •  🦷 %d dégâts / %.2fs",
							math.round(tonumber(z.maxHp) or 100),
							tonumber(z.speed) or 3,
							math.round(tonumber(z.damage) or 18),
							tonumber(z.attackRate) or 1
						),
						extraColor = ThemePalette.RedText,
						tipLine = weakTip,
						accentColor = if typeof(z.accentColor) == "Color3" then z.accentColor else ThemePalette.RedText,
						portraitId = if hasPortrait then zId else nil,
						zombieEmblemTag = if not hasPortrait
							then (ZOMBIE_EMBLEM_TAGS[zId] or string.upper(string.sub(zId, 7, 10)))
							else nil,
						rarity = if type(z.rarity) == "string" then z.rarity else nil,
						elementBadge = if type(z.element) == "string" then z.element else nil,
					})
				end
			end

			pushHeader("⚡ Mutations Adaptatives (à partir de la Vague 2)", ThemePalette.CyanText)
			local mutOrder = { "Carapace", "Sauteur", "Ignifuge", "Antigivre", "Regenerant", "SurchargeBrainrot" }
			local mutTable: { [string]: any } = if typeof(ctx.GameConfig) == "table"
					and typeof(ctx.GameConfig.ZOMBIE_MUTATIONS) == "table"
				then ctx.GameConfig.ZOMBIE_MUTATIONS
				else {}
			for _, mId in ipairs(mutOrder) do
				local m = mutTable[mId]
				if m then
					pushCard({
						kind = "Card",
						yTop = 0,
						height = 0,
						cardName = "CodexMutationCard_" .. mId,
						title = "⚡ " .. tostring(m.name or mId),
						description = tostring(m.description or ""),
						tipLine = ZOMBIE_MUTATION_COUNTERS[mId],
						accentColor = if typeof(m.color) == "Color3" then m.color else ThemePalette.CyanText,
					})
				end
			end

		-- ====================================================================
		-- ONGLET 4 : LES 8 SYNERGIES D'ORGANES (`ORGAN_SYNERGY_ORDER`)
		-- ====================================================================
		elseif activeCodexTab == "Synergies" then
			local synOrder = if typeof(ctx.GeneticsSystem) == "table"
					and typeof(ctx.GeneticsSystem.ORGAN_SYNERGY_ORDER) == "table"
				then ctx.GeneticsSystem.ORGAN_SYNERGY_ORDER
				elseif
					typeof(ctx.GameConfig) == "table" and typeof(ctx.GameConfig.ORGAN_SYNERGY_ORDER) == "table"
				then ctx.GameConfig.ORGAN_SYNERGY_ORDER
				else {}
			local synMap = if typeof(ctx.GeneticsSystem) == "table"
					and typeof(ctx.GeneticsSystem.ORGAN_SYNERGIES) == "table"
				then ctx.GeneticsSystem.ORGAN_SYNERGIES
				elseif
					typeof(ctx.GameConfig) == "table" and typeof(ctx.GameConfig.ORGAN_SYNERGIES) == "table"
				then ctx.GameConfig.ORGAN_SYNERGIES
				else {}

			-- Détecte quelles synergies sont déjà actives dans l'inventaire custom du joueur
			local ownedActiveSynergies: { [string]: boolean } = {}
			local customSeeds = if typeof(state) == "table" then state.customSeeds else nil
			if
				typeof(customSeeds) == "table"
				and typeof(ctx.GeneticsSystem) == "table"
				and typeof(ctx.GeneticsSystem.EvaluateSynergies) == "function"
			then
				for _, entry in pairs(customSeeds) do
					if typeof(entry) == "table" and typeof(entry.organs) == "table" then
						local _, _, activeIds = ctx.GeneticsSystem.EvaluateSynergies(entry.organs, entry.dna)
						if typeof(activeIds) == "table" then
							for _, sId in ipairs(activeIds) do
								ownedActiveSynergies[sId] = true
							end
						end
					end
				end
			end

			pushHeader(
				string.format("✨ Synergies d'Organes (%d) — Hybrides >= 2 espèces", #synOrder),
				ThemePalette.OrangeText
			)
			for _, synId in ipairs(synOrder) do
				local def = synMap[synId]
				if def then
					local isOwned = ownedActiveSynergies[synId] == true
					pushCard({
						kind = "Card",
						yTop = 0,
						height = 0,
						cardName = "CodexSynergyCard_" .. tostring(synId),
						title = string.format("%s %s", tostring(def.icon or "✨"), tostring(def.name or synId)),
						badge = if isOwned then "✅ Active dans ton Labo" else tostring(def.bonusLabel or "Synergie"),
						badgeColor = if isOwned then ThemePalette.GreenText else ThemePalette.OrangeText,
						description = tostring(def.description or ""),
						extraLine = "⚡ Bonus : " .. tostring(def.bonusLabel or ""),
						extraColor = ThemePalette.GreenText,
						tipLine = SYNERGY_RECIPES_HINT[synId] or "Greffe au moins 2 espèces distinctes au Labo.",
						accentColor = if typeof(def.color) == "Color3" then def.color else ThemePalette.CyanText,
						isActive = isOwned,
					})
				end
			end

		-- ====================================================================
		-- ONGLET 5 : RECETTES SECRÈTES `???`
		-- ====================================================================
		elseif activeCodexTab == "Recipes" then
			pushHeader(
				string.format("🌟 Recettes d'Hybrides Spéciaux (%d / %d découvertes)", discoveredCount, #allRecipes),
				ThemePalette.OrangeText
			)
			for _, recipe in ipairs(allRecipes) do
				local unlocked = (discoveredMap[recipe.id] == true)
				if unlocked then
					local defA = UIHelpers.getPlantDef(ctx.GameConfig, recipe.parentA)
					local defB = UIHelpers.getPlantDef(ctx.GameConfig, recipe.parentB)
					local nameA = if defA and defA.name then tostring(defA.name) else recipe.parentA
					local nameB = if defB and defB.name then tostring(defB.name) else recipe.parentB
					pushCard({
						kind = "Card",
						yTop = 0,
						height = 0,
						cardName = "RecipeCard_" .. tostring(recipe.id),
						title = string.format("%s %s", tostring(recipe.icon or "🌟"), tostring(recipe.name)),
						badge = "✅ Découverte",
						badgeColor = ThemePalette.GreenText,
						description = tostring(recipe.description or ""),
						extraLine = string.format(
							"🧬 Parents : %s × %s  •  ✨ Bonus : %s",
							nameA,
							nameB,
							tostring(recipe.bonusLabel or "")
						),
						extraColor = ThemePalette.OrangeText,
						accentColor = if typeof(recipe.accentColor) == "Color3"
							then recipe.accentColor
							else ThemePalette.OrangeText,
						dualPortraits = { parentA = recipe.parentA, parentB = recipe.parentB },
					})
				else
					pushCard({
						kind = "Card",
						yTop = 0,
						height = 0,
						cardName = "RecipeCard_" .. tostring(recipe.id),
						title = "❓ ??? (Recette Mystère)",
						badge = string.format("🔒 +%d $", tonumber(recipe.discoveryReward) or 75),
						badgeColor = ThemePalette.OrangeText,
						description = "💡 Indice : "
							.. tostring(recipe.hint or "Croise deux espèces complémentaires dans la Machine."),
						extraLine = "🧬 Combinaison secrète : ??? × ??? → Bonus passif unique",
						extraColor = ThemePalette.TextMuted,
						accentColor = COLOR_MYSTERY_STROKE,
						mysterySilhouette = true,
					})
				end
			end

		-- ====================================================================
		-- ONGLET 6 : GÈNES, ÉLÉMENTS & TRAITS SPÉCIAUX
		-- ====================================================================
		elseif activeCodexTab == "Genes" then
			pushHeader("🔥 Les 5 Éléments", ThemePalette.OrangeText)
			for _, elem in ipairs(ELEMENT_CODEX_INFO) do
				local elemBadge: string? = nil
				local elemBadgeColor: Color3? = nil
				if elem.id ~= "Neutre" then
					local unlocked = (codex.elements[elem.id] == true)
					elemBadge = if unlocked then "✅ Découvert" else "🔒 +45 $"
					elemBadgeColor = if unlocked then ThemePalette.GreenText else ThemePalette.OrangeText
				end
				pushCard({
					kind = "Card",
					yTop = 0,
					height = 0,
					cardName = "CodexElemCard_" .. tostring(elem.id),
					title = elem.title,
					badge = elemBadge,
					badgeColor = elemBadgeColor,
					description = elem.desc,
					accentColor = elem.color,
					elementVisualId = elem.id,
				})
			end

			pushHeader("✨ Les Traits Spéciaux", ThemePalette.OrangeText)
			for _, tr in ipairs(TRAIT_CODEX_INFO) do
				local unlocked = (codex.traits[tr.id] == true)
				pushCard({
					kind = "Card",
					yTop = 0,
					height = 0,
					cardName = "CodexTraitCard_" .. tostring(tr.id),
					title = tr.title,
					badge = if unlocked then "✅ Découvert" else "🔒 +55 $",
					badgeColor = if unlocked then ThemePalette.GreenText else ThemePalette.OrangeText,
					description = tr.desc,
					accentColor = tr.color,
				})
			end

			pushHeader("🧬 Les 6 Emplacements de Gènes (Machine ADN)", ThemePalette.CyanText)
			for _, g in ipairs(GENE_CODEX_INFO) do
				pushCard({
					kind = "Card",
					yTop = 0,
					height = 0,
					cardName = "CodexGeneCard_" .. tostring(g.slot),
					title = g.title,
					badge = g.costText,
					badgeColor = ThemePalette.OrangeText,
					description = g.desc,
					accentColor = ThemePalette.CyanText,
				})
			end

		-- ====================================================================
		-- ONGLET 7 : CATÉGORIES ESTHÉTIQUES / THÈMES (Compteur dynamique `/#plantOrder`)
		-- ====================================================================
		else
			if not isValidThemeCategory(activeThemeCategory) then
				activeThemeCategory = "BrainrotCore"
			end
			local counts = codex.categoryCounts
			local totalSpeciesCount = math.max(1, #plantOrder)

			pushHeader("🎨 Catégories Esthétiques V1.0 (Bannières & Titres)", ThemePalette.CyanText)

			-- Met à jour les 4 boutons bannières Lot 4
			for _, entry in ipairs(themeFilterButtons) do
				local countVal = tonumber(counts[entry.def.id]) or 0
				local selected = (activeThemeCategory == entry.def.id)
				UISkinHelper.ApplyThemeBanner(entry.btn, entry.def.id, {
					text = string.format("%s (%d/%d)", entry.def.shortLabel, countVal, totalSpeciesCount),
					showLabel = true,
					textSize = 11,
				})
				entry.bar.Visible = selected
			end

			table.insert(virtualItems, { kind = "ThemeFilter", yTop = yCursor, height = 36 })
			yCursor += 44

			local catId = activeThemeCategory
			local catLabel = UIHelpers.getCategoryLabel(ctx.GameConfig, catId)
			local catColor = UIHelpers.getCategoryBadgeColor(ctx.GameConfig, catId)
			local catCount = tonumber(counts[catId]) or 0
			local titleUnlocked = (codex.unlockedTitles[catId] == true)
			local isTitleActive = (codex.activeTitleId == catId)
			local titleDisplayName = codex.titleLabels[catId]

			PetSimMenuTheme.ApplyCardStyle(ThemeSummaryCard, {
				isSelected = isTitleActive,
				cornerRadius = 12,
				strokeThickness = if isTitleActive then 2.8 else 2.2,
				showSparkles = false,
			})
			UISkinHelper.ApplyThemeBanner(summaryBanner, catId, { showLabel = true, textSize = 12 })
			summaryTitle.TextColor3 = ThemePalette.TextDark
			summaryTitle.Text = if typeof(titleDisplayName) == "string" and titleDisplayName ~= ""
				then string.format("%d / %d découvertes • Titre : %s", catCount, totalSpeciesCount, titleDisplayName)
				else string.format("%d / %d découvertes", catCount, totalSpeciesCount)

			if isTitleActive then
				equipTitleLbl.Text = "✅ Titre actif"
				equipTitleCanClick = false
				EquipTitleBtn.Active = false
				PetSimMenuTheme.ApplyChunkyButton(EquipTitleBtn, "Green", {
					label = equipTitleLbl,
					cornerRadius = 10,
					strokeThickness = 2.2,
					enableBounce = false,
				})
				equipTitleStroke.Enabled = true
			elseif titleUnlocked then
				equipTitleLbl.Text = "👑 Équiper titre"
				equipTitleCanClick = true
				EquipTitleBtn.Active = true
				PetSimMenuTheme.ApplyChunkyButton(EquipTitleBtn, "Gold", {
					label = equipTitleLbl,
					cornerRadius = 10,
					strokeThickness = 2.2,
					enableBounce = true,
				})
				equipTitleStroke.Enabled = false
			else
				equipTitleLbl.Text =
					string.format("🔒 Terminez %d/%d pour débloquer le titre", totalSpeciesCount, totalSpeciesCount)
				equipTitleCanClick = false
				EquipTitleBtn.Active = false
				PetSimMenuTheme.ApplyChunkyButton(EquipTitleBtn, "Muted", {
					label = equipTitleLbl,
					cornerRadius = 10,
					strokeThickness = 2.0,
					enableBounce = false,
				})
				equipTitleStroke.Enabled = true
			end

			table.insert(virtualItems, { kind = "ThemeSummary", yTop = yCursor, height = 90 })
			yCursor += 98

			for _, plantId in ipairs(plantOrder) do
				local def = UIHelpers.getPlantDef(ctx.GameConfig, plantId)
				if def then
					local discovered = (codex.categorySpecies[catId .. ":" .. plantId] == true)
					local plantName = tostring(def.name or plantId)
					pushCard({
						kind = "Card",
						yTop = 0,
						height = 0,
						cardName = "CodexCatCard_" .. catId .. "_" .. plantId,
						title = string.format("%s — %s", plantName, catLabel),
						badge = if discovered then "✅ Découverte" else "🔒 Non découverte (+35 $)",
						badgeColor = if discovered then ThemePalette.GreenText else ThemePalette.OrangeText,
						description = if discovered
							then string.format(
								"Variante %s de %s enregistrée dans ton Codex Génétique.",
								catLabel,
								plantName
							)
							else string.format(
								"Obtenez une graine %s de %s (Boutique ou Mutation ADN) pour débloquer cette entrée.",
								catLabel,
								plantName
							),
						extraLine = if discovered
							then "✨ Entrée validée dans la collection V1.0"
							else "💡 Bonus de première découverte : +35 $",
						extraColor = if discovered then ThemePalette.GreenText else ThemePalette.OrangeText,
						accentColor = if discovered then catColor else ThemePalette.CardBorder,
						portraitId = plantId,
						portraitDimmed = not discovered,
						themeKey = catId,
					})
				end
			end

			pushHeader("✨ Aperçu Thèmes V1.1 (Prochainement)", ThemePalette.OrangeText)
			table.insert(virtualItems, { kind = "V1_1Preview", yTop = yCursor, height = 88 })
			yCursor += 96
		end

		CodexScroll.CanvasSize = UDim2.fromOffset(0, math.max(0, yCursor + 8))
		renderVisibleWindow()
	end

	-- Connexions des boutons filtres de l'onglet Thèmes
	for _, entry in ipairs(themeFilterButtons) do
		panelTrove:Connect(entry.btn.MouseButton1Click, function()
			if activeThemeCategory ~= entry.def.id then
				AudioManager.PlayUI("Tab")
				activeThemeCategory = entry.def.id
				refreshCodexPanel()
			end
		end)
	end

	-- Connexions des 7 onglets + scroll virtualisé + cycle de vie 3D
	for _, tabWidget in ipairs(ALL_TABS) do
		panelTrove:Connect(tabWidget.btn.MouseButton1Click, function()
			AudioManager.PlayUI("Tab")
			activeCodexTab = tabWidget.key
			closePlantDetailView()
			CodexScroll.CanvasPosition = Vector2.zero
			refreshCodexPanel()
		end)
	end

	panelTrove:Connect(CodexScroll:GetPropertyChangedSignal("CanvasPosition"), renderVisibleWindow)
	panelTrove:Connect(CodexScroll:GetPropertyChangedSignal("AbsoluteSize"), function()
		if CodexPanel.Visible and not CodexPlantDetailView.Visible then
			refreshCodexPanel()
		end
	end)
	panelTrove:Connect(ctx.ScreenGui:GetPropertyChangedSignal("AbsoluteSize"), function()
		applyResponsiveCodexLayout()
		if CodexPanel.Visible then
			renderVisibleWindow()
		end
	end)
	local camInit = Workspace.CurrentCamera
	if camInit then
		panelTrove:Connect(camInit:GetPropertyChangedSignal("ViewportSize"), function()
			applyResponsiveCodexLayout()
			if CodexPanel.Visible then
				renderVisibleWindow()
			end
		end)
	end

	if typeof(UIThemeAssets.OnSkinToggleChanged) == "function" then
		local unsubSkin = UIThemeAssets.OnSkinToggleChanged(function()
			for idx, cw in pairs(activeCards) do
				local item = virtualItems[idx]
				if item then
					bindCardToItem(cw, idx, item)
				end
			end
		end)
		panelTrove:Add(unsubSkin)
	end

	panelTrove:Connect(CodexPanel:GetPropertyChangedSignal("Visible"), function()
		if CodexPanel.Visible then
			applyResponsiveCodexLayout()
		else
			closePlantDetailView()
		end
	end)

	panelTrove:Connect(CodexPanel.Destroying, function()
		if detailPreview then
			OrganViewportPreview.Release(detailPreview)
			detailPreview = nil
		end
		panelTrove:Clean()
	end)

	updateCodexTabStyles()
	applyResponsiveCodexLayout()

	return {
		Panel = CodexPanel,
		Refresh = refreshCodexPanel,
	}
end

return CodexUI

--!strict
--[[
	================================================================================
	PetSimMenuTheme.luau — Thème Menus « Pet Simulator 99 / TDAH-Friendly »
	================================================================================
	Direction artistique validée (Mix A + touches B & C) :
	  - Strictement découplé du HUD principal flottant transparent (`v298`,
	    `HudLayoutController.luau`) et des 9-slices sombres GW2 (`UISkinHelper`).
	  - Corps de fenêtres lumineux crème-chaud vers ciel doux (`#FFFCF0` -> `#F4F9FF`),
	    jamais blanc pur éblouissant `#FFFFFF`.
	  - Gros contours cartoon bleu marine (`InkBorder` `#101E34`, `LineJoinMode.Round`),
	    rubans titres bombés colorés par écran, touches discrètes de feuilles B en
	    coin, fond ciel + rayons doux derrière les aperçus 3D, et boutons 3D dodus
	    à reflet supérieur, lèvre inférieure et rebond tactile nettoyé par `Trove`.
	================================================================================
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local SharedFolder = ReplicatedStorage:WaitForChild("Shared")
local UIThemeAssets: any = (require :: any)(SharedFolder:WaitForChild("UIThemeAssets"))
local Trove: any = (require :: any)(SharedFolder:WaitForChild("Trove"))
local UISkinHelper: any = (require :: any)(script.Parent:WaitForChild("UISkinHelper"))

-- Chargement protégé des packages communautaires (spr & RbxUtil/Signal) pour compatibilité tests headless
local PackagesFolder = SharedFolder:FindFirstChild("Packages")
local spr: any = nil
local Signal: any = nil
if PackagesFolder then
	local sprMod = PackagesFolder:FindFirstChild("spr")
	if sprMod and sprMod:IsA("ModuleScript") then
		local ok, loaded = pcall(require, sprMod)
		if ok then
			spr = loaded
		end
	end
	local sigMod = PackagesFolder:FindFirstChild("Signal")
	if sigMod and sigMod:IsA("ModuleScript") then
		local ok, loaded = pcall(require, sigMod)
		if ok then
			Signal = loaded
		end
	end
end

export type RibbonStyleKey = "Cyan" | "OrangeGold" | "Gold" | "Emerald" | "Purple" | "Sky" | "SlateBlue" | "CoralRed"

export type ButtonVariant = "Green" | "Gold" | "Cyan" | "Orange" | "Purple" | "Red" | "Slate" | "InactiveTab" | "Muted"

export type RibbonPalette = {
	top: Color3,
	bottom: Color3,
	lip: Color3,
	border: Color3,
	textColor: Color3,
	strokeColor: Color3,
}

export type ButtonPalette = {
	top: Color3,
	bottom: Color3,
	lip: Color3,
	border: Color3,
	textColor: Color3,
	strokeColor: Color3,
	useTextStroke: boolean,
	allowBounce: boolean,
}

export type RaritySpec = {
	border: Color3,
	badgeBg: Color3,
	badgeText: Color3,
	cardTop: Color3,
	cardBottom: Color3,
}

export type PanelApplyOptions = {
	isCompact: boolean?,
	cornerRadius: number?,
	strokeThickness: number?,
	withShadow: boolean?,
	topColor: Color3?,
	bottomColor: Color3?,
	borderColor: Color3?,
}

export type PanelApplyResult = {
	borderStroke: UIStroke,
	gradient: UIGradient,
	corner: UICorner,
	shadow: Frame?,
}

export type CornerLeavesOptions = {
	name: string?,
	position: UDim2?,
	size: UDim2?,
	rotation: number?,
	zIndex: number?,
}

export type SkySunburstOptions = {
	name: string?,
	zIndex: number?,
	cornerRadius: number?,
	topColor: Color3?,
	bottomColor: Color3?,
	sunburstTransparency: number?,
	sunburstColor: Color3?,
}

export type HeaderRibbonOptions = {
	isCompact: boolean?,
	cornerRadius: number?,
	strokeThickness: number?,
	attachLeaves: boolean?,
	leafOpts: CornerLeavesOptions?,
	titleText: string?,
	minTextSize: number?,
	maxTextSize: number?,
}

export type InsetTrayOptions = {
	cornerRadius: number?,
	strokeThickness: number?,
	bgColor: Color3?,
	bgBottomColor: Color3?,
	borderColor: Color3?,
}

export type CardStyleOptions = {
	rarity: string?,
	isSelected: boolean?,
	isMythic: boolean?,
	accentColor: Color3?,
	cornerRadius: number?,
	strokeThickness: number?,
	showSparkles: boolean?,
	enableHover: boolean?,
}

export type ChunkyButtonOptions = {
	name: string?,
	parent: Instance?,
	size: UDim2?,
	position: UDim2?,
	anchorPoint: Vector2?,
	layoutOrder: number?,
	zIndex: number?,
	variant: ButtonVariant?,
	text: string?,
	textSize: number?,
	minTextSize: number?,
	maxTextSize: number?,
	cornerRadius: number?,
	strokeThickness: number?,
	withCoinIcon: boolean?,
	showCoin: boolean?,
	enableBounce: boolean?,
	textColorOverride: Color3?,
}

export type ApplyChunkyButtonOptions = {
	text: string?,
	label: TextLabel?,
	cornerRadius: number?,
	strokeThickness: number?,
	enableBounce: boolean?,
	textColorOverride: Color3?,
	minTextSize: number?,
	maxTextSize: number?,
}

export type ChunkyButtonHandle = {
	button: TextButton,
	label: TextLabel,
	stroke: UIStroke,
	coinIcon: Frame?,
	setStyle: (variant: ButtonVariant, text: string, showCoin: boolean?, textColorOverride: Color3?) -> (),
	destroy: () -> (),
}

export type ResourcePillKind = "BrainCash" | "OrganParts" | "Timer"

export type ResourcePillOptions = {
	name: string?,
	parent: Instance?,
	kind: ResourcePillKind?,
	iconCategory: string?,
	iconKey: string?,
	initialText: string?,
	layoutOrder: number?,
	zIndex: number?,
	minWidth: number?,
	height: number?,
	iconSize: number?,
	textSize: number?,
	padLeft: number?,
	padRight: number?,
}

export type ResourcePillHandle = {
	frame: Frame,
	content: Frame,
	icon: GuiObject,
	valueLabel: TextLabel,
	pad: UIPadding,
}

export type PreviewPillStyle = {
	bgColor: Color3?,
	bgTransparency: number?,
	textColor: Color3?,
	selectedBgColor: Color3?,
	selectedTextColor: Color3?,
	borderColor: Color3?,
	selectedBorderColor: Color3?,
	strokeEnabled: boolean?,
	textSize: number?,
}

export type PreviewStyleOptions = {
	backdropColor: Color3?,
	backdropTransparency: number?,
	hidePedestal: boolean?,
	ambient: Color3?,
	lightColor: Color3?,
	pillStyle: PreviewPillStyle?,
	frenchLabels: boolean?,
}

local PetSimMenuTheme = {}

-- ============================================================================
-- 1. PALETTES CENTRALES (MIX A + TOUCHES B & C)
-- ============================================================================

PetSimMenuTheme.Colors = {
	-- Corps de fenêtre lumineux (crème chaud vers bleu-ciel très doux)
	WindowTop = Color3.fromRGB(255, 252, 240),
	WindowBottom = Color3.fromRGB(244, 249, 255),
	WindowShadow = Color3.fromRGB(16, 30, 52),

	-- Contour cartoon bleu marine & encres très lisibles
	InkBorder = Color3.fromRGB(16, 30, 52),
	TextDark = Color3.fromRGB(21, 36, 58),
	TextBody = Color3.fromRGB(58, 78, 106),
	TextMuted = Color3.fromRGB(108, 128, 154),
	TextWhite = Color3.fromRGB(255, 255, 255),

	-- Cuves intérieures pastel (listes, grilles, onglets)
	InsetBg = Color3.fromRGB(229, 242, 255),
	InsetBgBottom = Color3.fromRGB(215, 236, 255),
	InsetBorder = Color3.fromRGB(158, 194, 232),

	-- Cartes crème-blanc & vitrines Mythique / Sélection
	CardTop = Color3.fromRGB(255, 253, 247),
	CardBottom = Color3.fromRGB(242, 248, 255),
	CardBorder = Color3.fromRGB(164, 196, 230),
	MythicTop = Color3.fromRGB(255, 246, 206),
	MythicBottom = Color3.fromRGB(255, 228, 154),
	MythicBorder = Color3.fromRGB(240, 170, 18),
	SelectedBorder = Color3.fromRGB(255, 194, 24),
	SelectedCardTop = Color3.fromRGB(255, 250, 218),
	SelectedCardBottom = Color3.fromRGB(255, 240, 184),

	-- Fond ciel 3D pour ViewportFrame
	SkyTop = Color3.fromRGB(110, 210, 255),
	SkyBottom = Color3.fromRGB(190, 240, 255),

	-- Pilules ressources & textes d'état
	GoldPillBg = Color3.fromRGB(255, 243, 188),
	GoldPillBorder = Color3.fromRGB(226, 156, 20),
	CyanPillBg = Color3.fromRGB(218, 246, 255),
	CyanPillBorder = Color3.fromRGB(42, 168, 232),
	SkyPillBg = Color3.fromRGB(226, 242, 255),
	SkyPillBorder = Color3.fromRGB(84, 156, 232),

	GoldAccent = Color3.fromRGB(255, 210, 48),
	GreenAccent = Color3.fromRGB(54, 210, 74),
	GreenText = Color3.fromRGB(22, 134, 44),
	CyanText = Color3.fromRGB(12, 122, 206),
	OrangeText = Color3.fromRGB(204, 102, 12),
	PurpleText = Color3.fromRGB(124, 54, 214),
	RedText = Color3.fromRGB(206, 40, 56),

	-- Touches organiques B (feuilles) & étoiles C (sparkles)
	LeafGreen = Color3.fromRGB(88, 210, 76),
	LeafGreenDark = Color3.fromRGB(46, 156, 48),
	LeafStroke = Color3.fromRGB(20, 62, 26),
	SparkleGold = Color3.fromRGB(255, 216, 60),
}

-- Couleurs de bordure & badge par rareté (avec alias accentués et sans accent)
PetSimMenuTheme.RarityColors = {
	Commun = Color3.fromRGB(142, 166, 196),
	Rare = Color3.fromRGB(42, 154, 255),
	Epique = Color3.fromRGB(168, 72, 255),
	["Épique"] = Color3.fromRGB(168, 72, 255),
	Legendaire = Color3.fromRGB(255, 174, 24),
	["Légendaire"] = Color3.fromRGB(255, 174, 24),
	Mythique = Color3.fromRGB(28, 214, 246),
	Brainrot = Color3.fromRGB(255, 56, 204),
	Hybride = Color3.fromRGB(124, 90, 255),
} :: { [string]: Color3 }

PetSimMenuTheme.RaritySpecs = {
	Commun = {
		border = Color3.fromRGB(142, 166, 196),
		badgeBg = Color3.fromRGB(224, 234, 246),
		badgeText = Color3.fromRGB(52, 72, 98),
		cardTop = Color3.fromRGB(255, 253, 247),
		cardBottom = Color3.fromRGB(242, 248, 255),
	},
	Rare = {
		border = Color3.fromRGB(42, 154, 255),
		badgeBg = Color3.fromRGB(214, 238, 255),
		badgeText = Color3.fromRGB(14, 88, 178),
		cardTop = Color3.fromRGB(250, 253, 255),
		cardBottom = Color3.fromRGB(232, 245, 255),
	},
	Epique = {
		border = Color3.fromRGB(168, 72, 255),
		badgeBg = Color3.fromRGB(238, 220, 255),
		badgeText = Color3.fromRGB(108, 32, 186),
		cardTop = Color3.fromRGB(253, 249, 255),
		cardBottom = Color3.fromRGB(243, 232, 255),
	},
	Legendaire = {
		border = Color3.fromRGB(255, 174, 24),
		badgeBg = Color3.fromRGB(255, 238, 188),
		badgeText = Color3.fromRGB(164, 88, 6),
		cardTop = Color3.fromRGB(255, 251, 234),
		cardBottom = Color3.fromRGB(255, 240, 202),
	},
	Mythique = {
		border = Color3.fromRGB(28, 214, 246),
		badgeBg = Color3.fromRGB(212, 250, 255),
		badgeText = Color3.fromRGB(8, 114, 148),
		cardTop = Color3.fromRGB(255, 246, 206),
		cardBottom = Color3.fromRGB(255, 228, 154),
	},
	Brainrot = {
		border = Color3.fromRGB(255, 56, 204),
		badgeBg = Color3.fromRGB(255, 220, 246),
		badgeText = Color3.fromRGB(168, 18, 126),
		cardTop = Color3.fromRGB(255, 248, 254),
		cardBottom = Color3.fromRGB(255, 230, 248),
	},
	Hybride = {
		border = Color3.fromRGB(124, 90, 255),
		badgeBg = Color3.fromRGB(228, 224, 255),
		badgeText = Color3.fromRGB(74, 44, 186),
		cardTop = Color3.fromRGB(251, 249, 255),
		cardBottom = Color3.fromRGB(238, 234, 255),
	},
} :: { [string]: RaritySpec }

PetSimMenuTheme.RaritySpecs["Épique"] = PetSimMenuTheme.RaritySpecs.Epique
PetSimMenuTheme.RaritySpecs["Légendaire"] = PetSimMenuTheme.RaritySpecs.Legendaire

-- Palettes des rubans d'en-tête bombés
PetSimMenuTheme.RibbonPalettes = {
	Cyan = {
		top = Color3.fromRGB(38, 189, 255),
		bottom = Color3.fromRGB(10, 132, 230),
		lip = Color3.fromRGB(7, 94, 168),
		border = PetSimMenuTheme.Colors.InkBorder,
		textColor = PetSimMenuTheme.Colors.TextWhite,
		strokeColor = Color3.fromRGB(10, 48, 98),
	},
	OrangeGold = {
		top = Color3.fromRGB(255, 186, 46),
		bottom = Color3.fromRGB(238, 122, 8),
		lip = Color3.fromRGB(184, 83, 4),
		border = PetSimMenuTheme.Colors.InkBorder,
		textColor = PetSimMenuTheme.Colors.TextWhite,
		strokeColor = Color3.fromRGB(112, 48, 6),
	},
	Gold = {
		top = Color3.fromRGB(255, 216, 70),
		bottom = Color3.fromRGB(240, 155, 14),
		lip = Color3.fromRGB(182, 110, 6),
		border = PetSimMenuTheme.Colors.InkBorder,
		textColor = PetSimMenuTheme.Colors.TextWhite,
		strokeColor = Color3.fromRGB(116, 62, 6),
	},
	Emerald = {
		top = Color3.fromRGB(77, 226, 96),
		bottom = Color3.fromRGB(28, 166, 54),
		lip = Color3.fromRGB(18, 118, 36),
		border = PetSimMenuTheme.Colors.InkBorder,
		textColor = PetSimMenuTheme.Colors.TextWhite,
		strokeColor = Color3.fromRGB(12, 72, 24),
	},
	Purple = {
		top = Color3.fromRGB(167, 104, 255),
		bottom = Color3.fromRGB(106, 46, 230),
		lip = Color3.fromRGB(74, 28, 168),
		border = PetSimMenuTheme.Colors.InkBorder,
		textColor = PetSimMenuTheme.Colors.TextWhite,
		strokeColor = Color3.fromRGB(52, 18, 116),
	},
	Sky = {
		top = Color3.fromRGB(60, 180, 255),
		bottom = Color3.fromRGB(24, 115, 227),
		lip = Color3.fromRGB(16, 80, 168),
		border = PetSimMenuTheme.Colors.InkBorder,
		textColor = PetSimMenuTheme.Colors.TextWhite,
		strokeColor = Color3.fromRGB(14, 48, 104),
	},
	SlateBlue = {
		top = Color3.fromRGB(91, 122, 158),
		bottom = Color3.fromRGB(55, 79, 110),
		lip = Color3.fromRGB(36, 54, 78),
		border = PetSimMenuTheme.Colors.InkBorder,
		textColor = PetSimMenuTheme.Colors.TextWhite,
		strokeColor = Color3.fromRGB(16, 28, 46),
	},
	CoralRed = {
		top = Color3.fromRGB(255, 94, 104),
		bottom = Color3.fromRGB(206, 36, 54),
		lip = Color3.fromRGB(148, 20, 34),
		border = PetSimMenuTheme.Colors.InkBorder,
		textColor = PetSimMenuTheme.Colors.TextWhite,
		strokeColor = Color3.fromRGB(106, 14, 24),
	},
} :: { [string]: RibbonPalette }

-- Palettes des boutons 3D dodus
PetSimMenuTheme.ButtonPalettes = {
	Green = {
		top = Color3.fromRGB(82, 230, 96),
		bottom = Color3.fromRGB(32, 178, 52),
		lip = Color3.fromRGB(20, 124, 34),
		border = PetSimMenuTheme.Colors.InkBorder,
		textColor = PetSimMenuTheme.Colors.TextWhite,
		strokeColor = Color3.fromRGB(14, 74, 24),
		useTextStroke = true,
		allowBounce = true,
	},
	Gold = {
		top = Color3.fromRGB(255, 224, 74),
		bottom = Color3.fromRGB(244, 164, 18),
		lip = Color3.fromRGB(184, 112, 6),
		border = PetSimMenuTheme.Colors.InkBorder,
		textColor = PetSimMenuTheme.Colors.TextDark,
		strokeColor = Color3.fromRGB(116, 66, 8),
		useTextStroke = false,
		allowBounce = true,
	},
	Cyan = {
		top = Color3.fromRGB(56, 202, 255),
		bottom = Color3.fromRGB(16, 138, 235),
		lip = Color3.fromRGB(10, 96, 176),
		border = PetSimMenuTheme.Colors.InkBorder,
		textColor = PetSimMenuTheme.Colors.TextWhite,
		strokeColor = Color3.fromRGB(12, 54, 110),
		useTextStroke = true,
		allowBounce = true,
	},
	Orange = {
		top = Color3.fromRGB(255, 190, 54),
		bottom = Color3.fromRGB(238, 120, 14),
		lip = Color3.fromRGB(176, 80, 6),
		border = PetSimMenuTheme.Colors.InkBorder,
		textColor = PetSimMenuTheme.Colors.TextWhite,
		strokeColor = Color3.fromRGB(108, 46, 6),
		useTextStroke = true,
		allowBounce = true,
	},
	Purple = {
		top = Color3.fromRGB(176, 114, 255),
		bottom = Color3.fromRGB(114, 52, 235),
		lip = Color3.fromRGB(78, 30, 172),
		border = PetSimMenuTheme.Colors.InkBorder,
		textColor = PetSimMenuTheme.Colors.TextWhite,
		strokeColor = Color3.fromRGB(52, 20, 112),
		useTextStroke = true,
		allowBounce = true,
	},
	Red = {
		top = Color3.fromRGB(255, 96, 106),
		bottom = Color3.fromRGB(214, 38, 54),
		lip = Color3.fromRGB(148, 20, 34),
		border = PetSimMenuTheme.Colors.InkBorder,
		textColor = PetSimMenuTheme.Colors.TextWhite,
		strokeColor = Color3.fromRGB(104, 14, 24),
		useTextStroke = true,
		allowBounce = true,
	},
	Slate = {
		top = Color3.fromRGB(114, 142, 176),
		bottom = Color3.fromRGB(76, 102, 136),
		lip = Color3.fromRGB(50, 70, 100),
		border = PetSimMenuTheme.Colors.InkBorder,
		textColor = PetSimMenuTheme.Colors.TextWhite,
		strokeColor = Color3.fromRGB(22, 36, 56),
		useTextStroke = true,
		allowBounce = true,
	},
	InactiveTab = {
		top = Color3.fromRGB(232, 243, 255),
		bottom = Color3.fromRGB(204, 224, 248),
		lip = Color3.fromRGB(152, 184, 222),
		border = Color3.fromRGB(92, 126, 168),
		textColor = PetSimMenuTheme.Colors.TextDark,
		strokeColor = Color3.fromRGB(255, 255, 255),
		useTextStroke = false,
		allowBounce = true,
	},
	Muted = {
		top = Color3.fromRGB(216, 225, 236),
		bottom = Color3.fromRGB(188, 200, 216),
		lip = Color3.fromRGB(148, 162, 182),
		border = Color3.fromRGB(122, 138, 160),
		textColor = PetSimMenuTheme.Colors.TextMuted,
		strokeColor = Color3.fromRGB(255, 255, 255),
		useTextStroke = false,
		allowBounce = false,
	},
} :: { [string]: ButtonPalette }

-- ============================================================================
-- 2. OUTILS INTERNES DE NETTOYAGE & CYCLE DE VIE TROVE
-- ============================================================================

local LEGACY_SKIN_ARTIFACTS = {
	"__UISkinBg",
	"__UISkinText",
	"__UISkinFallbackCorner",
	"__UISkinFallbackStroke",
	"__UISkinSunburst",
	"__UISkinLeafSprig",
	"__UISkinHoloRing",
}

local _troveByInstance: { [Instance]: any } = {}
local _bounceEnabledByButton: { [GuiButton]: boolean } = {}
local _activeBounceTweens: { [GuiButton]: Tween } = {}
local _reducedMotion = false

-- Configuration mutable des ressorts `spr` (réglable en direct via `DevInspectorUI` / Iris `F8`)
PetSimMenuTheme.SpringConfig = {
	PressDamping = 1.0,
	PressFrequency = 7.5,
	ReleaseDamping = 0.72,
	ReleaseFrequency = 6.0,
	HoverDamping = 0.78,
	HoverFrequency = 6.0,
	ModalDamping = 0.78,
	ModalFrequency = 5.5,
	PopoverDamping = 0.84,
	PopoverFrequency = 6.2,
	CardHoverDamping = 0.78,
	CardHoverFrequency = 6.0,
}

-- Signal RbxUtil diffusant les changements de « Effets réduits » vers ClientUIStore et VideComboHud
PetSimMenuTheme.ReducedMotionChanged = if Signal and type(Signal.new) == "function" then Signal.new() else nil

--- Anime des propriétés via `spr` (ou applique instantanément si Effets réduits / hors Roblox).
function PetSimMenuTheme.SpringTarget(
	instance: Instance,
	dampingRatio: number,
	frequency: number,
	props: { [string]: any }
): ()
	if _reducedMotion or not spr or type(spr.target) ~= "function" then
		if spr and type(spr.stop) == "function" then
			pcall(spr.stop, instance)
		end
		for k, v in pairs(props) do
			pcall(function()
				(instance :: any)[k] = v
			end)
		end
		return
	end
	pcall(spr.target, instance, dampingRatio, frequency, props)
end

--- Arrête les ressorts `spr` actifs sur une instance (optionnellement sur une seule propriété).
function PetSimMenuTheme.SpringStop(instance: Instance, prop: string?): ()
	if spr and type(spr.stop) == "function" then
		pcall(spr.stop, instance, prop)
	end
end

--- Ouvre une modale principale par ressort `spr` (0.94 -> 1.0, instantané si Effets réduits).
function PetSimMenuTheme.AnimateModalOpen(scaleObj: UIScale): ()
	PetSimMenuTheme.SpringStop(scaleObj, "Scale")
	if _reducedMotion then
		scaleObj.Scale = 1
		return
	end
	local cfg = PetSimMenuTheme.SpringConfig
	scaleObj.Scale = 0.94
	PetSimMenuTheme.SpringTarget(scaleObj, cfg.ModalDamping, cfg.ModalFrequency, { Scale = 1 })
end

--- Ouvre un tiroir / popover par ressort `spr` (0.95 -> 1.0, instantané si Effets réduits).
function PetSimMenuTheme.AnimatePopoverOpen(scaleObj: UIScale): ()
	PetSimMenuTheme.SpringStop(scaleObj, "Scale")
	if _reducedMotion then
		scaleObj.Scale = 1
		return
	end
	local cfg = PetSimMenuTheme.SpringConfig
	scaleObj.Scale = 0.95
	PetSimMenuTheme.SpringTarget(scaleObj, cfg.PopoverDamping, cfg.PopoverFrequency, { Scale = 1 })
end

--- Pulse un compteur HUD via `spr` en respectant le plafond strict <= 1.26x (Charte Juice).
function PetSimMenuTheme.AnimateCounterPulse(scaleObj: UIScale, peakScale: number?): ()
	local clampedPeak = math.clamp(peakScale or 1.20, 1.04, 1.26)
	PetSimMenuTheme.SpringStop(scaleObj, "Scale")
	if _reducedMotion then
		scaleObj.Scale = 1
		return
	end
	scaleObj.Scale = math.min(math.max(scaleObj.Scale, clampedPeak), 1.26)
	PetSimMenuTheme.SpringTarget(scaleObj, 0.68, 5.8, { Scale = 1 })
end

-- Détecte un vrai pointeur souris capable de survol (protégé par pcall pour Lune / tests headless)
local function hasHoverPointer(): boolean
	local mouseOk, mouseEnabled = pcall(function()
		return UserInputService.MouseEnabled
	end)
	if not (mouseOk and mouseEnabled) then
		return false
	end
	local prefOk, prefInput = pcall(function()
		return (UserInputService :: any).PreferredInput
	end)
	if prefOk and prefInput == (Enum :: any).PreferredInput.Touch then
		return false
	end
	return true
end

--- Active ou désactive le mode « Effets réduits » pour toutes les micro-animations UI.
function PetSimMenuTheme.SetReducedMotion(enabled: boolean): ()
	local nextVal = enabled == true
	if _reducedMotion == nextVal then
		return
	end
	_reducedMotion = nextVal
	if PetSimMenuTheme.ReducedMotionChanged then
		pcall(function()
			PetSimMenuTheme.ReducedMotionChanged:Fire(nextVal)
		end)
	end
end

--- Retourne true si les animations UI doivent rester instantanées / réduites.
function PetSimMenuTheme.IsReducedMotion(): boolean
	return _reducedMotion
end

--- Expose la détection d'un pointeur compatible hover (souris non-tactile).
function PetSimMenuTheme.HasHoverPointer(): boolean
	return hasHoverPointer()
end

--- Secoue horizontalement un élément UI pour signaler une erreur (désactivé si Effets réduits).
function PetSimMenuTheme.PlayErrorShake(target: GuiObject): ()
	if _reducedMotion then
		return
	end
	local basePos = target.Position
	local offsets = { -6, 6, -4, 4, 0 }
	task.spawn(function()
		for _, dx in ipairs(offsets) do
			if not target.Parent then
				return
			end
			local goal = UDim2.new(basePos.X.Scale, basePos.X.Offset + dx, basePos.Y.Scale, basePos.Y.Offset)
			local ok, tw = pcall(function()
				return TweenService:Create(
					target,
					TweenInfo.new(0.045, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
					{ Position = goal }
				)
			end)
			if ok and tw then
				pcall(function()
					tw:Play()
				end)
				task.wait(0.048)
			else
				target.Position = goal
				task.wait(0.048)
			end
		end
		if target.Parent then
			target.Position = basePos
		end
	end)
end

-- Crée ou récupère un Trove rattaché à l'événement `Destroying` de l'instance
local function getInstanceTrove(target: Instance): any
	local existing = _troveByInstance[target]
	if existing then
		return existing
	end
	local trove = Trove.new()
	_troveByInstance[target] = trove
	trove:Connect(target.Destroying, function()
		if _troveByInstance[target] == trove then
			_troveByInstance[target] = nil
		end
		if target:IsA("GuiButton") then
			_bounceEnabledByButton[target] = nil
			local tw = _activeBounceTweens[target]
			if tw then
				_activeBounceTweens[target] = nil
				pcall(function()
					tw:Cancel()
				end)
			end
		end
		trove:Clean()
	end)
	return trove
end

-- Supprime les anciens calques 9-slice GW2 s'ils existaient sur un objet recyclé
local function cleanLegacySkinArtifacts(target: Instance): ()
	for _, artifactName in ipairs(LEGACY_SKIN_ARTIFACTS) do
		local child = target:FindFirstChild(artifactName)
		if child then
			child:Destroy()
		end
	end
end

-- Indique si un conteneur possède déjà un Layout/Padding direct (protection des overlays)
local function hasDirectLayout(target: Instance): boolean
	return target:FindFirstChildWhichIsA("UIListLayout") ~= nil
		or target:FindFirstChildWhichIsA("UIGridLayout") ~= nil
		or target:FindFirstChildWhichIsA("UIPadding") ~= nil
end

-- Crée ou met à jour un `UICorner` nommé
local function ensureCorner(target: GuiObject, name: string, radius: number): UICorner
	local existing = target:FindFirstChild(name)
	if existing and existing:IsA("UICorner") then
		existing.CornerRadius = UDim.new(0, radius)
		return existing
	end
	-- Supprime un éventuel UICorner anonyme concurrent
	for _, child in ipairs(target:GetChildren()) do
		if child:IsA("UICorner") and child.Name ~= name then
			child:Destroy()
		end
	end
	local corner = Instance.new("UICorner")
	corner.Name = name
	corner.CornerRadius = UDim.new(0, radius)
	corner.Parent = target
	return corner
end

-- Crée ou met à jour un `UIStroke` nommé sans écraser un stroke de mode différent (Border vs Contextual)
local function ensureStroke(
	target: Instance,
	name: string,
	color: Color3,
	thickness: number,
	applyMode: Enum.ApplyStrokeMode,
	transparency: number?
): UIStroke
	local existing = target:FindFirstChild(name)
	if existing and existing:IsA("UIStroke") then
		existing.Color = color
		existing.Thickness = thickness
		existing.ApplyStrokeMode = applyMode
		existing.LineJoinMode = Enum.LineJoinMode.Round
		existing.Transparency = if transparency ~= nil then transparency else 0
		existing.Enabled = true
		return existing
	end
	-- Nettoie un ancien UIStroke du même ApplyStrokeMode s'il n'est pas géré par ce thème
	for _, child in ipairs(target:GetChildren()) do
		if child:IsA("UIStroke") and child.Name ~= name and child.ApplyStrokeMode == applyMode then
			child:Destroy()
		end
	end
	local stroke = Instance.new("UIStroke")
	stroke.Name = name
	stroke.Color = color
	stroke.Thickness = thickness
	stroke.ApplyStrokeMode = applyMode
	stroke.LineJoinMode = Enum.LineJoinMode.Round
	stroke.Transparency = if transparency ~= nil then transparency else 0
	stroke.Parent = target
	return stroke
end

-- Crée ou met à jour un `UIGradient` nommé (2 couleurs ou `ColorSequence` complet)
local function ensureGradient(
	target: GuiObject,
	name: string,
	topColor: Color3,
	bottomColor: Color3,
	rotation: number?,
	sequenceOverride: ColorSequence?
): UIGradient
	local seq = sequenceOverride or ColorSequence.new(topColor, bottomColor)
	local existing = target:FindFirstChild(name)
	if existing and existing:IsA("UIGradient") then
		existing.Color = seq
		existing.Rotation = rotation or 90
		existing.Enabled = true
		return existing
	end
	for _, child in ipairs(target:GetChildren()) do
		if child:IsA("UIGradient") and child.Name ~= name then
			child:Destroy()
		end
	end
	local grad = Instance.new("UIGradient")
	grad.Name = name
	grad.Color = seq
	grad.Rotation = rotation or 90
	grad.Parent = target
	return grad
end

-- Construit un dégradé 3D (reflet haut + corps + lèvre basse) sans calque enfant sur `.Text`
local function buildChunkyGradientSequence(
	topColor: Color3,
	bottomColor: Color3,
	lipColor: Color3,
	shiny: boolean
): ColorSequence
	local highlightColor = if shiny
		then Color3.new(
			topColor.R + (1 - topColor.R) * 0.26,
			topColor.G + (1 - topColor.G) * 0.26,
			topColor.B + (1 - topColor.B) * 0.26
		)
		else topColor
	return ColorSequence.new({
		ColorSequenceKeypoint.new(0.00, highlightColor),
		ColorSequenceKeypoint.new(0.28, topColor),
		ColorSequenceKeypoint.new(0.84, bottomColor),
		ColorSequenceKeypoint.new(0.88, lipColor),
		ColorSequenceKeypoint.new(1.00, lipColor),
	})
end

-- Lance un ressort `spr` sur le `UIScale` d'un bouton (fallback instantané si Effets réduits / hors Roblox)
local function tweenButtonScale(
	btn: GuiButton,
	scaleObj: UIScale,
	targetScale: number,
	duration: number,
	_easingStyle: Enum.EasingStyle?,
	dampingOverride: number?,
	freqOverride: number?
): ()
	local prev = _activeBounceTweens[btn]
	if prev then
		_activeBounceTweens[btn] = nil
		pcall(function()
			prev:Cancel()
		end)
	end
	if _reducedMotion or duration <= 0 then
		PetSimMenuTheme.SpringStop(scaleObj, "Scale")
		scaleObj.Scale = targetScale
		return
	end
	local cfg = PetSimMenuTheme.SpringConfig
	local damping = dampingOverride or (if targetScale < 1 then cfg.PressDamping else cfg.ReleaseDamping)
	local freq = freqOverride or (if targetScale < 1 then cfg.PressFrequency else cfg.ReleaseFrequency)
	if spr and type(spr.target) == "function" then
		PetSimMenuTheme.SpringTarget(scaleObj, damping, freq, { Scale = targetScale })
		return
	end
	local ok, tween = pcall(function()
		return TweenService:Create(
			scaleObj,
			TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Scale = targetScale }
		)
	end)
	if ok and tween then
		_activeBounceTweens[btn] = tween
		pcall(function()
			tween:Play()
		end)
	else
		scaleObj.Scale = targetScale
	end
end

-- Branche une écoute de signal uniquement si disponible (compatible tests Lune)
local function connectIfSignal(trove: any, sig: any, cb: () -> ()): ()
	if typeof(sig) == "RBXScriptSignal" or (type(sig) == "table" and type(sig.Connect) == "function") then
		trove:Connect(sig, cb)
	end
end

--- Ajoute un micro-survol `spr` sur une carte (bureau uniquement, zéro hover collant tactile).
function PetSimMenuTheme.WireCardHover(card: GuiObject): ()
	if card:GetAttribute("__PetSimCardHoverWired") then
		return
	end
	card:SetAttribute("__PetSimCardHoverWired", true)

	local scaleObj = card:FindFirstChild("__PetSimCardHoverScale")
	if not (scaleObj and scaleObj:IsA("UIScale")) then
		local newScale = Instance.new("UIScale")
		newScale.Name = "__PetSimCardHoverScale"
		newScale.Scale = 1
		newScale.Parent = card
		scaleObj = newScale
	end
	local uiScale = scaleObj :: UIScale
	local trove = getInstanceTrove(card)
	trove:Add(function()
		PetSimMenuTheme.SpringStop(uiScale, "Scale")
	end)
	connectIfSignal(trove, card.MouseEnter, function()
		if hasHoverPointer() and not _reducedMotion then
			local cfg = PetSimMenuTheme.SpringConfig
			PetSimMenuTheme.SpringTarget(uiScale, cfg.CardHoverDamping, cfg.CardHoverFrequency, { Scale = 1.028 })
		end
	end)
	connectIfSignal(trove, card.MouseLeave, function()
		local cfg = PetSimMenuTheme.SpringConfig
		PetSimMenuTheme.SpringTarget(uiScale, cfg.CardHoverDamping, cfg.CardHoverFrequency, { Scale = 1.0 })
	end)
end

-- Crée/réutilise un calque texte enfant (`__PetSimAutoLabel`) au-dessus du UIGradient d'un TextButton nu
-- (En Roblox, un UIGradient directement sur un TextButton teinte aussi son .Text !)
local function ensureAutoTextLabel(btn: TextButton, padX: number?, padY: number?): TextLabel
	local existing = btn:FindFirstChild("__PetSimAutoLabel")
	local label: TextLabel
	if existing and existing:IsA("TextLabel") then
		label = existing
	else
		if existing then
			existing:Destroy()
		end
		label = Instance.new("TextLabel")
		label.Name = "__PetSimAutoLabel"
		label.BackgroundTransparency = 1
		label.BorderSizePixel = 0
		label.AnchorPoint = Vector2.new(0.5, 0.5)
		label.Position = UDim2.fromScale(0.5, 0.5)
		label.Active = false
		label.Selectable = false
		label.TextTruncate = Enum.TextTruncate.AtEnd
		label.Parent = btn
	end

	local px = if padX ~= nil then padX else 10
	local py = if padY ~= nil then padY else 4
	label.Size = UDim2.new(1, -px, 1, -py)
	label.ZIndex = math.max(label.ZIndex, btn.ZIndex + 3)

	local function syncFromButton()
		label.Text = btn.Text
		label.Font = btn.Font
		label.TextScaled = btn.TextScaled
		label.TextSize = btn.TextSize
		label.TextWrapped = btn.TextWrapped
		label.TextXAlignment = btn.TextXAlignment
		label.TextYAlignment = btn.TextYAlignment
	end
	syncFromButton()

	-- Recopie toute contrainte UITextSizeConstraint présente sur le TextButton
	local srcConstraint = btn:FindFirstChildOfClass("UITextSizeConstraint")
	if srcConstraint then
		local dstConstraint = label:FindFirstChildOfClass("UITextSizeConstraint")
		if not dstConstraint then
			dstConstraint = Instance.new("UITextSizeConstraint")
			dstConstraint.Parent = label
		end
		dstConstraint.MinTextSize = srcConstraint.MinTextSize
		dstConstraint.MaxTextSize = srcConstraint.MaxTextSize
	end

	-- Masque le texte natif du TextButton (et tout stroke Contextual dessus) pour éviter le double rendu
	btn.TextTransparency = 1
	for _, child in ipairs(btn:GetChildren()) do
		if child:IsA("UIStroke") and child.ApplyStrokeMode == Enum.ApplyStrokeMode.Contextual then
			child.Enabled = false
		end
	end

	if not btn:GetAttribute("__PetSimAutoLabelWired") then
		btn:SetAttribute("__PetSimAutoLabelWired", true)
		local trove = getInstanceTrove(btn)
		local okText, textSig = pcall(function()
			return btn:GetPropertyChangedSignal("Text")
		end)
		if okText and textSig then
			connectIfSignal(trove, textSig, function()
				if label.Parent then
					label.Text = btn.Text
				end
			end)
		end
		local okFont, fontSig = pcall(function()
			return btn:GetPropertyChangedSignal("Font")
		end)
		if okFont and fontSig then
			connectIfSignal(trove, fontSig, function()
				if label.Parent then
					label.Font = btn.Font
				end
			end)
		end
		local okScaled, scaledSig = pcall(function()
			return btn:GetPropertyChangedSignal("TextScaled")
		end)
		if okScaled and scaledSig then
			connectIfSignal(trove, scaledSig, function()
				if label.Parent then
					label.TextScaled = btn.TextScaled
				end
			end)
		end
		local okSize, sizeSig = pcall(function()
			return btn:GetPropertyChangedSignal("TextSize")
		end)
		if okSize and sizeSig then
			connectIfSignal(trove, sizeSig, function()
				if label.Parent then
					label.TextSize = btn.TextSize
				end
			end)
		end
	end

	return label
end

-- Branche le rebond ressort `spr` survol / pression sur un `GuiButton` (nettoyé par `Trove`)
local function wireButtonBounce(btn: GuiButton, enabled: boolean): ()
	_bounceEnabledByButton[btn] = enabled

	local scaleObj = btn:FindFirstChild("__PetSimBounceScale")
	if not (scaleObj and scaleObj:IsA("UIScale")) then
		if scaleObj then
			scaleObj:Destroy()
		end
		local newScale = Instance.new("UIScale")
		newScale.Name = "__PetSimBounceScale"
		newScale.Scale = 1
		newScale.Parent = btn
		scaleObj = newScale
	end

	local uiScale = scaleObj :: UIScale
	if not enabled then
		PetSimMenuTheme.SpringStop(uiScale, "Scale")
		uiScale.Scale = 1
	end

	if btn:GetAttribute("__PetSimBounceWired") then
		return
	end
	btn:SetAttribute("__PetSimBounceWired", true)

	local trove = getInstanceTrove(btn)
	trove:Add(function()
		PetSimMenuTheme.SpringStop(uiScale, "Scale")
	end)
	connectIfSignal(trove, btn.MouseEnter, function()
		if hasHoverPointer() and _bounceEnabledByButton[btn] and btn.Active then
			local cfg = PetSimMenuTheme.SpringConfig
			tweenButtonScale(btn, uiScale, 1.04, 0.12, nil, cfg.HoverDamping, cfg.HoverFrequency)
		end
	end)
	connectIfSignal(trove, btn.MouseLeave, function()
		local cfg = PetSimMenuTheme.SpringConfig
		tweenButtonScale(btn, uiScale, 1.0, 0.14, nil, cfg.HoverDamping, cfg.HoverFrequency)
	end)
	connectIfSignal(trove, btn.MouseButton1Down, function()
		if _bounceEnabledByButton[btn] and btn.Active then
			-- Enfoncement ressort `spr` net à 0.96 sans overshoot
			local cfg = PetSimMenuTheme.SpringConfig
			tweenButtonScale(btn, uiScale, 0.96, 0.10, nil, cfg.PressDamping, cfg.PressFrequency)
		end
	end)
	connectIfSignal(trove, btn.MouseButton1Up, function()
		-- Retour ressort `spr` vers 1.0 (jamais bloqué grossi sur tactile)
		if _bounceEnabledByButton[btn] then
			local cfg = PetSimMenuTheme.SpringConfig
			tweenButtonScale(btn, uiScale, 1.0, 0.16, nil, cfg.ReleaseDamping, cfg.ReleaseFrequency)
		else
			PetSimMenuTheme.SpringStop(uiScale, "Scale")
			uiScale.Scale = 1
		end
	end)
end

-- Résout la palette d'une variante de bouton (avec alias pratiques)
local function resolveButtonPalette(variant: ButtonVariant | string | nil): (ButtonVariant, ButtonPalette)
	local key = tostring(variant or "Green")
	if key == "Blue" then
		key = "Cyan"
	elseif key == "Danger" then
		key = "Red"
	end
	local pal = PetSimMenuTheme.ButtonPalettes[key]
	if pal then
		return key :: ButtonVariant, pal
	end
	return "Green", PetSimMenuTheme.ButtonPalettes.Green
end

-- Ajoute ou met à jour le reflet brillant haut + lèvre 3D basse sur un élément dodu
local function applyChunkyOverlays(
	target: GuiObject,
	lipColor: Color3,
	cornerRadius: number,
	highlightTransparency: number?,
	useGradientOnly: boolean?
): ()
	if hasDirectLayout(target) or useGradientOnly == true then
		local oldHl = target:FindFirstChild("__PetSimTopHighlight")
		if oldHl then
			oldHl:Destroy()
		end
		local oldLip = target:FindFirstChild("__PetSimBottomLip")
		if oldLip then
			oldLip:Destroy()
		end
		return
	end

	local topHighlight = target:FindFirstChild("__PetSimTopHighlight")
	local hlFrame: Frame
	if topHighlight and topHighlight:IsA("Frame") then
		hlFrame = topHighlight
	else
		if topHighlight then
			topHighlight:Destroy()
		end
		hlFrame = Instance.new("Frame")
		hlFrame.Name = "__PetSimTopHighlight"
		hlFrame.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
		hlFrame.BorderSizePixel = 0
		hlFrame.AnchorPoint = Vector2.new(0.5, 0)
		hlFrame.Position = UDim2.new(0.5, 0, 0, 3)
		hlFrame.Size = UDim2.new(1, -12, 0.34, 0)
		hlFrame.Active = false
		hlFrame.Selectable = false
		hlFrame.Parent = target
		ensureCorner(hlFrame, "__PetSimCorner", math.max(4, cornerRadius - 3))
	end
	hlFrame.BackgroundTransparency = if highlightTransparency ~= nil then highlightTransparency else 0.68
	hlFrame.ZIndex = target.ZIndex + 1

	local bottomLip = target:FindFirstChild("__PetSimBottomLip")
	local lipFrame: Frame
	if bottomLip and bottomLip:IsA("Frame") then
		lipFrame = bottomLip
	else
		if bottomLip then
			bottomLip:Destroy()
		end
		lipFrame = Instance.new("Frame")
		lipFrame.Name = "__PetSimBottomLip"
		lipFrame.BorderSizePixel = 0
		lipFrame.AnchorPoint = Vector2.new(0.5, 1)
		lipFrame.Position = UDim2.fromScale(0.5, 1)
		lipFrame.Size = UDim2.new(1, -4, 0, 5)
		lipFrame.Active = false
		lipFrame.Selectable = false
		lipFrame.Parent = target
		ensureCorner(lipFrame, "__PetSimCorner", math.max(4, cornerRadius - 2))
	end
	lipFrame.BackgroundColor3 = lipColor
	lipFrame.BackgroundTransparency = 0.14
	lipFrame.ZIndex = target.ZIndex + 1
end

-- ============================================================================
-- 3. API PUBLIQUE DU THÈME PET SIMULATOR 99 / TDAH-FRIENDLY
-- ============================================================================

--- Retourne la palette principale du thème Pet Sim 99.
function PetSimMenuTheme.GetPalette()
	return PetSimMenuTheme.Colors
end

--- Retourne la fiche de couleurs d'une rareté (`Commun`, `Rare`, `Epique`, `Legendaire`, `Mythique`, `Brainrot`, `Hybride`).
function PetSimMenuTheme.GetRaritySpec(rarity: string?): RaritySpec
	local key = if type(rarity) == "string" and rarity ~= "" then rarity else "Commun"
	return PetSimMenuTheme.RaritySpecs[key] or PetSimMenuTheme.RaritySpecs.Commun
end

--- Ajoute un contour net autour d'un texte (`ApplyStrokeMode.Contextual`, `LineJoinMode.Round`).
function PetSimMenuTheme.AddTextStroke(
	label: GuiObject,
	color: Color3?,
	thickness: number?,
	transparency: number?
): UIStroke
	return ensureStroke(
		label,
		"__PetSimTextStroke",
		color or PetSimMenuTheme.Colors.InkBorder,
		thickness or 2.0,
		Enum.ApplyStrokeMode.Contextual,
		if transparency ~= nil then transparency else 0.08
	)
end

--- Ajoute une contrainte de taille texte bornée (lisibilité garantie 800x360 et 1920x1080).
function PetSimMenuTheme.AddTextConstraint(label: GuiObject, minSize: number, maxSize: number): UITextSizeConstraint
	local existing = label:FindFirstChild("__PetSimTextConstraint")
	if existing and existing:IsA("UITextSizeConstraint") then
		existing.MinTextSize = minSize
		existing.MaxTextSize = maxSize
		return existing
	end
	for _, child in ipairs(label:GetChildren()) do
		if child:IsA("UITextSizeConstraint") and child.Name ~= "__PetSimTextConstraint" then
			child:Destroy()
		end
	end
	local constraint = Instance.new("UITextSizeConstraint")
	constraint.Name = "__PetSimTextConstraint"
	constraint.MinTextSize = minSize
	constraint.MaxTextSize = maxSize
	constraint.Parent = label
	return constraint
end

--- Ajoute une touche discrète de feuilles vertes (style B) au coin haut-gauche d'un menu ou ruban.
function PetSimMenuTheme.AttachCornerLeaves(panel: GuiObject, opts: CornerLeavesOptions?): GuiObject?
	if hasDirectLayout(panel) then
		return nil
	end

	local leafName = if opts and opts.name then opts.name else "__PetSimCornerLeaves"
	local old = panel:FindFirstChild(leafName)
	if old then
		old:Destroy()
	end

	local container = Instance.new("Frame")
	container.Name = leafName
	container.BackgroundTransparency = 1
	container.BorderSizePixel = 0
	container.AnchorPoint = Vector2.new(0.5, 0.5)
	container.Position = if opts and opts.position then opts.position else UDim2.fromOffset(10, -2)
	container.Size = if opts and opts.size then opts.size else UDim2.fromOffset(38, 38)
	container.Rotation = if opts and opts.rotation ~= nil then opts.rotation else -14
	container.ZIndex = if opts and opts.zIndex then opts.zIndex else panel.ZIndex + 2
	container.Active = false
	container.Selectable = false
	container.Parent = panel

	-- Image PNG LeafSprig si disponible et skin actif
	local img = Instance.new("ImageLabel")
	img.Name = "LeafImage"
	img.BackgroundTransparency = 1
	img.BorderSizePixel = 0
	img.Size = UDim2.fromScale(1, 1)
	img.ScaleType = Enum.ScaleType.Fit
	img.ZIndex = container.ZIndex
	img.Active = false
	img.Selectable = false
	img.Parent = container

	-- Fallback stylisé 2 feuilles cartoon (si skin désactivé)
	local fallback = Instance.new("Frame")
	fallback.Name = "LeafFallback"
	fallback.BackgroundTransparency = 1
	fallback.BorderSizePixel = 0
	fallback.Size = UDim2.fromScale(1, 1)
	fallback.ZIndex = container.ZIndex
	fallback.Active = false
	fallback.Selectable = false
	fallback.Parent = container

	local leafLeft = Instance.new("Frame")
	leafLeft.Name = "LeafA"
	leafLeft.AnchorPoint = Vector2.new(0.5, 0.5)
	leafLeft.Position = UDim2.fromScale(0.36, 0.48)
	leafLeft.Size = UDim2.fromScale(0.52, 0.34)
	leafLeft.Rotation = -28
	leafLeft.BackgroundColor3 = PetSimMenuTheme.Colors.LeafGreen
	leafLeft.BorderSizePixel = 0
	leafLeft.ZIndex = container.ZIndex
	leafLeft.Active = false
	leafLeft.Parent = fallback
	ensureCorner(leafLeft, "__PetSimCorner", 999)
	ensureStroke(leafLeft, "__PetSimBorderStroke", PetSimMenuTheme.Colors.LeafStroke, 2, Enum.ApplyStrokeMode.Border, 0)

	local leafRight = Instance.new("Frame")
	leafRight.Name = "LeafB"
	leafRight.AnchorPoint = Vector2.new(0.5, 0.5)
	leafRight.Position = UDim2.fromScale(0.64, 0.58)
	leafRight.Size = UDim2.fromScale(0.46, 0.30)
	leafRight.Rotation = 22
	leafRight.BackgroundColor3 = PetSimMenuTheme.Colors.LeafGreenDark
	leafRight.BorderSizePixel = 0
	leafRight.ZIndex = container.ZIndex + 1
	leafRight.Active = false
	leafRight.Parent = fallback
	ensureCorner(leafRight, "__PetSimCorner", 999)
	ensureStroke(
		leafRight,
		"__PetSimBorderStroke",
		PetSimMenuTheme.Colors.LeafStroke,
		2,
		Enum.ApplyStrokeMode.Border,
		0
	)

	local function syncSkinState()
		local skinEnabled = if type(UIThemeAssets.IsSkinEnabled) == "function"
			then UIThemeAssets.IsSkinEnabled()
			else false
		local rawId = if skinEnabled and type(UIThemeAssets.GetRawAssetId) == "function"
			then UIThemeAssets.GetRawAssetId("Frames", "LeafSprig")
			else ""
		local usePng = skinEnabled and rawId ~= ""
		img.Image = rawId
		img.Visible = usePng
		fallback.Visible = not usePng
	end

	syncSkinState()
	if type(UIThemeAssets.OnSkinToggleChanged) == "function" then
		local trove = getInstanceTrove(container)
		local disconnect = UIThemeAssets.OnSkinToggleChanged(function()
			if container.Parent then
				syncSkinState()
			end
		end)
		trove:Add(disconnect)
	end

	return container
end

--- Ajoute un fond ciel lumineux + rayons sunburst discrets (style A) derrière une vitrine 3D.
function PetSimMenuTheme.AttachSkySunburst(container: GuiObject, opts: SkySunburstOptions?): Frame
	local bgName = if opts and opts.name then opts.name else "__PetSimSkyBg"
	local old = container:FindFirstChild(bgName)
	if old then
		old:Destroy()
	end

	local skyFrame = Instance.new("Frame")
	skyFrame.Name = bgName
	skyFrame.Size = UDim2.fromScale(1, 1)
	skyFrame.Position = UDim2.fromScale(0, 0)
	skyFrame.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	skyFrame.BackgroundTransparency = 0
	skyFrame.BorderSizePixel = 0
	skyFrame.ClipsDescendants = true
	skyFrame.ZIndex = if opts and opts.zIndex then opts.zIndex else math.max(1, container.ZIndex)
	skyFrame.Active = false
	skyFrame.Selectable = false
	skyFrame.Parent = container

	ensureCorner(skyFrame, "__PetSimCorner", if opts and opts.cornerRadius then opts.cornerRadius else 12)
	ensureGradient(
		skyFrame,
		"__PetSimSkyGradient",
		if opts and opts.topColor then opts.topColor else PetSimMenuTheme.Colors.SkyTop,
		if opts and opts.bottomColor then opts.bottomColor else PetSimMenuTheme.Colors.SkyBottom,
		90
	)

	-- Rayons doux au centre du ciel
	local burstImg = Instance.new("ImageLabel")
	burstImg.Name = "SunburstImage"
	burstImg.BackgroundTransparency = 1
	burstImg.BorderSizePixel = 0
	burstImg.AnchorPoint = Vector2.new(0.5, 0.5)
	burstImg.Position = UDim2.fromScale(0.5, 0.48)
	burstImg.Size = UDim2.fromScale(1.22, 1.22)
	burstImg.ScaleType = Enum.ScaleType.Fit
	burstImg.ImageColor3 = if opts and opts.sunburstColor then opts.sunburstColor else Color3.fromRGB(255, 252, 224)
	burstImg.ImageTransparency = if opts and opts.sunburstTransparency ~= nil then opts.sunburstTransparency else 0.72
	burstImg.ZIndex = skyFrame.ZIndex + 1
	burstImg.Active = false
	burstImg.Selectable = false
	burstImg.Parent = skyFrame

	-- Halo doux de secours si les PNG sont désactivés
	local glowCircle = Instance.new("Frame")
	glowCircle.Name = "SunHaloFallback"
	glowCircle.AnchorPoint = Vector2.new(0.5, 0.5)
	glowCircle.Position = UDim2.fromScale(0.5, 0.48)
	glowCircle.Size = UDim2.fromScale(0.68, 0.68)
	glowCircle.BackgroundColor3 = Color3.fromRGB(255, 255, 240)
	glowCircle.BackgroundTransparency = 0.62
	glowCircle.BorderSizePixel = 0
	glowCircle.ZIndex = skyFrame.ZIndex + 1
	glowCircle.Active = false
	glowCircle.Parent = skyFrame
	ensureCorner(glowCircle, "__PetSimCorner", 999)

	local glowRatio = Instance.new("UIAspectRatioConstraint")
	glowRatio.AspectRatio = 1
	glowRatio.Parent = glowCircle

	local function syncSkinState()
		local skinEnabled = if type(UIThemeAssets.IsSkinEnabled) == "function"
			then UIThemeAssets.IsSkinEnabled()
			else false
		local rawId = if skinEnabled and type(UIThemeAssets.GetRawAssetId) == "function"
			then UIThemeAssets.GetRawAssetId("Frames", "Sunburst")
			else ""
		local usePng = skinEnabled and rawId ~= ""
		burstImg.Image = rawId
		burstImg.Visible = usePng
		glowCircle.Visible = not usePng
	end

	syncSkinState()
	if type(UIThemeAssets.OnSkinToggleChanged) == "function" then
		local trove = getInstanceTrove(skyFrame)
		local disconnect = UIThemeAssets.OnSkinToggleChanged(function()
			if skyFrame.Parent then
				syncSkinState()
			end
		end)
		trove:Add(disconnect)
	end

	return skyFrame
end

--- Habille un panneau principal (cadre crème lumineux, gros contour cartoon, ombre douce).
function PetSimMenuTheme.ApplyPanelFrame(frame: GuiObject, opts: PanelApplyOptions?): PanelApplyResult
	cleanLegacySkinArtifacts(frame)

	local isCompact = if opts and opts.isCompact ~= nil then opts.isCompact else false
	-- Rayons concentriques : panneau externe 18/22 >= bac interne 14 + marge
	local cornerRadius = if opts and opts.cornerRadius then opts.cornerRadius elseif isCompact then 18 else 22
	local strokeThickness = if opts and opts.strokeThickness then opts.strokeThickness elseif isCompact then 2.5 else 3.5
	local topColor = if opts and opts.topColor then opts.topColor else PetSimMenuTheme.Colors.WindowTop
	local bottomColor = if opts and opts.bottomColor then opts.bottomColor else PetSimMenuTheme.Colors.WindowBottom
	local borderColor = if opts and opts.borderColor then opts.borderColor else PetSimMenuTheme.Colors.InkBorder

	frame.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	frame.BackgroundTransparency = 0
	frame.BorderSizePixel = 0

	local corner = ensureCorner(frame, "__PetSimCorner", cornerRadius)
	local borderStroke =
		ensureStroke(frame, "__PetSimBorderStroke", borderColor, strokeThickness, Enum.ApplyStrokeMode.Border, 0)
	local gradient = ensureGradient(frame, "__PetSimPanelGradient", topColor, bottomColor, 90)

	local wantShadow = if opts and opts.withShadow ~= nil then opts.withShadow else true
	local shadowFrame: Frame? = nil
	local existingShadow = frame:FindFirstChild("__PetSimDropShadow")

	if wantShadow and not hasDirectLayout(frame) then
		frame.ClipsDescendants = false
		if existingShadow and existingShadow:IsA("Frame") then
			shadowFrame = existingShadow
		else
			if existingShadow then
				existingShadow:Destroy()
			end
			local sf = Instance.new("Frame")
			sf.Name = "__PetSimDropShadow"
			sf.Size = UDim2.fromScale(1, 1)
			sf.AnchorPoint = Vector2.new(0, 0)
			sf.BackgroundColor3 = PetSimMenuTheme.Colors.WindowShadow
			sf.BackgroundTransparency = 0.72
			sf.BorderSizePixel = 0
			sf.Active = false
			sf.Selectable = false
			sf.Parent = frame
			shadowFrame = sf
		end
		if shadowFrame then
			shadowFrame.BackgroundTransparency = 0.72
			shadowFrame.Position = UDim2.fromOffset(0, if isCompact then 5 else 7)
			shadowFrame.ZIndex = math.max(0, frame.ZIndex - 1)
			ensureCorner(shadowFrame, "__PetSimCorner", cornerRadius)
		end
	elseif existingShadow then
		existingShadow:Destroy()
	end

	-- Reflet spéculaire supérieur discret pour donner du relief façon Pet Sim 99
	local existingSheen = frame:FindFirstChild("__PetSimPanelSheen")
	if not hasDirectLayout(frame) then
		local sheen: Frame
		if existingSheen and existingSheen:IsA("Frame") then
			sheen = existingSheen
		else
			if existingSheen then
				existingSheen:Destroy()
			end
			sheen = Instance.new("Frame")
			sheen.Name = "__PetSimPanelSheen"
			sheen.BorderSizePixel = 0
			sheen.Active = false
			sheen.Selectable = false
			sheen.Parent = frame
		end
		sheen.Position = UDim2.fromOffset(math.max(4, math.floor(strokeThickness + 1)), 3)
		sheen.Size = UDim2.new(1, -math.max(8, math.floor((strokeThickness + 1) * 2)), 0, if isCompact then 14 else 20)
		sheen.BackgroundColor3 = Color3.new(1, 1, 1)
		sheen.BackgroundTransparency = 0.58
		sheen.ZIndex = frame.ZIndex + 1
		ensureCorner(sheen, "__PetSimCorner", math.max(6, cornerRadius - 4))
		local sheenGrad = ensureGradient(sheen, "__PetSimSheenGrad", Color3.new(1, 1, 1), Color3.new(1, 1, 1), 90)
		sheenGrad.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.2),
			NumberSequenceKeypoint.new(1, 1),
		})
	elseif existingSheen then
		existingSheen:Destroy()
	end

	return {
		borderStroke = borderStroke,
		gradient = gradient,
		corner = corner,
		shadow = shadowFrame,
	}
end

--- Habille le ruban de titre bombé en haut d'un menu (Cyan, OrangeGold, Gold, Emerald, Purple, Sky, SlateBlue, CoralRed).
function PetSimMenuTheme.ApplyHeaderRibbon(
	ribbonFrame: GuiObject,
	titleLabel: TextLabel?,
	styleKey: RibbonStyleKey | string,
	opts: HeaderRibbonOptions?
): ()
	cleanLegacySkinArtifacts(ribbonFrame)

	local pal = PetSimMenuTheme.RibbonPalettes[tostring(styleKey)] or PetSimMenuTheme.RibbonPalettes.Cyan
	local isCompact = if opts and opts.isCompact ~= nil then opts.isCompact else false
	local cornerRadius = if opts and opts.cornerRadius then opts.cornerRadius elseif isCompact then 12 else 14
	local strokeThickness = if opts and opts.strokeThickness then opts.strokeThickness elseif isCompact then 2.5 else 3.2

	ribbonFrame.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	ribbonFrame.BackgroundTransparency = 0
	ribbonFrame.BorderSizePixel = 0

	ensureCorner(ribbonFrame, "__PetSimCorner", cornerRadius)
	ensureStroke(ribbonFrame, "__PetSimBorderStroke", pal.border, strokeThickness, Enum.ApplyStrokeMode.Border, 0)
	ensureGradient(ribbonFrame, "__PetSimRibbonGradient", pal.top, pal.bottom, 90)
	applyChunkyOverlays(ribbonFrame, pal.lip, cornerRadius, 0.66)

	if titleLabel then
		if opts and type(opts.titleText) == "string" then
			titleLabel.Text = opts.titleText
		end
		titleLabel.BackgroundTransparency = 1
		titleLabel.Font = Enum.Font.GothamBlack
		titleLabel.TextColor3 = pal.textColor
		titleLabel.TextScaled = true
		titleLabel.ZIndex = math.max(titleLabel.ZIndex, ribbonFrame.ZIndex + 2)
		PetSimMenuTheme.AddTextConstraint(
			titleLabel,
			if opts and opts.minTextSize then opts.minTextSize else 13,
			if opts and opts.maxTextSize then opts.maxTextSize else 24
		)
		PetSimMenuTheme.AddTextStroke(titleLabel, pal.strokeColor, if isCompact then 2.0 else 2.6, 0.04)
	end

	if opts and opts.attachLeaves then
		PetSimMenuTheme.AttachCornerLeaves(ribbonFrame, opts.leafOpts or {
			position = UDim2.fromOffset(6, 0),
			size = UDim2.fromOffset(32, 32),
			rotation = -16,
			zIndex = ribbonFrame.ZIndex + 3,
		})
	end
end

--- Habille le bouton de fermeture rouge dodu (`X`), avec rebond tactile nettoyé par `Trove`.
function PetSimMenuTheme.ApplyCloseButton(btn: TextButton, isCompact: boolean?): ()
	cleanLegacySkinArtifacts(btn)

	local compact = isCompact == true
	local cornerRadius = if compact then 10 else 12
	local strokeThickness = if compact then 2.5 else 3.0

	btn.AutoButtonColor = false
	btn.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	btn.BackgroundTransparency = 0
	btn.BorderSizePixel = 0
	btn.Font = Enum.Font.GothamBlack
	btn.Text = "X"
	btn.TextColor3 = PetSimMenuTheme.Colors.TextWhite
	btn.TextScaled = true

	ensureCorner(btn, "__PetSimCorner", cornerRadius)
	ensureStroke(
		btn,
		"__PetSimBorderStroke",
		PetSimMenuTheme.Colors.InkBorder,
		strokeThickness,
		Enum.ApplyStrokeMode.Border,
		0
	)
	ensureGradient(
		btn,
		"__PetSimCloseGradient",
		Color3.fromRGB(255, 88, 94),
		Color3.fromRGB(209, 33, 46),
		90,
		buildChunkyGradientSequence(
			Color3.fromRGB(255, 88, 94),
			Color3.fromRGB(209, 33, 46),
			Color3.fromRGB(148, 18, 28),
			true
		)
	)
	applyChunkyOverlays(btn, Color3.fromRGB(148, 18, 28), cornerRadius, 0.65, true)
	local closeLabel = ensureAutoTextLabel(btn, 4, 2)
	closeLabel.Text = "X"
	closeLabel.Font = Enum.Font.GothamBlack
	closeLabel.TextColor3 = PetSimMenuTheme.Colors.TextWhite
	closeLabel.TextScaled = true
	closeLabel.TextTransparency = 0
	PetSimMenuTheme.AddTextConstraint(closeLabel, 12, 22)
	PetSimMenuTheme.AddTextStroke(closeLabel, Color3.fromRGB(108, 14, 24), 2.0, 0.05)
	wireButtonBounce(btn, true)
end

--- Habille une cuve intérieure pastel ciel-crème (`#E5F2FF`, bordure `#9EC2E8`).
function PetSimMenuTheme.ApplyInsetTray(frame: GuiObject, opts: InsetTrayOptions?): ()
	cleanLegacySkinArtifacts(frame)

	local cornerRadius = if opts and opts.cornerRadius then opts.cornerRadius else 14
	local strokeThickness = if opts and opts.strokeThickness then opts.strokeThickness else 2.0
	local topColor = if opts and opts.bgColor then opts.bgColor else PetSimMenuTheme.Colors.InsetBg
	local bottomColor = if opts and opts.bgBottomColor then opts.bgBottomColor else PetSimMenuTheme.Colors.InsetBgBottom
	local borderColor = if opts and opts.borderColor then opts.borderColor else PetSimMenuTheme.Colors.InsetBorder

	frame.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	frame.BackgroundTransparency = 0
	frame.BorderSizePixel = 0

	ensureCorner(frame, "__PetSimCorner", cornerRadius)
	ensureStroke(frame, "__PetSimBorderStroke", borderColor, strokeThickness, Enum.ApplyStrokeMode.Border, 0)
	ensureGradient(frame, "__PetSimInsetGradient", topColor, bottomColor, 90)
end

--- Habille une carte arrondie lumineuse (rareté, sélection dorée ou vitrine Mythique étoilée).
function PetSimMenuTheme.ApplyCardStyle(frame: GuiObject, opts: CardStyleOptions?): ()
	cleanLegacySkinArtifacts(frame)

	-- Rayon interne concentrique (10px dans un bac 14px)
	local cornerRadius = if opts and opts.cornerRadius then opts.cornerRadius else 10
	local isSelected = opts ~= nil and opts.isSelected == true
	local isMythic = opts ~= nil and (opts.isMythic == true or opts.rarity == "Mythique")
	local rarityKey = if opts and type(opts.rarity) == "string" then opts.rarity else nil
	local rarityColor = if rarityKey then PetSimMenuTheme.RarityColors[rarityKey] else nil

	local topColor = PetSimMenuTheme.Colors.CardTop
	local bottomColor = PetSimMenuTheme.Colors.CardBottom
	local borderColor = PetSimMenuTheme.Colors.CardBorder
	local strokeThickness = if opts and opts.strokeThickness then opts.strokeThickness else 2.4

	if isSelected then
		topColor = PetSimMenuTheme.Colors.SelectedCardTop
		bottomColor = PetSimMenuTheme.Colors.SelectedCardBottom
		borderColor = PetSimMenuTheme.Colors.SelectedBorder
		strokeThickness = if opts and opts.strokeThickness then opts.strokeThickness else 3.2
	elseif isMythic then
		topColor = PetSimMenuTheme.Colors.MythicTop
		bottomColor = PetSimMenuTheme.Colors.MythicBottom
		borderColor = PetSimMenuTheme.Colors.MythicBorder
		strokeThickness = if opts and opts.strokeThickness then opts.strokeThickness else 2.8
	elseif opts and opts.accentColor then
		borderColor = opts.accentColor
		strokeThickness = if opts and opts.strokeThickness then opts.strokeThickness else 2.6
	elseif rarityColor then
		borderColor = rarityColor
		strokeThickness = if opts and opts.strokeThickness then opts.strokeThickness else 2.6
	end

	frame.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	frame.BackgroundTransparency = 0
	frame.BorderSizePixel = 0

	ensureCorner(frame, "__PetSimCorner", cornerRadius)
	ensureStroke(frame, "__PetSimBorderStroke", borderColor, strokeThickness, Enum.ApplyStrokeMode.Border, 0)
	ensureGradient(frame, "__PetSimCardGradient", topColor, bottomColor, 90)

	-- Petites étoiles dorées géométriques (4 branches, zéro caractère Unicode tofu) sur les cartes Mythique
	local existingSparkles = frame:FindFirstChild("__PetSimSparkles")
	local showSparkles = isMythic and (not opts or opts.showSparkles ~= false) and not hasDirectLayout(frame)
	if showSparkles then
		if not (existingSparkles and existingSparkles:IsA("Frame")) then
			if existingSparkles then
				existingSparkles:Destroy()
			end
			local holder = Instance.new("Frame")
			holder.Name = "__PetSimSparkles"
			holder.BackgroundTransparency = 1
			holder.BorderSizePixel = 0
			holder.Size = UDim2.fromScale(1, 1)
			holder.ZIndex = frame.ZIndex + 4
			holder.Active = false
			holder.Selectable = false
			holder.Parent = frame

			local starPositions = {
				{ pos = UDim2.new(1, -12, 0, 34), size = 14, rot = 12 },
				{ pos = UDim2.new(1, -24, 0, 48), size = 10, rot = -18 },
				{ pos = UDim2.fromOffset(12, 40), size = 11, rot = 8 },
			}
			local starBorder = Color3.fromRGB(168, 92, 6)
			for i, sp in ipairs(starPositions) do
				local star = Instance.new("Frame")
				star.Name = `Star_{i}`
				star.BackgroundTransparency = 1
				star.BorderSizePixel = 0
				star.AnchorPoint = Vector2.new(0.5, 0.5)
				star.Position = sp.pos
				star.Size = UDim2.fromOffset(sp.size, sp.size)
				star.Rotation = sp.rot
				star.ZIndex = holder.ZIndex
				star.Active = false
				star.Selectable = false
				star.Parent = holder

				local armThick = math.max(3, math.floor(sp.size * 0.28 + 0.5))
				local vArm = Instance.new("Frame")
				vArm.Name = "VerticalArm"
				vArm.AnchorPoint = Vector2.new(0.5, 0.5)
				vArm.Position = UDim2.fromScale(0.5, 0.5)
				vArm.Size = UDim2.fromOffset(armThick, sp.size)
				vArm.BackgroundColor3 = PetSimMenuTheme.Colors.SparkleGold
				vArm.BorderSizePixel = 0
				vArm.ZIndex = holder.ZIndex
				vArm.Active = false
				vArm.Parent = star
				ensureCorner(vArm, "__PetSimCorner", 999)
				ensureStroke(vArm, "__PetSimBorderStroke", starBorder, 1.1, Enum.ApplyStrokeMode.Border, 0.08)

				local hArm = Instance.new("Frame")
				hArm.Name = "HorizontalArm"
				hArm.AnchorPoint = Vector2.new(0.5, 0.5)
				hArm.Position = UDim2.fromScale(0.5, 0.5)
				hArm.Size = UDim2.fromOffset(sp.size, armThick)
				hArm.BackgroundColor3 = PetSimMenuTheme.Colors.SparkleGold
				hArm.BorderSizePixel = 0
				hArm.ZIndex = holder.ZIndex
				hArm.Active = false
				hArm.Parent = star
				ensureCorner(hArm, "__PetSimCorner", 999)
				ensureStroke(hArm, "__PetSimBorderStroke", starBorder, 1.1, Enum.ApplyStrokeMode.Border, 0.08)

				local glint = Instance.new("Frame")
				glint.Name = "CenterGlint"
				glint.AnchorPoint = Vector2.new(0.5, 0.5)
				glint.Position = UDim2.fromScale(0.5, 0.5)
				glint.Size = UDim2.fromOffset(math.max(2, armThick - 1), math.max(2, armThick - 1))
				glint.BackgroundColor3 = Color3.fromRGB(255, 255, 240)
				glint.BorderSizePixel = 0
				glint.ZIndex = holder.ZIndex + 1
				glint.Active = false
				glint.Parent = star
				ensureCorner(glint, "__PetSimCorner", 999)
			end
		end
	elseif existingSparkles then
		existingSparkles:Destroy()
	end

	-- Reflet spéculaire subtil en haut de la carte pour renforcer la profondeur tactile
	local existingCardSheen = frame:FindFirstChild("__PetSimCardSheen")
	if not hasDirectLayout(frame) then
		local sheen: Frame
		if existingCardSheen and existingCardSheen:IsA("Frame") then
			sheen = existingCardSheen
		else
			if existingCardSheen then
				existingCardSheen:Destroy()
			end
			sheen = Instance.new("Frame")
			sheen.Name = "__PetSimCardSheen"
			sheen.BorderSizePixel = 0
			sheen.Active = false
			sheen.Selectable = false
			sheen.Parent = frame
		end
		sheen.Position = UDim2.fromOffset(3, 2)
		sheen.Size = UDim2.new(1, -6, 0, 10)
		sheen.BackgroundColor3 = Color3.new(1, 1, 1)
		sheen.BackgroundTransparency = if isSelected or isMythic then 0.42 else 0.56
		sheen.ZIndex = frame.ZIndex + 1
		ensureCorner(sheen, "__PetSimCorner", math.max(4, cornerRadius - 3))
		local grad = ensureGradient(sheen, "__PetSimSheenGrad", Color3.new(1, 1, 1), Color3.new(1, 1, 1), 90)
		grad.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.15),
			NumberSequenceKeypoint.new(1, 1),
		})
	elseif existingCardSheen then
		existingCardSheen:Destroy()
	end

	-- Survol ressort desktop (1.028) sur boutons et cartes avec enableHover = true
	if frame:IsA("GuiButton") or (opts ~= nil and opts.enableHover == true) then
		PetSimMenuTheme.WireCardHover(frame)
	end
end

--- Restyle un `TextButton` existant en bouton 3D dodu Pet Sim 99 (sans 9-slice GW2 sombre).
function PetSimMenuTheme.ApplyChunkyButton(
	btn: TextButton,
	variant: ButtonVariant | string | nil,
	opts: ApplyChunkyButtonOptions?
): ()
	cleanLegacySkinArtifacts(btn)

	local _, pal = resolveButtonPalette(variant)
	local cornerRadius = if opts and opts.cornerRadius then opts.cornerRadius else 12
	local strokeThickness = if opts and opts.strokeThickness then opts.strokeThickness else 2.6
	local textColor = if opts and opts.textColorOverride then opts.textColorOverride else pal.textColor

	btn.AutoButtonColor = false
	btn.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	btn.BackgroundTransparency = 0
	btn.BorderSizePixel = 0

	local targetLabel: TextLabel? = if opts and opts.label then opts.label else nil
	if not targetLabel then
		local existingChildLabel = btn:FindFirstChild("ButtonLabel") or btn:FindFirstChild("Label")
		if existingChildLabel and existingChildLabel:IsA("TextLabel") then
			targetLabel = existingChildLabel
		end
	end
	local isAutoLabel = false
	if not targetLabel and not hasDirectLayout(btn) then
		if opts and type(opts.text) == "string" then
			btn.Text = opts.text
		end
		targetLabel = ensureAutoTextLabel(btn)
		isAutoLabel = true
	end

	local hasChildLabel = targetLabel ~= nil
	ensureCorner(btn, "__PetSimCorner", cornerRadius)
	ensureStroke(btn, "__PetSimBorderStroke", pal.border, strokeThickness, Enum.ApplyStrokeMode.Border, 0)
	ensureGradient(
		btn,
		"__PetSimBtnGradient",
		pal.top,
		pal.bottom,
		90,
		if not hasChildLabel then buildChunkyGradientSequence(pal.top, pal.bottom, pal.lip, pal.allowBounce) else nil
	)
	applyChunkyOverlays(btn, pal.lip, cornerRadius, if pal.allowBounce then 0.68 else 0.85, not hasChildLabel)

	if targetLabel then
		if opts and type(opts.text) == "string" then
			targetLabel.Text = opts.text
			if isAutoLabel then
				btn.Text = opts.text
			end
		end
		targetLabel.TextColor3 = textColor
		targetLabel.TextTransparency = 0
		targetLabel.ZIndex = math.max(targetLabel.ZIndex, btn.ZIndex + 3)
		if opts and opts.minTextSize and opts.maxTextSize then
			PetSimMenuTheme.AddTextConstraint(targetLabel, opts.minTextSize, opts.maxTextSize)
		end
		if pal.useTextStroke then
			PetSimMenuTheme.AddTextStroke(targetLabel, pal.strokeColor, 1.8, 0.08)
		else
			local s = targetLabel:FindFirstChild("__PetSimTextStroke")
			if s and s:IsA("UIStroke") then
				s.Enabled = false
			end
		end
	else
		if opts and type(opts.text) == "string" then
			btn.Text = opts.text
		end
		btn.Font = Enum.Font.GothamBlack
		btn.TextColor3 = textColor
		btn.TextTransparency = 0
		if opts and opts.minTextSize and opts.maxTextSize then
			PetSimMenuTheme.AddTextConstraint(btn, opts.minTextSize, opts.maxTextSize)
		end
		if pal.useTextStroke then
			PetSimMenuTheme.AddTextStroke(btn, pal.strokeColor, 1.8, 0.08)
		else
			local s = btn:FindFirstChild("__PetSimTextStroke")
			if s and s:IsA("UIStroke") then
				s.Enabled = false
			end
		end
	end

	local wantBounce = if opts and opts.enableBounce ~= nil then opts.enableBounce else pal.allowBounce
	wireButtonBounce(btn, wantBounce)
end

--- Crée un bouton 3D dodu Pet Sim 99 complet (`setStyle` anti-redessin, icône BrainCash optionnelle, rebond Trove).
function PetSimMenuTheme.CreateChunkyButton(opts: ChunkyButtonOptions): ChunkyButtonHandle
	local baseZ = opts.zIndex or 22
	local cornerRadius = opts.cornerRadius or 12
	local strokeThickness = opts.strokeThickness or 2.6

	local btn = Instance.new("TextButton")
	btn.Name = opts.name or "ChunkyButton"
	btn.Size = opts.size or UDim2.fromOffset(140, 40)
	if opts.position then
		btn.Position = opts.position
	end
	if opts.anchorPoint then
		btn.AnchorPoint = opts.anchorPoint
	end
	if opts.layoutOrder ~= nil then
		btn.LayoutOrder = opts.layoutOrder
	end
	btn.AutoButtonColor = false
	btn.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	btn.BackgroundTransparency = 0
	btn.BorderSizePixel = 0
	btn.Text = ""
	btn.ZIndex = baseZ
	if opts.parent then
		btn.Parent = opts.parent
	end

	-- Conteneur interne dédié au contenu (jamais de UIListLayout/UIPadding directement sur `btn`)
	local content = Instance.new("Frame")
	content.Name = "Content"
	content.Size = UDim2.fromScale(1, 1)
	content.BackgroundTransparency = 1
	content.ClipsDescendants = opts.withCoinIcon == true
	content.Active = false
	content.Selectable = false
	content.ZIndex = baseZ + 2
	content.Parent = btn

	local coinIcon: Frame? = nil
	local label = Instance.new("TextLabel")
	label.Name = "Label"
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBlack
	label.TextSize = opts.textSize or 14
	label.TextColor3 = PetSimMenuTheme.Colors.TextWhite
	label.Text = opts.text or ""
	label.Active = false
	label.Selectable = false
	label.ZIndex = baseZ + 3

	if opts.withCoinIcon then
		local layout = Instance.new("UIListLayout")
		layout.FillDirection = Enum.FillDirection.Horizontal
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
		layout.VerticalAlignment = Enum.VerticalAlignment.Center
		layout.Padding = UDim.new(0, 5)
		layout.Parent = content

		coinIcon = UISkinHelper.CreateIcon("Hud", "BrainCash", {
			name = "CoinIcon",
			size = UDim2.fromOffset(18, 18),
			layoutOrder = 1,
			zIndex = baseZ + 3,
			parent = content,
		})
		if coinIcon and opts.showCoin == false then
			coinIcon.Visible = false
		end

		label.LayoutOrder = 2
		label.AutomaticSize = Enum.AutomaticSize.X
		label.Size = UDim2.fromScale(0, 0.86)
		label.TextTruncate = Enum.TextTruncate.None
		label.Parent = content
	else
		label.AnchorPoint = Vector2.new(0.5, 0.5)
		label.Position = UDim2.fromScale(0.5, 0.5)
		label.Size = UDim2.new(1, -12, 0.82, 0)
		label.TextScaled = opts.minTextSize ~= nil or opts.maxTextSize ~= nil or opts.textSize == nil
		label.TextTruncate = Enum.TextTruncate.AtEnd
		label.Parent = content
	end

	if opts.minTextSize or opts.maxTextSize then
		label.TextScaled = true
		PetSimMenuTheme.AddTextConstraint(label, opts.minTextSize or 12, opts.maxTextSize or 18)
	end

	local stroke = PetSimMenuTheme.AddTextStroke(label, PetSimMenuTheme.Colors.InkBorder, 1.8, 0.08)

	local lastVariant: ButtonVariant? = nil
	local lastText: string? = nil
	local lastShowCoin: boolean? = nil
	local lastColorOverride: Color3? = nil

	local function setStyle(variant: ButtonVariant, text: string, showCoin: boolean?, textColorOverride: Color3?): ()
		if lastText ~= text then
			lastText = text
			label.Text = text
		end

		local coinFlag = showCoin == true
		if coinIcon and lastShowCoin ~= coinFlag then
			lastShowCoin = coinFlag
			coinIcon.Visible = coinFlag
		end

		if lastVariant == variant and lastColorOverride == textColorOverride then
			return
		end
		lastVariant = variant
		lastColorOverride = textColorOverride

		local resolvedVariant, pal = resolveButtonPalette(variant)
		local finalBounce = if opts.enableBounce ~= nil then opts.enableBounce and pal.allowBounce else pal.allowBounce

		PetSimMenuTheme.ApplyChunkyButton(btn, resolvedVariant, {
			label = label,
			cornerRadius = cornerRadius,
			strokeThickness = strokeThickness,
			enableBounce = finalBounce,
			textColorOverride = textColorOverride,
		})
	end

	setStyle(opts.variant or "Green", opts.text or "", opts.showCoin, opts.textColorOverride)

	return {
		button = btn,
		label = label,
		stroke = stroke,
		coinIcon = coinIcon,
		setStyle = setStyle,
		destroy = function()
			if btn.Parent then
				btn:Destroy()
			end
		end,
	}
end

--- Crée une pilule ressource lumineuse (`BrainCash` or, `OrganParts` cyan, `Timer` ciel) sans troncature.
function PetSimMenuTheme.CreateResourcePill(opts: ResourcePillOptions): ResourcePillHandle
	local kind: ResourcePillKind = opts.kind or "BrainCash"
	local baseZ = opts.zIndex or 23
	local height = opts.height or 34

	local bgColor = PetSimMenuTheme.Colors.GoldPillBg
	local borderColor = PetSimMenuTheme.Colors.GoldPillBorder
	local defaultIconCat = "Hud"
	local defaultIconKey = "BrainCash"

	if kind == "OrganParts" then
		bgColor = PetSimMenuTheme.Colors.CyanPillBg
		borderColor = PetSimMenuTheme.Colors.CyanPillBorder
		defaultIconKey = "OrganParts"
	elseif kind == "Timer" then
		bgColor = PetSimMenuTheme.Colors.SkyPillBg
		borderColor = PetSimMenuTheme.Colors.SkyPillBorder
		defaultIconKey = ""
	end

	local pill = Instance.new("Frame")
	pill.Name = opts.name or `ResourcePill_{kind}`
	if opts.layoutOrder ~= nil then
		pill.LayoutOrder = opts.layoutOrder
	end
	pill.AutomaticSize = Enum.AutomaticSize.X
	pill.Size = UDim2.fromOffset(0, height)
	pill.BackgroundColor3 = bgColor
	pill.BackgroundTransparency = 0
	pill.BorderSizePixel = 0
	pill.ZIndex = baseZ
	if opts.parent then
		pill.Parent = opts.parent
	end

	local minSize = Instance.new("UISizeConstraint")
	minSize.MinSize = Vector2.new(opts.minWidth or 68, height)
	minSize.Parent = pill

	ensureCorner(pill, "__PetSimCorner", 999)
	ensureStroke(pill, "__PetSimBorderStroke", borderColor, 2.2, Enum.ApplyStrokeMode.Border, 0)

	local content = Instance.new("Frame")
	content.Name = "Content"
	content.AutomaticSize = Enum.AutomaticSize.X
	content.Size = UDim2.fromScale(0, 1)
	content.BackgroundTransparency = 1
	content.ZIndex = baseZ + 1
	content.Parent = pill

	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, opts.padLeft or 8)
	pad.PaddingRight = UDim.new(0, opts.padRight or 10)
	pad.Parent = content

	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.Padding = UDim.new(0, 5)
	layout.Parent = content

	local iconPx = opts.iconSize or 20
	local iconKey = if opts.iconKey ~= nil then opts.iconKey else defaultIconKey
	local iconCat = opts.iconCategory or defaultIconCat
	local iconObj: GuiObject

	if iconKey ~= "" then
		iconObj = UISkinHelper.CreateIcon(iconCat, iconKey, {
			name = "Icon",
			size = UDim2.fromOffset(iconPx, iconPx),
			layoutOrder = 1,
			zIndex = baseZ + 2,
			parent = content,
		})
	else
		local timerGlyph = Instance.new("TextLabel")
		timerGlyph.Name = "Icon"
		timerGlyph.LayoutOrder = 1
		timerGlyph.BackgroundTransparency = 1
		timerGlyph.Size = UDim2.fromOffset(iconPx, iconPx)
		timerGlyph.Font = Enum.Font.GothamBlack
		timerGlyph.Text = "⏱️"
		timerGlyph.TextSize = math.max(12, iconPx - 2)
		timerGlyph.TextColor3 = PetSimMenuTheme.Colors.TextDark
		timerGlyph.ZIndex = baseZ + 2
		timerGlyph.Parent = content
		iconObj = timerGlyph
	end

	local valueLbl = Instance.new("TextLabel")
	valueLbl.Name = "Value"
	valueLbl.LayoutOrder = 2
	valueLbl.BackgroundTransparency = 1
	valueLbl.AutomaticSize = Enum.AutomaticSize.X
	valueLbl.Size = UDim2.fromScale(0, 1)
	valueLbl.Font = Enum.Font.GothamBlack
	valueLbl.TextSize = opts.textSize or 13
	valueLbl.TextTruncate = Enum.TextTruncate.None
	valueLbl.TextColor3 = PetSimMenuTheme.Colors.TextDark
	valueLbl.Text = opts.initialText or "0"
	valueLbl.ZIndex = baseZ + 2
	valueLbl.Parent = content

	return {
		frame = pill,
		content = content,
		icon = iconObj,
		valueLabel = valueLbl,
		pad = pad,
	}
end

--- Retourne la configuration opt-in `PreviewStyleOptions` pour `OrganViewportPreview`.
function PetSimMenuTheme.GetViewportStyleOptions(): PreviewStyleOptions
	return {
		backdropColor = Color3.fromRGB(145, 224, 255),
		backdropTransparency = 1,
		hidePedestal = true,
		ambient = Color3.fromRGB(220, 232, 245),
		lightColor = Color3.fromRGB(255, 252, 242),
		frenchLabels = true,
		pillStyle = {
			bgColor = PetSimMenuTheme.Colors.WindowTop,
			bgTransparency = 0.04,
			textColor = PetSimMenuTheme.Colors.TextDark,
			selectedBgColor = Color3.fromRGB(255, 230, 112),
			selectedTextColor = PetSimMenuTheme.Colors.TextDark,
			borderColor = PetSimMenuTheme.Colors.InkBorder,
			selectedBorderColor = Color3.fromRGB(214, 134, 8),
			strokeEnabled = false,
			textSize = 12,
		},
	}
end

return PetSimMenuTheme

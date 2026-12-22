--!strict
--[[
	================================================================================
	UISkinHelper.luau — Moteur d'Habillage UI Débranchable (Étape 28)
	================================================================================
	Rôle dans Brainrot Garden :
	  - Applique les assets PNG RGBA 9-slice, icônes, bannières de thèmes et socle
	    holographique définis dans `ReplicatedStorage.Shared.UIThemeAssets`.
	  - Respecte en temps réel l'interrupteur `UIThemeAssets.USE_SKIN_ASSETS` :
	    * `true`  : affiche les PNG RGBA 9-slice / icônes / bannières / holo.
	    * `false` : bascule instantanément sur un rendu plat moderne propre
	      (`UICorner` + `UIStroke` + palette `UIHelpers.COLORS`) sans casser aucun
	      bouton, clic ou texte gameplay.
	  - Nettoie 100 % des connexions (`RenderStepped`, `Destroying`, `Text` sync)
	    via `ReplicatedStorage.Shared.Trove` pour garantir zéro fuite mémoire.
	================================================================================
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local SharedFolder = ReplicatedStorage:WaitForChild("Shared")
local UIThemeAssets = (require :: any)(SharedFolder:WaitForChild("UIThemeAssets"))
local Trove = (require :: any)(SharedFolder:WaitForChild("Trove"))
local UIHelpers = (require :: any)(script.Parent:WaitForChild("UIHelpers"))

export type ButtonVariant = "Green" | "Slate" | "Blue" | "Purple" | "Gold" | "Red" | "RedClose" | "Muted" | "Danger"

export type FrameSkinOptions = {
	sliceScale: number?,
	fallbackColor: Color3?,
	fallbackStroke: Color3?,
	fallbackCorner: number?,
	strokeThickness: number?,
	imageColor3: Color3?,
	variant: string?,
}

export type ButtonSkinOptions = FrameSkinOptions & {
	hideTextWhenSkinned: boolean?,
	enableHoverFeedback: boolean?,
}

export type SlotSkinOptions = FrameSkinOptions & {
	isActive: boolean?,
}

export type IconOptions = {
	name: string?,
	size: UDim2?,
	position: UDim2?,
	anchorPoint: Vector2?,
	layoutOrder: number?,
	zIndex: number?,
	aspectRatio: number?,
	parent: Instance?,
}

export type ThemeBannerOptions = {
	text: string?,
	showLabel: boolean?,
	useNineSlice: boolean?,
	sliceScale: number?,
	textSize: number?,
	font: Enum.Font?,
}

export type HoloPedestalOptions = {
	name: string?,
	size: UDim2?,
	position: UDim2?,
	anchorPoint: Vector2?,
	zIndex: number?,
	rotationSpeedDeg: number?,
	imageTransparency: number?,
	tiltScaleY: number?,
}

export type RarityDiamondOptions = {
	name: string?,
	size: UDim2?,
	position: UDim2?,
	anchorPoint: Vector2?,
	layoutOrder: number?,
	zIndex: number?,
	parent: Instance?,
}

export type DottedConnectorOptions = {
	name: string?,
	dotCount: number?,
	dotSizePx: number?,
	color: Color3?,
	transparency: number?,
	zIndex: number?,
}

type TrackedBinding = {
	target: GuiObject,
	trove: any,
	apply: (skinEnabled: boolean) -> (),
	origBgTransparency: number,
	origBgColor: Color3,
	origTextTransparency: number?,
	baseImageColor: Color3,
	hoverEnabled: boolean,
	textSignalsWired: boolean,
	iconCategory: string?,
	iconKey: string?,
}

local UISkinHelper = {}

-- Table faible-logique (nettoyée sur Destroying via Trove) des éléments habillés actifs
local _bindings: { [GuiObject]: TrackedBinding } = {}

local SKIN_BG_NAME = "__UISkinBg"
local SKIN_TEXT_NAME = "__UISkinText"
local FALLBACK_CORNER_NAME = "__UISkinFallbackCorner"
local FALLBACK_STROKE_NAME = "__UISkinFallbackStroke"
local HOLO_RING_NAME = "__UISkinHoloRing"

-- Crée ou réinitialise le binding Trove associé à un GuiObject
local function getOrCreateBinding(target: GuiObject): TrackedBinding
	local existing = _bindings[target]
	if existing then
		return existing
	end

	local trove = Trove.new()
	local origTextTrans: number? = nil
	if target:IsA("TextButton") or target:IsA("TextLabel") then
		origTextTrans = target.TextTransparency
	end

	local binding: TrackedBinding = {
		target = target,
		trove = trove,
		apply = function(_enabled: boolean) end,
		origBgTransparency = target.BackgroundTransparency,
		origBgColor = target.BackgroundColor3,
		origTextTransparency = origTextTrans,
		baseImageColor = Color3.new(1, 1, 1),
		hoverEnabled = false,
		textSignalsWired = false,
		iconCategory = nil,
		iconKey = nil,
	}

	_bindings[target] = binding

	-- Nettoyage garanti dès que l'objet UI est détruit
	trove:Connect(target.Destroying, function()
		if _bindings[target] == binding then
			_bindings[target] = nil
		end
		trove:Clean()
	end)

	return binding
end

-- Récupère ou crée un enfant UICorner dédié au mode fallback plat
local function ensureFallbackCorner(target: GuiObject, radius: number, enabled: boolean): ()
	local corner = target:FindFirstChild(FALLBACK_CORNER_NAME)
	if enabled then
		if not corner or not corner:IsA("UICorner") then
			if corner then
				corner:Destroy()
			end
			local newCorner = Instance.new("UICorner")
			newCorner.Name = FALLBACK_CORNER_NAME
			newCorner.Parent = target
			corner = newCorner
		end
		(corner :: UICorner).CornerRadius = UDim.new(0, radius)
	else
		if corner then
			corner:Destroy()
		end
	end
end

-- Récupère ou crée un enfant UIStroke dédié au mode fallback plat
local function ensureFallbackStroke(target: GuiObject, color: Color3, thickness: number, enabled: boolean): ()
	local stroke = target:FindFirstChild(FALLBACK_STROKE_NAME)
	if enabled then
		if not stroke or not stroke:IsA("UIStroke") then
			if stroke then
				stroke:Destroy()
			end
			local newStroke = Instance.new("UIStroke")
			newStroke.Name = FALLBACK_STROKE_NAME
			newStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
			newStroke.Parent = target
			stroke = newStroke
		end
		local s = stroke :: UIStroke
		s.Color = color
		s.Thickness = thickness
		s.Transparency = 0
		s.Enabled = true
	else
		if stroke then
			stroke:Destroy()
		end
	end
end

-- Récupère ou crée le calque ImageLabel arrière-plan (`__UISkinBg`) sur un Frame / TextButton / TextLabel
local function ensureSkinBg(target: GuiObject): ImageLabel
	local existing = target:FindFirstChild(SKIN_BG_NAME)
	if existing and existing:IsA("ImageLabel") then
		return existing
	end
	if existing then
		existing:Destroy()
	end

	local bg = Instance.new("ImageLabel")
	bg.Name = SKIN_BG_NAME
	bg.BackgroundTransparency = 1
	bg.BorderSizePixel = 0
	bg.Position = UDim2.fromScale(0, 0)
	bg.Size = UDim2.fromScale(1, 1)
	bg.ZIndex = target.ZIndex
	bg.Active = false
	bg.Selectable = false
	bg.Parent = target
	return bg
end

-- Miroir texte au-dessus du 9-slice quand la cible est un TextButton ou TextLabel
local function syncTextMirror(
	target: GuiObject,
	binding: TrackedBinding,
	skinActive: boolean,
	hideTextWhenSkinned: boolean
): ()
	if not (target:IsA("TextButton") or target:IsA("TextLabel")) then
		return
	end

	local textObj = target :: TextButton | TextLabel
	local mirror = target:FindFirstChild(SKIN_TEXT_NAME)

	if not skinActive then
		if mirror then
			mirror:Destroy()
		end
		textObj.TextTransparency = binding.origTextTransparency or 0
		return
	end

	if hideTextWhenSkinned then
		if mirror then
			mirror:Destroy()
		end
		textObj.TextTransparency = 1
		return
	end

	-- Synchronise automatiquement le texte même si `target.Text` est initialement vide (`""`)
	if not binding.textSignalsWired then
		binding.textSignalsWired = true
		binding.trove:Connect(textObj:GetPropertyChangedSignal("Text"), function()
			local currentMirror = target:FindFirstChild(SKIN_TEXT_NAME)
			if textObj.Text == "" then
				if currentMirror then
					currentMirror:Destroy()
				end
			elseif currentMirror and currentMirror:IsA("TextLabel") then
				currentMirror.Text = textObj.Text
			elseif UIThemeAssets.IsSkinEnabled() and not hideTextWhenSkinned then
				syncTextMirror(target, binding, hideTextWhenSkinned)
			end
		end)
		binding.trove:Connect(textObj:GetPropertyChangedSignal("TextColor3"), function()
			local currentMirror = target:FindFirstChild(SKIN_TEXT_NAME)
			if currentMirror and currentMirror:IsA("TextLabel") then
				currentMirror.TextColor3 = textObj.TextColor3
			end
		end)
	end

	-- Si aucun texte n'est affiché sur la cible, inutile de créer un miroir pour l'instant
	if textObj.Text == "" then
		if mirror then
			mirror:Destroy()
		end
		return
	end

	local label: TextLabel
	if mirror and mirror:IsA("TextLabel") then
		label = mirror
	else
		if mirror then
			mirror:Destroy()
		end
		label = Instance.new("TextLabel")
		label.Name = SKIN_TEXT_NAME
		label.BackgroundTransparency = 1
		label.BorderSizePixel = 0
		label.AnchorPoint = Vector2.new(0.5, 0.5)
		label.Position = UDim2.fromScale(0.5, 0.5)
		label.Size = UDim2.fromScale(0.86, 0.66)
		label.Active = false
		label.Selectable = false

		local stroke = Instance.new("UIStroke")
		stroke.Color = Color3.fromRGB(16, 22, 34)
		stroke.Thickness = 1.6
		stroke.Transparency = 0.25
		stroke.Parent = label

		label.Parent = target
	end

	label.Text = textObj.Text
	label.Font = textObj.Font
	label.TextColor3 = textObj.TextColor3
	label.TextSize = textObj.TextSize
	label.TextScaled = textObj.TextScaled
	label.TextWrapped = textObj.TextWrapped
	label.TextXAlignment = textObj.TextXAlignment
	label.TextYAlignment = textObj.TextYAlignment
	label.ZIndex = target.ZIndex + 1

	-- Masque le texte natif de `target` (qui serait sinon masqué derrière `__UISkinBg`)
	textObj.TextTransparency = 1
end

-- Applique un asset cadre/bouton 9-slice générique avec gestion automatique du fallback plat
local function applyFrameSpec(
	target: GuiObject,
	specKey: string,
	opts: FrameSkinOptions?,
	hideTextWhenSkinned: boolean?
): ()
	local spec = UIThemeAssets.GetFrameSpec(specKey)
	if not spec then
		return
	end

	local binding = getOrCreateBinding(target)
	local sliceScale = if opts and opts.sliceScale then opts.sliceScale else spec.sliceScale
	local fbColor = if opts and opts.fallbackColor then opts.fallbackColor else spec.fallbackColor
	local fbStroke = if opts and opts.fallbackStroke then opts.fallbackStroke else spec.fallbackStroke
	local fbCorner = if opts and opts.fallbackCorner then opts.fallbackCorner else spec.fallbackCorner
	local strokeThickness = if opts and opts.strokeThickness then opts.strokeThickness else 2
	local imgColor = if opts and opts.imageColor3 then opts.imageColor3 else Color3.new(1, 1, 1)
	local hideText = hideTextWhenSkinned == true
	binding.baseImageColor = imgColor

	local function apply(skinEnabled: boolean)
		local assetId = if skinEnabled then UIThemeAssets.GetRawAssetId("Frames", specKey) else ""
		local useImage = skinEnabled and assetId ~= ""

		if target:IsA("ImageButton") or target:IsA("ImageLabel") then
			local imgTarget = target :: ImageButton | ImageLabel
			if useImage then
				imgTarget.BackgroundTransparency = 1
				imgTarget.Image = assetId
				imgTarget.ImageColor3 = imgColor
				imgTarget.ImageTransparency = 0
				if spec.isNineSlice then
					imgTarget.ScaleType = Enum.ScaleType.Slice
					imgTarget.SliceCenter = spec.sliceCenter
					imgTarget.SliceScale = sliceScale
				else
					imgTarget.ScaleType = Enum.ScaleType.Fit
				end
				ensureFallbackCorner(target, fbCorner, false)
				ensureFallbackStroke(target, fbStroke, strokeThickness, false)
			else
				imgTarget.Image = ""
				imgTarget.BackgroundTransparency = 0
				imgTarget.BackgroundColor3 = fbColor
				ensureFallbackCorner(target, fbCorner, true)
				ensureFallbackStroke(target, fbStroke, strokeThickness, true)
			end
			return
		end

		-- Cas Frame / TextButton / TextLabel : calque enfant `__UISkinBg`
		if useImage then
			target.BackgroundTransparency = 1
			local bg = ensureSkinBg(target)
			bg.Image = assetId
			bg.ImageColor3 = imgColor
			bg.ImageTransparency = 0
			bg.Visible = true
			if spec.isNineSlice then
				bg.ScaleType = Enum.ScaleType.Slice
				bg.SliceCenter = spec.sliceCenter
				bg.SliceScale = sliceScale
			else
				bg.ScaleType = Enum.ScaleType.Fit
			end
			ensureFallbackCorner(target, fbCorner, false)
			ensureFallbackStroke(target, fbStroke, strokeThickness, false)
			syncTextMirror(target, binding, true, hideText)
		else
			local existingBg = target:FindFirstChild(SKIN_BG_NAME)
			if existingBg and existingBg:IsA("ImageLabel") then
				existingBg.Visible = false
			end
			target.BackgroundTransparency = 0
			target.BackgroundColor3 = fbColor
			ensureFallbackCorner(target, fbCorner, true)
			ensureFallbackStroke(target, fbStroke, strokeThickness, true)
			syncTextMirror(target, binding, false, false)
		end
	end

	binding.apply = apply
	apply(UIThemeAssets.IsSkinEnabled())
end

--- Applique le cadre principal 9-slice « GW2 Moderne 2026 » (`Panel_GW2_Steel`) ou le fallback ardoise/acier.
function UISkinHelper.ApplyPanelSkin(target: GuiObject, opts: FrameSkinOptions?): ()
	local merged: FrameSkinOptions = if opts then table.clone(opts) else {}
	if not merged.fallbackColor then
		merged.fallbackColor = Color3.fromRGB(28, 43, 59)
	end
	if not merged.fallbackStroke then
		merged.fallbackStroke = Color3.fromRGB(154, 178, 190)
	end
	if not merged.strokeThickness then
		merged.strokeThickness = 3
	end
	applyFrameSpec(target, "PanelDarkTech", merged, false)
end

--- Applique une cuve intérieure encastrée ardoise foncé (`Panel_GW2_Inset`) pour listes, grilles et scène 3D.
function UISkinHelper.ApplyInsetSkin(target: GuiObject, opts: FrameSkinOptions?): ()
	local merged: FrameSkinOptions = if opts then table.clone(opts) else {}
	if not merged.fallbackColor then
		merged.fallbackColor = Color3.fromRGB(22, 34, 48)
	end
	if not merged.fallbackStroke then
		merged.fallbackStroke = Color3.fromRGB(84, 108, 124)
	end
	if not merged.strokeThickness then
		merged.strokeThickness = 1.5
	end
	applyFrameSpec(target, "PanelInset", merged, false)
end

--- Applique la pancarte bois 9-slice (`WoodPlank_GW2`) pour étiquettes contextuelles (ex. SeedInfoCard).
function UISkinHelper.ApplyWoodPlankSkin(target: GuiObject, opts: FrameSkinOptions?): ()
	local merged: FrameSkinOptions = if opts then table.clone(opts) else {}
	if not merged.fallbackColor then
		merged.fallbackColor = Color3.fromRGB(184, 130, 76)
	end
	if not merged.fallbackStroke then
		merged.fallbackStroke = Color3.fromRGB(68, 38, 16)
	end
	if not merged.strokeThickness then
		merged.strokeThickness = 2
	end
	applyFrameSpec(target, "WoodPlank", merged, false)
end

--- Applique le ruban titre riveté ardoise/acier (`Header_GW2_Slate`).
function UISkinHelper.ApplyHeaderSkin(target: GuiObject, opts: FrameSkinOptions?): ()
	applyFrameSpec(target, "HeaderMetal", opts, false)
end

--- Applique un skin bouton 9-slice GW2 (`Green`, `Slate`, `Gold`, `Red`, `RedClose`, `Muted`, `Danger` ; `Blue`/`Purple` mappés sur `Slate`).
function UISkinHelper.ApplyButtonSkin(target: GuiObject, variant: ButtonVariant?, opts: ButtonSkinOptions?): ()
	local chosen: ButtonVariant = variant or "Green"
	local specKey: string
	local mergedOpts: ButtonSkinOptions = if opts then table.clone(opts) else {}

	if chosen == "Green" then
		specKey = "BtnGreen"
	elseif chosen == "Slate" or chosen == "Blue" or chosen == "Purple" then
		specKey = "BtnSlate"
	elseif chosen == "Gold" then
		specKey = "BtnGold"
	elseif chosen == "Red" or chosen == "Danger" then
		specKey = "BtnRed"
	elseif chosen == "Muted" then
		specKey = "BtnSlate"
		if not mergedOpts.imageColor3 then
			mergedOpts.imageColor3 = Color3.fromRGB(156, 170, 186)
		end
		if not mergedOpts.fallbackColor then
			mergedOpts.fallbackColor = Color3.fromRGB(38, 52, 68)
		end
		if not mergedOpts.fallbackStroke then
			mergedOpts.fallbackStroke = Color3.fromRGB(84, 102, 118)
		end
	else
		specKey = "BtnRedClose"
	end

	-- Sur Btn_RedClose, la croix X blanche est déjà dessinée dans le PNG ; Muted/Danger gardent le texte visible
	local hideText = if mergedOpts.hideTextWhenSkinned ~= nil
		then mergedOpts.hideTextWhenSkinned
		else (chosen == "RedClose")

	applyFrameSpec(target, specKey, mergedOpts, hideText)

	-- Micro-feedback survol / pression dynamique (respecte la teinte de la variante active, sans jamais doubler les connexions)
	local wantHover = if mergedOpts.enableHoverFeedback ~= nil then mergedOpts.enableHoverFeedback else true
	local binding = getOrCreateBinding(target)
	binding.hoverEnabled = wantHover

	if target:IsA("GuiButton") then
		if not target:GetAttribute("__UISkinHoverWired") then
			target:SetAttribute("__UISkinHoverWired", true)
			local btn = target :: GuiButton
			local function setTint(tint: Color3)
				if target:IsA("ImageButton") then
					target.ImageColor3 = tint
				else
					local bg = target:FindFirstChild(SKIN_BG_NAME)
					if bg and bg:IsA("ImageLabel") then
						bg.ImageColor3 = tint
					end
				end
			end

			local function scaleColor(base: Color3, factor: number): Color3
				return Color3.new(
					math.clamp(base.R * factor, 0, 1),
					math.clamp(base.G * factor, 0, 1),
					math.clamp(base.B * factor, 0, 1)
				)
			end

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

			binding.trove:Connect(btn.MouseEnter, function()
				if UIThemeAssets.IsSkinEnabled() and binding.hoverEnabled and btn.Active and hasHoverPointer() then
					setTint(binding.baseImageColor:Lerp(Color3.new(1, 1, 1), 0.14))
				end
			end)
			binding.trove:Connect(btn.MouseLeave, function()
				if UIThemeAssets.IsSkinEnabled() and binding.hoverEnabled then
					setTint(binding.baseImageColor)
				end
			end)
			binding.trove:Connect(btn.MouseButton1Down, function()
				if UIThemeAssets.IsSkinEnabled() and binding.hoverEnabled and btn.Active then
					setTint(scaleColor(binding.baseImageColor, 0.82))
				end
			end)
			binding.trove:Connect(btn.MouseButton1Up, function()
				if UIThemeAssets.IsSkinEnabled() and binding.hoverEnabled then
					-- Sur tactile, toujours restaurer la teinte de base pour éviter un bouton éclairci bloqué
					if hasHoverPointer() and btn.Active then
						setTint(binding.baseImageColor:Lerp(Color3.new(1, 1, 1), 0.08))
					else
						setTint(binding.baseImageColor)
					end
				end
			end)
		end
	end
end

--- Applique un cadre de case ardoise/or GW2 (`Slot_GW2_Slate` ou `Slot_GW2_Gold`).
function UISkinHelper.ApplySlotSkin(target: GuiObject, isActive: boolean?, opts: SlotSkinOptions?): ()
	local active = if isActive ~= nil then isActive else (if opts and opts.isActive == true then true else false)
	local specKey = if active then "SlotActiveGlow" else "SlotDefault"
	local merged: FrameSkinOptions = if opts then table.clone(opts) else {}
	if not merged.fallbackColor then
		merged.fallbackColor = if active then Color3.fromRGB(252, 212, 78) else Color3.fromRGB(48, 68, 90)
	end
	if not merged.fallbackStroke then
		merged.fallbackStroke = if active then Color3.fromRGB(152, 92, 10) else Color3.fromRGB(132, 156, 170)
	end
	applyFrameSpec(target, specKey, merged, false)
end

--- Ajoute un calque discret de rayons radiaux (`Sunburst_GW2`) en arrière-plan d'une scène 3D (débranchable).
function UISkinHelper.AttachSunburst(
	parent: GuiObject,
	opts: { name: string?, transparency: number?, zIndex: number?, color: Color3? }?
): ImageLabel
	local imgName = if opts and opts.name then opts.name else "__UISkinSunburst"
	local old = parent:FindFirstChild(imgName)
	if old then
		old:Destroy()
	end

	local img = Instance.new("ImageLabel")
	img.Name = imgName
	img.BackgroundTransparency = 1
	img.BorderSizePixel = 0
	img.AnchorPoint = Vector2.new(0.5, 0.5)
	img.Position = UDim2.fromScale(0.5, 0.5)
	img.Size = UDim2.fromScale(1.1, 1.1)
	img.ScaleType = Enum.ScaleType.Fit
	img.ImageColor3 = if opts and opts.color then opts.color else Color3.fromRGB(178, 224, 255)
	img.ImageTransparency = if opts and opts.transparency ~= nil then opts.transparency else 0.12
	img.ZIndex = if opts and opts.zIndex then opts.zIndex else math.max(1, parent.ZIndex + 1)
	img.Active = false
	img.Selectable = false
	img.Parent = parent

	local binding = getOrCreateBinding(img)
	binding.apply = function(skinEnabled: boolean)
		local rawId = if skinEnabled then UIThemeAssets.GetRawAssetId("Frames", "Sunburst") else ""
		img.Image = rawId
		img.Visible = skinEnabled and rawId ~= ""
	end
	binding.apply(UIThemeAssets.IsSkinEnabled())
	return img
end

--- Ajoute une touche organique discrète de feuilles PvZ (`LeafSprig_GW2`) sur un coin de cadre (débranchable).
function UISkinHelper.AttachCornerLeaves(
	parent: GuiObject,
	opts: {
		name: string?,
		position: UDim2?,
		size: UDim2?,
		rotation: number?,
		zIndex: number?,
	}?
): ImageLabel
	local imgName = if opts and opts.name then opts.name else "__UISkinLeafSprig"
	local old = parent:FindFirstChild(imgName)
	if old then
		old:Destroy()
	end

	local img = Instance.new("ImageLabel")
	img.Name = imgName
	img.BackgroundTransparency = 1
	img.BorderSizePixel = 0
	img.AnchorPoint = Vector2.new(0.5, 0.5)
	img.Position = if opts and opts.position then opts.position else UDim2.fromOffset(6, -4)
	img.Size = if opts and opts.size then opts.size else UDim2.fromOffset(38, 38)
	img.Rotation = if opts and opts.rotation then opts.rotation else -14
	img.ScaleType = Enum.ScaleType.Fit
	img.ZIndex = if opts and opts.zIndex then opts.zIndex else math.max(1, parent.ZIndex - 1)
	img.Active = false
	img.Selectable = false
	img.Parent = parent

	local binding = getOrCreateBinding(img)
	binding.apply = function(skinEnabled: boolean)
		local rawId = if skinEnabled then UIThemeAssets.GetRawAssetId("Frames", "LeafSprig") else ""
		img.Image = rawId
		img.Visible = skinEnabled and rawId ~= ""
	end
	binding.apply(UIThemeAssets.IsSkinEnabled())
	return img
end

--- Crée une icône responsive (`Frame` léger + `ImageLabel` + fallback texte plat) pilotée par `USE_SKIN_ASSETS`.
function UISkinHelper.CreateIcon(category: string, key: string, opts: IconOptions?): Frame
	local spec = UIThemeAssets.GetIconSpec(category, key)

	local container = Instance.new("Frame")
	container.Name = if opts and opts.name then opts.name else `Icon_{category}_{key}`
	container.BackgroundTransparency = 1
	container.BorderSizePixel = 0
	container.Size = if opts and opts.size then opts.size else UDim2.fromScale(1, 1)
	container.Position = if opts and opts.position then opts.position else UDim2.fromScale(0.5, 0.5)
	container.AnchorPoint = if opts and opts.anchorPoint then opts.anchorPoint else Vector2.new(0.5, 0.5)
	if opts and opts.layoutOrder then
		container.LayoutOrder = opts.layoutOrder
	end
	if opts and opts.zIndex then
		container.ZIndex = opts.zIndex
	end

	local ratio = Instance.new("UIAspectRatioConstraint")
	ratio.AspectRatio = if opts and opts.aspectRatio then opts.aspectRatio else 1
	ratio.Parent = container

	local img = Instance.new("ImageLabel")
	img.Name = "IconImage"
	img.BackgroundTransparency = 1
	img.BorderSizePixel = 0
	img.Size = UDim2.fromScale(1, 1)
	img.Position = UDim2.fromScale(0.5, 0.5)
	img.AnchorPoint = Vector2.new(0.5, 0.5)
	img.ScaleType = Enum.ScaleType.Fit
	img.ZIndex = container.ZIndex + 1
	img.Parent = container

	local fallbackBadge = Instance.new("Frame")
	fallbackBadge.Name = "FallbackBadge"
	fallbackBadge.BorderSizePixel = 0
	fallbackBadge.Size = UDim2.fromScale(0.88, 0.88)
	fallbackBadge.Position = UDim2.fromScale(0.5, 0.5)
	fallbackBadge.AnchorPoint = Vector2.new(0.5, 0.5)
	fallbackBadge.BackgroundColor3 = if spec then spec.fallbackColor else UIHelpers.COLORS.AccentBlue
	fallbackBadge.ZIndex = container.ZIndex + 1
	fallbackBadge.Parent = container
	UIHelpers.addCorner(fallbackBadge, 10)
	UIHelpers.addStroke(fallbackBadge, Color3.fromRGB(240, 246, 255), 1.5, 0.25)

	local fallbackLabel = Instance.new("TextLabel")
	fallbackLabel.Name = "FallbackText"
	fallbackLabel.BackgroundTransparency = 1
	fallbackLabel.Size = UDim2.fromScale(0.9, 0.72)
	fallbackLabel.Position = UDim2.fromScale(0.5, 0.5)
	fallbackLabel.AnchorPoint = Vector2.new(0.5, 0.5)
	fallbackLabel.Font = Enum.Font.GothamBlack
	fallbackLabel.TextColor3 = UIHelpers.COLORS.TextPrimary
	fallbackLabel.TextScaled = true
	fallbackLabel.Text = if spec then spec.fallbackText else string.upper(string.sub(key, 1, 4))
	fallbackLabel.ZIndex = container.ZIndex + 2
	fallbackLabel.Parent = fallbackBadge

	local binding = getOrCreateBinding(container)
	binding.iconCategory = category
	binding.iconKey = key
	binding.apply = function(skinEnabled: boolean)
		local activeCat = binding.iconCategory or category
		local activeKey = binding.iconKey or key
		local activeSpec = UIThemeAssets.GetIconSpec(activeCat, activeKey)
		fallbackBadge.BackgroundColor3 = if activeSpec then activeSpec.fallbackColor else UIHelpers.COLORS.AccentBlue
		fallbackLabel.Text = if activeSpec then activeSpec.fallbackText else string.upper(string.sub(activeKey, 1, 4))

		local rawId = if skinEnabled then UIThemeAssets.GetRawAssetId(activeCat, activeKey) else ""
		local showImg = skinEnabled and rawId ~= ""
		img.Image = rawId
		img.Visible = showImg
		fallbackBadge.Visible = not showImg
	end

	binding.apply(UIThemeAssets.IsSkinEnabled())

	if opts and opts.parent then
		container.Parent = opts.parent
	end

	return container
end

--- Met à jour dynamiquement la catégorie et la clé d'une icône existante (pour cellules poolées Shop/Codex/Hotbar).
function UISkinHelper.UpdateIcon(container: GuiObject, category: string, key: string): ()
	if not container then
		return
	end
	local binding = _bindings[container]
	if binding then
		binding.iconCategory = category
		binding.iconKey = key
		binding.apply(UIThemeAssets.IsSkinEnabled())
		return
	end

	-- Repli si le conteneur a été créé manuellement hors `CreateIcon`
	local img = container:FindFirstChild("IconImage")
	local fallbackBadge = container:FindFirstChild("FallbackBadge")
	local spec = UIThemeAssets.GetIconSpec(category, key)
	local skinEnabled = UIThemeAssets.IsSkinEnabled()
	local rawId = if skinEnabled then UIThemeAssets.GetRawAssetId(category, key) else ""
	local showImg = skinEnabled and rawId ~= ""

	if img and img:IsA("ImageLabel") then
		img.Image = rawId
		img.Visible = showImg
	end
	if fallbackBadge and fallbackBadge:IsA("GuiObject") then
		fallbackBadge.BackgroundColor3 = if spec then spec.fallbackColor else UIHelpers.COLORS.AccentBlue
		fallbackBadge.Visible = not showImg
		local fbText = fallbackBadge:FindFirstChild("FallbackText")
		if fbText and fbText:IsA("TextLabel") then
			fbText.Text = if spec then spec.fallbackText else string.upper(string.sub(key, 1, 4))
		end
	end
end

--- Indique si un asset skin PNG est actuellement actif et disponible pour `(category, key)`.
function UISkinHelper.HasSkinAsset(category: string, key: string): boolean
	if not UIThemeAssets.IsSkinEnabled() then
		return false
	end
	return UIThemeAssets.GetRawAssetId(category, key) ~= ""
end

local RARITY_DIAMOND_COLORS: { [string]: Color3 } = {
	Commun = Color3.fromRGB(154, 168, 194),
	Rare = Color3.fromRGB(64, 156, 255),
	Epique = Color3.fromRGB(178, 86, 255),
	["Épique"] = Color3.fromRGB(178, 86, 255),
	Legendaire = Color3.fromRGB(255, 204, 54),
	["Légendaire"] = Color3.fromRGB(255, 204, 54),
	Mythique = Color3.fromRGB(58, 238, 255),
	Brainrot = Color3.fromRGB(255, 58, 214),
}

--- Crée un badge circulaire d'élément (Feu, Gel, Acide, Brainrot). Retourne `nil` si vide, `"Neutre"` ou inconnu.
function UISkinHelper.CreateElementCircle(elementId: string, opts: IconOptions?): Frame?
	if type(elementId) ~= "string" or elementId == "" or elementId == "Neutre" then
		return nil
	end

	local spec = UIThemeAssets.GetIconSpec("Elements", elementId)
	if not spec then
		return nil
	end

	local circle = Instance.new("Frame")
	circle.Name = if opts and opts.name then opts.name else `ElemCircle_{elementId}`
	circle.BackgroundColor3 = Color3.fromRGB(16, 20, 32)
	circle.BackgroundTransparency = 0.14
	circle.BorderSizePixel = 0
	circle.Size = if opts and opts.size then opts.size else UDim2.fromOffset(22, 22)
	circle.Position = if opts and opts.position then opts.position else UDim2.fromScale(0.5, 0.5)
	circle.AnchorPoint = if opts and opts.anchorPoint then opts.anchorPoint else Vector2.new(0.5, 0.5)
	if opts and opts.layoutOrder then
		circle.LayoutOrder = opts.layoutOrder
	end
	if opts and opts.zIndex then
		circle.ZIndex = opts.zIndex
	end

	local ratio = Instance.new("UIAspectRatioConstraint")
	ratio.AspectRatio = if opts and opts.aspectRatio then opts.aspectRatio else 1
	ratio.Parent = circle

	UIHelpers.addCorner(circle, 999)
	UIHelpers.addStroke(circle, spec.fallbackColor, 1.8, 0.08)

	UISkinHelper.CreateIcon("Elements", elementId, {
		name = "ElementIcon",
		size = UDim2.fromScale(0.78, 0.78),
		position = UDim2.fromScale(0.5, 0.5),
		anchorPoint = Vector2.new(0.5, 0.5),
		zIndex = circle.ZIndex + 1,
		parent = circle,
	})

	if opts and opts.parent then
		circle.Parent = opts.parent
	end

	return circle
end

--- Crée un badge losange (Rotation = 45) teinté selon la rareté (Commun, Rare, Epique, Legendaire, Mythique, Brainrot).
function UISkinHelper.CreateRarityDiamond(rarity: string, opts: RarityDiamondOptions?): Frame
	local rarityKey = if type(rarity) == "string" and rarity ~= "" then rarity else "Commun"
	local color = RARITY_DIAMOND_COLORS[rarityKey] or RARITY_DIAMOND_COLORS.Commun

	local container = Instance.new("Frame")
	container.Name = if opts and opts.name then opts.name else `RarityDiamond_{rarityKey}`
	container.BackgroundTransparency = 1
	container.BorderSizePixel = 0
	container.Size = if opts and opts.size then opts.size else UDim2.fromOffset(14, 14)
	container.Position = if opts and opts.position then opts.position else UDim2.fromScale(0.5, 0.5)
	container.AnchorPoint = if opts and opts.anchorPoint then opts.anchorPoint else Vector2.new(0.5, 0.5)
	if opts and opts.layoutOrder then
		container.LayoutOrder = opts.layoutOrder
	end
	if opts and opts.zIndex then
		container.ZIndex = opts.zIndex
	end

	local containerRatio = Instance.new("UIAspectRatioConstraint")
	containerRatio.AspectRatio = 1
	containerRatio.Parent = container

	local diamond = Instance.new("Frame")
	diamond.Name = "Diamond"
	diamond.AnchorPoint = Vector2.new(0.5, 0.5)
	diamond.Position = UDim2.fromScale(0.5, 0.5)
	diamond.Size = UDim2.fromScale(0.7, 0.7)
	diamond.Rotation = 45
	diamond.BackgroundColor3 = color
	diamond.BorderSizePixel = 0
	diamond.ZIndex = container.ZIndex + 1
	diamond.Parent = container

	local diamondRatio = Instance.new("UIAspectRatioConstraint")
	diamondRatio.AspectRatio = 1
	diamondRatio.Parent = diamond
	UIHelpers.addCorner(diamond, 3)
	UIHelpers.addStroke(diamond, Color3.fromRGB(255, 255, 255), 1.5, 0.1)

	if opts and opts.parent then
		container.Parent = opts.parent
	end

	return container
end

--- Dessine une ligne de points ronds répartis linéairement entre `fromScale` et `toScale` dans `parent` (Labo Radial).
function UISkinHelper.CreateDottedConnector(
	parent: Instance,
	fromScale: Vector2,
	toScale: Vector2,
	opts: DottedConnectorOptions?
): Frame
	local dotCount = math.max(1, math.floor(if opts and opts.dotCount then opts.dotCount else 6))
	local dotSizePx = math.max(2, math.floor(if opts and opts.dotSizePx then opts.dotSizePx else 5))
	local dotColor = if opts and opts.color then opts.color else Color3.fromRGB(122, 226, 255)
	local dotTrans = if opts and opts.transparency ~= nil then opts.transparency else 0.25
	local baseZ = if opts and opts.zIndex then opts.zIndex elseif parent:IsA("GuiObject") then parent.ZIndex + 1 else 1

	local container = Instance.new("Frame")
	container.Name = if opts and opts.name then opts.name else "DottedConnector"
	container.BackgroundTransparency = 1
	container.BorderSizePixel = 0
	container.Position = UDim2.fromScale(0, 0)
	container.Size = UDim2.fromScale(1, 1)
	container.Active = false
	container.Selectable = false
	container.ZIndex = baseZ
	container.Parent = parent

	for i = 1, dotCount do
		local t = if dotCount == 1 then 0.5 else (i - 1) / (dotCount - 1)
		local pos = fromScale:Lerp(toScale, t)

		local dot = Instance.new("Frame")
		dot.Name = `Dot_{i}`
		dot.AnchorPoint = Vector2.new(0.5, 0.5)
		dot.Position = UDim2.fromScale(pos.X, pos.Y)
		dot.Size = UDim2.fromOffset(dotSizePx, dotSizePx)
		dot.BackgroundColor3 = dotColor
		dot.BackgroundTransparency = dotTrans
		dot.BorderSizePixel = 0
		dot.Active = false
		dot.Selectable = false
		dot.ZIndex = baseZ
		dot.Parent = container
		UIHelpers.addCorner(dot, 999)
	end

	return container
end

--- Applique une bannière de thème pilule (Lot 4 : BrainrotCore, FrutigerAero, Cyberpunk, Cristal, etc.).
function UISkinHelper.ApplyThemeBanner(target: GuiObject, themeKey: string, opts: ThemeBannerOptions?): ()
	local spec = UIThemeAssets.GetThemeSpec(themeKey)
	if not spec then
		return
	end

	local binding = getOrCreateBinding(target)
	local showLabel = if opts and opts.showLabel ~= nil then opts.showLabel else true
	local labelText = if opts and opts.text then opts.text else spec.label
	local labelFont = if opts and opts.font then opts.font else Enum.Font.GothamBlack
	local useNineSlice = if opts and opts.useNineSlice ~= nil then opts.useNineSlice else true
	local sliceScale = if opts and opts.sliceScale then opts.sliceScale else spec.sliceScale

	local function ensureBannerLabel(): TextLabel
		local maxSize = if opts and opts.textSize then opts.textSize else 22
		local existing = target:FindFirstChild(SKIN_TEXT_NAME)
		if existing and existing:IsA("TextLabel") then
			local existingConstraint = existing:FindFirstChildOfClass("UITextSizeConstraint")
			if existingConstraint then
				existingConstraint.MaxTextSize = maxSize
			end
			return existing
		end
		if existing then
			existing:Destroy()
		end
		local lbl = Instance.new("TextLabel")
		lbl.Name = SKIN_TEXT_NAME
		lbl.BackgroundTransparency = 1
		lbl.BorderSizePixel = 0
		lbl.Position = UDim2.fromScale(0.5, 0.5)
		lbl.AnchorPoint = Vector2.new(0.5, 0.5)
		lbl.Size = UDim2.fromScale(0.84, 0.68)
		lbl.Font = labelFont
		lbl.TextColor3 = spec.textColor
		lbl.TextScaled = true
		lbl.ZIndex = target.ZIndex + 2
		lbl.Active = false
		lbl.Selectable = false

		local stroke = Instance.new("UIStroke")
		stroke.Color = Color3.fromRGB(12, 16, 28)
		stroke.Thickness = 2
		stroke.Transparency = 0.12
		stroke.Parent = lbl

		local sizeConstraint = Instance.new("UITextSizeConstraint")
		sizeConstraint.MinTextSize = 11
		sizeConstraint.MaxTextSize = if opts and opts.textSize then opts.textSize else 22
		sizeConstraint.Parent = lbl

		lbl.Parent = target
		return lbl
	end

	binding.apply = function(skinEnabled: boolean)
		local rawId = if skinEnabled then UIThemeAssets.GetRawAssetId("Themes", themeKey) else ""
		local useImage = skinEnabled and rawId ~= ""

		if useImage then
			target.BackgroundTransparency = 1
			local bg = ensureSkinBg(target)
			bg.Image = rawId
			bg.ImageColor3 = Color3.new(1, 1, 1)
			bg.ImageTransparency = 0
			if useNineSlice then
				bg.ScaleType = Enum.ScaleType.Slice
				bg.SliceCenter = spec.sliceCenter
				bg.SliceScale = sliceScale
			else
				bg.ScaleType = Enum.ScaleType.Fit
			end
			bg.Visible = true
			ensureFallbackCorner(target, 999, false)
			ensureFallbackStroke(target, spec.fallbackStroke, 2, false)
		else
			local existingBg = target:FindFirstChild(SKIN_BG_NAME)
			if existingBg and existingBg:IsA("ImageLabel") then
				existingBg.Visible = false
			end
			target.BackgroundTransparency = 0
			target.BackgroundColor3 = spec.fallbackColor
			ensureFallbackCorner(target, 999, true)
			ensureFallbackStroke(target, spec.fallbackStroke, 2, true)
		end

		if showLabel then
			local lbl = ensureBannerLabel()
			lbl.Text = labelText
			lbl.Font = labelFont
			lbl.TextColor3 = spec.textColor
			lbl.ZIndex = target.ZIndex + 2
			lbl.Visible = true
		else
			local existingLbl = target:FindFirstChild(SKIN_TEXT_NAME)
			if existingLbl and existingLbl:IsA("TextLabel") then
				existingLbl.Visible = false
			end
		end
	end

	binding.apply(UIThemeAssets.IsSkinEnabled())
end

--- Crée le socle holographique rotatif (`HoloPedestal_Ring`) sous un `ViewportFrame`, nettoyé par `Trove`.
function UISkinHelper.ApplyHoloPedestal(parent: GuiObject, opts: HoloPedestalOptions?): (Frame, any)
	-- Nettoie un ancien socle du même nom si déjà présent sur ce parent
	local ringName = if opts and opts.name then opts.name else HOLO_RING_NAME
	local old = parent:FindFirstChild(ringName)
	if old then
		old:Destroy()
	end

	local container = Instance.new("Frame")
	container.Name = ringName
	container.BackgroundTransparency = 1
	container.BorderSizePixel = 0
	container.Size = if opts and opts.size then opts.size else UDim2.fromScale(0.75, 0.34)
	container.Position = if opts and opts.position then opts.position else UDim2.fromScale(0.5, 0.84)
	container.AnchorPoint = if opts and opts.anchorPoint then opts.anchorPoint else Vector2.new(0.5, 0.5)
	container.ZIndex = if opts and opts.zIndex then opts.zIndex else math.max(1, parent.ZIndex)
	container.Parent = parent

	-- ImageLabel qui tourne doucement sur elle-même (avec squash vertical optionnel pour perspective)
	local img = Instance.new("ImageLabel")
	img.Name = "HoloRingImage"
	img.BackgroundTransparency = 1
	img.BorderSizePixel = 0
	img.Size = UDim2.fromScale(1, 1)
	img.Position = UDim2.fromScale(0.5, 0.5)
	img.AnchorPoint = Vector2.new(0.5, 0.5)
	img.ScaleType = Enum.ScaleType.Fit
	img.ImageTransparency = if opts and opts.imageTransparency then opts.imageTransparency else 0.08
	img.ZIndex = container.ZIndex
	img.Parent = container

	-- Fallback plat : anneau cyan épuré si `USE_SKIN_ASSETS == false`
	local fallbackRing = Instance.new("Frame")
	fallbackRing.Name = "HoloFallbackRing"
	fallbackRing.BackgroundColor3 = Color3.fromRGB(54, 198, 245)
	fallbackRing.BackgroundTransparency = 0.78
	fallbackRing.BorderSizePixel = 0
	fallbackRing.Size = UDim2.fromScale(0.92, 0.72)
	fallbackRing.Position = UDim2.fromScale(0.5, 0.5)
	fallbackRing.AnchorPoint = Vector2.new(0.5, 0.5)
	fallbackRing.ZIndex = container.ZIndex
	fallbackRing.Parent = container
	UIHelpers.addCorner(fallbackRing, 999)
	UIHelpers.addStroke(fallbackRing, Color3.fromRGB(120, 242, 255), 2.5, 0.15)

	local binding = getOrCreateBinding(container)
	-- Par défaut `rotationSpeedDeg = 0` : `HoloPedestal_GW2` est une ellipse horizontale en perspective
	local speedDeg = if opts and opts.rotationSpeedDeg ~= nil then opts.rotationSpeedDeg else 0

	if speedDeg ~= 0 then
		binding.trove:Connect(RunService.RenderStepped, function(dt: number)
			if img.Visible and container.Visible then
				img.Rotation = (img.Rotation + speedDeg * dt) % 360
			end
		end)
	end

	binding.apply = function(skinEnabled: boolean)
		local rawId = if skinEnabled then UIThemeAssets.GetRawAssetId("Frames", "HoloPedestal") else ""
		local useImg = skinEnabled and rawId ~= ""
		img.Image = rawId
		img.Visible = useImg
		fallbackRing.Visible = not useImg
	end

	binding.apply(UIThemeAssets.IsSkinEnabled())

	return container, binding.trove
end

--- Réapplique l'état courant de `UIThemeAssets.USE_SKIN_ASSETS` à tous les composants UI actifs.
function UISkinHelper.RefreshAll(): ()
	local enabled = UIThemeAssets.IsSkinEnabled()
	local stale: { GuiObject } = {}

	for target, binding in pairs(_bindings) do
		if target.Parent == nil then
			table.insert(stale, target)
		else
			pcall(binding.apply, enabled)
		end
	end

	for _, target in ipairs(stale) do
		local binding = _bindings[target]
		_bindings[target] = nil
		if binding then
			binding.trove:Clean()
		end
	end
end

-- Abonnement automatique : appeler `UIThemeAssets.SetSkinEnabled(...)` met à jour toute l'UI
UIThemeAssets.OnSkinToggleChanged(function(_enabled: boolean)
	UISkinHelper.RefreshAll()
end)

return UISkinHelper

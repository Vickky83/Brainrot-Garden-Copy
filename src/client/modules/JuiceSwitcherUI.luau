--!strict
--[[
	================================================================================
	JuiceSwitcherUI.luau — Basculeur En Jeu Version A / B ★ (Niv. 4) / N5 (Niv. 5)
	================================================================================
	NOTE : Module client commenté en français pour faciliter la maintenance.

	Rôle dans Brainrot Garden :
	  - Affiche une barre/pilule compacte « GW2 Moderne 2026 » (ardoise `#1C2B3A`,
	    bordure acier-menthe `#A9BDC4`, zéro fond blanc) permettant de comparer
	    en direct :
	      * Version A (vert doux `#49C652`)
	      * Version B ★ Niveau 4 (or GW2 `#FFD859` + encre sombre `#261606`)
	      * N5 Niveau 5 Chaos (violet `#B955FF`)
	  - S'adapte automatiquement à la taille d'écran et aux modales ouvertes
	    (zéro chevauchement sur Desktop et Mobile `800×360` / `ScreenGui 705×280`) :
	      * Desktop (`guiW >= 820` et `vpY >= 450` et `guiH > 320`) :
	        barre segmentée `154×44 px` en `(0, 12, 0, 8)`.
	      * Mobile `705×280` + `MachinePanel` visible :
	        barre compacte `98×26 px` (`30×24 px` par bouton) en `(0, 28, 0, 7)`.
	      * Mobile `705×280` + `SettingsPanel` visible :
	        pilule 1-tap `66×44 px` en `(0, 128, 0, 22)`.
	      * Mobile `705×280` HUD normal :
	        pilule 1-tap `56×44 px` en `(0, 64, 0, 6)`.
	  - Supporte le raccourci clavier `F8` (hors champ texte) pour cycler `A → B → L5 → A`.
	  - Nettoyage intégral des connexions et instances via `Trove`.
	================================================================================
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local SharedFolder = ReplicatedStorage:WaitForChild("Shared")
local JuiceConfig: any = (require :: any)(SharedFolder:WaitForChild("JuiceConfig"))
local Trove = (require :: any)(SharedFolder:WaitForChild("Trove"))

export type JuiceSwitcherContext = {
	ScreenGui: ScreenGui,
	UIHelpers: any,
	UISkinHelper: any?,
	UIThemeAssets: any?,
	AudioManager: any?,
	MachinePanel: GuiObject?,
	SettingsPanel: GuiObject?,
	OnModeSelected: ((mode: string) -> ())?,
}

export type JuiceSwitcherHandle = {
	Root: Frame,
	SetVisible: (visible: boolean) -> (),
	Refresh: () -> (),
	Destroy: () -> (),
}

type SegmentButtonRef = {
	mode: "A" | "B" | "L5",
	button: TextButton,
	label: TextLabel,
	stroke: UIStroke,
}

local COLORS = {
	RootSlate = Color3.fromRGB(28, 43, 58), -- #1C2B3A
	BorderSteel = Color3.fromRGB(169, 189, 196), -- #A9BDC4
	SlateInactive = Color3.fromRGB(51, 73, 95), -- #33495F
	SlateStroke = Color3.fromRGB(132, 156, 170),
	InkOutline = Color3.fromRGB(18, 30, 42),
	TextPrimary = Color3.fromRGB(244, 249, 255),
	TextSecondary = Color3.fromRGB(182, 202, 222),
	GreenA = Color3.fromRGB(73, 198, 82), -- #49C652
	GreenStroke = Color3.fromRGB(28, 92, 34),
	GoldB = Color3.fromRGB(255, 216, 89), -- #FFD859
	GoldStroke = Color3.fromRGB(162, 102, 12),
	TextOnGold = Color3.fromRGB(38, 22, 6), -- #261606
	PurpleL5 = Color3.fromRGB(185, 85, 255), -- #B955FF
	PurpleStroke = Color3.fromRGB(108, 38, 162),
}

local JuiceSwitcherUI = {}

-- Vérifie le verrou développeur strict : actif uniquement dans Roblox Studio avec DevToolsEnabled == true
local function isDevToolsAllowed(): boolean
	return RunService:IsStudio() == true and ReplicatedStorage:GetAttribute("DevToolsEnabled") == true
end

-- Attache un label enfant centré + contour texte sur un bouton pour respecter `UISkinHelper`
local function createButtonLabel(btn: TextButton, text: string, zIndex: number): (TextLabel, UIStroke)
	btn.Text = ""
	local lbl = Instance.new("TextLabel")
	lbl.Name = "ButtonLabel"
	lbl.BackgroundTransparency = 1
	lbl.BorderSizePixel = 0
	lbl.AnchorPoint = Vector2.new(0.5, 0.5)
	lbl.Position = UDim2.fromScale(0.5, 0.5)
	lbl.Size = UDim2.fromScale(0.92, 0.80)
	lbl.Font = Enum.Font.GothamBlack
	lbl.TextScaled = true
	lbl.TextColor3 = COLORS.TextPrimary
	lbl.Text = text
	lbl.Active = false
	lbl.Selectable = false
	lbl.ZIndex = zIndex
	lbl.Parent = btn

	local constraint = Instance.new("UITextSizeConstraint")
	constraint.MinTextSize = 9
	constraint.MaxTextSize = 15
	constraint.Parent = lbl

	local stroke = Instance.new("UIStroke")
	stroke.Name = "TextOutline"
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	stroke.LineJoinMode = Enum.LineJoinMode.Round
	stroke.Color = COLORS.InkOutline
	stroke.Thickness = 1.4
	stroke.Transparency = 0.16
	stroke.Parent = lbl

	return lbl, stroke
end

--- Initialise le basculeur en jeu A / B ★ / N5 dans le `ScreenGui` fourni.
function JuiceSwitcherUI.Init(ctx: JuiceSwitcherContext): JuiceSwitcherHandle
	local screenGui = ctx.ScreenGui
	assert(screenGui ~= nil, "[JuiceSwitcherUI] ScreenGui requis dans ctx")

	local UIHelpers = ctx.UIHelpers
	local UISkinHelper = ctx.UISkinHelper
	local UIThemeAssets = ctx.UIThemeAssets
	local AudioManager = ctx.AudioManager
	local machinePanel = ctx.MachinePanel
	local settingsPanel = ctx.SettingsPanel

	local uiTrove = Trove.new()
	-- Masqué par défaut même en Studio tant que DevToolsEnabled n'est pas activé
	local isVisible = false
	local lastCompactRootState: boolean? = nil

	-- Conteneur racine pilule GW2 (`Panel_GW2_Inset` / `#1C2B3A`, bordure `#A9BDC4`, ZIndex 65)
	local Root = Instance.new("Frame")
	Root.Name = "JuiceSwitcherRoot"
	Root.AnchorPoint = Vector2.new(0, 0)
	Root.Position = UDim2.fromOffset(12, 8)
	Root.Size = UDim2.fromOffset(154, 44)
	Root.BackgroundColor3 = COLORS.RootSlate
	Root.BackgroundTransparency = 0
	Root.BorderSizePixel = 0
	Root.ClipsDescendants = false
	Root.Active = true
	Root.Visible = false
	Root.ZIndex = 65
	Root.Parent = screenGui
	uiTrove:Add(Root)

	local function applyRootSkin(isTinyBar: boolean)
		local desiredSlice = if isTinyBar then 0.20 else 0.34
		if UISkinHelper and type(UISkinHelper.ApplyInsetSkin) == "function" then
			UISkinHelper.ApplyInsetSkin(Root, {
				sliceScale = desiredSlice,
				fallbackColor = COLORS.RootSlate,
				fallbackStroke = COLORS.BorderSteel,
				fallbackCorner = if isTinyBar then 7 else 10,
				strokeThickness = 1.5,
			})
		elseif UIHelpers then
			UIHelpers.addCorner(Root, if isTinyBar then 7 else 10)
			UIHelpers.addStroke(Root, COLORS.BorderSteel, 1.5, 0)
		end
	end

	-- Conteneur interne barre segmentée 3 boutons (`A`, `B ★`, `N5`) — jamais de layout sur le Frame skinné
	local SegBar = Instance.new("Frame")
	SegBar.Name = "SegmentedBar"
	SegBar.BackgroundTransparency = 1
	SegBar.Size = UDim2.fromScale(1, 1)
	SegBar.ZIndex = 66
	SegBar.Parent = Root

	local segPadding = Instance.new("UIPadding")
	segPadding.Name = "SegPadding"
	segPadding.PaddingTop = UDim.new(0, 3)
	segPadding.PaddingBottom = UDim.new(0, 3)
	segPadding.PaddingLeft = UDim.new(0, 4)
	segPadding.PaddingRight = UDim.new(0, 4)
	segPadding.Parent = SegBar

	local segLayout = Instance.new("UIListLayout")
	segLayout.FillDirection = Enum.FillDirection.Horizontal
	segLayout.SortOrder = Enum.SortOrder.LayoutOrder
	segLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	segLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	segLayout.Padding = UDim.new(0, 4)
	segLayout.Parent = SegBar

	-- Conteneur interne pilule 1-tap mobile (`🧪 A` / `🧪 B★` / `🧪 N5`)
	local CyclePillHolder = Instance.new("Frame")
	CyclePillHolder.Name = "CyclePillHolder"
	CyclePillHolder.BackgroundTransparency = 1
	CyclePillHolder.Size = UDim2.fromScale(1, 1)
	CyclePillHolder.Visible = false
	CyclePillHolder.ZIndex = 66
	CyclePillHolder.Parent = Root

	local CyclePillBtn = Instance.new("TextButton")
	CyclePillBtn.Name = "CyclePillButton"
	CyclePillBtn.AnchorPoint = Vector2.new(0.5, 0.5)
	CyclePillBtn.Position = UDim2.fromScale(0.5, 0.5)
	-- Zone tactile >= 52×44 px en mode pilule 1-tap mobile (56×44 ou 66×44)
	CyclePillBtn.Size = UDim2.new(1, -4, 1, 0)
	CyclePillBtn.AutoButtonColor = false
	CyclePillBtn.BackgroundColor3 = COLORS.GreenA
	CyclePillBtn.BorderSizePixel = 0
	CyclePillBtn.Selectable = true
	CyclePillBtn.ZIndex = 67
	CyclePillBtn.Parent = CyclePillHolder
	local cycleLbl, cycleStroke = createButtonLabel(CyclePillBtn, "🧪 A", 68)

	-- Applique la couleur d'état exacte GW2 / comparatif sur un bouton de mode
	local function applyModeButtonStyle(
		btn: TextButton,
		lbl: TextLabel,
		stroke: UIStroke,
		mode: "A" | "B" | "L5",
		isActive: boolean,
		isTiny: boolean
	)
		local sliceScale = if isTiny then 0.16 else 0.28
		local cornerRadius = if isTiny then 5 else 7

		if not isActive then
			if UISkinHelper and type(UISkinHelper.ApplyButtonSkin) == "function" then
				UISkinHelper.ApplyButtonSkin(btn, "Slate", {
					sliceScale = sliceScale,
					fallbackColor = COLORS.SlateInactive,
					fallbackStroke = COLORS.SlateStroke,
					fallbackCorner = cornerRadius,
					strokeThickness = 1,
				})
			else
				btn.BackgroundColor3 = COLORS.SlateInactive
			end
			lbl.TextColor3 = COLORS.TextSecondary
			stroke.Enabled = true
			return
		end

		if mode == "A" then
			if UISkinHelper and type(UISkinHelper.ApplyButtonSkin) == "function" then
				UISkinHelper.ApplyButtonSkin(btn, "Green", {
					sliceScale = sliceScale,
					fallbackColor = COLORS.GreenA,
					fallbackStroke = COLORS.GreenStroke,
					fallbackCorner = cornerRadius,
					strokeThickness = 1.5,
				})
			else
				btn.BackgroundColor3 = COLORS.GreenA
			end
			lbl.TextColor3 = COLORS.TextPrimary
			stroke.Enabled = true
		elseif mode == "B" then
			if UISkinHelper and type(UISkinHelper.ApplyButtonSkin) == "function" then
				UISkinHelper.ApplyButtonSkin(btn, "Gold", {
					sliceScale = sliceScale,
					fallbackColor = COLORS.GoldB,
					fallbackStroke = COLORS.GoldStroke,
					fallbackCorner = cornerRadius,
					strokeThickness = 1.5,
				})
			else
				btn.BackgroundColor3 = COLORS.GoldB
			end
			lbl.TextColor3 = COLORS.TextOnGold
			stroke.Enabled = false
		else
			if UISkinHelper and type(UISkinHelper.ApplyButtonSkin) == "function" then
				UISkinHelper.ApplyButtonSkin(btn, "Slate", {
					sliceScale = sliceScale,
					imageColor3 = Color3.fromRGB(220, 128, 255),
					fallbackColor = COLORS.PurpleL5,
					fallbackStroke = COLORS.PurpleStroke,
					fallbackCorner = cornerRadius,
					strokeThickness = 1.5,
				})
			else
				btn.BackgroundColor3 = COLORS.PurpleL5
			end
			lbl.TextColor3 = COLORS.TextPrimary
			stroke.Enabled = true
		end
	end

	local modeDefs: { { mode: "A" | "B" | "L5", labelDesktop: string, labelCompact: string } } = {
		{ mode = "A", labelDesktop = "A", labelCompact = "A" },
		{ mode = "B", labelDesktop = "B (N4)", labelCompact = "B4" },
		{ mode = "L5", labelDesktop = "N5", labelCompact = "N5" },
	}

	local segmentRefs: { SegmentButtonRef } = {}

	local function notifyModeSelected(mode: string)
		if AudioManager and type(AudioManager.PlayUI) == "function" then
			AudioManager.PlayUI("Tab")
		end
		if ctx.OnModeSelected then
			ctx.OnModeSelected(mode)
		end
	end

	local function selectMode(mode: "A" | "B" | "L5")
		JuiceConfig.SetMode(mode)
		notifyModeSelected(mode)
	end

	local function cycleMode()
		local nextMode = JuiceConfig.CycleMode()
		notifyModeSelected(nextMode)
	end

	for idx, def in ipairs(modeDefs) do
		local btn = Instance.new("TextButton")
		btn.Name = "JuiceBtn_" .. def.mode
		btn.LayoutOrder = idx
		btn.Size = UDim2.fromOffset(46, 38)
		btn.AutoButtonColor = false
		btn.BorderSizePixel = 0
		btn.Selectable = true
		btn.ZIndex = 67
		btn.Parent = SegBar

		local lbl, stroke = createButtonLabel(btn, def.labelDesktop, 68)
		uiTrove:Connect(btn.MouseButton1Click, function()
			selectMode(def.mode)
		end)

		table.insert(segmentRefs, {
			mode = def.mode,
			button = btn,
			label = lbl,
			stroke = stroke,
		})
	end

	uiTrove:Connect(CyclePillBtn.MouseButton1Click, function()
		cycleMode()
	end)

	-- Calcule la disposition exacte (Desktop vs Mobile 705×280 HUD / Labo / Paramètres)
	local function refreshLayoutAndVisuals()
		local cam = Workspace.CurrentCamera
		local vpY = if cam and cam.ViewportSize.Y > 0 then cam.ViewportSize.Y else screenGui.AbsoluteSize.Y
		local guiSize = screenGui.AbsoluteSize
		local guiW = guiSize.X
		local guiH = guiSize.Y

		local isDesktop = (guiW <= 0 or guiW >= 820) and (vpY <= 0 or vpY >= 450) and (guiH <= 0 or guiH > 320)
		local isMobile = not isDesktop
		local isMachineOpen = machinePanel ~= nil and machinePanel.Visible == true
		local isSettingsOpen = settingsPanel ~= nil and settingsPanel.Visible == true
		local isTinyLaboBar = isMobile and isMachineOpen

		if lastCompactRootState ~= isTinyLaboBar then
			lastCompactRootState = isTinyLaboBar
			applyRootSkin(isTinyLaboBar)
		end

		local useSegBar = isDesktop or isTinyLaboBar
		SegBar.Visible = useSegBar
		CyclePillHolder.Visible = not useSegBar

		if isDesktop then
			Root.Size = UDim2.fromOffset(154, 44)
			Root.Position = UDim2.fromOffset(12, 8)
			segPadding.PaddingTop = UDim.new(0, 3)
			segPadding.PaddingBottom = UDim.new(0, 3)
			segPadding.PaddingLeft = UDim.new(0, 4)
			segPadding.PaddingRight = UDim.new(0, 4)
			segLayout.Padding = UDim.new(0, 4)
			for idx, ref in ipairs(segmentRefs) do
				ref.button.Size = UDim2.fromOffset(46, 38)
				ref.label.Text = modeDefs[idx].labelDesktop
			end
		elseif isTinyLaboBar then
			-- Mobile 705×280 avec Labo ouvert : barre compacte 98×26 alignée sur l'en-tête Labo
			Root.Size = UDim2.fromOffset(98, 26)
			Root.Position = UDim2.fromOffset(28, 7)
			segPadding.PaddingTop = UDim.new(0, 1)
			segPadding.PaddingBottom = UDim.new(0, 1)
			segPadding.PaddingLeft = UDim.new(0, 2)
			segPadding.PaddingRight = UDim.new(0, 2)
			segLayout.Padding = UDim.new(0, 2)
			for idx, ref in ipairs(segmentRefs) do
				ref.button.Size = UDim2.fromOffset(30, 24)
				ref.label.Text = modeDefs[idx].labelCompact
			end
		elseif isSettingsOpen then
			-- Mobile 705×280 avec Paramètres ouvert : pilule 66×44 en (128, 22) libérant 5–6 px au-dessus de ContentTray
			Root.Size = UDim2.fromOffset(66, 44)
			Root.Position = UDim2.fromOffset(128, 22)
		else
			-- Mobile 705×280 HUD normal : pilule 56×44 en (64, 6) avec marge >= 4.5 px gauche et >= 7.8 px droite
			Root.Size = UDim2.fromOffset(56, 44)
			Root.Position = UDim2.fromOffset(64, 6)
		end

		local currentMode: "A" | "B" | "L5" = JuiceConfig.GetMode()
		for _, ref in ipairs(segmentRefs) do
			applyModeButtonStyle(ref.button, ref.label, ref.stroke, ref.mode, ref.mode == currentMode, isTinyLaboBar)
		end

		local pillTag = if currentMode == "B" then "B4" elseif currentMode == "L5" then "N5" else "A"
		cycleLbl.Text = "🧪 " .. pillTag
		applyModeButtonStyle(CyclePillBtn, cycleLbl, cycleStroke, currentMode, true, false)

		Root.Visible = isVisible and isDevToolsAllowed()
	end

	-- Réagit immédiatement aux changements de l'attribut DevToolsEnabled (masquage forcé hors Studio/dev)
	uiTrove:Connect(ReplicatedStorage:GetAttributeChangedSignal("DevToolsEnabled"), function()
		if not isDevToolsAllowed() then
			isVisible = false
		end
		Root.Visible = isVisible and isDevToolsAllowed()
	end)

	-- Abonnements réactifs (tout est nettoyé automatiquement par uiTrove)
	uiTrove:Add(JuiceConfig.OnModeChanged(function()
		refreshLayoutAndVisuals()
	end))

	if UIThemeAssets and type(UIThemeAssets.OnSkinToggleChanged) == "function" then
		uiTrove:Add(UIThemeAssets.OnSkinToggleChanged(function()
			lastCompactRootState = nil
			refreshLayoutAndVisuals()
		end))
	end

	uiTrove:Connect(screenGui:GetPropertyChangedSignal("AbsoluteSize"), refreshLayoutAndVisuals)

	local camRef = Workspace.CurrentCamera
	if camRef then
		uiTrove:Connect(camRef:GetPropertyChangedSignal("ViewportSize"), refreshLayoutAndVisuals)
	end
	uiTrove:Connect(Workspace:GetPropertyChangedSignal("CurrentCamera"), function()
		local newCam = Workspace.CurrentCamera
		if newCam then
			uiTrove:Connect(newCam:GetPropertyChangedSignal("ViewportSize"), refreshLayoutAndVisuals)
		end
		refreshLayoutAndVisuals()
	end)

	if machinePanel then
		uiTrove:Connect(machinePanel:GetPropertyChangedSignal("Visible"), refreshLayoutAndVisuals)
	end
	if settingsPanel then
		uiTrove:Connect(settingsPanel:GetPropertyChangedSignal("Visible"), refreshLayoutAndVisuals)
	end

	-- Raccourci clavier PC/Studio F8 pour cycler A -> B -> L5 -> A (réservé uniquement au mode dev Studio)
	uiTrove:Connect(UserInputService.InputBegan, function(input: InputObject, gameProcessedEvent: boolean)
		if gameProcessedEvent or UserInputService:GetFocusedTextBox() then
			return
		end
		if not isDevToolsAllowed() or not isVisible then
			return
		end
		if input.KeyCode == Enum.KeyCode.F8 then
			cycleMode()
		end
	end)

	refreshLayoutAndVisuals()

	return {
		Root = Root,
		SetVisible = function(visible: boolean)
			isVisible = (visible == true) and isDevToolsAllowed()
			Root.Visible = isVisible
		end,
		Refresh = refreshLayoutAndVisuals,
		Destroy = function()
			uiTrove:Destroy()
		end,
	}
end

return JuiceSwitcherUI

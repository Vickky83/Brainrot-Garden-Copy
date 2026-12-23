--!strict
--[[
	================================================================================
	SettingsUI.luau — Menu Paramètres Audio 3D & Qualité VFX (« GW2 Moderne 2026 »)
	================================================================================
	NOTE : Module client commenté en français pour faciliter la maintenance.

	Rôle dans Brainrot Garden :
	  - Panneau central `SettingsPanel` accessible depuis `☰ Menu -> Paramètres`,
	    respectant strictement la charte « GW2 Moderne 2026 » (acier-menthe
	    riveté `#A9BDC4`, ardoise profonde `#1C2B3A`, zéro grand fond blanc `#FFFFFF`,
	    hiérarchie `#33495F` / `#FFD859` / `#49C652`, 100 % débranchable via
	    `UIThemeAssets.USE_SKIN_ASSETS` + `UISkinHelper`).
	  - Conçu mobile-first (testé pour `800×360` sans `UIScale` réducteur sur `Panel`,
	    cibles tactiles >= 44 px, marges >= 12 px, `ScrollingFrame` interne).
	  - Propose :
	      1. Bannière de conseil mobile faible (`LowPerfBanner`) sans jamais forcer
	         `"Leger"` au premier lancement (défaut toujours `"Eleve"`).
	      2. Bouton général couper / activer le son (`muted`).
	      3. 3 curseurs tactiles + boutons `-`/`+` pour Musique, Effets 3D (SFX)
	         et Interface (UI), avec mise à jour en direct sur `AudioManager` et
	         sauvegarde anti-spam (`0.35 s`) vers le Remote `UpdateSettings`.
	      4. Protection anti-race (`isDragging` + `pendingSyncUntil = +0.85 s`) pour
	         empêcher les paquets `GameStateUpdate` rapides de faire reculer un
	         curseur pendant ou juste après une modification locale.
	      5. Sélecteur qualité VFX `Élevé` / `Léger` câblé à `VFXManager.SetQuality`.
	      6. Bouton `Réinitialiser par défaut`.
	  - Nettoyage intégral des connexions, tâches et instances via `Trove`.
	================================================================================
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local SharedFolder = ReplicatedStorage:WaitForChild("Shared")
local Trove = (require :: any)(SharedFolder:WaitForChild("Trove"))
local DefaultUIThemeAssets: any = (require :: any)(SharedFolder:WaitForChild("UIThemeAssets"))

local ScriptModules = script.Parent
local DefaultUIHelpers: any = (require :: any)(ScriptModules:WaitForChild("UIHelpers"))
local DefaultUISkinHelper: any = (require :: any)(ScriptModules:WaitForChild("UISkinHelper"))
local GW2Components = (require :: any)(ScriptModules:WaitForChild("GW2Components"))
local PetSimMenuTheme: any = (require :: any)(ScriptModules:WaitForChild("PetSimMenuTheme"))
local DefaultAudioManager: any = (require :: any)(ScriptModules:WaitForChild("AudioManager"))
local DefaultVFXManager: any = (require :: any)(ScriptModules:WaitForChild("VFXManager"))

export type VFXQuality = "Eleve" | "Leger"

export type PlayerSettings = {
	musicVolume: number,
	sfxVolume: number,
	uiVolume: number,
	muted: boolean,
	vfxQuality: VFXQuality,
	lowPerfPromptDismissed: boolean,
}

export type SettingsUIContext = {
	ScreenGui: ScreenGui?,
	UIHelpers: any?,
	UISkinHelper: any?,
	UIThemeAssets: any?,
	AudioManager: any?,
	VFXManager: any?,
	Remotes: { [string]: any }?,
	GetState: (() -> any)?,
	OnClose: (() -> ())?,
	OnLowPerfHintChanged: ((shouldShow: boolean) -> ())?,
}

export type SettingsUIHandle = {
	Panel: Frame,
	Refresh: () -> (),
	SetVisible: (visible: boolean) -> (),
	UpdateSettings: (settings: any) -> (),
	SetSettings: (settings: any) -> (),
	SyncFromServer: (settings: any) -> (),
	SyncState: (stateOrSettings: any) -> (),
	IsWeakMobileDetected: () -> boolean,
	ShouldShowLowPerfPrompt: () -> boolean,
	ShouldShowLowPerfHint: () -> boolean,
	GetSettings: () -> PlayerSettings,
	Destroy: () -> (),
}

type GW2Palette = GW2Components.GW2Palette

type SliderKey = "musicVolume" | "sfxVolume" | "uiVolume"

type SliderControl = {
	key: SliderKey,
	fillBar: Frame,
	thumb: Frame,
	valueLabel: TextLabel,
	trackBar: Frame,
}

local SAVE_DEBOUNCE_SEC = 0.35
local ANTI_RACE_WINDOW_SEC = 0.85
local VOLUME_STEP = 0.10
local FPS_SAMPLE_WARMUP_FRAMES = 10
local FPS_SAMPLE_TARGET_FRAMES = 75
local FPS_SAMPLE_MAX_DURATION_SEC = 3.0
local FPS_WEAK_THRESHOLD = 28

local SettingsUI = {}

local function isFiniteNumber(v: any): boolean
	return type(v) == "number" and v == v and math.abs(v) ~= math.huge
end

local function round2(v: number): number
	return math.round(math.clamp(v, 0, 1) * 100) / 100
end

local function createDefaultSettings(): PlayerSettings
	return {
		musicVolume = 0.50,
		sfxVolume = 0.80,
		uiVolume = 0.80,
		muted = false,
		vfxQuality = "Eleve",
		lowPerfPromptDismissed = false,
	}
end

-- Ajoute une contrainte de taille texte lisible sur mobile comme sur desktop
local function addTextConstraint(label: TextLabel, minSize: number, maxSize: number): UITextSizeConstraint
	return GW2Components.AddTextConstraint(label, minSize, maxSize)
end

--- Initialise le menu Paramètres (`SettingsPanel`) dans le `ScreenGui` fourni.
function SettingsUI.Init(ctx: SettingsUIContext): SettingsUIHandle
	local screenGui = ctx.ScreenGui
	assert(screenGui ~= nil, "[SettingsUI] ScreenGui requis dans ctx")

	local UIHelpers = ctx.UIHelpers or DefaultUIHelpers
	local UISkinHelper = ctx.UISkinHelper or DefaultUISkinHelper
	local UIThemeAssets = ctx.UIThemeAssets or DefaultUIThemeAssets
	local AudioManager = ctx.AudioManager or DefaultAudioManager
	local VFXManager = ctx.VFXManager or DefaultVFXManager
	local ThemePalette = PetSimMenuTheme.GetPalette()
	local GW2: GW2Palette = GW2Components.GetPalette(UIThemeAssets)
	local _ = GW2
	local _ = UISkinHelper

	local uiTrove = Trove.new()
	local isDestroyed = false

	-- État local courant des réglages + verrous anti-race
	local currentSettings: PlayerSettings = createDefaultSettings()
	local isDragging = false
	local activeDragKey: SliderKey? = nil
	local activeDragInput: InputObject? = nil
	local pendingSyncUntil = 0
	local saveThread: thread? = nil
	local fpsWeakDetected = false
	local hasServerSettings = false
	local lastHintVisible = false

	-- Fabrique un bouton dodu Pet Sim 99 avec label enfant dédié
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
		addTextConstraint(lbl, minSize, maxSize)
		local stroke = PetSimMenuTheme.AddTextStroke(lbl, ThemePalette.InkBorder, 1.6, 0.12)
		stroke.Enabled = false
		return lbl, stroke
	end

	local function applyButtonVariant(
		btn: TextButton,
		lbl: TextLabel,
		stroke: UIStroke,
		variant: "Green" | "Slate" | "Gold" | "Red" | "Danger" | "Muted"
	)
		local mapped: any = if variant == "Slate" then "InactiveTab" elseif variant == "Danger" then "Red" else variant
		PetSimMenuTheme.ApplyChunkyButton(btn, mapped, {
			label = lbl,
			cornerRadius = 11,
			strokeThickness = if variant == "Gold"
					or variant == "Green"
					or variant == "Red"
					or variant == "Danger"
				then 2.4
				else 2.0,
			enableBounce = variant ~= "Muted",
		})
		if variant == "Gold" or variant == "Slate" then
			stroke.Enabled = false
		else
			stroke.Enabled = true
		end
	end

	-- Résout le RemoteEvent UpdateSettings (injecté ou depuis ReplicatedStorage.Remotes)
	local function resolveUpdateSettingsRemote(): RemoteEvent?
		if ctx.Remotes and ctx.Remotes.UpdateSettings then
			local r = ctx.Remotes.UpdateSettings
			if typeof(r) == "Instance" and r:IsA("RemoteEvent") then
				return r
			end
		end
		local remotesFolder = ReplicatedStorage:FindFirstChild("Remotes")
		if remotesFolder then
			local found = remotesFolder:FindFirstChild("UpdateSettings")
			if found and found:IsA("RemoteEvent") then
				return found
			end
		end
		return nil
	end

	local function playUISound(action: string)
		if AudioManager and type(AudioManager.PlayUI) == "function" then
			AudioManager.PlayUI(action)
		end
	end

	local function applySettingsToEngines(s: PlayerSettings)
		if AudioManager and type(AudioManager.ApplySettings) == "function" then
			AudioManager.ApplySettings({
				musicVolume = s.musicVolume,
				sfxVolume = s.sfxVolume,
				uiVolume = s.uiVolume,
				muted = s.muted,
			})
		end
		if VFXManager and type(VFXManager.SetQuality) == "function" then
			VFXManager.SetQuality(s.vfxQuality)
		end
		-- Synchronise les micro-animations UI avec la qualité VFX (accessibilité / mode Léger)
		if PetSimMenuTheme and type(PetSimMenuTheme.SetReducedMotion) == "function" then
			PetSimMenuTheme.SetReducedMotion(s.vfxQuality == "Leger")
		end
	end

	local function detectWeakMobile(): boolean
		if not UserInputService.TouchEnabled then
			return false
		end
		local cam = Workspace.CurrentCamera
		local vpY = if cam then cam.ViewportSize.Y else 1080
		local isTouchOnly = (not UserInputService.KeyboardEnabled) or not UserInputService.MouseEnabled
		if vpY <= 420 then
			return true
		end
		return isTouchOnly and fpsWeakDetected
	end

	local function shouldShowLowPerfPrompt(): boolean
		if not hasServerSettings then
			return false
		end
		return detectWeakMobile()
			and currentSettings.vfxQuality == "Eleve"
			and not currentSettings.lowPerfPromptDismissed
	end

	local function notifyHintChangedIfNeeded()
		local shouldShow = shouldShowLowPerfPrompt()
		if lastHintVisible ~= shouldShow then
			lastHintVisible = shouldShow
			if ctx.OnLowPerfHintChanged then
				pcall(ctx.OnLowPerfHintChanged, shouldShow)
			end
		end
	end

	local function sendSettingsToServerNow()
		if isDestroyed then
			return
		end
		local remote = resolveUpdateSettingsRemote()
		if not remote then
			return
		end
		pendingSyncUntil = math.max(pendingSyncUntil, os.clock() + ANTI_RACE_WINDOW_SEC)
		remote:FireServer({
			musicVolume = round2(currentSettings.musicVolume),
			sfxVolume = round2(currentSettings.sfxVolume),
			uiVolume = round2(currentSettings.uiVolume),
			muted = currentSettings.muted == true,
			vfxQuality = currentSettings.vfxQuality,
			lowPerfPromptDismissed = currentSettings.lowPerfPromptDismissed == true,
		})
	end

	local function cancelScheduledSave()
		if saveThread then
			pcall(task.cancel, saveThread)
			saveThread = nil
		end
	end

	local function scheduleDebouncedSave(immediate: boolean?)
		cancelScheduledSave()
		pendingSyncUntil = os.clock() + ANTI_RACE_WINDOW_SEC
		if immediate then
			sendSettingsToServerNow()
			return
		end
		saveThread = task.delay(SAVE_DEBOUNCE_SEC, function()
			saveThread = nil
			sendSettingsToServerNow()
		end)
	end

	-- ========================================================================
	-- SECTION 1 : CADRE PRINCIPAL PET SIMULATOR 99 (`SettingsPanel`)
	-- Aucun `UIScale` réducteur ici pour éviter toute collision avec `ModalAnimScale`
	-- ========================================================================
	local Panel = Instance.new("Frame")
	Panel.Name = "SettingsPanel"
	Panel.AnchorPoint = Vector2.new(0.5, 0.5)
	Panel.Position = UDim2.fromScale(0.5, 0.5)
	Panel.Size = UDim2.fromScale(0.78, 0.82)
	Panel.BackgroundColor3 = ThemePalette.WindowTop
	Panel.BackgroundTransparency = 0
	Panel.BorderSizePixel = 0
	Panel.ClipsDescendants = false
	Panel.Active = true
	Panel.Visible = false
	Panel.ZIndex = 30
	Panel.Parent = screenGui
	uiTrove:Add(Panel)

	local panelConstraint = Instance.new("UISizeConstraint")
	panelConstraint.MinSize = Vector2.new(300, 250)
	panelConstraint.MaxSize = Vector2.new(620, 540)
	panelConstraint.Parent = Panel

	PetSimMenuTheme.ApplyPanelFrame(Panel, { isCompact = false, cornerRadius = 18, strokeThickness = 3.5 })

	-- Ruban titre bombé « SlateBlue » centré
	local Header = Instance.new("Frame")
	Header.Name = "SettingsHeader"
	Header.AnchorPoint = Vector2.new(0.5, 0)
	Header.Position = UDim2.new(0.5, 0, 0, -6)
	Header.Size = UDim2.new(0.50, 0, 0, 46)
	Header.ZIndex = 34
	Header.Parent = Panel

	local headerConstraint = Instance.new("UISizeConstraint")
	headerConstraint.MinSize = Vector2.new(170, 42)
	headerConstraint.MaxSize = Vector2.new(300, 48)
	headerConstraint.Parent = Header

	local HeaderTitle = Instance.new("TextLabel")
	HeaderTitle.Name = "HeaderTitle"
	HeaderTitle.BackgroundTransparency = 1
	HeaderTitle.AnchorPoint = Vector2.new(0.5, 0.5)
	HeaderTitle.Position = UDim2.fromScale(0.5, 0.5)
	HeaderTitle.Size = UDim2.fromScale(0.86, 0.70)
	HeaderTitle.Font = Enum.Font.GothamBlack
	HeaderTitle.TextScaled = true
	HeaderTitle.TextColor3 = ThemePalette.TextWhite
	HeaderTitle.Text = "PARAMÈTRES"
	HeaderTitle.ZIndex = 36
	HeaderTitle.Parent = Header

	PetSimMenuTheme.ApplyHeaderRibbon(Header, HeaderTitle, "SlateBlue", {
		isCompact = false,
		attachLeaves = true,
		minTextSize = 14,
		maxTextSize = 22,
	})

	-- Bouton fermer `44×44` encastré à l'intérieur du coin haut-droit (cible tactile >= 44 px)
	local CloseBtn = Instance.new("TextButton")
	CloseBtn.Name = "SettingsCloseBtn"
	CloseBtn.AnchorPoint = Vector2.new(1, 0)
	CloseBtn.Position = UDim2.new(1, -12, 0, 10)
	CloseBtn.Size = UDim2.fromOffset(44, 44)
	CloseBtn.Selectable = true
	CloseBtn.ZIndex = 36
	CloseBtn.Parent = Panel
	PetSimMenuTheme.ApplyCloseButton(CloseBtn, false)

	-- ========================================================================
	-- SECTION 2 : CUVE PASTEL + ZONE DÉFILANTE `Content`
	-- ========================================================================
	local ContentTray = Instance.new("Frame")
	ContentTray.Name = "ContentTray"
	ContentTray.Position = UDim2.fromOffset(14, 56)
	ContentTray.Size = UDim2.new(1, -28, 1, -70)
	ContentTray.BackgroundColor3 = ThemePalette.InsetBg
	ContentTray.BorderSizePixel = 0
	ContentTray.ZIndex = 31
	ContentTray.Parent = Panel
	PetSimMenuTheme.ApplyInsetTray(ContentTray, { cornerRadius = 14, strokeThickness = 2.2 })

	-- Le `UIPadding` et `UIListLayout` vivent dans ce `ScrollingFrame` enfant
	local Content = Instance.new("ScrollingFrame")
	Content.Name = "Content"
	Content.Position = UDim2.fromOffset(4, 4)
	Content.Size = UDim2.new(1, -8, 1, -8)
	Content.BackgroundTransparency = 1
	Content.BorderSizePixel = 0
	Content.ScrollingDirection = Enum.ScrollingDirection.Y
	Content.AutomaticCanvasSize = Enum.AutomaticSize.Y
	Content.CanvasSize = UDim2.new(0, 0, 0, 0)
	Content.ScrollBarThickness = 4
	Content.ScrollBarImageColor3 = ThemePalette.InsetBorder
	Content.ZIndex = 32
	Content.Parent = ContentTray
	UIHelpers.addPadding(Content, 12, 14, 12, 12)

	local contentLayout = Instance.new("UIListLayout")
	contentLayout.Name = "ContentLayout"
	contentLayout.SortOrder = Enum.SortOrder.LayoutOrder
	contentLayout.Padding = UDim.new(0, 8)
	contentLayout.Parent = Content

	-- ========================================================================
	-- SECTION 3 : CONTRÔLES INTERNES
	-- ========================================================================

	-- 1) Bannière mobile faible non intrusive (n'impose jamais "Leger" au 1er lancement)
	local LowPerfBanner = Instance.new("Frame")
	LowPerfBanner.Name = "LowPerfBanner"
	LowPerfBanner.LayoutOrder = 1
	LowPerfBanner.AutomaticSize = Enum.AutomaticSize.Y
	LowPerfBanner.Size = UDim2.fromScale(1, 0)
	LowPerfBanner.BackgroundColor3 = ThemePalette.SelectedCardTop
	LowPerfBanner.BorderSizePixel = 0
	LowPerfBanner.Visible = false
	LowPerfBanner.ZIndex = 33
	LowPerfBanner.Parent = Content
	UIHelpers.addCorner(LowPerfBanner, 12)
	UIHelpers.addStroke(LowPerfBanner, ThemePalette.GoldPillBorder, 2.4, 0)

	local bannerInner = Instance.new("Frame")
	bannerInner.Name = "BannerContent"
	bannerInner.BackgroundTransparency = 1
	bannerInner.AutomaticSize = Enum.AutomaticSize.Y
	bannerInner.Size = UDim2.fromScale(1, 0)
	bannerInner.ZIndex = 34
	bannerInner.Parent = LowPerfBanner
	UIHelpers.addPadding(bannerInner, 10, 12, 10, 12)

	local bannerLayout = Instance.new("UIListLayout")
	bannerLayout.SortOrder = Enum.SortOrder.LayoutOrder
	bannerLayout.Padding = UDim.new(0, 6)
	bannerLayout.Parent = bannerInner

	local bannerTitle = Instance.new("TextLabel")
	bannerTitle.Name = "BannerTitle"
	bannerTitle.LayoutOrder = 1
	bannerTitle.BackgroundTransparency = 1
	bannerTitle.AutomaticSize = Enum.AutomaticSize.Y
	bannerTitle.Size = UDim2.fromScale(1, 0)
	bannerTitle.Font = Enum.Font.GothamBlack
	bannerTitle.TextSize = 14
	bannerTitle.TextWrapped = true
	bannerTitle.TextXAlignment = Enum.TextXAlignment.Left
	bannerTitle.TextColor3 = ThemePalette.OrangeText
	bannerTitle.Text = "Appareil mobile détecté : mode VFX Léger conseillé"
	bannerTitle.ZIndex = 35
	bannerTitle.Parent = bannerInner

	local bannerDesc = Instance.new("TextLabel")
	bannerDesc.Name = "BannerDesc"
	bannerDesc.LayoutOrder = 2
	bannerDesc.BackgroundTransparency = 1
	bannerDesc.AutomaticSize = Enum.AutomaticSize.Y
	bannerDesc.Size = UDim2.fromScale(1, 0)
	bannerDesc.Font = Enum.Font.GothamMedium
	bannerDesc.TextSize = 12
	bannerDesc.TextWrapped = true
	bannerDesc.TextXAlignment = Enum.TextXAlignment.Left
	bannerDesc.TextColor3 = ThemePalette.TextBody
	bannerDesc.Text =
		"La qualité reste sur Élevé par défaut. Passe en Léger pour optimiser la fluidité sur téléphone."
	bannerDesc.ZIndex = 35
	bannerDesc.Parent = bannerInner

	local bannerActions = Instance.new("Frame")
	bannerActions.Name = "BannerActions"
	bannerActions.LayoutOrder = 3
	bannerActions.BackgroundTransparency = 1
	bannerActions.Size = UDim2.new(1, 0, 0, 44)
	bannerActions.ZIndex = 35
	bannerActions.Parent = bannerInner

	local SwitchLowBtn = Instance.new("TextButton")
	SwitchLowBtn.Name = "PasserLegerBtn"
	SwitchLowBtn.AutoButtonColor = false
	SwitchLowBtn.Selectable = true
	SwitchLowBtn.Position = UDim2.fromScale(0, 0)
	SwitchLowBtn.Size = UDim2.new(0.54, -4, 1, 0)
	SwitchLowBtn.ZIndex = 36
	SwitchLowBtn.Parent = bannerActions
	local switchLowLbl, switchLowStroke = attachButtonLabel(SwitchLowBtn, "Passer en Léger", 11, 15, 37)
	applyButtonVariant(SwitchLowBtn, switchLowLbl, switchLowStroke, "Green")

	local KeepHighBtn = Instance.new("TextButton")
	KeepHighBtn.Name = "GarderEleveBtn"
	KeepHighBtn.AutoButtonColor = false
	KeepHighBtn.Selectable = true
	KeepHighBtn.Position = UDim2.new(0.54, 4, 0, 0)
	KeepHighBtn.Size = UDim2.new(0.46, -4, 1, 0)
	KeepHighBtn.ZIndex = 36
	KeepHighBtn.Parent = bannerActions
	local keepHighLbl, keepHighStroke = attachButtonLabel(KeepHighBtn, "Garder Élevé", 11, 15, 37)
	applyButtonVariant(KeepHighBtn, keepHighLbl, keepHighStroke, "Slate")

	-- 2) Bouton Couper / Activer le Son (`>= 44 px`)
	local MuteSection = Instance.new("Frame")
	MuteSection.Name = "MuteSection"
	MuteSection.LayoutOrder = 2
	MuteSection.Size = UDim2.new(1, 0, 0, 52)
	MuteSection.BackgroundColor3 = ThemePalette.CardTop
	MuteSection.BorderSizePixel = 0
	MuteSection.ZIndex = 33
	MuteSection.Parent = Content
	PetSimMenuTheme.ApplyCardStyle(MuteSection, { cornerRadius = 12, strokeThickness = 2.2 })

	local MuteToggleBtn = Instance.new("TextButton")
	MuteToggleBtn.Name = "MuteToggleBtn"
	MuteToggleBtn.AutoButtonColor = false
	MuteToggleBtn.Selectable = true
	MuteToggleBtn.Position = UDim2.fromOffset(6, 4)
	MuteToggleBtn.Size = UDim2.new(1, -12, 0, 44)
	MuteToggleBtn.ZIndex = 34
	MuteToggleBtn.Parent = MuteSection
	local muteLbl, muteStroke = attachButtonLabel(MuteToggleBtn, "SON : ACTIVÉ", 12, 17, 35)
	applyButtonVariant(MuteToggleBtn, muteLbl, muteStroke, "Green")

	-- 3) 3 Curseurs Volume séparés (`Musique`, `Effets 3D (SFX)`, `Interface (UI)`)
	local sliderControls: { [SliderKey]: SliderControl } = {}
	local sliderStyleRefreshers: { () -> () } = {}

	local function refreshAllControlsVisuals()
		-- Mute
		if currentSettings.muted then
			muteLbl.Text = "SON : COUPÉ (MUET)"
			applyButtonVariant(MuteToggleBtn, muteLbl, muteStroke, "Red")
		else
			muteLbl.Text = "SON : ACTIVÉ"
			applyButtonVariant(MuteToggleBtn, muteLbl, muteStroke, "Green")
		end

		-- Sliders
		for key, ctrl in pairs(sliderControls) do
			local val = round2(currentSettings[key])
			local pct = math.round(val * 100)
			ctrl.valueLabel.Text = string.format("%d %%", pct)
			ctrl.fillBar.Size = UDim2.fromScale(val, 1)
			ctrl.thumb.Position = UDim2.fromScale(val, 0.5)
		end

		for _, refreshBtn in ipairs(sliderStyleRefreshers) do
			refreshBtn()
		end

		-- Qualité VFX
		LowPerfBanner.Visible = shouldShowLowPerfPrompt()
		notifyHintChangedIfNeeded()
	end

	local vfxStatusBadge: TextLabel
	local VfxHighBtn: TextButton
	local vfxHighLbl: TextLabel
	local vfxHighStroke: UIStroke
	local VfxLowBtn: TextButton
	local vfxLowLbl: TextLabel
	local vfxLowStroke: UIStroke

	local function refreshVfxButtonsVisuals()
		local isHigh = currentSettings.vfxQuality == "Eleve"
		vfxStatusBadge.Text = if isHigh then "Actif : Élevé" else "Actif : Léger"
		applyButtonVariant(VfxHighBtn, vfxHighLbl, vfxHighStroke, if isHigh then "Gold" else "Slate")
		applyButtonVariant(VfxLowBtn, vfxLowLbl, vfxLowStroke, if not isHigh then "Gold" else "Slate")
	end

	local function setSliderValue(key: SliderKey, rawValue: number, immediateSave: boolean?)
		local nextVal = round2(rawValue)
		currentSettings[key] = nextVal
		pendingSyncUntil = os.clock() + ANTI_RACE_WINDOW_SEC

		if AudioManager then
			if key == "musicVolume" and type(AudioManager.SetMusicVolume) == "function" then
				AudioManager.SetMusicVolume(nextVal)
			elseif key == "sfxVolume" and type(AudioManager.SetSfxVolume) == "function" then
				AudioManager.SetSfxVolume(nextVal)
			elseif key == "uiVolume" and type(AudioManager.SetUiVolume) == "function" then
				AudioManager.SetUiVolume(nextVal)
			end
		end

		local ctrl = sliderControls[key]
		if ctrl then
			ctrl.valueLabel.Text = string.format("%d %%", math.round(nextVal * 100))
			ctrl.fillBar.Size = UDim2.fromScale(nextVal, 1)
			ctrl.thumb.Position = UDim2.fromScale(nextVal, 0.5)
		end

		scheduleDebouncedSave(immediateSave)
	end

	local function updateSliderFromScreenX(key: SliderKey, screenX: number)
		local ctrl = sliderControls[key]
		if not ctrl then
			return
		end
		local absPos = ctrl.trackBar.AbsolutePosition.X
		local absWidth = math.max(1, ctrl.trackBar.AbsoluteSize.X)
		local ratio = math.clamp((screenX - absPos) / absWidth, 0, 1)
		setSliderValue(key, ratio, false)
	end

	local function createVolumeSliderRow(order: number, key: SliderKey, titleText: string)
		local card = Instance.new("Frame")
		card.Name = "SliderCard_" .. key
		card.LayoutOrder = order
		card.Size = UDim2.new(1, 0, 0, 74)
		card.BackgroundColor3 = ThemePalette.CardTop
		card.BorderSizePixel = 0
		card.ZIndex = 33
		card.Parent = Content
		PetSimMenuTheme.ApplyCardStyle(card, { cornerRadius = 12, strokeThickness = 2.2 })

		local inner = Instance.new("Frame")
		inner.Name = "Inner"
		inner.BackgroundTransparency = 1
		inner.Size = UDim2.fromScale(1, 1)
		inner.ZIndex = 34
		inner.Parent = card
		UIHelpers.addPadding(inner, 6, 10, 6, 10)

		local headerRow = Instance.new("Frame")
		headerRow.Name = "HeaderRow"
		headerRow.BackgroundTransparency = 1
		headerRow.Size = UDim2.new(1, 0, 0, 18)
		headerRow.ZIndex = 34
		headerRow.Parent = inner

		local titleLbl = Instance.new("TextLabel")
		titleLbl.Name = "Title"
		titleLbl.BackgroundTransparency = 1
		titleLbl.Size = UDim2.fromScale(0.72, 1)
		titleLbl.Font = Enum.Font.GothamBold
		titleLbl.TextSize = 14
		titleLbl.TextXAlignment = Enum.TextXAlignment.Left
		titleLbl.TextColor3 = ThemePalette.TextDark
		titleLbl.Text = titleText
		titleLbl.ZIndex = 35
		titleLbl.Parent = headerRow

		local valueLbl = Instance.new("TextLabel")
		valueLbl.Name = "Value"
		valueLbl.BackgroundTransparency = 1
		valueLbl.AnchorPoint = Vector2.new(1, 0)
		valueLbl.Position = UDim2.fromScale(1, 0)
		valueLbl.Size = UDim2.fromScale(0.28, 1)
		valueLbl.Font = Enum.Font.GothamBlack
		valueLbl.TextSize = 14
		valueLbl.TextXAlignment = Enum.TextXAlignment.Right
		valueLbl.TextColor3 = ThemePalette.CyanText
		valueLbl.Text = "80 %"
		valueLbl.ZIndex = 35
		valueLbl.Parent = headerRow

		local controlsRow = Instance.new("Frame")
		controlsRow.Name = "ControlsRow"
		controlsRow.BackgroundTransparency = 1
		controlsRow.Position = UDim2.fromOffset(0, 18)
		controlsRow.Size = UDim2.new(1, 0, 0, 44)
		controlsRow.ZIndex = 34
		controlsRow.Parent = inner

		local minusBtn = Instance.new("TextButton")
		minusBtn.Name = "MinusBtn"
		minusBtn.AutoButtonColor = false
		minusBtn.Selectable = true
		minusBtn.Position = UDim2.fromOffset(0, 0)
		minusBtn.Size = UDim2.fromOffset(44, 44)
		minusBtn.ZIndex = 35
		minusBtn.Parent = controlsRow
		local minusLbl, minusStroke = attachButtonLabel(minusBtn, "-", 16, 22, 36)
		applyButtonVariant(minusBtn, minusLbl, minusStroke, "Slate")

		local plusBtn = Instance.new("TextButton")
		plusBtn.Name = "PlusBtn"
		plusBtn.AutoButtonColor = false
		plusBtn.Selectable = true
		plusBtn.AnchorPoint = Vector2.new(1, 0)
		plusBtn.Position = UDim2.fromScale(1, 0)
		plusBtn.Size = UDim2.fromOffset(44, 44)
		plusBtn.ZIndex = 35
		plusBtn.Parent = controlsRow
		local plusLbl, plusStroke = attachButtonLabel(plusBtn, "+", 16, 22, 36)
		applyButtonVariant(plusBtn, plusLbl, plusStroke, "Slate")

		table.insert(sliderStyleRefreshers, function()
			applyButtonVariant(minusBtn, minusLbl, minusStroke, "Slate")
			applyButtonVariant(plusBtn, plusLbl, plusStroke, "Slate")
		end)

		-- Piste tactile >= 44 px de haut pour clic direct et glisser sur mobile/desktop
		local trackHitbox = Instance.new("TextButton")
		trackHitbox.Name = "TrackHitbox"
		trackHitbox.BackgroundTransparency = 1
		trackHitbox.AutoButtonColor = false
		trackHitbox.Text = ""
		trackHitbox.Selectable = true
		trackHitbox.Position = UDim2.fromOffset(52, 0)
		trackHitbox.Size = UDim2.new(1, -104, 0, 44)
		trackHitbox.ZIndex = 35
		trackHitbox.Parent = controlsRow

		local trackBar = Instance.new("Frame")
		trackBar.Name = "TrackBar"
		trackBar.AnchorPoint = Vector2.new(0, 0.5)
		trackBar.Position = UDim2.fromScale(0, 0.5)
		trackBar.Size = UDim2.new(1, 0, 0, 14)
		trackBar.BackgroundColor3 = ThemePalette.InsetBg
		trackBar.BorderSizePixel = 0
		trackBar.ZIndex = 35
		trackBar.Parent = trackHitbox
		UIHelpers.addCorner(trackBar, 7)
		UIHelpers.addStroke(trackBar, ThemePalette.InsetBorder, 1.8, 0)

		local fillBar = Instance.new("Frame")
		fillBar.Name = "FillBar"
		fillBar.Size = UDim2.fromScale(0.8, 1)
		fillBar.BackgroundColor3 = ThemePalette.GreenAccent
		fillBar.BorderSizePixel = 0
		fillBar.ZIndex = 36
		fillBar.Parent = trackBar
		UIHelpers.addCorner(fillBar, 7)

		local thumb = Instance.new("Frame")
		thumb.Name = "Thumb"
		thumb.AnchorPoint = Vector2.new(0.5, 0.5)
		thumb.Position = UDim2.fromScale(0.8, 0.5)
		thumb.Size = UDim2.fromOffset(22, 24)
		thumb.BackgroundColor3 = ThemePalette.GoldAccent
		thumb.BorderSizePixel = 0
		thumb.ZIndex = 37
		thumb.Parent = trackBar
		UIHelpers.addCorner(thumb, 8)
		UIHelpers.addStroke(thumb, ThemePalette.InkBorder, 2.2, 0)

		sliderControls[key] = {
			key = key,
			fillBar = fillBar,
			thumb = thumb,
			valueLabel = valueLbl,
			trackBar = trackBar,
		}

		uiTrove:Connect(minusBtn.Activated, function()
			setSliderValue(key, currentSettings[key] - VOLUME_STEP, false)
			playUISound("Tab")
		end)

		uiTrove:Connect(plusBtn.Activated, function()
			setSliderValue(key, currentSettings[key] + VOLUME_STEP, false)
			playUISound("Tab")
		end)

		uiTrove:Connect(trackHitbox.InputBegan, function(input: InputObject)
			if
				input.UserInputType == Enum.UserInputType.MouseButton1
				or input.UserInputType == Enum.UserInputType.Touch
			then
				isDragging = true
				activeDragKey = key
				activeDragInput = input
				Content.ScrollingEnabled = false
				updateSliderFromScreenX(key, input.Position.X)
			end
		end)
	end

	createVolumeSliderRow(3, "musicVolume", "Volume Musique")
	createVolumeSliderRow(4, "sfxVolume", "Volume Effets 3D (SFX)")
	createVolumeSliderRow(5, "uiVolume", "Volume Interface (UI)")

	-- Suivi global du glisser souris/tactile pour éviter tout blocage et tout piratage multi-touch
	uiTrove:Connect(UserInputService.InputChanged, function(input: InputObject)
		if not isDragging or not activeDragKey then
			return
		end
		local isTouchDrag = activeDragInput ~= nil and activeDragInput.UserInputType == Enum.UserInputType.Touch
		local matches = if isTouchDrag
			then (input == activeDragInput)
			else (input == activeDragInput or input.UserInputType == Enum.UserInputType.MouseMovement)
		if matches then
			updateSliderFromScreenX(activeDragKey, input.Position.X)
		end
	end)

	uiTrove:Connect(UserInputService.InputEnded, function(input: InputObject)
		if not isDragging then
			return
		end
		local isTouchDrag = activeDragInput ~= nil and activeDragInput.UserInputType == Enum.UserInputType.Touch
		local matchesEnd = if isTouchDrag
			then (input == activeDragInput)
			else (input == activeDragInput or input.UserInputType == Enum.UserInputType.MouseButton1)
		if matchesEnd then
			local finishedKey = activeDragKey
			isDragging = false
			activeDragKey = nil
			activeDragInput = nil
			Content.ScrollingEnabled = true
			pendingSyncUntil = os.clock() + ANTI_RACE_WINDOW_SEC
			scheduleDebouncedSave(false)
			if finishedKey == "uiVolume" or finishedKey == "sfxVolume" then
				playUISound("Tab")
			end
		end
	end)

	-- 4) Sélecteur Qualité VFX (`Élevé` / `Léger` >= 44 px)
	local VfxSection = Instance.new("Frame")
	VfxSection.Name = "VfxSection"
	VfxSection.LayoutOrder = 6
	VfxSection.Size = UDim2.new(1, 0, 0, 80)
	VfxSection.BackgroundColor3 = ThemePalette.CardTop
	VfxSection.BorderSizePixel = 0
	VfxSection.ZIndex = 33
	VfxSection.Parent = Content
	PetSimMenuTheme.ApplyCardStyle(VfxSection, { cornerRadius = 12, strokeThickness = 2.2 })

	local vfxInner = Instance.new("Frame")
	vfxInner.Name = "Inner"
	vfxInner.BackgroundTransparency = 1
	vfxInner.Size = UDim2.fromScale(1, 1)
	vfxInner.ZIndex = 34
	vfxInner.Parent = VfxSection
	UIHelpers.addPadding(vfxInner, 6, 10, 6, 10)

	local vfxHeader = Instance.new("Frame")
	vfxHeader.Name = "VfxHeader"
	vfxHeader.BackgroundTransparency = 1
	vfxHeader.Size = UDim2.new(1, 0, 0, 18)
	vfxHeader.ZIndex = 34
	vfxHeader.Parent = vfxInner

	local vfxTitle = Instance.new("TextLabel")
	vfxTitle.Name = "Title"
	vfxTitle.BackgroundTransparency = 1
	vfxTitle.Size = UDim2.fromScale(0.62, 1)
	vfxTitle.Font = Enum.Font.GothamBold
	vfxTitle.TextSize = 14
	vfxTitle.TextXAlignment = Enum.TextXAlignment.Left
	vfxTitle.TextColor3 = ThemePalette.TextDark
	vfxTitle.Text = "Qualité VFX 3D"
	vfxTitle.ZIndex = 35
	vfxTitle.Parent = vfxHeader

	vfxStatusBadge = Instance.new("TextLabel")
	vfxStatusBadge.Name = "Status"
	vfxStatusBadge.BackgroundTransparency = 1
	vfxStatusBadge.AnchorPoint = Vector2.new(1, 0)
	vfxStatusBadge.Position = UDim2.fromScale(1, 0)
	vfxStatusBadge.Size = UDim2.fromScale(0.38, 1)
	vfxStatusBadge.Font = Enum.Font.GothamBlack
	vfxStatusBadge.TextSize = 13
	vfxStatusBadge.TextXAlignment = Enum.TextXAlignment.Right
	vfxStatusBadge.TextColor3 = ThemePalette.OrangeText
	vfxStatusBadge.Text = "Actif : Élevé"
	vfxStatusBadge.ZIndex = 35
	vfxStatusBadge.Parent = vfxHeader

	local vfxRow = Instance.new("Frame")
	vfxRow.Name = "VfxRow"
	vfxRow.BackgroundTransparency = 1
	vfxRow.Position = UDim2.fromOffset(0, 22)
	vfxRow.Size = UDim2.new(1, 0, 0, 44)
	vfxRow.ZIndex = 34
	vfxRow.Parent = vfxInner

	VfxHighBtn = Instance.new("TextButton")
	VfxHighBtn.Name = "VfxHighBtn"
	VfxHighBtn.AutoButtonColor = false
	VfxHighBtn.Selectable = true
	VfxHighBtn.Position = UDim2.fromScale(0, 0)
	VfxHighBtn.Size = UDim2.new(0.5, -4, 1, 0)
	VfxHighBtn.ZIndex = 35
	VfxHighBtn.Parent = vfxRow
	vfxHighLbl, vfxHighStroke = attachButtonLabel(VfxHighBtn, "Élevé", 12, 16, 36)

	VfxLowBtn = Instance.new("TextButton")
	VfxLowBtn.Name = "VfxLowBtn"
	VfxLowBtn.AutoButtonColor = false
	VfxLowBtn.Selectable = true
	VfxLowBtn.Position = UDim2.new(0.5, 4, 0, 0)
	VfxLowBtn.Size = UDim2.new(0.5, -4, 1, 0)
	VfxLowBtn.ZIndex = 35
	VfxLowBtn.Parent = vfxRow
	vfxLowLbl, vfxLowStroke = attachButtonLabel(VfxLowBtn, "Léger", 12, 16, 36)

	-- 5) Bouton Réinitialiser (`>= 44 px`)
	local ResetBtn = Instance.new("TextButton")
	ResetBtn.Name = "ResetSettingsBtn"
	ResetBtn.LayoutOrder = 7
	ResetBtn.AutoButtonColor = false
	ResetBtn.Selectable = true
	ResetBtn.Size = UDim2.new(1, 0, 0, 44)
	ResetBtn.ZIndex = 34
	ResetBtn.Parent = Content
	local resetLbl, resetStroke = attachButtonLabel(ResetBtn, "Réinitialiser par défaut", 12, 16, 35)
	applyButtonVariant(ResetBtn, resetLbl, resetStroke, "Slate")

	-- ========================================================================
	-- SECTION 4 : LOGIQUE MÉTIER, SYNCHRO SERVEUR & DÉTECTION MOBILE FAIBLE
	-- ========================================================================

	local function refreshAll()
		refreshAllControlsVisuals()
		refreshVfxButtonsVisuals()
		applyButtonVariant(SwitchLowBtn, switchLowLbl, switchLowStroke, "Green")
		applyButtonVariant(KeepHighBtn, keepHighLbl, keepHighStroke, "Slate")
		applyButtonVariant(ResetBtn, resetLbl, resetStroke, "Slate")
	end

	local function setVisible(visible: boolean)
		local nextVis = visible == true
		Panel.Visible = nextVis
		if not nextVis and isDragging then
			isDragging = false
			activeDragKey = nil
			activeDragInput = nil
			Content.ScrollingEnabled = true
		end
		if nextVis then
			refreshAll()
		end
	end

	local function applyIncomingSettings(rawSettings: any)
		if type(rawSettings) ~= "table" then
			return
		end
		hasServerSettings = true
		-- Garde-fou anti-race : ne jamais écraser pendant un drag actif ou la fenêtre post-édition
		if isDragging or os.clock() < pendingSyncUntil then
			return
		end

		local nextSettings: PlayerSettings = {
			musicVolume = if isFiniteNumber(rawSettings.musicVolume)
				then round2(rawSettings.musicVolume)
				else currentSettings.musicVolume,
			sfxVolume = if isFiniteNumber(rawSettings.sfxVolume)
				then round2(rawSettings.sfxVolume)
				else currentSettings.sfxVolume,
			uiVolume = if isFiniteNumber(rawSettings.uiVolume)
				then round2(rawSettings.uiVolume)
				else currentSettings.uiVolume,
			muted = if type(rawSettings.muted) == "boolean" then rawSettings.muted else currentSettings.muted,
			vfxQuality = if rawSettings.vfxQuality == "Leger" or rawSettings.vfxQuality == "Eleve"
				then rawSettings.vfxQuality
				else currentSettings.vfxQuality,
			lowPerfPromptDismissed = if type(rawSettings.lowPerfPromptDismissed) == "boolean"
				then rawSettings.lowPerfPromptDismissed
				else currentSettings.lowPerfPromptDismissed,
		}

		currentSettings = nextSettings
		applySettingsToEngines(currentSettings)
		refreshAll()
	end

	local function syncState(stateOrSettings: any)
		if type(stateOrSettings) ~= "table" then
			return
		end
		if type(stateOrSettings.settings) == "table" then
			applyIncomingSettings(stateOrSettings.settings)
		elseif
			stateOrSettings.musicVolume ~= nil
			or stateOrSettings.sfxVolume ~= nil
			or stateOrSettings.uiVolume ~= nil
			or stateOrSettings.muted ~= nil
			or stateOrSettings.vfxQuality ~= nil
			or stateOrSettings.lowPerfPromptDismissed ~= nil
		then
			applyIncomingSettings(stateOrSettings)
		end
	end

	local function setVfxQuality(mode: VFXQuality)
		if currentSettings.vfxQuality == mode then
			playUISound("Tab")
			return
		end
		currentSettings.vfxQuality = mode
		if VFXManager and type(VFXManager.SetQuality) == "function" then
			VFXManager.SetQuality(mode)
		end
		playUISound("Tab")
		refreshAll()
		scheduleDebouncedSave(true)
	end

	uiTrove:Connect(CloseBtn.Activated, function()
		playUISound("Click")
		setVisible(false)
		if ctx.OnClose then
			ctx.OnClose()
		end
	end)

	uiTrove:Connect(MuteToggleBtn.Activated, function()
		local nextMuted = not currentSettings.muted
		if not nextMuted then
			currentSettings.muted = false
			applySettingsToEngines(currentSettings)
			playUISound("Click")
		else
			playUISound("Click")
			currentSettings.muted = true
			applySettingsToEngines(currentSettings)
		end
		refreshAll()
		scheduleDebouncedSave(true)
	end)

	uiTrove:Connect(VfxHighBtn.Activated, function()
		setVfxQuality("Eleve")
	end)

	uiTrove:Connect(VfxLowBtn.Activated, function()
		setVfxQuality("Leger")
	end)

	uiTrove:Connect(SwitchLowBtn.Activated, function()
		currentSettings.vfxQuality = "Leger"
		if VFXManager and type(VFXManager.SetQuality) == "function" then
			VFXManager.SetQuality("Leger")
		end
		playUISound("Click")
		refreshAll()
		scheduleDebouncedSave(true)
	end)

	uiTrove:Connect(KeepHighBtn.Activated, function()
		currentSettings.lowPerfPromptDismissed = true
		playUISound("Click")
		refreshAll()
		scheduleDebouncedSave(true)
	end)

	uiTrove:Connect(ResetBtn.Activated, function()
		currentSettings = createDefaultSettings()
		applySettingsToEngines(currentSettings)
		playUISound("Click")
		refreshAll()
		scheduleDebouncedSave(true)
	end)

	-- Resynchronise tous les skins dynamiques lorsque `UIThemeAssets.USE_SKIN_ASSETS` bascule
	if UIThemeAssets and type(UIThemeAssets.OnSkinToggleChanged) == "function" then
		local unsubSkin = UIThemeAssets.OnSkinToggleChanged(function()
			if not isDestroyed then
				refreshAll()
			end
		end)
		uiTrove:Add(unsubSkin)
	end

	-- Dimensionnement responsive QHD (820×680) et CloseBtn tactile (36 ultra-compact / 44 mobile / 40 desktop)
	local function applyResponsiveSettingsLayout()
		local camNow = Workspace.CurrentCamera
		local vpY = if camNow and camNow.ViewportSize.Y > 0 then camNow.ViewportSize.Y else screenGui.AbsoluteSize.Y
		local isUltraCompact = vpY > 0 and vpY < 390
		local isCompact = vpY > 0 and vpY < 450
		if vpY >= 1300 then
			panelConstraint.MaxSize = Vector2.new(820, 680)
		else
			panelConstraint.MaxSize = Vector2.new(620, 540)
		end
		local closeSz = if isUltraCompact then 36 elseif isCompact then 44 else 40
		CloseBtn.Size = UDim2.fromOffset(closeSz, closeSz)
	end
	applyResponsiveSettingsLayout()
	uiTrove:Connect(screenGui:GetPropertyChangedSignal("AbsoluteSize"), applyResponsiveSettingsLayout)

	-- Surveillance réactive de la résolution (ex. Simulateur Mobile 800×360 / QHD 2560×1440)
	local cam = Workspace.CurrentCamera
	if cam then
		uiTrove:Connect(cam:GetPropertyChangedSignal("ViewportSize"), function()
			if not isDestroyed then
				applyResponsiveSettingsLayout()
				LowPerfBanner.Visible = shouldShowLowPerfPrompt()
				notifyHintChangedIfNeeded()
			end
		end)
	end

	-- Sonde FPS légère au démarrage (se débranche automatiquement après ~3 s, zéro coût permanent)
	if UserInputService.TouchEnabled then
		local framesSeen = 0
		local sampleFrames = 0
		local sampleDt = 0
		local fpsConn: RBXScriptConnection? = nil
		fpsConn = RunService.RenderStepped:Connect(function(dt: number)
			if isDestroyed then
				if fpsConn then
					fpsConn:Disconnect()
					fpsConn = nil
				end
				return
			end
			framesSeen += 1
			if framesSeen <= FPS_SAMPLE_WARMUP_FRAMES then
				return
			end
			sampleFrames += 1
			sampleDt += math.min(dt, 0.25)
			if sampleFrames >= FPS_SAMPLE_TARGET_FRAMES or sampleDt >= FPS_SAMPLE_MAX_DURATION_SEC then
				if fpsConn then
					uiTrove:Pop(fpsConn)
					fpsConn:Disconnect()
					fpsConn = nil
				end
				local avgFps = if sampleDt > 0 then (sampleFrames / sampleDt) else 60
				if avgFps < FPS_WEAK_THRESHOLD then
					fpsWeakDetected = true
					LowPerfBanner.Visible = shouldShowLowPerfPrompt()
					notifyHintChangedIfNeeded()
				end
			end
		end)
		if fpsConn then
			uiTrove:Add(fpsConn)
		end
	end

	-- Applique immédiatement les valeurs par défaut (dont VFX "Eleve" par défaut)
	applySettingsToEngines(currentSettings)
	refreshAll()

	if ctx.GetState then
		local initialState = ctx.GetState()
		if type(initialState) == "table" and type(initialState.settings) == "table" then
			applyIncomingSettings(initialState.settings)
		end
	end

	local function destroy()
		if isDestroyed then
			return
		end
		isDestroyed = true
		cancelScheduledSave()
		isDragging = false
		activeDragKey = nil
		activeDragInput = nil
		uiTrove:Clean()
	end

	uiTrove:Connect(Panel.Destroying, destroy)

	return {
		Panel = Panel,
		Refresh = refreshAll,
		SetVisible = setVisible,
		UpdateSettings = applyIncomingSettings,
		SetSettings = applyIncomingSettings,
		SyncFromServer = applyIncomingSettings,
		SyncState = syncState,
		IsWeakMobileDetected = detectWeakMobile,
		ShouldShowLowPerfPrompt = shouldShowLowPerfPrompt,
		ShouldShowLowPerfHint = shouldShowLowPerfPrompt,
		GetSettings = function(): PlayerSettings
			return table.clone(currentSettings)
		end,
		Destroy = destroy,
	}
end

--- Constructeur alternatif compatible `SettingsUI.Create(parentScreenGui, opts)`.
function SettingsUI.Create(parentScreenGui: ScreenGui, opts: SettingsUIContext?): SettingsUIHandle
	local merged: SettingsUIContext = if type(opts) == "table" then table.clone(opts) else {}
	merged.ScreenGui = parentScreenGui
	return SettingsUI.Init(merged)
end

return SettingsUI

--!strict
-- Gestionnaire des effets visuels (toasts, bannières, billboards flottants, anneaux Neon, flash dégâts)
-- NOTE : Module client commenté en français pour faciliter la maintenance.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local SharedFolder = ReplicatedStorage:WaitForChild("Shared")
local Trove = (require :: any)(SharedFolder:WaitForChild("Trove"))
local VFXConfig = (require :: any)(SharedFolder:WaitForChild("VFXConfig"))
local JuiceConfig = (require :: any)(SharedFolder:WaitForChild("JuiceConfig"))
local AudioManager = (require :: any)(script.Parent:WaitForChild("AudioManager"))
local PetSimMenuTheme: any = nil
do
	local mod = script.Parent:FindFirstChild("PetSimMenuTheme")
	if mod and mod:IsA("ModuleScript") then
		local ok, loaded = pcall(require, mod)
		if ok then
			PetSimMenuTheme = loaded
		end
	end
end

export type VisualFXContext = {
	LocalPlayer: Player,
	ScreenGui: ScreenGui,
	HpBadge: GuiObject?,
	UIHelpers: any,
	Remotes: { [string]: any }?,
	GetState: () -> any,
}

-- Distance Culling client unifiée via VFXConfig (95 st monde / 90 st billboards)
local MAX_WORLD_FX_DISTANCE: number = VFXConfig.CULL_OFF_DISTANCE_STUDS

local VisualFXController = {}

function VisualFXController.Init(ctx: VisualFXContext)
	local LocalPlayer = ctx.LocalPlayer
	local ScreenGui = ctx.ScreenGui
	local UIHelpers = ctx.UIHelpers
	local COLORS = UIHelpers.COLORS
	local controllerTrove = Trove.new()
	controllerTrove:Connect(ScreenGui.Destroying, function()
		controllerTrove:Destroy()
	end)

	-- Référence injectée vers l'unique moteur 3D VFX (`VFXManager.luau`, Étape 32)
	local vfxManager: any = nil

	local function setVFXManager(manager: any)
		vfxManager = manager
	end

	-- Retourne le profil Juice effectif combiné avec la qualité VFX active ("Eleve" | "Leger")
	local function getEffectiveJuiceProfile(): any
		local quality = VFXConfig.DEFAULT_QUALITY
		if vfxManager and type(vfxManager.GetQuality) == "function" then
			local ok, q = pcall(vfxManager.GetQuality)
			if ok and (q == "Eleve" or q == "Leger") then
				quality = q
			end
		end
		return JuiceConfig.GetEffectiveProfile(nil, quality)
	end

	-- Flash rouge lors de dégâts maison
	local DamageFlash = Instance.new("Frame")
	DamageFlash.Name = "DamageFlash"
	DamageFlash.Size = UDim2.fromScale(1, 1)
	DamageFlash.BackgroundColor3 = COLORS.AccentRed
	DamageFlash.BackgroundTransparency = 1
	DamageFlash.BorderSizePixel = 0
	DamageFlash.ZIndex = 1
	DamageFlash.Parent = ScreenGui

	-- Vignette douce d'alerte Boss (4 bords dégradés vers le centre, jamais opaque ni blanche)
	local BossVignetteFrame = Instance.new("Frame")
	BossVignetteFrame.Name = "BossVignetteOverlay"
	BossVignetteFrame.Size = UDim2.fromScale(1, 1)
	BossVignetteFrame.BackgroundTransparency = 1
	BossVignetteFrame.BorderSizePixel = 0
	BossVignetteFrame.Visible = false
	BossVignetteFrame.Active = false
	BossVignetteFrame.ZIndex = 4
	BossVignetteFrame.Parent = ScreenGui
	controllerTrove:Add(BossVignetteFrame)

	local vignetteStrips: { Frame } = {}
	local vignetteSpecList = {
		{
			name = "Top",
			pos = UDim2.fromScale(0, 0),
			size = UDim2.fromScale(1, 0.16),
			rot = 90,
		},
		{
			name = "Bottom",
			pos = UDim2.fromScale(0, 0.84),
			size = UDim2.fromScale(1, 0.16),
			rot = -90,
		},
		{
			name = "Left",
			pos = UDim2.fromScale(0, 0),
			size = UDim2.fromScale(0.12, 1),
			rot = 0,
		},
		{
			name = "Right",
			pos = UDim2.fromScale(0.88, 0),
			size = UDim2.fromScale(0.12, 1),
			rot = 180,
		},
	}
	for _, stripSpec in ipairs(vignetteSpecList) do
		local strip = Instance.new("Frame")
		strip.Name = "Vignette_" .. stripSpec.name
		strip.Position = stripSpec.pos
		strip.Size = stripSpec.size
		strip.BackgroundColor3 = Color3.fromRGB(168, 55, 245)
		strip.BackgroundTransparency = 1
		strip.BorderSizePixel = 0
		strip.Active = false
		strip.ZIndex = 4
		strip.Parent = BossVignetteFrame

		local grad = Instance.new("UIGradient")
		grad.Rotation = stripSpec.rot
		grad.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.55, 0.45),
			NumberSequenceKeypoint.new(1, 1),
		})
		grad.Parent = strip
		table.insert(vignetteStrips, strip)
	end

	local activeVignetteToken = 0
	local activeVignetteTweens: { Tween } = {}
	local function cancelActiveVignetteTweens()
		for _, tw in ipairs(activeVignetteTweens) do
			tw:Cancel()
		end
		table.clear(activeVignetteTweens)
	end
	controllerTrove:Add(function()
		activeVignetteToken += 1
		cancelActiveVignetteTweens()
	end)

	-- Affiche une vignette bordure brève lors des attaques/atterrissages Boss (Transparency >= 0.76 en B)
	local function showBossVignette(color: Color3, peakAlpha: number, durationSec: number)
		local profile = getEffectiveJuiceProfile()
		local maxAllowedAlpha = tonumber(profile.bossVignettePeakAlpha) or 0
		if maxAllowedAlpha <= 0 then
			activeVignetteToken += 1
			cancelActiveVignetteTweens()
			for _, strip in ipairs(vignetteStrips) do
				strip.BackgroundTransparency = 1
			end
			BossVignetteFrame.Visible = false
			return
		end

		local resolvedAlpha = math.clamp(math.min(tonumber(peakAlpha) or maxAllowedAlpha, maxAllowedAlpha), 0, 0.42)
		if resolvedAlpha <= 0.01 then
			return
		end

		-- Interdiction de flash blanc : garde une teinte saturée pourpre/orange/or même si `color` est très clair
		local safeColor = if typeof(color) == "Color3" then color else Color3.fromRGB(168, 55, 245)
		if safeColor.R > 0.92 and safeColor.G > 0.92 and safeColor.B > 0.92 then
			safeColor = Color3.fromRGB(168, 55, 245)
		end

		activeVignetteToken += 1
		local myToken = activeVignetteToken
		cancelActiveVignetteTweens()

		local peakTransparency = math.clamp(1 - resolvedAlpha, 0.58, 0.96)
		local dur = math.clamp(tonumber(durationSec) or 0.22, 0.10, 0.65)

		BossVignetteFrame.Visible = true
		for _, strip in ipairs(vignetteStrips) do
			strip.BackgroundColor3 = safeColor
			strip.BackgroundTransparency = 1
			local inTw = TweenService:Create(
				strip,
				TweenInfo.new(0.05, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ BackgroundTransparency = peakTransparency }
			)
			table.insert(activeVignetteTweens, inTw)
			inTw:Play()
		end

		task.delay(0.06, function()
			if myToken ~= activeVignetteToken or not BossVignetteFrame.Parent then
				return
			end
			cancelActiveVignetteTweens()
			local outInfo = TweenInfo.new(dur, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
			for idx, strip in ipairs(vignetteStrips) do
				local outTw = TweenService:Create(strip, outInfo, { BackgroundTransparency = 1 })
				table.insert(activeVignetteTweens, outTw)
				if idx == 1 then
					outTw.Completed:Connect(function()
						if myToken == activeVignetteToken then
							for _, s in ipairs(vignetteStrips) do
								s.BackgroundTransparency = 1
							end
							BossVignetteFrame.Visible = false
						end
					end)
				end
				outTw:Play()
			end
		end)
	end

	-- Petit éclat 2D non bloquant près du badge TopBar lors de la collecte d'un orbe Cash/Organe (B / L5)
	local function playOrbHudBurst(kind: "Cash" | "Organ", _amount: number, _worldPos: Vector3?)
		local profile = getEffectiveJuiceProfile()
		if profile.mode == "A" then
			return
		end

		local topBar = ScreenGui:FindFirstChild("TopBar")
		local content = if topBar then topBar:FindFirstChild("Content") else nil
		local badgeName = if kind == "Organ" then "OrganPartsBadge" else "CashBadge"
		local badge = if content then content:FindFirstChild(badgeName) else nil
		if not (badge and badge:IsA("GuiObject")) then
			return
		end

		local guiOrigin = ScreenGui.AbsolutePosition
		local center = badge.AbsolutePosition + badge.AbsoluteSize * 0.5 - guiOrigin
		local accentCol = if kind == "Organ" then Color3.fromRGB(95, 225, 255) else COLORS.AccentGold
		local isL5 = profile.mode == "L5"
		local sparkCount = if isL5 then 5 else 3
		local burstRadius = if isL5 then 30 else 22

		local burstHolder = Instance.new("Frame")
		burstHolder.Name = "OrbHudBurst"
		burstHolder.AnchorPoint = Vector2.new(0.5, 0.5)
		burstHolder.Position = UDim2.fromOffset(math.round(center.X), math.round(center.Y))
		burstHolder.Size = UDim2.fromOffset(10, 10)
		burstHolder.BackgroundTransparency = 1
		burstHolder.BorderSizePixel = 0
		burstHolder.Active = false
		burstHolder.ZIndex = 22
		burstHolder.Parent = ScreenGui
		controllerTrove:Add(burstHolder)

		local ring = Instance.new("Frame")
		ring.Name = "FlashRing"
		ring.AnchorPoint = Vector2.new(0.5, 0.5)
		ring.Position = UDim2.fromScale(0.5, 0.5)
		ring.Size = UDim2.fromOffset(18, 18)
		ring.BackgroundTransparency = 1
		ring.BorderSizePixel = 0
		ring.Active = false
		ring.ZIndex = 22
		ring.Parent = burstHolder
		UIHelpers.addCorner(ring, 999)
		local ringStroke = UIHelpers.addStroke(ring, accentCol, 2.2)
		ringStroke.Transparency = 0.15

		local targetRingPx = if isL5 then 56 else 44
		TweenService:Create(ring, TweenInfo.new(0.24, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = UDim2.fromOffset(targetRingPx, targetRingPx),
		}):Play()
		TweenService:Create(ringStroke, TweenInfo.new(0.24, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Transparency = 1,
		}):Play()

		for i = 1, sparkCount do
			local angle = ((i - 1) / sparkCount) * math.pi * 2 + (math.random() * 0.45)
			local spark = Instance.new("Frame")
			spark.Name = "Spark_" .. tostring(i)
			spark.AnchorPoint = Vector2.new(0.5, 0.5)
			spark.Position = UDim2.fromScale(0.5, 0.5)
			spark.Rotation = 45
			spark.Size = UDim2.fromOffset(if isL5 then 7 else 5, if isL5 then 7 else 5)
			spark.BackgroundColor3 = accentCol
			spark.BackgroundTransparency = 0.08
			spark.BorderSizePixel = 0
			spark.Active = false
			spark.ZIndex = 23
			spark.Parent = burstHolder
			UIHelpers.addCorner(spark, 2)

			local dist = burstRadius * (0.85 + math.random() * 0.35)
			local dx = math.cos(angle) * dist
			local dy = math.sin(angle) * dist
			TweenService:Create(spark, TweenInfo.new(0.26, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Position = UDim2.new(0.5, math.round(dx), 0.5, math.round(dy)),
				Size = UDim2.fromOffset(2, 2),
				BackgroundTransparency = 1,
			}):Play()
		end

		task.delay(0.28, function()
			if not burstHolder.Parent then
				return
			end
			controllerTrove:Pop(burstHolder)
			burstHolder:Destroy()
		end)
	end

	-- Conteneur Bannières & Toasts (avec UIScale responsive pour mobile 800×360)
	local ToastContainer = Instance.new("Frame")
	ToastContainer.Name = "ToastContainer"
	ToastContainer.AnchorPoint = Vector2.new(0.5, 0)
	ToastContainer.Position = UDim2.new(0.5, 0, 0, 134)
	ToastContainer.Size = UDim2.fromOffset(520, 200)
	ToastContainer.BackgroundTransparency = 1
	ToastContainer.ZIndex = 30
	ToastContainer.Parent = ScreenGui

	local ToastScale = Instance.new("UIScale")
	ToastScale.Name = "ResponsiveScale"
	ToastScale.Scale = 1
	ToastScale.Parent = ToastContainer

	local ToastLayout = Instance.new("UIListLayout")
	ToastLayout.Name = "ToastLayout"
	ToastLayout.SortOrder = Enum.SortOrder.LayoutOrder
	ToastLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	ToastLayout.Padding = UDim.new(0, 6)
	ToastLayout.Parent = ToastContainer

	local BannerFrame = Instance.new("Frame")
	BannerFrame.Name = "BannerFrame"
	BannerFrame.Size = UDim2.fromScale(1, 1)
	BannerFrame.BackgroundTransparency = 1
	BannerFrame.ZIndex = 35
	BannerFrame.Parent = ScreenGui

	local activeBanner: Frame? = nil
	local activeBannerScale: UIScale? = nil
	local activeBannerRawHeight = 0
	local activeBannerToken = 0
	local activeBannerTitle = ""
	local activeBannerSub: string? = nil
	local activeBannerColor: Color3? = nil
	local isConvertingBannerToToast = false
	ScreenGui:SetAttribute("WaveBannerBottomY", 0)

	local function getViewportResponsiveInfo(): (number, number, number, number)
		local cam = Workspace.CurrentCamera
		local vpX = if cam then cam.ViewportSize.X else 1920
		local vpY = if cam then cam.ViewportSize.Y else 1080
		local guiSize = ScreenGui.AbsoluteSize
		local guiH = if guiSize.Y > 0 then guiSize.Y else vpY
		local isCompact = vpY < 450 or guiH <= 320
		local sc = if isCompact then 0.66 elseif vpY < 640 then 0.86 else 1
		return vpX, vpY, guiH, sc
	end

	-- Lit les limites verticales des obstacles du haut du HUD pour empiler bannières et toasts en dessous
	local function getTopObstacleInfo(): (number, number, number, number, number)
		local hudGui: Instance? = ScreenGui
		if not hudGui or not hudGui.Parent then
			local pg = LocalPlayer:FindFirstChild("PlayerGui")
			hudGui = if pg then pg:FindFirstChild("BrainrotGardenHUD") else nil
		end
		local compassBottom = 0
		local bossBottom = 0
		local tutBottom = 0
		local nextWaveBottom = 0
		if hudGui then
			compassBottom = tonumber(hudGui:GetAttribute("MiniCompassBottomY")) or 0
			bossBottom = tonumber(hudGui:GetAttribute("BossBarBottomY")) or 0
			tutBottom = tonumber(hudGui:GetAttribute("TutorialBannerBottomY")) or 0
			nextWaveBottom = tonumber(hudGui:GetAttribute("NextWaveButtonBottomY")) or 0
		end
		return compassBottom,
			bossBottom,
			tutBottom,
			nextWaveBottom,
			math.max(70, compassBottom, bossBottom, tutBottom, nextWaveBottom)
	end

	-- Calcule la borne basse autorisée pour WaveBanner/Toasts sur compact (toujours strictement au-dessus de HotbarFilterBar)
	local function getCompactMaxBottom(guiH: number, nextWaveBottom: number, defaultFloor: number): number
		local baseMax = if guiH > 0 then math.max(defaultFloor, guiH - 114) else 166
		local filterBar = ScreenGui:FindFirstChild("HotbarFilterBar")
		if filterBar and filterBar:IsA("GuiObject") and filterBar.Visible == true then
			if filterBar.AbsolutePosition.Y > 0 then
				local relTop = filterBar.AbsolutePosition.Y - ScreenGui.AbsolutePosition.Y
				baseMax = math.min(baseMax, relTop - 2)
			else
				local fScaleInst = filterBar:FindFirstChild("ResponsiveScale")
				local fScale = if fScaleInst and fScaleInst:IsA("UIScale") then fScaleInst.Scale else 0.68
				local posOffset = filterBar.Position.Y.Offset
				local barH = math.max(20, filterBar.Size.Y.Offset)
				if guiH > 0 and posOffset < 0 then
					local computedTop = guiH + posOffset - math.ceil(barH * fScale)
					baseMax = math.min(baseMax, computedTop - 2)
				end
				local fallbackCap = if guiH > 0 and guiH <= 300
					then 144
					else math.max(120, (if guiH > 0 then guiH else 360) - 138)
				baseMax = math.min(baseMax, fallbackCap)
			end
		end
		if nextWaveBottom > 0 then
			local nextWaveCap = if guiH > 0 and guiH <= 300
				then 144
				else math.max(144, (if guiH > 0 then guiH else 360) - 138)
			baseMax = math.min(baseMax, nextWaveCap)
		end
		return baseMax
	end

	local function getActiveToastsSorted(): { GuiObject }
		local list: { GuiObject } = {}
		for _, child in ipairs(ToastContainer:GetChildren()) do
			if child:IsA("GuiObject") then
				table.insert(list, child)
			end
		end
		table.sort(list, function(a, b)
			return a.LayoutOrder < b.LayoutOrder
		end)
		return list
	end

	local function applyToastConstraints(toast: GuiObject, isCompact: boolean, isMidLeftCorridor: boolean)
		local sizeConstraint = toast:FindFirstChild("ToastSizeConstraint")
		if not sizeConstraint then
			local c = Instance.new("UISizeConstraint")
			c.Name = "ToastSizeConstraint"
			c.Parent = toast
			sizeConstraint = c
		end
		if sizeConstraint and sizeConstraint:IsA("UISizeConstraint") then
			if isMidLeftCorridor then
				-- Couloir libre gauche-centre (`X ∈ [116, 240]`, largeur max 122 px) sans toucher `WavePreviewCard`
				sizeConstraint.MaxSize = Vector2.new(122, 42)
				toast.AutomaticSize = Enum.AutomaticSize.None
				toast.Size = UDim2.fromOffset(122, 42)
			else
				sizeConstraint.MaxSize = if isCompact then Vector2.new(260, 40) else Vector2.new(460, 56)
				toast.AutomaticSize = Enum.AutomaticSize.X
				toast.Size = UDim2.fromOffset(if isCompact then 220 else 460, if isCompact then 34 else 38)
			end
		end

		local lbl = toast:FindFirstChildOfClass("TextLabel")
		if lbl then
			local lblConstraint = lbl:FindFirstChild("LabelSizeConstraint")
			if not lblConstraint then
				local lc = Instance.new("UISizeConstraint")
				lc.Name = "LabelSizeConstraint"
				lc.Parent = lbl
				lblConstraint = lc
			end
			local textSizeConstraint = lbl:FindFirstChild("MidLeftTextConstraint")
			if isMidLeftCorridor then
				if lblConstraint and lblConstraint:IsA("UISizeConstraint") then
					lblConstraint.MaxSize = Vector2.new(106, 34)
				end
				lbl.AutomaticSize = Enum.AutomaticSize.None
				lbl.Size = UDim2.fromScale(1, 1)
				lbl.TextWrapped = true
				lbl.TextScaled = true
				lbl.TextTruncate = Enum.TextTruncate.None
				if not textSizeConstraint then
					local tc = Instance.new("UITextSizeConstraint")
					tc.Name = "MidLeftTextConstraint"
					tc.MinTextSize = 8
					tc.MaxTextSize = 11
					tc.Parent = lbl
				end
			else
				if lblConstraint and lblConstraint:IsA("UISizeConstraint") then
					lblConstraint.MaxSize = if isCompact then Vector2.new(236, 36) else Vector2.new(428, 48)
				end
				lbl.AutomaticSize = Enum.AutomaticSize.X
				lbl.Size = UDim2.fromScale(0, 1)
				lbl.TextWrapped = false
				lbl.TextScaled = false
				lbl.TextSize = if isCompact then 14 else 15
				lbl.TextTruncate = Enum.TextTruncate.AtEnd
				if textSizeConstraint then
					textSizeConstraint:Destroy()
				end
			end
		end
	end

	-- Déclaration anticipée pour permettre le repli bannière -> toast sans récursion
	local showToast: (message: string, accentColor: Color3?, duration: number?) -> ()

	local function layoutBannersAndToasts(): number
		local _, vpY, guiH, baseScale = getViewportResponsiveInfo()
		local isCompact = vpY < 450 or guiH <= 320
		local compassBottom, bossBottom, tutBottom, nextWaveBottom, obstacleBottom = getTopObstacleInfo()
		local bannerTargetTop = if isCompact then math.max(70, obstacleBottom + 3) else math.max(96, obstacleBottom + 6)
		local waveBottom = 0
		local isWaveBannerVisible = activeBanner ~= nil and activeBanner.Parent ~= nil

		if isWaveBannerVisible and activeBanner then
			local effectiveScale = baseScale
			if isCompact then
				local maxBannerBottom = getCompactMaxBottom(guiH, nextWaveBottom, 120)
				local availH = maxBannerBottom - bannerTargetTop
				if availH < 26 then
					-- Espace insuffisant (ex. NextWaveButton actif) : convertit proprement en toast compact sans boucle
					local fallbackTitle = activeBannerTitle
					local fallbackSub = activeBannerSub
					local fallbackCol = activeBannerColor
					activeBannerToken += 1
					activeBanner:Destroy()
					activeBanner = nil
					activeBannerScale = nil
					activeBannerRawHeight = 0
					ScreenGui:SetAttribute("WaveBannerBottomY", 0)
					if not isConvertingBannerToToast and fallbackTitle ~= "" then
						isConvertingBannerToToast = true
						local compactMsg = if fallbackSub and fallbackSub ~= ""
							then string.format("%s • %s", fallbackTitle, fallbackSub)
							else fallbackTitle
						showToast(compactMsg, fallbackCol, 2.8)
						isConvertingBannerToToast = false
						return bannerTargetTop
					end
					isWaveBannerVisible = false
				else
					effectiveScale =
						math.clamp(math.min(baseScale, availH / math.max(1, activeBannerRawHeight)), 0.36, baseScale)
				end
			end
			if isWaveBannerVisible and activeBanner then
				if activeBannerScale then
					activeBannerScale.Scale = effectiveScale
				end
				local scaledH = math.round(activeBannerRawHeight * effectiveScale)
				waveBottom = bannerTargetTop + scaledH
				activeBanner.Position = UDim2.new(0.5, 0, 0, bannerTargetTop)
				ScreenGui:SetAttribute("WaveBannerBottomY", waveBottom)
			end
		else
			ScreenGui:SetAttribute("WaveBannerBottomY", 0)
		end

		local bossBar = ScreenGui:FindFirstChild("BossBarFrame")
		local isBossVisible = bossBar ~= nil and bossBar:IsA("GuiObject") and bossBar.Visible == true
		local tutBanner = ScreenGui:FindFirstChild("TutorialBanner")
		local isTutVisible = tutBanner ~= nil and tutBanner:IsA("GuiObject") and tutBanner.Visible == true
		local wavePreviewCard = ScreenGui:FindFirstChild("WavePreviewCard")
		local isWavePreviewVisible = wavePreviewCard ~= nil
			and wavePreviewCard:IsA("GuiObject")
			and wavePreviewCard.Visible == true

		local hasTopObstacle = isBossVisible or isTutVisible or isWaveBannerVisible or (nextWaveBottom > 0)
		local activeToasts = getActiveToastsSorted()
		local maxToasts = if isCompact then (if hasTopObstacle then 1 else 2) else 4
		while #activeToasts > maxToasts do
			local oldest = table.remove(activeToasts, 1)
			if oldest and oldest.Parent then
				oldest:Destroy()
			end
		end

		ToastLayout.Padding = UDim.new(0, if isCompact then 4 else 6)

		if isCompact then
			local toastTop = math.max(70, compassBottom, bossBottom, tutBottom, waveBottom, nextWaveBottom) + 3
			local maxToastBottom = getCompactMaxBottom(guiH, nextWaveBottom, 116)
			local fitsCenter = (toastTop + 26) <= maxToastBottom
			local rightStack = ScreenGui:FindFirstChild("RightHudStack")
			local rightStackBottom = 94
			if rightStack and rightStack:IsA("GuiObject") and rightStack.Visible and rightStack.AbsoluteSize.Y > 0 then
				rightStackBottom = math.max(rightStackBottom, rightStack.Position.Y.Offset + rightStack.AbsoluteSize.Y)
			else
				local juiceBtn = ScreenGui:FindFirstChild("JuiceBoostBtn", true)
				local weatherCont = ScreenGui:FindFirstChild("WeatherHudContainer", true)
				if
					weatherCont
					and weatherCont:IsA("GuiObject")
					and weatherCont.Visible
					and weatherCont.Parent == ScreenGui
					and weatherCont.AnchorPoint.X >= 0.9
				then
					rightStackBottom =
						math.max(rightStackBottom, weatherCont.Position.Y.Offset + weatherCont.Size.Y.Offset)
				end
				if
					juiceBtn
					and juiceBtn:IsA("GuiObject")
					and juiceBtn.Visible
					and juiceBtn.Parent == ScreenGui
					and juiceBtn.AnchorPoint.X >= 0.9
				then
					rightStackBottom = math.max(rightStackBottom, juiceBtn.Position.Y.Offset + juiceBtn.Size.Y.Offset)
				end
			end
			local rightCandidateY = math.max(152, rightStackBottom + 6)
			local canFitRightClear = (nextWaveBottom <= 0) and ((rightCandidateY + 24) <= maxToastBottom)
			local useMidLeftCorridor = not fitsCenter
				and ((nextWaveBottom > 0) or isWavePreviewVisible or not canFitRightClear)

			for _, toast in ipairs(activeToasts) do
				applyToastConstraints(toast, true, useMidLeftCorridor)
			end

			if fitsCenter then
				-- Place toujours les toasts sous les bannières / objectifs actifs, jamais par-dessus
				ToastScale.Scale = baseScale
				ToastLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
				ToastContainer.AnchorPoint = Vector2.new(0.5, 0)
				ToastContainer.Size = UDim2.fromOffset(270, 90)
				ToastContainer.Position = UDim2.new(0.5, 0, 0, toastTop)
			elseif useMidLeftCorridor then
				-- Couloir libre gauche-centre (`X ∈ [114, 236]`, max 122 px) sans toucher `LeftActionColumn` ni `JuiceBoostBtn`/`NextWaveButton`
				ToastScale.Scale = 1
				ToastLayout.HorizontalAlignment = Enum.HorizontalAlignment.Left
				ToastContainer.AnchorPoint = Vector2.new(0, 0)
				ToastContainer.Size = UDim2.fromOffset(122, 72)
				ToastContainer.Position = UDim2.fromOffset(114, 72)
			else
				-- En combat avec espace bas suffisant : repli propre à droite strictement sous Météo + JuiceBoostBtn
				ToastScale.Scale = 0.62
				ToastLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
				ToastContainer.AnchorPoint = Vector2.new(1, 0)
				ToastContainer.Size = UDim2.fromOffset(270, 90)
				ToastContainer.Position = UDim2.new(1, -10, 0, rightCandidateY)
			end
		else
			for _, toast in ipairs(activeToasts) do
				applyToastConstraints(toast, false, false)
			end
			ToastScale.Scale = baseScale
			ToastLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
			ToastContainer.AnchorPoint = Vector2.new(0.5, 0)
			ToastContainer.Size = UDim2.fromOffset(520, 200)
			local toastTop = math.max(134, obstacleBottom + 6, if waveBottom > 0 then waveBottom + 6 else 0)
			ToastContainer.Position = UDim2.new(0.5, 0, 0, toastTop)
		end

		return bannerTargetTop
	end

	layoutBannersAndToasts()
	controllerTrove:Connect(ScreenGui:GetPropertyChangedSignal("AbsoluteSize"), function()
		layoutBannersAndToasts()
	end)
	controllerTrove:Connect(ScreenGui:GetAttributeChangedSignal("MiniCompassBottomY"), function()
		layoutBannersAndToasts()
	end)
	controllerTrove:Connect(ScreenGui:GetAttributeChangedSignal("BossBarBottomY"), function()
		layoutBannersAndToasts()
	end)
	controllerTrove:Connect(ScreenGui:GetAttributeChangedSignal("TutorialBannerBottomY"), function()
		layoutBannersAndToasts()
	end)
	controllerTrove:Connect(ScreenGui:GetAttributeChangedSignal("NextWaveButtonBottomY"), function()
		layoutBannersAndToasts()
	end)
	-- Surveille la visibilité/position de WavePreviewCard / BossBarFrame / TutorialBanner / HotbarFilterBar pour éviter toute collision
	local watchedBannerObstacles: { [Instance]: boolean } = {}
	local function watchBannerObstacle(inst: Instance)
		if watchedBannerObstacles[inst] then
			return
		end
		if
			(
				inst.Name == "WavePreviewCard"
				or inst.Name == "BossBarFrame"
				or inst.Name == "TutorialBanner"
				or inst.Name == "HotbarFilterBar"
			) and inst:IsA("GuiObject")
		then
			watchedBannerObstacles[inst] = true
			controllerTrove:Connect(inst:GetPropertyChangedSignal("Visible"), function()
				layoutBannersAndToasts()
			end)
			if inst.Name == "HotbarFilterBar" then
				controllerTrove:Connect(inst:GetPropertyChangedSignal("Position"), function()
					layoutBannersAndToasts()
				end)
				controllerTrove:Connect(inst:GetPropertyChangedSignal("AbsolutePosition"), function()
					layoutBannersAndToasts()
				end)
			end
		end
	end
	for _, existingChild in ipairs(ScreenGui:GetChildren()) do
		watchBannerObstacle(existingChild)
	end
	controllerTrove:Connect(ScreenGui.ChildAdded, watchBannerObstacle)
	controllerTrove:Add(function()
		table.clear(watchedBannerObstacles)
	end)
	local camViewportConn: RBXScriptConnection? = nil
	local function hookCameraViewport()
		if camViewportConn then
			camViewportConn:Disconnect()
			camViewportConn = nil
		end
		local cam = Workspace.CurrentCamera
		if cam then
			camViewportConn = controllerTrove:Connect(cam:GetPropertyChangedSignal("ViewportSize"), function()
				layoutBannersAndToasts()
			end)
		end
	end
	hookCameraViewport()
	controllerTrove:Connect(Workspace:GetPropertyChangedSignal("CurrentCamera"), function()
		hookCameraViewport()
		layoutBannersAndToasts()
	end)

	local toastCounter = 0
	showToast = function(message: string, accentColor: Color3?, duration: number?)
		local _, vpY, guiH, _ = getViewportResponsiveInfo()
		local isCompact = vpY < 450 or guiH <= 320
		local _, _, _, nextWaveBottom, _ = getTopObstacleInfo()
		local isWaveVisible = activeBanner ~= nil and activeBanner.Parent ~= nil
		local bossBar = ScreenGui:FindFirstChild("BossBarFrame")
		local isBossVisible = bossBar ~= nil and bossBar:IsA("GuiObject") and bossBar.Visible == true
		local tutBanner = ScreenGui:FindFirstChild("TutorialBanner")
		local isTutVisible = tutBanner ~= nil and tutBanner:IsA("GuiObject") and tutBanner.Visible == true
		local hasTopObstacle = isBossVisible or isTutVisible or isWaveVisible or (nextWaveBottom > 0)
		local maxToasts = if isCompact then (if hasTopObstacle then 1 else 2) else 4

		-- Plafonne à 1 toast compact (si Boss/Tuto/WaveBanner/NextWave actif) ou 2 sous vpY < 450
		local activeToasts = getActiveToastsSorted()
		while #activeToasts >= maxToasts do
			local oldest = table.remove(activeToasts, 1)
			if oldest and oldest.Parent then
				oldest:Destroy()
			end
		end

		toastCounter += 1
		local toast = Instance.new("Frame")
		toast.Name = "Toast_" .. tostring(toastCounter)
		toast.LayoutOrder = toastCounter
		toast.Size = UDim2.fromOffset(if isCompact then 220 else 460, if isCompact then 34 else 38)
		toast.AutomaticSize = Enum.AutomaticSize.X
		toast.ClipsDescendants = true
		toast.BackgroundColor3 = COLORS.PanelBg
		toast.BackgroundTransparency = 0.12
		toast.ZIndex = 31
		toast.Parent = ToastContainer
		UIHelpers.addCorner(toast, 10)
		local stroke = UIHelpers.addStroke(toast, accentColor or COLORS.AccentGold, 1.5)
		UIHelpers.addPadding(
			toast,
			if isCompact then 4 else 6,
			if isCompact then 8 else 16,
			if isCompact then 4 else 6,
			if isCompact then 8 else 16
		)

		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.AutomaticSize = Enum.AutomaticSize.X
		label.Size = UDim2.fromScale(0, 1)
		label.Font = Enum.Font.GothamBold
		label.TextSize = if isCompact then 14 else 15
		label.TextTruncate = Enum.TextTruncate.AtEnd
		label.TextColor3 = COLORS.TextPrimary
		label.Text = message
		label.ZIndex = 32
		label.Parent = toast

		layoutBannersAndToasts()

		local reducedToast = PetSimMenuTheme
			and type(PetSimMenuTheme.IsReducedMotion) == "function"
			and PetSimMenuTheme.IsReducedMotion()
		if not reducedToast then
			local toastScale = Instance.new("UIScale")
			toastScale.Name = "ToastAnimScale"
			toastScale.Scale = 0.94
			toastScale.Parent = toast
			toast.BackgroundTransparency = 1
			label.TextTransparency = 1
			stroke.Transparency = 1
			local enterInfo = TweenInfo.new(0.20, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
			if PetSimMenuTheme and type(PetSimMenuTheme.SpringTarget) == "function" then
				PetSimMenuTheme.SpringTarget(toastScale, 0.78, 6.5, { Scale = 1 })
			else
				TweenService:Create(toastScale, enterInfo, { Scale = 1 }):Play()
			end
			TweenService:Create(toast, enterInfo, { BackgroundTransparency = 0.12 }):Play()
			TweenService:Create(label, enterInfo, { TextTransparency = 0 }):Play()
			TweenService:Create(stroke, enterInfo, { Transparency = 0 }):Play()
		end

		task.delay(duration or 2.8, function()
			if not toast.Parent then
				return
			end
			if reducedToast then
				toast:Destroy()
				layoutBannersAndToasts()
				return
			end
			local exitInfo = TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
			local fade = TweenService:Create(toast, exitInfo, { BackgroundTransparency = 1 })
			local textFade = TweenService:Create(label, exitInfo, { TextTransparency = 1 })
			TweenService:Create(stroke, exitInfo, { Transparency = 1 }):Play()
			fade:Play()
			textFade:Play()
			fade.Completed:Connect(function()
				toast:Destroy()
				layoutBannersAndToasts()
			end)
		end)
	end

	local function showBanner(titleText: string, subText: string?, accentColor: Color3?)
		-- Remplace proprement toute bannière précédente pour éviter deux bannières superposées
		for _, prev in ipairs(BannerFrame:GetChildren()) do
			if prev:IsA("GuiObject") then
				prev:Destroy()
			end
		end

		local _, vpY, guiH, _ = getViewportResponsiveInfo()
		local isCompact = vpY < 450 or guiH <= 320
		local _, _, _, nextWaveBottom, obstacleBottom = getTopObstacleInfo()
		local previewTargetTop = if isCompact
			then math.max(70, obstacleBottom + 3)
			else math.max(96, obstacleBottom + 6)
		if isCompact then
			local maxBannerBottom = getCompactMaxBottom(guiH, nextWaveBottom, 120)
			local availH = maxBannerBottom - previewTargetTop
			if availH < 26 then
				-- Espace saturé sur 800×360 (ex. NextWaveButton actif en fin de vague) : repli direct en toast sans boucle
				activeBannerToken += 1
				activeBanner = nil
				activeBannerScale = nil
				activeBannerRawHeight = 0
				activeBannerTitle = ""
				activeBannerSub = nil
				activeBannerColor = nil
				ScreenGui:SetAttribute("WaveBannerBottomY", 0)
				local compactMsg = if subText and subText ~= ""
					then string.format("%s • %s", titleText, subText)
					else titleText
				showToast(compactMsg, accentColor, 2.8)
				return
			end
		end

		activeBannerToken += 1
		local myToken = activeBannerToken
		local rawHeight = if subText and subText ~= "" then 74 else 52
		activeBannerTitle = titleText
		activeBannerSub = subText
		activeBannerColor = accentColor

		local banner = Instance.new("Frame")
		banner.Name = "WaveBanner"
		banner.AnchorPoint = Vector2.new(0.5, 0)
		banner.Position = UDim2.new(0.5, 0, 0, 96)
		banner.Size = UDim2.fromOffset(480, rawHeight)
		banner.BackgroundColor3 = COLORS.PanelBg
		banner.BackgroundTransparency = 0.08
		banner.ZIndex = 35
		banner.Parent = BannerFrame
		UIHelpers.addCorner(banner, 14)
		local bannerStroke = UIHelpers.addStroke(banner, accentColor or COLORS.AccentBlue, 2)
		UIHelpers.addPadding(banner, 8, 18, 8, 18)

		local bannerScale = Instance.new("UIScale")
		bannerScale.Name = "ResponsiveScale"
		bannerScale.Scale = 1
		bannerScale.Parent = banner

		local bannerAnimScale = Instance.new("UIScale")
		bannerAnimScale.Name = "BannerAnimScale"
		bannerAnimScale.Scale = 1
		bannerAnimScale.Parent = banner

		local title = Instance.new("TextLabel")
		title.BackgroundTransparency = 1
		title.Size = UDim2.new(1, 0, 0, 30)
		title.Font = Enum.Font.GothamBlack
		title.TextSize = 21
		title.TextColor3 = accentColor or COLORS.TextPrimary
		title.Text = titleText
		title.ZIndex = 36
		title.Parent = banner

		local subLabel: TextLabel? = nil
		if subText and subText ~= "" then
			local sub = Instance.new("TextLabel")
			sub.BackgroundTransparency = 1
			sub.Position = UDim2.fromOffset(0, 32)
			sub.Size = UDim2.new(1, 0, 0, 24)
			sub.Font = Enum.Font.GothamMedium
			sub.TextSize = 14
			sub.TextColor3 = COLORS.TextMuted
			sub.Text = subText
			sub.ZIndex = 36
			sub.Parent = banner
			subLabel = sub
		end

		activeBanner = banner
		activeBannerScale = bannerScale
		activeBannerRawHeight = rawHeight
		local targetTopY = layoutBannersAndToasts()

		local reducedBanner = PetSimMenuTheme
			and type(PetSimMenuTheme.IsReducedMotion) == "function"
			and PetSimMenuTheme.IsReducedMotion()
		if reducedBanner then
			banner.Position = UDim2.new(0.5, 0, 0, targetTopY)
			bannerAnimScale.Scale = 1
		else
			-- Entrée bannière : slide Quart Out 0.24s + ressort spr 0.94 -> 1.0 (sortie courte 0.18s conservée)
			banner.Position = UDim2.new(0.5, 0, 0, math.max(48, targetTopY - 12))
			TweenService:Create(banner, TweenInfo.new(0.24, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
				Position = UDim2.new(0.5, 0, 0, targetTopY),
			}):Play()
			if PetSimMenuTheme and type(PetSimMenuTheme.SpringTarget) == "function" then
				bannerAnimScale.Scale = 0.94
				PetSimMenuTheme.SpringTarget(bannerAnimScale, 0.78, 6.5, { Scale = 1 })
			end
		end

		task.delay(3.0, function()
			if not banner.Parent then
				return
			end
			if reducedBanner then
				banner:Destroy()
				if activeBannerToken == myToken then
					activeBanner = nil
					activeBannerScale = nil
					activeBannerRawHeight = 0
					activeBannerTitle = ""
					activeBannerSub = nil
					activeBannerColor = nil
					ScreenGui:SetAttribute("WaveBannerBottomY", 0)
					layoutBannersAndToasts()
				end
				return
			end
			local exitInfo = TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
			local tw = TweenService:Create(banner, exitInfo, { BackgroundTransparency = 1 })
			TweenService:Create(title, exitInfo, { TextTransparency = 1 }):Play()
			TweenService:Create(bannerStroke, exitInfo, { Transparency = 1 }):Play()
			if subLabel then
				TweenService:Create(subLabel, exitInfo, { TextTransparency = 1 }):Play()
			end
			tw:Play()
			tw.Completed:Connect(function()
				if banner.Parent then
					banner:Destroy()
				end
				if activeBannerToken == myToken then
					activeBanner = nil
					activeBannerScale = nil
					activeBannerRawHeight = 0
					activeBannerTitle = ""
					activeBannerSub = nil
					activeBannerColor = nil
					layoutBannersAndToasts()
				end
			end)
		end)
	end

	local function getWorldPosition(data: { [string]: any }): Vector3?
		local pos = data.position or data.pos or data.worldPosition
		if typeof(pos) == "Vector3" then
			return pos
		elseif typeof(pos) == "CFrame" then
			return pos.Position
		end
		local char = LocalPlayer.Character
		if char then
			return char:GetPivot().Position
		end
		return nil
	end

	local function isWithinWorldFXDistance(worldPos: Vector3): boolean
		local char = LocalPlayer.Character
		local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
		if hrp and hrp:IsA("BasePart") then
			return (worldPos - hrp.Position).Magnitude <= MAX_WORLD_FX_DISTANCE
		end
		local cam = Workspace.CurrentCamera
		if cam then
			return (worldPos - cam.CFrame.Position).Magnitude <= MAX_WORLD_FX_DISTANCE
		end
		return true
	end

	-- Pool pré-alloué de billboards flottants (max 28 en Élevé, 14 en Léger) pour 0 Instance.new/Destroy par coup
	type BillboardSlot = {
		anchor: Part,
		bb: BillboardGui,
		label: TextLabel,
		popScale: UIScale,
		inUse: boolean,
		token: number,
		moveTween: Tween?,
		popIn: Tween?,
		popSettle: Tween?,
		fadeTween: Tween?,
	}

	local MAX_BILLBOARD_POOL_CAPACITY = 28
	local allBillboardSlots: { BillboardSlot } = {}
	local freeBillboardSlots: { BillboardSlot } = {}
	local activeBillboardSlots: { BillboardSlot } = {}
	local isDestroyed = false

	local function createBillboardSlot(): BillboardSlot
		local anchor = Instance.new("Part")
		anchor.Name = "VFXBillboardAnchor"
		anchor.Anchored = true
		anchor.CanCollide = false
		anchor.CanQuery = false
		anchor.CanTouch = false
		anchor.CastShadow = false
		anchor.Transparency = 1
		anchor.Size = Vector3.new(0.2, 0.2, 0.2)

		local bb = Instance.new("BillboardGui")
		bb.AlwaysOnTop = true
		bb.MaxDistance = VFXConfig.CULL_DISTANCE_STUDS
		bb.Size = UDim2.fromOffset(220, 60)
		bb.StudsOffset = Vector3.new(0, 1.5, 0)
		bb.Enabled = false
		bb.Parent = anchor

		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.AnchorPoint = Vector2.new(0.5, 0.5)
		label.Position = UDim2.fromScale(0.5, 0.5)
		label.Size = UDim2.fromScale(1, 1)
		label.Font = Enum.Font.GothamBlack
		label.TextSize = 18
		label.TextColor3 = Color3.new(1, 1, 1)
		label.TextStrokeColor3 = Color3.new(0, 0, 0)
		label.TextStrokeTransparency = 0.16
		label.Text = ""
		label.Parent = bb

		local popScale = Instance.new("UIScale")
		popScale.Name = "PopScale"
		popScale.Scale = 1
		popScale.Parent = label

		local slot: BillboardSlot = {
			anchor = anchor,
			bb = bb,
			label = label,
			popScale = popScale,
			inUse = false,
			token = 0,
			moveTween = nil,
			popIn = nil,
			popSettle = nil,
			fadeTween = nil,
		}
		table.insert(allBillboardSlots, slot)
		return slot
	end

	for _ = 1, MAX_BILLBOARD_POOL_CAPACITY do
		table.insert(freeBillboardSlots, createBillboardSlot())
	end

	local function cancelSlotTweens(slot: BillboardSlot)
		if slot.moveTween then
			slot.moveTween:Cancel()
			slot.moveTween = nil
		end
		if slot.popIn then
			slot.popIn:Cancel()
			slot.popIn = nil
		end
		if slot.popSettle then
			slot.popSettle:Cancel()
			slot.popSettle = nil
		end
		if slot.fadeTween then
			slot.fadeTween:Cancel()
			slot.fadeTween = nil
		end
	end

	local function releaseBillboardSlot(slot: BillboardSlot)
		slot.token += 1
		cancelSlotTweens(slot)
		slot.inUse = false
		local idx = table.find(activeBillboardSlots, slot)
		if idx then
			table.remove(activeBillboardSlots, idx)
		end
		slot.label.TextTransparency = 0
		slot.label.TextStrokeTransparency = 0.16
		slot.popScale.Scale = 1
		slot.bb.Enabled = false
		slot.anchor.Parent = nil
		if not isDestroyed and not table.find(freeBillboardSlots, slot) then
			table.insert(freeBillboardSlots, slot)
		end
	end

	local function acquireBillboardSlot(maxPool: number): BillboardSlot?
		if isDestroyed then
			return nil
		end
		while #activeBillboardSlots >= maxPool do
			local oldest = table.remove(activeBillboardSlots, 1)
			if oldest then
				releaseBillboardSlot(oldest)
			else
				break
			end
		end
		local slot = table.remove(freeBillboardSlots)
		if not slot then
			if #allBillboardSlots < MAX_BILLBOARD_POOL_CAPACITY then
				slot = createBillboardSlot()
			else
				local oldest = table.remove(activeBillboardSlots, 1)
				if oldest then
					releaseBillboardSlot(oldest)
					slot = table.remove(freeBillboardSlots)
				end
			end
		end
		return slot
	end

	controllerTrove:Add(function()
		isDestroyed = true
		for _, slot in ipairs(allBillboardSlots) do
			slot.token += 1
			cancelSlotTweens(slot)
			slot.inUse = false
			if slot.anchor then
				slot.anchor:Destroy()
			end
		end
		table.clear(allBillboardSlots)
		table.clear(freeBillboardSlots)
		table.clear(activeBillboardSlots)
	end)

	-- Réutilise un billboard flottant issu du pool avec pop UIScale dynamique piloté par JuiceConfig
	local function createPopBillboard(
		worldPos: Vector3,
		text: string,
		textColor: Color3,
		textSize: number,
		riseHeight: number,
		duration: number,
		bounce: boolean,
		bounceMult: number,
		maxPool: number,
		bbWidth: number?,
		bbHeight: number?
	)
		local slot = acquireBillboardSlot(maxPool)
		if not slot then
			return
		end

		slot.token += 1
		local myToken = slot.token
		slot.inUse = true

		local anchor = slot.anchor
		local bb = slot.bb
		local label = slot.label
		local popScale = slot.popScale

		anchor.Position = worldPos
		bb.Size = UDim2.fromOffset(bbWidth or 220, bbHeight or 60)
		bb.Enabled = true
		label.TextSize = textSize
		label.TextColor3 = textColor
		label.Text = text
		label.TextTransparency = 0
		label.TextStrokeTransparency = 0.16
		popScale.Scale = 1
		anchor.Parent = Workspace
		table.insert(activeBillboardSlots, slot)

		if bounce then
			local startScale = math.clamp(0.55 - 0.10 * bounceMult, 0.35, 0.65)
			local peakScale = math.clamp(1 + 0.25 * bounceMult, 1.08, 1.55)
			popScale.Scale = startScale
			local popIn = TweenService:Create(
				popScale,
				TweenInfo.new(0.11, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
				{ Scale = peakScale }
			)
			slot.popIn = popIn
			popIn:Play()
			popIn.Completed:Connect(function()
				if slot.token == myToken and slot.inUse and popScale.Parent then
					local popSettle = TweenService:Create(
						popScale,
						TweenInfo.new(0.13, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
						{ Scale = 1 }
					)
					slot.popSettle = popSettle
					popSettle:Play()
				end
			end)
		end

		local moveTween =
			TweenService:Create(anchor, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Position = worldPos + Vector3.new(0, riseHeight, 0),
			})
		slot.moveTween = moveTween
		moveTween:Play()

		task.delay(duration * 0.55, function()
			if slot.token == myToken and slot.inUse and label.Parent then
				local fadeTween = TweenService:Create(label, TweenInfo.new(duration * 0.45), {
					TextTransparency = 1,
					TextStrokeTransparency = 1,
				})
				slot.fadeTween = fadeTween
				fadeTween:Play()
			end
		end)

		moveTween.Completed:Connect(function()
			if slot.token == myToken and slot.inUse then
				releaseBillboardSlot(slot)
			end
		end)
	end

	local function spawnFloatingBillboard(
		worldPos: Vector3,
		text: string,
		textColor: Color3,
		textSize: number,
		riseHeight: number,
		duration: number,
		bounce: boolean
	)
		if not isWithinWorldFXDistance(worldPos) then
			return
		end
		local profile = getEffectiveJuiceProfile()
		local bounceMult = tonumber(profile.rewardPopBounceMult) or 1.0
		local maxPool = tonumber(profile.maxFloatingBillboards) or 28
		createPopBillboard(
			worldPos,
			text,
			textColor,
			textSize,
			riseHeight,
			duration,
			bounce,
			bounceMult,
			maxPool,
			230,
			64
		)
	end

	-- Affiche un chiffre de dégâts pop 2D borné par le pool (0 en Version A, actif en B / L5)
	local function spawnDamageNumber(worldPos: Vector3, amount: number, kind: string, element: string?)
		if typeof(worldPos) ~= "Vector3" then
			return
		end
		if not isWithinWorldFXDistance(worldPos) then
			return
		end
		local profile = getEffectiveJuiceProfile()
		local dmgScale = tonumber(profile.damagePopScale) or 0
		if dmgScale <= 0 then
			return
		end

		local rounded = math.max(1, math.round(tonumber(amount) or 0))
		local maxPool = tonumber(profile.maxFloatingBillboards) or 28
		local k = tostring(kind or "H")

		-- En forte charge mobile (pool plein), on abandonne proprement les petits tirs normaux pour garder les Crits/Boss lisibles
		if k == "H" and #activeBillboardSlots >= maxPool then
			return
		end

		local textColor = Color3.fromRGB(255, 255, 255)
		local baseSize = 18
		local textStr = tostring(rounded)
		local rise = 1.85
		local dur = 0.65

		if k == "Crit" then
			textColor = if element == "Brainrot" then Color3.fromRGB(255, 95, 235) else Color3.fromRGB(255, 216, 72)
			baseSize = 23
			textStr = string.format("💥 %d!", rounded)
			rise = 2.35
			dur = 0.82
		elseif k == "X" then
			textColor = Color3.fromRGB(255, 165, 55)
			baseSize = 25
			textStr = string.format("💥 %d", rounded)
			rise = 2.55
			dur = 0.88
		elseif k == "S" then
			textColor = Color3.fromRGB(95, 225, 255)
			baseSize = 18
			textStr = string.format("🛡️ %d", rounded)
			rise = 1.95
			dur = 0.72
		end

		local jitterPos = worldPos + Vector3.new((math.random() - 0.5) * 0.9, 1.4, (math.random() - 0.5) * 0.9)
		local finalTextSize = math.clamp(math.round(baseSize * dmgScale), 14, 38)
		createPopBillboard(jitterPos, textStr, textColor, finalTextSize, rise, dur, true, dmgScale, maxPool, 200, 56)
	end

	local function spawnBurstRing(
		worldPos: Vector3,
		color: Color3,
		startSize: number,
		endSize: number,
		duration: number
	)
		-- Délègue les effets 3D monde à `VFXManager` dès qu'il est câblé
		if vfxManager and vfxManager.PlayWorldEvent then
			vfxManager.PlayWorldEvent("BurstRing", {
				position = worldPos,
				color = color,
				startSize = startSize,
				endSize = endSize,
				duration = duration,
			})
			return
		end
		if not isWithinWorldFXDistance(worldPos) then
			return
		end
		local part = Instance.new("Part")
		part.Name = "VFXBurst"
		part.Shape = Enum.PartType.Ball
		part.Material = Enum.Material.Neon
		part.Color = color
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.Transparency = 0.25
		part.Size = Vector3.new(startSize, startSize, startSize)
		part.Position = worldPos
		part.Parent = Workspace

		local tw = TweenService:Create(part, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = Vector3.new(endSize, endSize, endSize),
			Transparency = 1,
		})
		tw:Play()
		tw.Completed:Connect(function()
			part:Destroy()
		end)
	end

	local function handleVisualFX(arg1: any, arg2: any)
		local fxType: string
		local data: { [string]: any }
		if typeof(arg1) == "string" then
			fxType = arg1
			data = if typeof(arg2) == "table" then arg2 else { value = arg2 }
		elseif typeof(arg1) == "table" then
			fxType = tostring(arg1.type or arg1.fxType or arg1.kind or "")
			data = arg1
		else
			return
		end

		local currentState = ctx.GetState()
		local pos = getWorldPosition(data)

		if fxType == "CashPop" then
			AudioManager.PlayWorldEvent("CashPop", data)
			if pos then
				if vfxManager and vfxManager.PlayWorldEvent then
					vfxManager.PlayWorldEvent("CashPop", data)
				end
				local amount = data.amount or data.value or 0
				spawnFloatingBillboard(
					pos + Vector3.new(0, 1.5, 0),
					string.format("+%s", UIHelpers.formatCash(tonumber(amount) or 0)),
					COLORS.AccentGold,
					22,
					3.2,
					1.1,
					true
				)
			end
		elseif fxType == "HitSpark" then
			if vfxManager and vfxManager.PlayWorldEvent then
				vfxManager.PlayWorldEvent("HitSpark", data)
			elseif pos then
				local sparkColor = if typeof(data.color) == "Color3" then data.color :: Color3 else COLORS.AccentGold
				spawnBurstRing(pos, sparkColor, 0.5, 2.6, 0.24)
			end
		elseif fxType == "PlantPlaced" then
			AudioManager.PlayWorldEvent(
				"PlantPlaced",
				if pos and typeof(data.position) ~= "Vector3" then { position = pos } else data
			)
			if vfxManager and vfxManager.PlayWorldEvent then
				vfxManager.PlayWorldEvent("PlantPlaced", data)
			elseif pos then
				spawnBurstRing(pos + Vector3.new(0, 0.4, 0), COLORS.AccentLime, 0.8, 3.4, 0.35)
			end
		elseif fxType == "PlantGrown" then
			if pos then
				AudioManager.PlayWorldEvent(
					"PlantGrown",
					if typeof(data.position) == "Vector3" then data else { position = pos }
				)
				if vfxManager and vfxManager.PlayWorldEvent then
					vfxManager.PlayWorldEvent("PlantGrown", data)
				else
					spawnBurstRing(pos + Vector3.new(0, 1, 0), COLORS.AccentGold, 0.7, 3.6, 0.45)
				end
				spawnFloatingBillboard(
					pos + Vector3.new(0, 2, 0),
					"✨ Prête !",
					COLORS.AccentLime,
					18,
					2.2,
					1.1,
					true
				)
			end
		elseif fxType == "PlantWatered" then
			if pos and isWithinWorldFXDistance(pos) then
				AudioManager.PlayWorldEvent(
					"PlantWatered",
					if typeof(data.position) == "Vector3" then data else { position = pos }
				)
				spawnFloatingBillboard(
					pos + Vector3.new(0, 2.4, 0),
					"💧 Arrosée (-35%)",
					COLORS.AccentBlue,
					18,
					2.4,
					1.15,
					true
				)
				if vfxManager and vfxManager.PlayWorldEvent then
					vfxManager.PlayWorldEvent("PlantWatered", data)
				else
					spawnBurstRing(pos + Vector3.new(0, 0.7, 0), COLORS.AccentBlue, 0.8, 4.2, 0.4)
					for idx = 1, 6 do
						local angle = (idx / 6) * math.pi * 2
						local drop = Instance.new("Part")
						drop.Name = "VFXWaterDrop"
						drop.Shape = Enum.PartType.Ball
						drop.Material = Enum.Material.Neon
						drop.Color = Color3.fromRGB(95, 215, 255)
						drop.Size = Vector3.new(0.32, 0.45, 0.32)
						drop.Anchored = true
						drop.CanCollide = false
						drop.CanQuery = false
						drop.CanTouch = false
						drop.Transparency = 0.15
						drop.Position = pos + Vector3.new(math.cos(angle) * 1.4, 3.4, math.sin(angle) * 1.4)
						drop.Parent = Workspace

						local dropTween = TweenService:Create(
							drop,
							TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
							{
								Position = pos + Vector3.new(math.cos(angle) * 1.8, 0.3, math.sin(angle) * 1.8),
								Transparency = 1,
							}
						)
						dropTween:Play()
						dropTween.Completed:Connect(function()
							drop:Destroy()
						end)
					end
				end
			end
		elseif fxType == "PlantFertilized" then
			if pos then
				AudioManager.PlayWorldEvent(
					"PlantFertilized",
					if typeof(data.position) == "Vector3" then data else { position = pos }
				)
				if vfxManager and vfxManager.PlayWorldEvent then
					vfxManager.PlayWorldEvent("PlantFertilized", data)
				else
					spawnBurstRing(pos + Vector3.new(0, 0.6, 0), COLORS.AccentGold, 0.9, 4.5, 0.45)
				end
				local charges = tonumber(data.charges) or 3
				spawnFloatingBillboard(
					pos + Vector3.new(0, 2.5, 0),
					string.format("✨ Fertilisée (x%d)", charges),
					COLORS.AccentGold,
					19,
					2.5,
					1.2,
					true
				)
			end
		elseif fxType == "PlantUpgraded" then
			if pos then
				AudioManager.PlayWorldEvent(
					"PlantUpgraded",
					if typeof(data.position) == "Vector3" then data else { position = pos }
				)
				local slotName = tostring(data.slot or "Gène")
				local newLevel = tonumber(data.newLevel) or 2
				if vfxManager and vfxManager.PlayWorldEvent then
					vfxManager.PlayWorldEvent("PlantUpgraded", data)
				else
					spawnBurstRing(pos + Vector3.new(0, 1.0, 0), COLORS.AccentPurple, 0.9, 4.6, 0.45)
				end
				spawnFloatingBillboard(
					pos + Vector3.new(0, 2.5, 0),
					string.format("⬆️ %s Nv.%d", slotName, newLevel),
					COLORS.AccentGold,
					20,
					2.8,
					1.2,
					true
				)
				showToast(
					string.format("⬆️ Amélioration locale : %s Nv.%d !", slotName, newLevel),
					COLORS.AccentPurple,
					1.8
				)
			end
		elseif fxType == "UprootPlant" then
			if pos then
				AudioManager.PlayWorldEvent(
					"UprootPlant",
					if typeof(data.position) == "Vector3" then data else { position = pos }
				)
				spawnBurstRing(pos + Vector3.new(0, 0.4, 0), COLORS.AccentOrange, 0.6, 2.8, 0.3)
			end
		elseif fxType == "GoldenHarvest" then
			AudioManager.PlayWorldEvent("GoldenHarvest", data)
			if pos then
				local amount = tonumber(data.amount) or 0
				local cashStr = UIHelpers.formatCash(amount)
				if vfxManager and vfxManager.PlayWorldEvent then
					vfxManager.PlayWorldEvent("GoldenHarvest", data)
				else
					spawnBurstRing(pos + Vector3.new(0, 1.0, 0), COLORS.AccentGold, 1.0, 5.4, 0.5)
				end
				spawnFloatingBillboard(
					pos + Vector3.new(0, 2.2, 0),
					string.format("🌟 DORÉE ! +%s", cashStr),
					COLORS.AccentGold,
					24,
					3.8,
					1.35,
					true
				)
				showToast(string.format("🌟 Récolte Dorée (x2) : +%s !", cashStr), COLORS.AccentGold, 2.5)
			end
		elseif fxType == "WaveStart" then
			AudioManager.PlayWorldEvent("WaveStart", data)
			local waveNum = data.wave or (if typeof(currentState) == "table" then currentState.wave else nil) or 1
			local mutText = if data.mutation and data.mutation ~= ""
				then ("⚡ Mutation : " .. tostring(data.mutation))
				else nil
			showBanner(string.format("🌊 Vague %s en approche !", tostring(waveNum)), mutText, COLORS.AccentBlue)
		elseif fxType == "WaveCleared" then
			AudioManager.PlayWorldEvent("WaveCleared", data)
			local waveNum = data.wave or (if typeof(currentState) == "table" then currentState.wave else nil) or 1
			local bonus = data.bonus or data.reward
			local sub = if bonus
				then string.format("Récompense : +%s", UIHelpers.formatCash(tonumber(bonus) or 0))
				else "Bien joué !"
			showBanner(string.format("🎉 Vague %s repoussée !", tostring(waveNum)), sub, COLORS.AccentGreen)
		elseif fxType == "HouseHit" then
			AudioManager.PlayWorldEvent("HouseHit", data)
			DamageFlash.BackgroundTransparency = 0.55
			TweenService:Create(DamageFlash, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				BackgroundTransparency = 1,
			}):Play()
			if ctx.HpBadge then
				local stroke = ctx.HpBadge:FindFirstChildOfClass("UIStroke")
				if stroke then
					stroke.Thickness = 3.5
					TweenService:Create(stroke, TweenInfo.new(0.35), { Thickness = 1.5 }):Play()
				end
			end
			showToast("⚠️ La maison a subi des dégâts !", COLORS.AccentRed, 1.8)
		elseif fxType == "GameOver" then
			AudioManager.PlayWorldEvent("GameOver", data)
			-- Modale pédagogique gérée directement par `GameOverUI.luau` (aucune bannière superposée)
			DamageFlash.BackgroundTransparency = 0.65
			TweenService:Create(DamageFlash, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				BackgroundTransparency = 1,
			}):Play()
		elseif fxType == "WeedScream" then
			if pos then
				local weedId = if type(data.weedId) == "string" then data.weedId else nil
				local rarity = tostring(data.rarity or "Commun")
				AudioManager.PlayWeedScream(weedId, rarity, pos)
				local comboMult = tonumber(data.comboMultiplier) or 1.0
				local cashText = if data.amount
					then string.format("+%s", UIHelpers.formatCash(tonumber(data.amount) or 12))
					else "+12 $"
				local screamText = if data.phrase and data.phrase ~= "" then tostring(data.phrase) else "AAAAAHHH !!"

				local accentCol = COLORS.AccentLime
				if rarity == "Brainrot" then
					accentCol = Color3.fromRGB(255, 110, 240)
				elseif rarity == "Epique" then
					accentCol = COLORS.AccentGold
				elseif rarity == "Rare" then
					accentCol = COLORS.AccentPurple
				end

				-- Hauteur proportionnelle à la taille réelle des 10 herbes évoluées M5 (2.9 à 4.2 st)
				local WEED_TOP_OFFSET: { [string]: number } = {
					Paniquille = 3.4,
					PitiePousse = 3.2,
					RonflHerbe = 3.2,
					RougiPousse = 3.3,
					RigolHerbe = 3.3,
					RonceRage = 3.5,
					CramponPousse = 3.4,
					ChocRacine = 4.0,
					DivaFleur = 4.2,
					TruffeRoi = 4.5,
				}
				local topY = if weedId and WEED_TOP_OFFSET[weedId]
					then WEED_TOP_OFFSET[weedId]
					elseif rarity == "Brainrot" then 4.5
					elseif rarity == "Epique" then 4.1
					elseif rarity == "Rare" then 3.8
					else 3.3

				spawnFloatingBillboard(pos + Vector3.new(0, topY + 0.25, 0), screamText, accentCol, 22, 3.6, 1.3, true)
				spawnFloatingBillboard(
					pos + Vector3.new(0.5, math.max(1.8, topY - 0.85), 0),
					cashText,
					COLORS.AccentLime,
					20,
					2.8,
					1.15,
					true
				)
				local organPartsGain = math.max(0, math.floor(tonumber(data.organParts) or 0))
				if organPartsGain > 0 then
					spawnFloatingBillboard(
						pos + Vector3.new(-0.7, topY + 0.85, 0),
						string.format("+%d ⚙️", organPartsGain),
						Color3.fromRGB(118, 228, 255),
						22,
						3.4,
						1.45,
						true
					)
					if vfxManager and vfxManager.SpawnOrganOrbFlight then
						vfxManager.SpawnOrganOrbFlight(pos, organPartsGain)
					end
				end
				if vfxManager and vfxManager.PlayWorldEvent then
					local vfxData = table.clone(data)
					vfxData._audioPlayed = true
					vfxManager.PlayWorldEvent("WeedScream", vfxData)
				else
					spawnBurstRing(
						pos + Vector3.new(0, 0.5, 0),
						accentCol,
						0.6,
						if comboMult > 1 then 4.2 else 3.0,
						0.34
					)
				end

				if comboMult > 1 then
					local comboText = string.format("🔥 COMBO x%.1f !", comboMult)
					spawnFloatingBillboard(
						pos + Vector3.new(0, topY + 1.55, 0),
						comboText,
						COLORS.AccentGold,
						24,
						3.8,
						1.4,
						true
					)
				end
				if rarity == "Brainrot" then
					local brainrotLabel = if weedId == "TruffeRoi" then "TRUFFE-ROI" else "TRUFFE SKIBIDI"
					showToast(string.format("👑 %s ! %s", brainrotLabel, cashText), COLORS.AccentGold, 2.8)
				end
			end
		elseif fxType == "ParcelUnlocked" then
			AudioManager.PlayWorldEvent("ParcelUnlocked", data)
			showBanner("🏡 Parcelle Agrandie !", "Nouvelles cases prêtes à planter !", COLORS.AccentBlue)
			if pos then
				if vfxManager and vfxManager.PlayWorldEvent then
					vfxManager.PlayWorldEvent("ParcelUnlocked", data)
				else
					spawnBurstRing(pos, COLORS.AccentBlue, 1.2, 6.0, 0.55)
				end
			end
		elseif fxType == "MutationAlert" then
			AudioManager.PlayWorldEvent("MutationAlert", data)
			local msg = tostring(data.message or data.mutation or "Mutation détectée !")
			showBanner("⚡ Alerte Mutation !", msg, COLORS.AccentPurple)
		elseif fxType == "ShieldBlock" then
			if pos then
				AudioManager.PlayWorldEvent(
					"ShieldBlock",
					if typeof(data.position) == "Vector3" then data else { position = pos, broken = data.broken }
				)
				local broken = data.broken == true
				local label = if broken then "💥 Bouclier brisé !" else "🛡️ Bloqué !"
				local col = if broken then COLORS.AccentGold else Color3.fromRGB(80, 215, 255)
				if vfxManager and vfxManager.PlayWorldEvent then
					vfxManager.PlayWorldEvent("ShieldBlock", data)
				else
					spawnBurstRing(pos, col, 0.7, if broken then 4.5 else 2.8, 0.32)
				end
				spawnFloatingBillboard(pos + Vector3.new(0, 1.8, 0), label, col, 18, 2.2, 0.9, broken)
			end
		elseif fxType == "ZombieSummon" then
			if pos then
				AudioManager.PlayWorldEvent(
					"ZombieSummon",
					if typeof(data.position) == "Vector3" then data else { position = pos }
				)
				if vfxManager and vfxManager.PlayWorldEvent then
					vfxManager.PlayWorldEvent("ZombieSummon", data)
				else
					spawnBurstRing(pos + Vector3.new(0, 1.2, 0), COLORS.AccentPurple, 1.0, 5.2, 0.45)
				end
				spawnFloatingBillboard(
					pos + Vector3.new(0, 2.8, 0),
					"🔮 +2 Mini-Zombies !",
					COLORS.AccentPurple,
					20,
					2.8,
					1.3,
					true
				)
			end
		elseif fxType == "ZombieGlitch" then
			if pos then
				AudioManager.PlayWorldEvent(
					"ZombieGlitch",
					if typeof(data.position) == "Vector3" then data else { position = pos }
				)
				local col = Color3.fromRGB(255, 55, 195)
				if vfxManager and vfxManager.PlayWorldEvent then
					vfxManager.PlayWorldEvent("ZombieGlitch", data)
				else
					spawnBurstRing(pos, col, 0.9, 4.2, 0.3)
				end
				spawnFloatingBillboard(pos + Vector3.new(0, 2.4, 0), "🕶️ GLITCH !", col, 19, 2.4, 1.0, true)
			end
		elseif fxType == "LootCapsule" then
			AudioManager.PlayWorldEvent("LootCapsule", data)
			local col = if typeof(data.color) == "Color3" then data.color :: Color3 else COLORS.AccentGold
			if pos then
				if vfxManager and vfxManager.PlayWorldEvent then
					vfxManager.PlayWorldEvent("LootCapsule", data)
				else
					spawnBurstRing(pos + Vector3.new(0, 1.0, 0), col, 0.8, 5.8, 0.55)
				end
				spawnFloatingBillboard(pos + Vector3.new(0, 2.6, 0), "💊 CAPSULE !", col, 22, 3.6, 1.5, true)
			end
			local catLabel = tostring(data.categoryLabel or data.category or "")
			local rarityLabel = tostring(data.rarity or "Rare")
			local seedName = tostring(data.displayName or "Graine")
			local prefix = if data.outcome == "queued" then "📥 Capsule en file" else "💊 Capsule Graine"
			showToast(string.format("%s [%s • %s] : %s", prefix, rarityLabel, catLabel, seedName), col, 3.4)
		elseif fxType == "BossShockwave" then
			local targetPos = if typeof(data.targetPosition) == "Vector3"
				then data.targetPosition :: Vector3
				elseif typeof(data.plantPosition) == "Vector3" then data.plantPosition :: Vector3
				else nil
			if targetPos then
				AudioManager.PlayWorldEvent("BossShockwave", data)
			end
			if vfxManager and vfxManager.PlayWorldEvent then
				vfxManager.PlayWorldEvent("BossShockwave", data)
			else
				if pos then
					spawnBurstRing(pos + Vector3.new(0, 1.4, 0), COLORS.AccentPurple, 1.2, 8.5, 0.55)
				end
				if targetPos then
					spawnBurstRing(targetPos + Vector3.new(0, 1.0, 0), COLORS.AccentGold, 0.8, 4.6, 0.45)
				end
			end
			if targetPos then
				spawnFloatingBillboard(
					targetPos + Vector3.new(0, 2.6, 0),
					"⚡ ÉTOURDIE (2s) !",
					COLORS.AccentGold,
					20,
					2.6,
					1.4,
					true
				)
			end
		elseif fxType == "BossChestReady" then
			AudioManager.PlayWorldEvent("BossChestReady", data)
			if pos then
				if vfxManager and vfxManager.PlayWorldEvent then
					vfxManager.PlayWorldEvent("BossChestReady", data)
				else
					spawnBurstRing(pos + Vector3.new(0, 1.5, 0), COLORS.AccentGold, 1.0, 6.8, 0.55)
				end
			end
			showBanner("👑 BOSS VAINCU !", "Choisis 1 graine parmi 3 dans le Coffre !", COLORS.AccentGold)
		elseif fxType == "LabFusion" then
			if vfxManager and vfxManager.PlayWorldEvent then
				vfxManager.PlayWorldEvent("LabFusion", data)
			end
			-- Si la vue 3D du Labo est ouverte, OrganViewportPreview joue déjà la séquence 3D dédiée ; sinon on joue le son 2D
			local labAction = tostring(data.action or "")
			if labAction == "Mutate" then
				AudioManager.PlayLab("Mutate")
			else
				local machinePanel = ScreenGui:FindFirstChild("MachinePanel", true)
				local machineOpen = machinePanel ~= nil and machinePanel:IsA("GuiObject") and machinePanel.Visible
				if not machineOpen then
					if labAction == "Graft" then
						AudioManager.PlayLab("GraftSuccess")
					else
						AudioManager.PlayWorldEvent("LabFusion", data)
					end
				end
			end
		elseif fxType == "WeatherAnnouncement" then
			AudioManager.PlayWorldEvent("WeatherAnnouncement", data)
			local iconStr = tostring(data.icon or "🌤️")
			local nameStr = tostring(data.name or "Météo Locale")
			local descStr = tostring(data.description or "")
			local col = if typeof(data.color) == "Color3" then data.color :: Color3 else COLORS.AccentBlue
			showBanner(string.format("%s Météo Parcelle (5 s) : %s", iconStr, nameStr), descStr, col)
		elseif fxType == "GlobalWeatherStart" then
			AudioManager.PlayWorldEvent("GlobalWeatherStart", data)
			local iconStr = tostring(data.icon or "🌍")
			local nameStr = tostring(data.name or "Météo Globale")
			local descStr = tostring(data.description or "")
			local col = if typeof(data.color) == "Color3" then data.color :: Color3 else COLORS.AccentPurple
			showBanner(string.format("🌍 MÉTÉO GLOBALE : %s %s", iconStr, nameStr), descStr, col)
		elseif fxType == "GlobalWeatherEnd" then
			AudioManager.PlayWorldEvent("GlobalWeatherEnd", data)
			showToast("🌤️ La météo globale est terminée.", COLORS.TextMuted, 2.4)
		elseif fxType == "StealSpawned" then
			AudioManager.PlayWorldEvent("StealSpawned", data)
			local col = if typeof(data.color) == "Color3" then data.color :: Color3 else COLORS.AccentGold
			if pos then
				if vfxManager and vfxManager.PlayWorldEvent then
					vfxManager.PlayWorldEvent("StealSpawned", data)
				else
					spawnBurstRing(pos + Vector3.new(0, 1.0, 0), col, 1.2, 8.0, 0.55)
				end
			end
			showBanner(
				"💎 CAPSULE ULTRA-RARE À L'ARÈNE !",
				tostring(data.seedLabel or "") .. " — Fonce au Hub !",
				col
			)
		elseif fxType == "StealPickedUp" then
			AudioManager.PlayWorldEvent("StealPickedUp", data)
			local col = if typeof(data.color) == "Color3" then data.color :: Color3 else COLORS.AccentGold
			if pos then
				if vfxManager and vfxManager.PlayWorldEvent then
					vfxManager.PlayWorldEvent("StealPickedUp", data)
				else
					spawnBurstRing(pos + Vector3.new(0, 1.2, 0), col, 1.0, 6.2, 0.45)
				end
			end
			showBanner(
				"🚨 CAPSULE PRISE !",
				string.format(
					"%s court vers sa parcelle ! Intercepte-le (F) !",
					tostring(data.carrierName or "Un joueur")
				),
				COLORS.AccentGold
			)
		elseif fxType == "StealIntercept" then
			AudioManager.PlayWorldEvent("StealIntercept", data)
			local col = Color3.fromRGB(255, 95, 180)
			if pos then
				if vfxManager and vfxManager.PlayWorldEvent then
					vfxManager.PlayWorldEvent("StealIntercept", data)
				else
					spawnBurstRing(pos + Vector3.new(0, 1.2, 0), col, 1.0, 6.5, 0.45)
				end
				spawnFloatingBillboard(pos + Vector3.new(0, 2.8, 0), "🥊 VOLÉ !", col, 22, 3.0, 1.3, true)
			end
			showBanner(
				"🥊 INTERCEPTION !",
				string.format(
					"%s a volé la Capsule à %s !",
					tostring(data.newCarrierName or "?"),
					tostring(data.oldCarrierName or "?")
				),
				col
			)
		elseif fxType == "StealBlocked" then
			AudioManager.PlayWorldEvent(
				"StealBlocked",
				if pos and typeof(data.position) ~= "Vector3" then { position = pos } else data
			)
			local cyan = Color3.fromRGB(80, 225, 255)
			if pos then
				if vfxManager and vfxManager.PlayWorldEvent then
					vfxManager.PlayWorldEvent("StealBlocked", data)
				else
					spawnBurstRing(pos + Vector3.new(0, 1.2, 0), cyan, 0.9, 4.5, 0.35)
				end
				spawnFloatingBillboard(pos + Vector3.new(0, 2.4, 0), "🛡️ BOUCLIER !", cyan, 19, 2.4, 1.1, true)
			end
			if tonumber(data.attackerUserId) == LocalPlayer.UserId then
				showToast("🛡️ Bouclier actif sur le porteur ! Réessaie dans un instant !", cyan, 2.0)
			end
		elseif fxType == "StealShield" then
			AudioManager.PlayWorldEvent(
				"StealShield",
				if pos and typeof(data.position) ~= "Vector3" then { position = pos } else data
			)
			local cyan = Color3.fromRGB(80, 225, 255)
			if pos then
				if vfxManager and vfxManager.PlayWorldEvent then
					vfxManager.PlayWorldEvent("StealShield", data)
				else
					spawnBurstRing(pos + Vector3.new(0, 1.2, 0), cyan, 1.0, 5.2, 0.4)
				end
				spawnFloatingBillboard(
					pos + Vector3.new(0, 2.6, 0),
					"🛡️ BOUCLIER ACTIF !",
					cyan,
					20,
					2.6,
					1.2,
					true
				)
			end
		elseif fxType == "StealDelivered" then
			AudioManager.PlayWorldEvent("StealDelivered", data)
			local col = if typeof(data.color) == "Color3" then data.color :: Color3 else COLORS.AccentGold
			if pos then
				if vfxManager and vfxManager.PlayWorldEvent then
					vfxManager.PlayWorldEvent("StealDelivered", data)
				else
					spawnBurstRing(pos + Vector3.new(0, 1.5, 0), col, 1.2, 7.5, 0.55)
				end
			end
			showBanner(
				"🏆 CAPSULE LIVRÉE !",
				string.format(
					"%s remporte %s (+%d $) !",
					tostring(data.carrierName or "?"),
					tostring(data.seedLabel or ""),
					tonumber(data.cashBonus) or 150
				),
				COLORS.AccentGold
			)
		elseif fxType == "StealDropped" then
			AudioManager.PlayWorldEvent("StealDropped", data)
			if pos then
				if vfxManager and vfxManager.PlayWorldEvent then
					vfxManager.PlayWorldEvent("StealDropped", data)
				else
					spawnBurstRing(pos + Vector3.new(0, 1.0, 0), COLORS.AccentOrange, 0.8, 5.2, 0.4)
				end
			end
			showToast("💎 La Capsule est tombée au sol ! Fonce la récupérer !", COLORS.AccentOrange, 3.0)
		elseif fxType == "StealExpired" then
			showToast("⏳ La Capsule Ultra-Rare de l'Arène a disparu.", COLORS.TextMuted, 2.5)
		elseif fxType == "Toast" then
			local msg = tostring(data.message or data.text or data.value or "")
			local soundTag = if type(data.sound) == "string" then data.sound else ""
			if soundTag ~= "" then
				AudioManager.PlayWorldEvent("Toast", data)
			elseif msg ~= "" then
				local lowerMsg = string.lower(msg)
				if
					string.sub(lowerMsg, 1, 6) == "erreur"
					or string.sub(lowerMsg, 1, 10) == "impossible"
					or string.sub(lowerMsg, 1, 9) == "pas assez"
					or string.sub(lowerMsg, 1, 9) == "verrouill"
					or string.sub(lowerMsg, 1, 5) == "plein"
				then
					AudioManager.PlayUI("Error")
				else
					AudioManager.PlayWorldEvent("Toast", data)
				end
			end
			if msg ~= "" then
				local col = if typeof(data.color) == "Color3" then data.color :: Color3 else COLORS.AccentGold
				showToast(msg, col, tonumber(data.duration) or 2.6)
			end
		end
	end

	local visualFXRemote = if ctx.Remotes then ctx.Remotes.VisualFX else nil
	if visualFXRemote then
		controllerTrove:Connect(visualFXRemote.OnClientEvent, handleVisualFX)
	end

	-- ========================================================================
	-- MINI-PILULE CONTEXTUELLE WEEDZONE (Rosée / Compost / ADN / Capsule)
	-- Visible UNIQUEMENT lorsque le joueur est dans la WeedZone (zéro collision 800×360)
	-- ========================================================================
	local WeedZoneMiniPill = Instance.new("Frame")
	WeedZoneMiniPill.Name = "WeedZoneMiniPill"
	WeedZoneMiniPill.AnchorPoint = Vector2.new(0.5, 1)
	WeedZoneMiniPill.Position = UDim2.new(0.5, 0, 1, -120)
	WeedZoneMiniPill.AutomaticSize = Enum.AutomaticSize.X
	WeedZoneMiniPill.Size = UDim2.fromOffset(0, 26)
	WeedZoneMiniPill.BackgroundColor3 = Color3.fromRGB(24, 37, 51)
	WeedZoneMiniPill.BackgroundTransparency = 0.08
	WeedZoneMiniPill.BorderSizePixel = 0
	WeedZoneMiniPill.Visible = false
	WeedZoneMiniPill.ZIndex = 12
	WeedZoneMiniPill.Parent = ScreenGui
	controllerTrove:Add(WeedZoneMiniPill)
	UIHelpers.addCorner(WeedZoneMiniPill, 10)
	UIHelpers.addStroke(WeedZoneMiniPill, Color3.fromRGB(118, 228, 255), 1.4, 0.25)

	local weedPillScale = Instance.new("UIScale")
	weedPillScale.Name = "ResponsiveScale"
	weedPillScale.Scale = 1
	weedPillScale.Parent = WeedZoneMiniPill

	local weedPillPad = Instance.new("UIPadding")
	weedPillPad.PaddingLeft = UDim.new(0, 10)
	weedPillPad.PaddingRight = UDim.new(0, 10)
	weedPillPad.Parent = WeedZoneMiniPill

	local WeedZonePillLabel = Instance.new("TextLabel")
	WeedZonePillLabel.Name = "Label"
	WeedZonePillLabel.BackgroundTransparency = 1
	WeedZonePillLabel.AutomaticSize = Enum.AutomaticSize.X
	WeedZonePillLabel.Size = UDim2.fromScale(0, 1)
	WeedZonePillLabel.Font = Enum.Font.GothamBold
	WeedZonePillLabel.TextSize = 12
	WeedZonePillLabel.TextColor3 = Color3.fromRGB(234, 244, 255)
	WeedZonePillLabel.Text = "💧 0/3 · 🌱 0/4 · 🧬 0/4 · 🎁 0/5"
	WeedZonePillLabel.ZIndex = 13
	WeedZonePillLabel.Parent = WeedZoneMiniPill

	local cachedWeedFloor: BasePart? = nil
	local weedPillCheckAcc = 0

	local MODAL_PANEL_NAMES = {
		"MachinePanel",
		"ShopPanel",
		"CodexPanel",
		"QuestsPanel",
		"RetentionPanel",
		"LeaderboardPanel",
		"SettingsPanel",
	}

	local function isAnyModalPanelVisible(): boolean
		for _, pName in ipairs(MODAL_PANEL_NAMES) do
			local panel = ScreenGui:FindFirstChild(pName)
			if panel and panel:IsA("GuiObject") and panel.Visible then
				return true
			end
		end
		return false
	end

	local function isLocalPlayerInWeedZone(): boolean
		local char = LocalPlayer.Character
		local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
		if not hrp or not hrp:IsA("BasePart") then
			return false
		end
		if not cachedWeedFloor or not cachedWeedFloor.Parent then
			local gw = Workspace:FindFirstChild("GameWorld")
			local hub = if gw then gw:FindFirstChild("Hub") else nil
			local wz = if hub then hub:FindFirstChild("WeedZone") else nil
			local wf = if wz then wz:FindFirstChild("WeedFloor") else nil
			cachedWeedFloor = if wf and wf:IsA("BasePart") then wf else nil
		end
		local wf = cachedWeedFloor
		if not wf then
			return false
		end
		local rel = hrp.Position - wf.Position
		local halfX = wf.Size.X * 0.5 + 3.0
		local halfZ = wf.Size.Z * 0.5 + 3.0
		return math.abs(rel.X) <= halfX and math.abs(rel.Z) <= halfZ and math.abs(rel.Y) <= 18
	end

	local function updateWeedZoneMiniPill()
		if isAnyModalPanelVisible() or not isLocalPlayerInWeedZone() then
			WeedZoneMiniPill.Visible = false
			return
		end

		local _, vpY, guiH = getViewportResponsiveInfo()
		local isCompact = vpY < 450 or guiH <= 320
		weedPillScale.Scale = if isCompact then 0.76 elseif vpY < 640 then 0.88 else 1.0

		local guiOriginY = ScreenGui.AbsolutePosition.Y
		local minBottomUiTop = guiH - 12
		for _, bottomName in ipairs({ "HotbarWrapper", "SeedInfoCard", "HotbarFilterBar" }) do
			local guiObj = ScreenGui:FindFirstChild(bottomName)
			if guiObj and guiObj:IsA("GuiObject") and guiObj.Visible then
				local relTop = guiObj.AbsolutePosition.Y - guiOriginY
				if relTop > 80 and relTop < minBottomUiTop then
					minBottomUiTop = relTop
				end
			end
		end
		WeedZoneMiniPill.Position = UDim2.new(0.5, 0, 0, math.max(106, math.round(minBottomUiTop - 6)))

		local state = if ctx.GetState then ctx.GetState() else nil
		local wp = if typeof(state) == "table" and typeof(state.weedProgress) == "table"
			then state.weedProgress :: { [string]: any }
			else nil
		local dew = if wp then math.clamp(math.floor(tonumber(wp.dew) or 0), 0, 3) else 0
		local compost = if wp then math.clamp(math.floor(tonumber(wp.compost) or 0), 0, 4) else 0
		local dnaFrag = if wp then math.clamp(math.floor(tonumber(wp.dnaFragments) or 0), 0, 4) else 0
		local capFrag = if wp then math.clamp(math.floor(tonumber(wp.capsuleFragments) or 0), 0, 5) else 0

		local segments = {
			string.format("💧 %d/3 · 🌱 %d/4 · 🧬 %d/4 · 🎁 %d/5", dew, compost, dnaFrag, capFrag),
		}
		if wp then
			local nowUnix = os.time()
			local fouRireRem = tonumber(wp.fouRireRemaining)
			if not fouRireRem and tonumber(wp.fouRireUntil) then
				fouRireRem = math.max(0, math.ceil((tonumber(wp.fouRireUntil) :: number) - nowUnix))
			end
			if fouRireRem and fouRireRem > 0 then
				table.insert(segments, string.format("😂 %ds", math.ceil(fouRireRem)))
			end
			if
				wp.rageVerteReady == true
				or (tonumber(wp.rageVerteStacks) or 0) > 0
				or (tonumber(wp.rageVerteRemaining) or 0) > 0
			then
				table.insert(segments, "😡 Prêt")
			end
		end

		WeedZonePillLabel.Text = table.concat(segments, " · ")
		WeedZoneMiniPill.Visible = true
	end

	-- Cache événementiel des instances taguées "SpinDNA" (0 CollectionService:GetTagged par frame)
	local spinDnaParts: { BasePart } = {}
	local spinDnaSet: { [BasePart]: boolean } = {}

	local function addSpinDnaInstance(inst: Instance)
		if inst:IsA("BasePart") and not spinDnaSet[inst] then
			spinDnaSet[inst] = true
			table.insert(spinDnaParts, inst)
		end
	end

	local function removeSpinDnaInstance(inst: Instance)
		if inst:IsA("BasePart") and spinDnaSet[inst] then
			spinDnaSet[inst] = nil
			local idx = table.find(spinDnaParts, inst)
			if idx then
				table.remove(spinDnaParts, idx)
			end
		end
	end

	for _, inst in ipairs(CollectionService:GetTagged("SpinDNA")) do
		addSpinDnaInstance(inst)
	end
	controllerTrove:Connect(CollectionService:GetInstanceAddedSignal("SpinDNA"), addSpinDnaInstance)
	controllerTrove:Connect(CollectionService:GetInstanceRemovedSignal("SpinDNA"), removeSpinDnaInstance)
	controllerTrove:Add(function()
		table.clear(spinDnaParts)
		table.clear(spinDnaSet)
	end)

	-- Animation ambiante 60 FPS locale (0 réseau, distance-culled <= 95 st) des hélices ADN & éléments rotatifs tagués "SpinDNA"
	controllerTrove:Connect(RunService.Heartbeat, function(dt: number)
		weedPillCheckAcc += dt
		if weedPillCheckAcc >= 0.20 then
			weedPillCheckAcc = 0
			updateWeedZoneMiniPill()
		end

		if #spinDnaParts == 0 then
			return
		end
		local cam = Workspace.CurrentCamera
		if not cam then
			return
		end
		local camPos = cam.CFrame.Position
		local rotStep = CFrame.Angles(0, math.rad(58) * dt, 0)
		for i = #spinDnaParts, 1, -1 do
			local inst = spinDnaParts[i]
			if inst.Parent then
				if (inst.Position - camPos).Magnitude <= MAX_WORLD_FX_DISTANCE then
					inst.CFrame = inst.CFrame * rotStep
				end
			else
				spinDnaSet[inst] = nil
				table.remove(spinDnaParts, i)
			end
		end
	end)

	return {
		ShowToast = showToast,
		ShowBanner = showBanner,
		SpawnFloatingBillboard = spawnFloatingBillboard,
		SpawnDamageNumber = spawnDamageNumber,
		ShowBossVignette = showBossVignette,
		PlayOrbHudBurst = playOrbHudBurst,
		SpawnBurstRing = spawnBurstRing,
		HandleVisualFX = handleVisualFX,
		SetVFXManager = setVFXManager,
		RefreshWeedPill = updateWeedZoneMiniPill,
		Destroy = function()
			controllerTrove:Destroy()
		end,
	}
end

return VisualFXController

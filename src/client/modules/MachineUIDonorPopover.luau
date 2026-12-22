--!strict
--[[
	================================================================================
	MachineUIDonorPopover.luau — Pop-Over Donneur & Pool Virtualisé 21 Espèces
	================================================================================
	Rôle dans Brainrot Garden :
	  - Construit la modale lumineuse Pet Sim 99 de sélection d'espèce donneuse
	    (`DonorPopoverPanel`) et pilote son ouverture/fermeture animée
	    (`openDonorPopover`, `closeDonorPopover`).
	  - Gère le pool virtualisé haute performance `DonorListScroll` (recyclage de
	    lignes `DonorRowWidget` pour les 21 espèces débloquées + Stock Bio-Lab
	    sans reconstruction ni lag sur mobile `800×360`).
	================================================================================
]]

local TweenService = game:GetService("TweenService")

local AudioManager: any = (require :: any)(script.Parent:WaitForChild("AudioManager"))
local MachineUIHelpers = (require :: any)(script.Parent:WaitForChild("MachineUIHelpers"))
local PetSimMenuTheme = (require :: any)(script.Parent:WaitForChild("PetSimMenuTheme"))

local COLORS = PetSimMenuTheme.Colors
local SUBTEXT_ON_GOLD = MachineUIHelpers.SUBTEXT_ON_GOLD

local MachineUIDonorPopover = {}

function MachineUIDonorPopover.Create(deps: {
	ctx: any,
	MachinePanel: Frame,
	panelTrove: any,
	UIHelpers: any,
	Skin: any,
	GW2: any?,
	H: any,
	addCorner: any,
	addStroke: any,
	activeTweens: { [Instance]: Tween },
	stApi: {
		getSelectedSeedKey: () -> string?,
		getSelectedOrganSlot: () -> string,
		getPreviewCandidate: () -> string?,
		getPreviewFromInventory: () -> boolean,
		setPreviewCandidate: (species: string?, fromInventory: boolean) -> (),
		clearCounterSpec: () -> (),
		bounceGraftBtn: () -> (),
		playScaleBounce: (scaleObj: UIScale, startScale: number, duration: number) -> (),
		refreshOrganSection: (state: any) -> (),
		update3DPreview: (state: any) -> (),
		updatePreviewCard: (state: any, seedKey: string?) -> (),
		bindMachinePortrait: (speciesId: string, img: ImageLabel, fb: Frame, fbTxt: TextLabel) -> (),
	},
})
	local ctx = deps.ctx
	local MachinePanel = deps.MachinePanel
	local panelTrove = deps.panelTrove
	local UIHelpers = deps.UIHelpers
	local Skin = deps.Skin
	local H = deps.H
	local addCorner = deps.addCorner
	local addStroke = deps.addStroke
	local activeTweens = deps.activeTweens
	local stApi = deps.stApi

	local createPaddedContent = H.createPaddedContent
	local addTextSizeConstraint = H.addTextSizeConstraint
	local getOrganUiInfo = H.getOrganUiInfo
	local getRadialSpec = H.getRadialSpec
	local getShortSpeciesName = H.getShortSpeciesName
	local clearGuiChildren = H.clearGuiChildren
	local resolveSeedMeta = H.resolveSeedMeta
	local getNormalizedOrgans = H.getNormalizedOrgans
	local previewGraftSafe = H.previewGraftSafe
	local formatGraftComparisonRichText = H.formatGraftComparisonRichText
	local getDnaVoucherCount = H.getDnaVoucherCount

	local DonorPopoverBackdrop: TextButton
	local DonorPopoverPanel: Frame
	local DonorPopoverConstraint: UISizeConstraint

	-- ========================================================================
	-- 5. POP-OVER SÉLECTEUR D'ESPÈCE DONNEUSE (THÈME PET SIM 99)
	-- ========================================================================

	DonorPopoverBackdrop = Instance.new("TextButton")
	DonorPopoverBackdrop.Name = "DonorPopoverBackdrop"
	DonorPopoverBackdrop.Size = UDim2.fromScale(1, 1)
	DonorPopoverBackdrop.BackgroundColor3 = Color3.fromRGB(16, 30, 52)
	DonorPopoverBackdrop.BackgroundTransparency = 0.48
	DonorPopoverBackdrop.BorderSizePixel = 0
	DonorPopoverBackdrop.Text = ""
	DonorPopoverBackdrop.AutoButtonColor = false
	DonorPopoverBackdrop.Visible = false
	DonorPopoverBackdrop.ZIndex = 34
	DonorPopoverBackdrop.Parent = MachinePanel
	addCorner(DonorPopoverBackdrop, 16)

	DonorPopoverPanel = Instance.new("Frame")
	DonorPopoverPanel.Name = "DonorPopoverPanel"
	DonorPopoverPanel.AnchorPoint = Vector2.new(0.5, 0.5)
	DonorPopoverPanel.Position = UDim2.fromScale(0.5, 0.5)
	DonorPopoverPanel.Size = UDim2.fromScale(0.76, 0.80)
	DonorPopoverPanel.BackgroundColor3 = COLORS.WindowTop
	DonorPopoverPanel.ZIndex = 35
	DonorPopoverPanel.Parent = DonorPopoverBackdrop
	PetSimMenuTheme.ApplyPanelFrame(DonorPopoverPanel, {
		isCompact = false,
		cornerRadius = 16,
		strokeThickness = 3.2,
	})

	local PopoverAnimScale = Instance.new("UIScale")
	PopoverAnimScale.Name = "PopoverAnimScale"
	PopoverAnimScale.Scale = 1
	PopoverAnimScale.Parent = DonorPopoverPanel

	DonorPopoverConstraint = Instance.new("UISizeConstraint")
	DonorPopoverConstraint.MinSize = Vector2.new(290, 260)
	DonorPopoverConstraint.MaxSize = Vector2.new(540, 440)
	DonorPopoverConstraint.Parent = DonorPopoverPanel

	local DonorHeader = Instance.new("Frame")
	DonorHeader.Name = "DonorHeader"
	DonorHeader.Position = UDim2.fromOffset(18, 12)
	DonorHeader.Size = UDim2.new(1, -70, 0, 44)
	DonorHeader.BackgroundTransparency = 1
	DonorHeader.ZIndex = 36
	DonorHeader.Parent = DonorPopoverPanel

	local DonorOrganIconHost = Instance.new("Frame")
	DonorOrganIconHost.Name = "DonorOrganIconHost"
	DonorOrganIconHost.AnchorPoint = Vector2.new(0, 0.5)
	DonorOrganIconHost.Position = UDim2.fromScale(0, 0.5)
	DonorOrganIconHost.Size = UDim2.fromOffset(38, 38)
	DonorOrganIconHost.BackgroundColor3 = Color3.fromRGB(218, 240, 255)
	DonorOrganIconHost.BackgroundTransparency = 0
	DonorOrganIconHost.BorderSizePixel = 0
	DonorOrganIconHost.ZIndex = 37
	DonorOrganIconHost.Parent = DonorHeader
	addCorner(DonorOrganIconHost, 10)
	addStroke(DonorOrganIconHost, Color3.fromRGB(142, 188, 232), 1.6, 0)

	local DonorSlotTitle = Instance.new("TextLabel")
	DonorSlotTitle.Name = "DonorSlotTitle"
	DonorSlotTitle.BackgroundTransparency = 1
	DonorSlotTitle.Position = UDim2.fromOffset(46, 2)
	DonorSlotTitle.Size = UDim2.new(1, -48, 0, 20)
	DonorSlotTitle.Font = Enum.Font.GothamBlack
	DonorSlotTitle.TextScaled = true
	DonorSlotTitle.TextXAlignment = Enum.TextXAlignment.Left
	DonorSlotTitle.TextTruncate = Enum.TextTruncate.AtEnd
	DonorSlotTitle.TextColor3 = COLORS.TextDark
	DonorSlotTitle.Text = "CŒUR — Visage / Cœur"
	DonorSlotTitle.ZIndex = 37
	DonorSlotTitle.Parent = DonorHeader
	addTextSizeConstraint(DonorSlotTitle, 11, 15)

	local DonorSlotSub = Instance.new("TextLabel")
	DonorSlotSub.Name = "DonorSlotSub"
	DonorSlotSub.BackgroundTransparency = 1
	DonorSlotSub.Position = UDim2.fromOffset(46, 23)
	DonorSlotSub.Size = UDim2.new(1, -48, 0, 18)
	DonorSlotSub.Font = Enum.Font.GothamBold
	DonorSlotSub.TextScaled = true
	DonorSlotSub.TextXAlignment = Enum.TextXAlignment.Left
	DonorSlotSub.TextTruncate = Enum.TextTruncate.AtEnd
	DonorSlotSub.TextColor3 = COLORS.TextBody
	DonorSlotSub.Text = "Choisis une espèce donneuse pour prévisualiser en 3D"
	DonorSlotSub.ZIndex = 37
	DonorSlotSub.Parent = DonorHeader
	addTextSizeConstraint(DonorSlotSub, 9, 12)

	-- Bouton fermer encastré à l'intérieur du coin haut-droit du Pop-over
	local DonorCloseBtn = Instance.new("TextButton")
	DonorCloseBtn.Name = "DonorCloseBtn"
	DonorCloseBtn.AnchorPoint = Vector2.new(1, 0)
	DonorCloseBtn.Position = UDim2.new(1, -12, 0, 12)
	DonorCloseBtn.Size = UDim2.fromOffset(40, 40)
	DonorCloseBtn.BackgroundColor3 = Color3.fromRGB(255, 88, 94)
	DonorCloseBtn.Font = Enum.Font.GothamBlack
	DonorCloseBtn.TextSize = 16
	DonorCloseBtn.TextColor3 = COLORS.TextWhite
	DonorCloseBtn.Text = "X"
	DonorCloseBtn.ZIndex = 39
	DonorCloseBtn.Parent = DonorPopoverPanel
	PetSimMenuTheme.ApplyCloseButton(DonorCloseBtn, false)

	local DonorListInset = Instance.new("Frame")
	DonorListInset.Name = "DonorListInset"
	DonorListInset.Position = UDim2.fromOffset(16, 62)
	DonorListInset.Size = UDim2.new(1, -32, 1, -120)
	DonorListInset.BackgroundColor3 = COLORS.InsetBg
	DonorListInset.ZIndex = 36
	DonorListInset.Parent = DonorPopoverPanel
	PetSimMenuTheme.ApplyInsetTray(DonorListInset, { cornerRadius = 12, strokeThickness = 2.0 })

	local DonorListContent = createPaddedContent(DonorListInset, 8, 8, 8, 8)

	local DonorListScroll = Instance.new("ScrollingFrame")
	DonorListScroll.Name = "DonorListScroll"
	DonorListScroll.Size = UDim2.fromScale(1, 1)
	DonorListScroll.BackgroundTransparency = 1
	DonorListScroll.BorderSizePixel = 0
	DonorListScroll.ScrollBarThickness = 4
	DonorListScroll.ScrollBarImageColor3 = COLORS.InsetBorder
	DonorListScroll.AutomaticCanvasSize = Enum.AutomaticSize.None
	DonorListScroll.CanvasSize = UDim2.fromOffset(0, 0)
	DonorListScroll.ZIndex = 37
	DonorListScroll.Parent = DonorListContent

	-- Zone basse du pop-over : pilule claire crème-ciel affichant l'impact chiffré exact
	local DonorPreviewFooter = Instance.new("Frame")
	DonorPreviewFooter.Name = "DonorPreviewFooter"
	DonorPreviewFooter.AnchorPoint = Vector2.new(0, 1)
	DonorPreviewFooter.Position = UDim2.new(0, 16, 1, -12)
	DonorPreviewFooter.Size = UDim2.new(1, -32, 0, 38)
	DonorPreviewFooter.BackgroundColor3 = Color3.fromRGB(239, 247, 255)
	DonorPreviewFooter.BackgroundTransparency = 0
	DonorPreviewFooter.BorderSizePixel = 0
	DonorPreviewFooter.ZIndex = 36
	DonorPreviewFooter.Parent = DonorPopoverPanel
	addCorner(DonorPreviewFooter, 10)
	addStroke(DonorPreviewFooter, Color3.fromRGB(152, 194, 236), 2.0, 0)

	local DonorPreviewFooterContent = createPaddedContent(DonorPreviewFooter, 3, 10, 3, 10)
	local DonorPreviewFooterLabel = Instance.new("TextLabel")
	DonorPreviewFooterLabel.Name = "DonorPreviewFooterLabel"
	DonorPreviewFooterLabel.BackgroundTransparency = 1
	DonorPreviewFooterLabel.Size = UDim2.fromScale(1, 1)
	DonorPreviewFooterLabel.Font = Enum.Font.GothamBold
	DonorPreviewFooterLabel.RichText = true
	DonorPreviewFooterLabel.TextScaled = true
	DonorPreviewFooterLabel.TextXAlignment = Enum.TextXAlignment.Center
	DonorPreviewFooterLabel.TextColor3 = COLORS.TextDark
	DonorPreviewFooterLabel.Text = "Sélectionne un donneur pour afficher le delta Avant → Après"
	DonorPreviewFooterLabel.ZIndex = 37
	DonorPreviewFooterLabel.Parent = DonorPreviewFooterContent
	addTextSizeConstraint(DonorPreviewFooterLabel, 11, 13)

	local popoverAnimToken = 0
	local function closeDonorPopover()
		popoverAnimToken += 1
		if type(PetSimMenuTheme.SpringStop) == "function" then
			PetSimMenuTheme.SpringStop(PopoverAnimScale, "Scale")
		end
		local prevPanelTw = activeTweens[PopoverAnimScale]
		if prevPanelTw then
			prevPanelTw:Cancel()
			activeTweens[PopoverAnimScale] = nil
		end
		local prevBgTw = activeTweens[DonorPopoverBackdrop]
		if prevBgTw then
			prevBgTw:Cancel()
			activeTweens[DonorPopoverBackdrop] = nil
		end
		PopoverAnimScale.Scale = 1
		DonorPopoverBackdrop.BackgroundTransparency = 0.45
		DonorPopoverBackdrop.Visible = false
	end

	local function openDonorPopover()
		popoverAnimToken += 1
		local token = popoverAnimToken
		local wasOpen = DonorPopoverBackdrop.Visible
		DonorPopoverBackdrop.Visible = true
		if wasOpen then
			return
		end
		local reduced = type(PetSimMenuTheme.IsReducedMotion) == "function" and PetSimMenuTheme.IsReducedMotion()
		if reduced then
			DonorPopoverBackdrop.BackgroundTransparency = 0.45
			PopoverAnimScale.Scale = 1
			return
		end
		DonorPopoverBackdrop.BackgroundTransparency = 1
		local bgTw = TweenService:Create(
			DonorPopoverBackdrop,
			TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ BackgroundTransparency = 0.45 }
		)
		activeTweens[DonorPopoverBackdrop] = bgTw
		bgTw.Completed:Connect(function()
			if activeTweens[DonorPopoverBackdrop] == bgTw then
				activeTweens[DonorPopoverBackdrop] = nil
			end
			if popoverAnimToken == token then
				DonorPopoverBackdrop.BackgroundTransparency = 0.45
			end
		end)
		bgTw:Play()
		-- Entrée popover par ressort spr (repli TweenService si indisponible)
		local prevScaleTw = activeTweens[PopoverAnimScale]
		if prevScaleTw then
			prevScaleTw:Cancel()
			activeTweens[PopoverAnimScale] = nil
		end
		if type(PetSimMenuTheme.AnimatePopoverOpen) == "function" then
			PetSimMenuTheme.AnimatePopoverOpen(PopoverAnimScale)
		else
			PopoverAnimScale.Scale = 0.95
			local scaleTw = TweenService:Create(
				PopoverAnimScale,
				TweenInfo.new(0.18, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
				{ Scale = 1 }
			)
			activeTweens[PopoverAnimScale] = scaleTw
			scaleTw.Completed:Connect(function()
				if activeTweens[PopoverAnimScale] == scaleTw then
					activeTweens[PopoverAnimScale] = nil
				end
				if popoverAnimToken == token then
					PopoverAnimScale.Scale = 1
				end
			end)
			scaleTw:Play()
		end
	end

	panelTrove:Connect(DonorPopoverBackdrop.MouseButton1Click, function()
		AudioManager.PlayUI("Close")
		closeDonorPopover()
	end)
	panelTrove:Connect(DonorCloseBtn.MouseButton1Click, function()
		AudioManager.PlayUI("Close")
		closeDonorPopover()
	end)

	-- ------------------------------------------------------------------------
	-- POOL VIRTUALISÉ POUR `DonorListScroll` (21 espèces + Stock Bio-Lab)
	-- ------------------------------------------------------------------------
	type DonorItem = {
		species: string,
		title: string,
		rarity: string,
		isEquipped: boolean,
		isHighlighted: boolean,
		fromInventory: boolean,
		costLabel: string,
		costParts: number,
		effectFallback: string,
		yTop: number,
	}
	type DonorRowWidget = {
		btn: TextButton,
		img: ImageLabel,
		fb: Frame,
		fbTxt: TextLabel,
		titleLbl: TextLabel,
		effectLbl: TextLabel,
		statusLbl: TextLabel,
		boundIdx: number?,
		boundItem: DonorItem?,
	}

	local donorItems: { DonorItem } = {}
	local donorPreviewCache: { [string]: any } = {}
	local donorRowPool: { DonorRowWidget } = {}
	local activeDonorRows: { [number]: DonorRowWidget } = {}
	local donorPopoverOrganParts = 0
	local donorPopoverSeedKey: string? = nil
	local donorPopoverSlot: string = "Core"
	local donorLastCacheKey: string = ""

	local function acquireDonorRow(): DonorRowWidget
		local recycled = table.remove(donorRowPool)
		if recycled then
			recycled.btn.Visible = true
			return recycled
		end
		local rowBtn = Instance.new("TextButton")
		rowBtn.Name = "VirtualDonorRow"
		rowBtn.Size = UDim2.new(1, -6, 0, 54)
		rowBtn.BackgroundColor3 = COLORS.CardTop
		rowBtn.Text = ""
		rowBtn.AutoButtonColor = false
		rowBtn.ZIndex = 38
		rowBtn.Parent = DonorListScroll
		PetSimMenuTheme.ApplyCardStyle(rowBtn, { cornerRadius = 11 })
		local rowContent = createPaddedContent(rowBtn, 4, 10, 4, 8)

		local portraitBox = Instance.new("Frame")
		portraitBox.Name = "PortraitBox"
		portraitBox.AnchorPoint = Vector2.new(0, 0.5)
		portraitBox.Position = UDim2.fromScale(0, 0.5)
		portraitBox.Size = UDim2.fromOffset(42, 42)
		portraitBox.BackgroundColor3 = Color3.fromRGB(218, 240, 255)
		portraitBox.BackgroundTransparency = 0
		portraitBox.BorderSizePixel = 0
		portraitBox.ZIndex = 39
		portraitBox.Parent = rowContent
		addCorner(portraitBox, 9)
		addStroke(portraitBox, Color3.fromRGB(142, 188, 232), 1.5, 0)

		local img = Instance.new("ImageLabel")
		img.BackgroundTransparency = 1
		img.BorderSizePixel = 0
		img.AnchorPoint = Vector2.new(0.5, 0.5)
		img.Position = UDim2.fromScale(0.5, 0.5)
		img.Size = UDim2.fromScale(0.88, 0.88)
		img.ScaleType = Enum.ScaleType.Fit
		img.ZIndex = 40
		img.Parent = portraitBox

		local fb = Instance.new("Frame")
		fb.AnchorPoint = Vector2.new(0.5, 0.5)
		fb.Position = UDim2.fromScale(0.5, 0.5)
		fb.Size = UDim2.fromScale(0.88, 0.88)
		fb.BorderSizePixel = 0
		fb.Visible = false
		fb.ZIndex = 40
		fb.Parent = portraitBox
		addCorner(fb, 8)
		addStroke(fb, Color3.fromRGB(240, 246, 255), 1.3, 0.25)

		local fbTxt = Instance.new("TextLabel")
		fbTxt.BackgroundTransparency = 1
		fbTxt.AnchorPoint = Vector2.new(0.5, 0.5)
		fbTxt.Position = UDim2.fromScale(0.5, 0.5)
		fbTxt.Size = UDim2.fromScale(0.9, 0.72)
		fbTxt.Font = Enum.Font.GothamBlack
		fbTxt.TextScaled = true
		fbTxt.TextColor3 = COLORS.TextWhite
		fbTxt.ZIndex = 41
		fbTxt.Parent = fb

		local titleLbl = Instance.new("TextLabel")
		titleLbl.BackgroundTransparency = 1
		titleLbl.Position = UDim2.fromOffset(50, 4)
		titleLbl.Size = UDim2.new(1, -152, 0, 20)
		titleLbl.Font = Enum.Font.GothamBlack
		titleLbl.TextSize = 13
		titleLbl.TextXAlignment = Enum.TextXAlignment.Left
		titleLbl.TextTruncate = Enum.TextTruncate.AtEnd
		titleLbl.TextColor3 = COLORS.TextDark
		titleLbl.ZIndex = 39
		titleLbl.Parent = rowContent

		local effectLbl = Instance.new("TextLabel")
		effectLbl.BackgroundTransparency = 1
		effectLbl.Position = UDim2.fromOffset(50, 25)
		effectLbl.Size = UDim2.new(1, -152, 0, 17)
		effectLbl.Font = Enum.Font.GothamBold
		effectLbl.RichText = true
		effectLbl.TextSize = 10
		effectLbl.TextXAlignment = Enum.TextXAlignment.Left
		effectLbl.TextTruncate = Enum.TextTruncate.AtEnd
		effectLbl.TextColor3 = COLORS.TextBody
		effectLbl.ZIndex = 39
		effectLbl.Parent = rowContent

		local statusLbl = Instance.new("TextLabel")
		statusLbl.BackgroundTransparency = 1
		statusLbl.AnchorPoint = Vector2.new(1, 0.5)
		statusLbl.Position = UDim2.fromScale(1, 0.5)
		statusLbl.Size = UDim2.fromOffset(96, 24)
		statusLbl.Font = Enum.Font.GothamBlack
		statusLbl.TextScaled = true
		statusLbl.TextXAlignment = Enum.TextXAlignment.Right
		statusLbl.TextColor3 = COLORS.OrangeText
		statusLbl.ZIndex = 39
		statusLbl.Parent = rowContent
		addTextSizeConstraint(statusLbl, 9, 12)

		local widget: DonorRowWidget = {
			btn = rowBtn,
			img = img,
			fb = fb,
			fbTxt = fbTxt,
			titleLbl = titleLbl,
			effectLbl = effectLbl,
			statusLbl = statusLbl,
			boundIdx = nil,
			boundItem = nil,
		}

		panelTrove:Connect(rowBtn.MouseButton1Click, function()
			local item = widget.boundItem
			if not item then
				return
			end
			AudioManager.PlayLab("SelectOrgan")
			if item.isEquipped and not item.fromInventory then
				stApi.setPreviewCandidate(nil, false)
			else
				stApi.setPreviewCandidate(item.species, item.fromInventory)
			end
			stApi.clearCounterSpec()
			closeDonorPopover()
			local st = ctx.GetState()
			stApi.refreshOrganSection(st)
			stApi.update3DPreview(st)
			if not item.isEquipped then
				stApi.bounceGraftBtn()
			end
		end)

		return widget
	end

	local function bindDonorRow(w: DonorRowWidget, idx: number, item: DonorItem)
		w.boundIdx = idx
		w.boundItem = item
		w.btn.Name = (if item.fromInventory then "InvDonor_" else "Donor_") .. item.species
		w.btn.Position = UDim2.fromOffset(0, item.yTop)
		PetSimMenuTheme.ApplyCardStyle(w.btn, {
			rarity = item.rarity,
			isSelected = item.isHighlighted,
			cornerRadius = 11,
		})
		stApi.bindMachinePortrait(item.species, w.img, w.fb, w.fbTxt)

		w.titleLbl.TextColor3 = if item.isHighlighted
			then COLORS.TextDark
			elseif item.fromInventory then COLORS.CyanText
			else COLORS.TextDark
		w.titleLbl.Text = item.title

		local deltaText = item.effectFallback
		if not item.isEquipped and donorPopoverSeedKey then
			local cacheKey = donorPopoverSeedKey
				.. "|"
				.. donorPopoverSlot
				.. "|"
				.. item.species
				.. "|"
				.. (if item.fromInventory then "1" else "0")
			local cachedPreview = donorPreviewCache[cacheKey]
			if cachedPreview == nil then
				cachedPreview = previewGraftSafe(
					ctx.GetState(),
					donorPopoverSeedKey,
					donorPopoverSlot,
					item.species,
					item.fromInventory
				) or false
				donorPreviewCache[cacheKey] = cachedPreview
			end
			if typeof(cachedPreview) == "table" and cachedPreview.beforeStats and cachedPreview.afterStats then
				local formatted = formatGraftComparisonRichText(
					cachedPreview.beforeStats,
					cachedPreview.afterStats,
					cachedPreview.unlockedRecipeName,
					item.isHighlighted
				)
				if formatted ~= "" then
					deltaText = formatted
				end
			end
		end
		w.effectLbl.TextColor3 = if item.isHighlighted then SUBTEXT_ON_GOLD else COLORS.TextBody
		w.effectLbl.Text = deltaText

		w.statusLbl.TextColor3 = if item.isHighlighted
			then COLORS.TextDark
			elseif donorPopoverOrganParts < item.costParts then COLORS.RedText
			elseif item.fromInventory then COLORS.GreenText
			else COLORS.OrangeText
		if item.isEquipped and not item.fromInventory then
			w.statusLbl.Text = "✅ Équipé"
		elseif item.isHighlighted and not item.isEquipped then
			w.statusLbl.Text = "👁 Aperçu"
		else
			w.statusLbl.Text = item.costLabel
		end
	end

	local function renderVisibleDonors()
		if not DonorPopoverBackdrop.Visible then
			return
		end
		local canvasY = DonorListScroll.CanvasPosition.Y
		local viewH = math.max(180, DonorListScroll.AbsoluteSize.Y)
		local minY = canvasY - 70
		local maxY = canvasY + viewH + 90
		local needed: { [number]: boolean } = {}
		for idx, item in ipairs(donorItems) do
			if (item.yTop + 54) >= minY and item.yTop <= maxY then
				needed[idx] = true
			end
		end
		for idx, w in pairs(activeDonorRows) do
			if not needed[idx] then
				activeDonorRows[idx] = nil
				w.boundIdx = nil
				w.boundItem = nil
				w.btn.Visible = false
				table.insert(donorRowPool, w)
			end
		end
		for idx in pairs(needed) do
			if not activeDonorRows[idx] then
				local w = acquireDonorRow()
				bindDonorRow(w, idx, donorItems[idx])
				activeDonorRows[idx] = w
			end
		end
	end

	panelTrove:Connect(DonorListScroll:GetPropertyChangedSignal("CanvasPosition"), renderVisibleDonors)
	panelTrove:Connect(DonorListScroll:GetPropertyChangedSignal("AbsoluteSize"), renderVisibleDonors)

	-- Remplit le Pop-over Sélecteur d'Espèce Donneuse virtualisé en thème Pet Sim 99
	local function populateDonorPopover(state: any, preserveScroll: boolean?)
		local cacheKey = tostring(stApi.getSelectedSeedKey() or "")
			.. ":"
			.. tostring(stApi.getSelectedOrganSlot() or "")
		local shouldResetScroll = (preserveScroll ~= true) or (cacheKey ~= donorLastCacheKey)
		local prevScrollY = DonorListScroll.CanvasPosition.Y

		clearGuiChildren(DonorOrganIconHost)
		for idx, w in pairs(activeDonorRows) do
			activeDonorRows[idx] = nil
			w.boundIdx = nil
			w.boundItem = nil
			w.btn.Visible = false
			table.insert(donorRowPool, w)
		end
		table.clear(donorItems)
		if shouldResetScroll then
			table.clear(donorPreviewCache)
			donorLastCacheKey = cacheKey
		end

		if not stApi.getSelectedSeedKey() then
			DonorListScroll.CanvasSize = UDim2.fromOffset(0, 0)
			return
		end

		local pId, _, _, _, organs = resolveSeedMeta(state, stApi.getSelectedSeedKey())
		local normalizedOrgans = getNormalizedOrgans(pId, organs)
		local spec = getRadialSpec(stApi.getSelectedOrganSlot())
		local activeInfo = getOrganUiInfo(stApi.getSelectedOrganSlot())
		local currentEquipped = tostring(normalizedOrgans[stApi.getSelectedOrganSlot()] or pId)
		local eqName = getShortSpeciesName(currentEquipped)

		Skin.CreateIcon("Organs", stApi.getSelectedOrganSlot(), {
			name = "PopoverOrganIcon",
			size = UDim2.fromScale(1, 1),
			position = UDim2.fromScale(0.5, 0.5),
			anchorPoint = Vector2.new(0.5, 0.5),
			zIndex = 38,
			parent = DonorOrganIconHost,
		})

		DonorSlotTitle.Text = string.format("%s — %s (Actuel : %s)", spec.frLabel, tostring(activeInfo.label), eqName)
		DonorSlotSub.Text = string.format("Effet : %s • Choisis une espèce donneuse", tostring(activeInfo.effect))

		local activeFooterSummary = ""
		if stApi.getPreviewCandidate() and stApi.getPreviewCandidate() ~= currentEquipped then
			local selPreview = previewGraftSafe(
				state,
				stApi.getSelectedSeedKey(),
				stApi.getSelectedOrganSlot(),
				stApi.getPreviewCandidate(),
				stApi.getPreviewFromInventory()
			)
			if selPreview and selPreview.beforeStats and selPreview.afterStats then
				activeFooterSummary = string.format(
					"Aperçu %s : %s",
					getShortSpeciesName(stApi.getPreviewCandidate()),
					formatGraftComparisonRichText(
						selPreview.beforeStats,
						selPreview.afterStats,
						selPreview.unlockedRecipeName,
						false
					)
				)
			end
		end
		DonorPreviewFooterLabel.Text = if activeFooterSummary ~= ""
			then activeFooterSummary
			else string.format(
				"%s actuel : %s • Clique une espèce pour prévisualiser l'impact réel",
				tostring(activeInfo.label),
				eqName
			)

		local plantOrder = UIHelpers.getPlantOrder(ctx.GameConfig)
		local organParts = if typeof(state) == "table" and typeof(state.organParts) == "number"
			then math.max(0, math.floor(state.organParts))
			else 0
		local vouchers = getDnaVoucherCount(state)
		donorPopoverOrganParts = organParts
		donorPopoverSeedKey = stApi.getSelectedSeedKey()
		donorPopoverSlot = stApi.getSelectedOrganSlot()

		local costStdInfo = if typeof(ctx.GeneticsSystem) == "table"
				and typeof(ctx.GeneticsSystem.GetOrganGraftCost) == "function"
			then ctx.GeneticsSystem.GetOrganGraftCost(stApi.getSelectedOrganSlot(), currentEquipped, false)
			else { cash = 65, organParts = 1 }
		local rawStdCash = tonumber(costStdInfo.cash) or 65
		local effStdCash = if vouchers > 0 then math.max(1, math.floor(rawStdCash * 0.5)) else rawStdCash
		local costStdParts = math.max(0, math.floor(tonumber(costStdInfo.organParts) or 0))
		local voucherSuffix = if vouchers > 0 then " (-50%)" else ""
		local costStdLabel = if costStdParts > 0
			then string.format("%d $ + %d ⚙%s", effStdCash, costStdParts, voucherSuffix)
			else string.format("%d $%s", effStdCash, voucherSuffix)

		local yCursor = 0
		for _, candSpecies in ipairs(plantOrder) do
			if UIHelpers.isPlantUnlocked(state, candSpecies) then
				local candDef = UIHelpers.getPlantDef(ctx.GameConfig, candSpecies)
				local candName = if candDef and candDef.name then tostring(candDef.name) else candSpecies
				local candTag = if candDef and candDef.shortTag then tostring(candDef.shortTag) else "PLANTE"
				local candRarity = if candDef
						and type(candDef.rarity) == "string"
						and candDef.rarity ~= ""
					then candDef.rarity
					else "Commun"
				local isEquipped = (candSpecies == currentEquipped)
				local isPreview = (candSpecies == stApi.getPreviewCandidate()) and not stApi.getPreviewFromInventory()
				table.insert(donorItems, {
					species = candSpecies,
					title = string.format("%s  [%s]", candName, candTag),
					rarity = candRarity,
					isEquipped = isEquipped,
					isHighlighted = isPreview or isEquipped,
					fromInventory = false,
					costLabel = costStdLabel,
					costParts = costStdParts,
					effectFallback = if isEquipped
						then ("Organe actuellement équipé • " .. tostring(activeInfo.effect))
						else tostring(activeInfo.effect),
					yTop = yCursor,
				})
				yCursor += 60
			end
		end

		local inv = if typeof(state) == "table" and typeof(state.organInventory) == "table"
			then state.organInventory
			else nil
		if inv then
			local invCostInfo = if typeof(ctx.GeneticsSystem) == "table"
					and typeof(ctx.GeneticsSystem.GetOrganGraftCost) == "function"
				then ctx.GeneticsSystem.GetOrganGraftCost(stApi.getSelectedOrganSlot(), currentEquipped, true)
				else { cash = 30, organParts = 0 }
			local rawInvCash = tonumber(invCostInfo.cash) or 30
			local effInvCash = if vouchers > 0 then math.max(1, math.floor(rawInvCash * 0.5)) else rawInvCash
			local invCostParts = math.max(0, math.floor(tonumber(invCostInfo.organParts) or 0))
			local invCostLabel = if invCostParts > 0
				then string.format("%d $ + %d ⚙%s", effInvCash, invCostParts, voucherSuffix)
				else string.format("%d $ (Stock)%s", effInvCash, voucherSuffix)

			for invKey, qty in pairs(inv) do
				local countNum = tonumber(qty) or 0
				if countNum > 0 then
					local slotPrefix, speciesSuffix = string.match(tostring(invKey), "^([^:]+):(.+)$")
					local matchedSlot = (slotPrefix == stApi.getSelectedOrganSlot()) or (slotPrefix == nil)
					local targetSp = speciesSuffix or tostring(invKey)
					if matchedSlot then
						local isInvPreview = (stApi.getPreviewCandidate() == targetSp)
							and stApi.getPreviewFromInventory()
						local invDef = UIHelpers.getPlantDef(ctx.GameConfig, targetSp)
						local invRarity = if invDef
								and type(invDef.rarity) == "string"
								and invDef.rarity ~= ""
							then invDef.rarity
							else "Rare"
						table.insert(donorItems, {
							species = targetSp,
							title = string.format("Stock Bio-Lab : %s (x%d)", getShortSpeciesName(targetSp), countNum),
							rarity = invRarity,
							isEquipped = false,
							isHighlighted = isInvPreview,
							fromInventory = true,
							costLabel = invCostLabel,
							costParts = invCostParts,
							effectFallback = tostring(activeInfo.effect),
							yTop = yCursor,
						})
						yCursor += 60
					end
				end
			end
		end

		DonorListScroll.CanvasSize = UDim2.fromOffset(0, math.max(0, yCursor))
		if shouldResetScroll then
			DonorListScroll.CanvasPosition = Vector2.zero
		else
			local maxScrollY = math.max(0, yCursor - DonorListScroll.AbsoluteWindowSize.Y)
			DonorListScroll.CanvasPosition = Vector2.new(0, math.clamp(prevScrollY, 0, maxScrollY))
		end
		renderVisibleDonors()
	end

	return {
		Backdrop = DonorPopoverBackdrop,
		Panel = DonorPopoverPanel,
		Constraint = DonorPopoverConstraint,
		ListScroll = DonorListScroll,
		PreviewFooterLabel = DonorPreviewFooterLabel,
		Open = openDonorPopover,
		Close = closeDonorPopover,
		Populate = populateDonorPopover,
		RenderVisible = renderVisibleDonors,
		RefreshOrganPartsTint = function(organParts: number)
			donorPopoverOrganParts = organParts
			for idx, w in pairs(activeDonorRows) do
				local item = donorItems[idx]
				if item then
					w.statusLbl.TextColor3 = if item.isHighlighted
						then COLORS.TextDark
						elseif donorPopoverOrganParts < item.costParts then COLORS.RedText
						elseif item.fromInventory then COLORS.GreenText
						else COLORS.OrangeText
				end
			end
		end,
		RebindVisibleRows = function()
			for idx, w in pairs(activeDonorRows) do
				if donorItems[idx] then
					bindDonorRow(w, idx, donorItems[idx])
				end
			end
		end,
		ClearCache = function()
			donorLastCacheKey = ""
			table.clear(donorPreviewCache)
		end,
	}
end

return MachineUIDonorPopover

--!strict
--[[
	================================================================================
	LeaderboardUI.luau — Interface Classements Serveur, Amis & Global (Étape 20)
	================================================================================
	NOTE : Ce nouveau fichier inclut des commentaires explicatifs en français
	pour décrire son fonctionnement et faciliter sa lecture.

	Rôle du module :
	  - Afficher le panneau modal `LeaderboardPanel` avec 3 onglets :
	      1. 🌐 Serveur (classement en temps réel des 20 joueurs de la session)
	      2. 🏆 Global Vagues (Top 10 mondial ou repli serveur en Studio)
	      3. 💰 Global Richesse (Top 10 mondial ou repli serveur en Studio)
	  - Offrir un bouton filtre `👥 Amis` pour ne garder que ses amis Roblox.
	  - Synchroniser automatiquement via `RequestLeaderboard` / `LeaderboardUpdate`.
	================================================================================
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SharedFolder = ReplicatedStorage:WaitForChild("Shared")
local Trove: any = (require :: any)(SharedFolder:WaitForChild("Trove"))
local PetSimMenuTheme: any = (require :: any)(script.Parent:WaitForChild("PetSimMenuTheme"))
local AudioManager = (require :: any)(script.Parent:WaitForChild("AudioManager"))

export type LeaderboardUIContext = {
	ScreenGui: ScreenGui,
	UIHelpers: any,
	Remotes: {
		RequestLeaderboard: RemoteEvent?,
		LeaderboardUpdate: RemoteEvent?,
	},
	OnClose: (() -> ())?,
}

local LeaderboardUI = {}

function LeaderboardUI.Init(ctx: LeaderboardUIContext)
	local ScreenGui = ctx.ScreenGui
	local UIHelpers = ctx.UIHelpers
	local ThemePalette = PetSimMenuTheme.GetPalette()
	local _ = UIHelpers.COLORS

	local uiTrove = Trove.new()
	local currentTab: "server" | "globalWave" | "globalCash" = "server"
	local friendsOnly = false
	local latestPayload: { [string]: any }? = nil

	-- Panneau principal Pet Sim 99 Mobile-first (Scale + UISizeConstraint)
	local Panel = Instance.new("Frame")
	Panel.Name = "LeaderboardPanel"
	Panel.AnchorPoint = Vector2.new(0.5, 0.5)
	Panel.Position = UDim2.fromScale(0.5, 0.5)
	Panel.Size = UDim2.fromScale(0.72, 0.70)
	Panel.BackgroundColor3 = ThemePalette.WindowTop
	Panel.BackgroundTransparency = 0
	Panel.ClipsDescendants = false
	Panel.Visible = false
	Panel.ZIndex = 32
	Panel.Parent = ScreenGui
	PetSimMenuTheme.ApplyPanelFrame(Panel, { isCompact = false, cornerRadius = 18, strokeThickness = 3.5 })

	local panelConstraint = Instance.new("UISizeConstraint")
	panelConstraint.MinSize = Vector2.new(320, 260)
	panelConstraint.MaxSize = Vector2.new(700, 500)
	panelConstraint.Parent = Panel

	-- Ruban titre bombé « Gold » centré en haut
	local HeaderRibbon = Instance.new("Frame")
	HeaderRibbon.Name = "HeaderRibbon"
	HeaderRibbon.AnchorPoint = Vector2.new(0.5, 0)
	HeaderRibbon.Position = UDim2.new(0.5, 0, 0, -6)
	HeaderRibbon.Size = UDim2.new(0.46, 0, 0, 46)
	HeaderRibbon.ZIndex = 35
	HeaderRibbon.Parent = Panel

	local HeaderSizeConstraint = Instance.new("UISizeConstraint")
	HeaderSizeConstraint.MinSize = Vector2.new(180, 38)
	HeaderSizeConstraint.MaxSize = Vector2.new(320, 48)
	HeaderSizeConstraint.Parent = HeaderRibbon

	local HeaderTitle = Instance.new("TextLabel")
	HeaderTitle.Name = "HeaderTitle"
	HeaderTitle.BackgroundTransparency = 1
	HeaderTitle.AnchorPoint = Vector2.new(0.5, 0.5)
	HeaderTitle.Position = UDim2.fromScale(0.5, 0.5)
	HeaderTitle.Size = UDim2.fromScale(0.86, 0.70)
	HeaderTitle.Font = Enum.Font.GothamBlack
	HeaderTitle.TextScaled = true
	HeaderTitle.TextXAlignment = Enum.TextXAlignment.Center
	HeaderTitle.TextColor3 = ThemePalette.TextDark
	HeaderTitle.Text = "CLASSEMENTS"
	HeaderTitle.ZIndex = 37
	HeaderTitle.Parent = HeaderRibbon
	PetSimMenuTheme.ApplyHeaderRibbon(HeaderRibbon, HeaderTitle, "Gold", {
		isCompact = false,
		attachLeaves = true,
		minTextSize = 13,
		maxTextSize = 21,
	})

	local CloseButton = Instance.new("TextButton")
	CloseButton.Name = "CloseButton"
	CloseButton.AnchorPoint = Vector2.new(1, 0)
	CloseButton.Position = UDim2.new(1, -14, 0, 12)
	CloseButton.Size = UDim2.fromOffset(40, 40)
	CloseButton.ZIndex = 37
	CloseButton.Parent = Panel
	PetSimMenuTheme.ApplyCloseButton(CloseButton, false)

	local WorkspaceSvc = game:GetService("Workspace")
	local function applyResponsiveLeaderboardLayout()
		local cam = WorkspaceSvc.CurrentCamera
		local vpY = if cam and cam.ViewportSize.Y > 0 then cam.ViewportSize.Y else ScreenGui.AbsoluteSize.Y
		local isUltraCompact = vpY > 0 and vpY < 390
		local isCompact = vpY > 0 and vpY < 450
		local isLargeDesktop = vpY >= 1300
		if isLargeDesktop then
			panelConstraint.MaxSize = Vector2.new(920, 660)
		elseif isCompact then
			panelConstraint.MaxSize = Vector2.new(700, 340)
		else
			panelConstraint.MaxSize = Vector2.new(700, 500)
		end
		local closeSz = if isUltraCompact then 36 elseif isCompact then 44 else 40
		CloseButton.Size = UDim2.fromOffset(closeSz, closeSz)
	end
	applyResponsiveLeaderboardLayout()
	uiTrove:Connect(ScreenGui:GetPropertyChangedSignal("AbsoluteSize"), applyResponsiveLeaderboardLayout)
	local camInitLb = WorkspaceSvc.CurrentCamera
	if camInitLb then
		uiTrove:Connect(camInitLb:GetPropertyChangedSignal("ViewportSize"), applyResponsiveLeaderboardLayout)
	end

	local BodyContent = Instance.new("Frame")
	BodyContent.Name = "Content"
	BodyContent.BackgroundTransparency = 1
	BodyContent.Position = UDim2.fromOffset(18, 52)
	BodyContent.Size = UDim2.new(1, -36, 1, -66)
	BodyContent.ZIndex = 33
	BodyContent.Parent = Panel

	-- Barre d'onglets + Filtre Amis
	local TabsBar = Instance.new("Frame")
	TabsBar.Name = "TabsBar"
	TabsBar.BackgroundTransparency = 1
	TabsBar.Position = UDim2.fromOffset(0, 0)
	TabsBar.Size = UDim2.new(1, 0, 0, 36)
	TabsBar.ZIndex = 33
	TabsBar.Parent = BodyContent

	local TabsLayout = Instance.new("UIListLayout")
	TabsLayout.FillDirection = Enum.FillDirection.Horizontal
	TabsLayout.SortOrder = Enum.SortOrder.LayoutOrder
	TabsLayout.Padding = UDim.new(0, 6)
	TabsLayout.Parent = TabsBar

	local function createTabBtn(name: string, order: number, text: string): TextButton
		local btn = Instance.new("TextButton")
		btn.Name = name
		btn.LayoutOrder = order
		btn.Size = UDim2.new(0.25, -5, 1, 0)
		btn.AutoButtonColor = false
		btn.Font = Enum.Font.GothamBlack
		btn.TextScaled = true
		btn.Text = text
		btn.ZIndex = 34
		btn.Parent = TabsBar
		PetSimMenuTheme.ApplyChunkyButton(btn, "InactiveTab", {
			text = text,
			cornerRadius = 10,
			strokeThickness = 2.0,
			enableBounce = true,
			minTextSize = 9,
			maxTextSize = 13,
		})
		return btn
	end

	local ServerTabBtn = createTabBtn("ServerTabBtn", 1, "Serveur")
	local GlobalWaveTabBtn = createTabBtn("GlobalWaveTabBtn", 2, "Vagues")
	local GlobalCashTabBtn = createTabBtn("GlobalCashTabBtn", 3, "Richesse")
	local FriendsFilterBtn = createTabBtn("FriendsFilterBtn", 4, "Amis : OFF")

	local StatusInfoLabel = Instance.new("TextLabel")
	StatusInfoLabel.Name = "StatusInfoLabel"
	StatusInfoLabel.BackgroundTransparency = 1
	StatusInfoLabel.Position = UDim2.fromOffset(2, 42)
	StatusInfoLabel.Size = UDim2.new(1, -4, 0, 18)
	StatusInfoLabel.Font = Enum.Font.GothamBold
	StatusInfoLabel.TextSize = 11
	StatusInfoLabel.TextXAlignment = Enum.TextXAlignment.Left
	StatusInfoLabel.TextColor3 = ThemePalette.TextMuted
	StatusInfoLabel.Text = "Chargement du classement..."
	StatusInfoLabel.ZIndex = 33
	StatusInfoLabel.Parent = BodyContent

	local ListTray = Instance.new("Frame")
	ListTray.Name = "ListTray"
	ListTray.Position = UDim2.fromOffset(0, 64)
	ListTray.Size = UDim2.new(1, 0, 1, -64)
	ListTray.ZIndex = 33
	ListTray.Parent = BodyContent
	PetSimMenuTheme.ApplyInsetTray(ListTray, { cornerRadius = 14, strokeThickness = 2.2 })

	local ListScroll = Instance.new("ScrollingFrame")
	ListScroll.Name = "ListScroll"
	ListScroll.Position = UDim2.fromOffset(4, 4)
	ListScroll.Size = UDim2.new(1, -8, 1, -8)
	ListScroll.BackgroundTransparency = 1
	ListScroll.BorderSizePixel = 0
	ListScroll.ScrollBarThickness = 5
	ListScroll.ScrollBarImageColor3 = ThemePalette.InsetBorder
	ListScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	ListScroll.CanvasSize = UDim2.fromOffset(0, 0)
	ListScroll.ZIndex = 34
	ListScroll.Parent = ListTray
	UIHelpers.addPadding(ListScroll, 6, 8, 6, 8)

	local ListLayout = Instance.new("UIListLayout")
	ListLayout.SortOrder = Enum.SortOrder.LayoutOrder
	ListLayout.Padding = UDim.new(0, 6)
	ListLayout.Parent = ListScroll

	local function updateTabVisuals()
		PetSimMenuTheme.ApplyChunkyButton(ServerTabBtn, if currentTab == "server" then "Gold" else "InactiveTab", {
			text = "Serveur",
			cornerRadius = 10,
			strokeThickness = if currentTab == "server" then 2.4 else 2.0,
			enableBounce = true,
			minTextSize = 9,
			maxTextSize = 13,
		})
		PetSimMenuTheme.ApplyChunkyButton(
			GlobalWaveTabBtn,
			if currentTab == "globalWave" then "Gold" else "InactiveTab",
			{
				text = "Vagues",
				cornerRadius = 10,
				strokeThickness = if currentTab == "globalWave" then 2.4 else 2.0,
				enableBounce = true,
				minTextSize = 9,
				maxTextSize = 13,
			}
		)
		PetSimMenuTheme.ApplyChunkyButton(
			GlobalCashTabBtn,
			if currentTab == "globalCash" then "Gold" else "InactiveTab",
			{
				text = "Richesse",
				cornerRadius = 10,
				strokeThickness = if currentTab == "globalCash" then 2.4 else 2.0,
				enableBounce = true,
				minTextSize = 9,
				maxTextSize = 13,
			}
		)
		PetSimMenuTheme.ApplyChunkyButton(FriendsFilterBtn, if friendsOnly then "Cyan" else "InactiveTab", {
			text = if friendsOnly then "Amis : ON" else "Amis : OFF",
			cornerRadius = 10,
			strokeThickness = if friendsOnly then 2.4 else 2.0,
			enableBounce = true,
			minTextSize = 9,
			maxTextSize = 13,
		})
	end

	local function renderRows()
		updateTabVisuals()
		for _, child in ipairs(ListScroll:GetChildren()) do
			if child:IsA("GuiObject") then
				child:Destroy()
			end
		end

		if not latestPayload then
			StatusInfoLabel.Text = "Synchronisation en cours avec le serveur..."
			return
		end

		local sourceList: { any } = if currentTab == "globalWave"
			then (latestPayload.globalWave or {})
			elseif currentTab == "globalCash" then (latestPayload.globalCash or {})
			else (latestPayload.server or {})

		local filtered: { any } = {}
		for _, item in ipairs(sourceList) do
			if not friendsOnly or item.isFriend == true then
				table.insert(filtered, item)
			end
		end

		local studioNote = if latestPayload.studioFallback and currentTab ~= "server"
			then " (Repli live Studio : DataStore API désactivé)"
			else ""
		StatusInfoLabel.Text = string.format("%d entrée(s) affichée(s)%s", #filtered, studioNote)

		if #filtered == 0 then
			local emptyLbl = Instance.new("TextLabel")
			emptyLbl.Size = UDim2.new(1, 0, 0, 44)
			emptyLbl.BackgroundTransparency = 1
			emptyLbl.Font = Enum.Font.GothamBold
			emptyLbl.TextSize = 13
			emptyLbl.TextColor3 = ThemePalette.TextMuted
			emptyLbl.Text = if friendsOnly
				then "Aucun ami connecté dans ce classement."
				else "Aucune donnée disponible."
			emptyLbl.ZIndex = 34
			emptyLbl.Parent = ListScroll
			return
		end

		for i, entry in ipairs(filtered) do
			local rank = tonumber(entry.rank) or i
			local rankColor = if rank == 1
				then ThemePalette.OrangeText
				elseif rank == 2 then Color3.fromRGB(96, 122, 154)
				elseif rank == 3 then Color3.fromRGB(168, 92, 36)
				else ThemePalette.TextMuted
			local rowAccent = if rank == 1
				then ThemePalette.SelectedBorder
				elseif rank == 2 then Color3.fromRGB(142, 166, 196)
				elseif rank == 3 then Color3.fromRGB(205, 128, 68)
				else nil

			local row = Instance.new("Frame")
			row.Name = "RankRow_" .. tostring(i)
			row.LayoutOrder = i
			row.Size = UDim2.new(1, 0, 0, 40)
			row.ZIndex = 35
			row.Parent = ListScroll
			PetSimMenuTheme.ApplyCardStyle(row, {
				isSelected = rank == 1,
				accentColor = if rank ~= 1 then rowAccent else nil,
				cornerRadius = 11,
				strokeThickness = if rank <= 3 then 2.6 else 2.0,
				showSparkles = false,
			})

			local rowContent = Instance.new("Frame")
			rowContent.Name = "Content"
			rowContent.BackgroundTransparency = 1
			rowContent.Size = UDim2.fromScale(1, 1)
			rowContent.ZIndex = 36
			rowContent.Parent = row
			UIHelpers.addPadding(rowContent, 4, 12, 4, 12)

			local rankLbl = Instance.new("TextLabel")
			rankLbl.BackgroundTransparency = 1
			rankLbl.Size = UDim2.new(0, 42, 1, 0)
			rankLbl.Font = Enum.Font.GothamBlack
			rankLbl.TextSize = 14
			rankLbl.TextXAlignment = Enum.TextXAlignment.Left
			rankLbl.TextColor3 = rankColor
			rankLbl.Text = "#" .. tostring(rank)
			rankLbl.ZIndex = 37
			rankLbl.Parent = rowContent

			local friendTag = if entry.isFriend then " (Ami)" else ""
			local nameLbl = Instance.new("TextLabel")
			nameLbl.BackgroundTransparency = 1
			nameLbl.Position = UDim2.fromOffset(44, 0)
			nameLbl.Size = UDim2.new(0.55, -44, 1, 0)
			nameLbl.Font = Enum.Font.GothamBlack
			nameLbl.TextSize = 13
			nameLbl.TextXAlignment = Enum.TextXAlignment.Left
			nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
			nameLbl.TextColor3 = ThemePalette.TextDark
			nameLbl.Text = tostring(entry.name or "Jardinier") .. friendTag
			nameLbl.ZIndex = 37
			nameLbl.Parent = rowContent

			local scoreText: string
			if currentTab == "globalCash" then
				scoreText = UIHelpers.formatCash(tonumber(entry.cash) or 0)
			elseif currentTab == "globalWave" then
				scoreText = string.format("Vague %d", tonumber(entry.bestWave) or 0)
			else
				scoreText = string.format(
					"V.%d  |  %s",
					tonumber(entry.bestWave) or 0,
					UIHelpers.formatCash(tonumber(entry.cash) or 0)
				)
			end

			local scoreLbl = Instance.new("TextLabel")
			scoreLbl.BackgroundTransparency = 1
			scoreLbl.Position = UDim2.fromScale(0.55, 0)
			scoreLbl.Size = UDim2.fromScale(0.45, 1)
			scoreLbl.Font = Enum.Font.GothamBlack
			scoreLbl.TextSize = 12
			scoreLbl.TextXAlignment = Enum.TextXAlignment.Right
			scoreLbl.TextColor3 = if currentTab == "globalCash" then ThemePalette.OrangeText else ThemePalette.GreenText
			scoreLbl.Text = scoreText
			scoreLbl.ZIndex = 37
			scoreLbl.Parent = rowContent
		end
	end

	local function refresh()
		renderRows()
		if ctx.Remotes and ctx.Remotes.RequestLeaderboard then
			ctx.Remotes.RequestLeaderboard:FireServer()
		end
	end

	uiTrove:Connect(ServerTabBtn.MouseButton1Click, function()
		AudioManager.PlayUI("Tab")
		currentTab = "server"
		renderRows()
	end)
	uiTrove:Connect(GlobalWaveTabBtn.MouseButton1Click, function()
		AudioManager.PlayUI("Tab")
		currentTab = "globalWave"
		renderRows()
	end)
	uiTrove:Connect(GlobalCashTabBtn.MouseButton1Click, function()
		AudioManager.PlayUI("Tab")
		currentTab = "globalCash"
		renderRows()
	end)
	uiTrove:Connect(FriendsFilterBtn.MouseButton1Click, function()
		AudioManager.PlayUI("Click")
		friendsOnly = not friendsOnly
		renderRows()
	end)
	uiTrove:Connect(CloseButton.MouseButton1Click, function()
		AudioManager.PlayUI("Close")
		if ctx.OnClose then
			ctx.OnClose()
		else
			Panel.Visible = false
		end
	end)

	if ctx.Remotes and ctx.Remotes.LeaderboardUpdate then
		uiTrove:Connect(ctx.Remotes.LeaderboardUpdate.OnClientEvent, function(payload: any)
			if typeof(payload) == "table" then
				latestPayload = payload
				if Panel.Visible then
					renderRows()
				end
			end
		end)
	end

	uiTrove:Connect(Panel.Destroying, function()
		uiTrove:Destroy()
	end)

	updateTabVisuals()

	return {
		Panel = Panel,
		Refresh = refresh,
		ApplyData = function(payload: any)
			if typeof(payload) == "table" then
				latestPayload = payload
				if Panel.Visible then
					renderRows()
				end
			end
		end,
		Destroy = function()
			uiTrove:Destroy()
		end,
	}
end

return LeaderboardUI

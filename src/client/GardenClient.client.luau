--!strict
--[[
	GardenClient.client.luau
	Orchestrateur client léger pour Brainrot Garden :
	- Charge les modules dans StarterPlayerScripts/Modules/
	- Délègue le HUD permanent (TopBar, Colonne Gauche, Tiroir Menu, Hotbar filtrable,
	  SeedInfoCard) à `HudLayoutController.luau`
	- Gère currentState, GameStateUpdate, panneaux modaux, raccourcis clavier & ProximityPrompts
]]

-- Services
local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local Workspace = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui

pcall(function()
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
	-- Masque la liste par défaut Roblox en haut à droite (le jeu possède son propre panneau 🏆 Top
	-- et libère ainsi l'angle supérieur droit pour le bouton ☰ Menu et son tiroir Pop-Arcade)
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)
end)

-- Modules partagés & modules client
local SharedFolder = ReplicatedStorage:WaitForChild("Shared")
local GameConfig: any = (require :: any)(SharedFolder:WaitForChild("GameConfig"))
local GeneticsSystem: any = (require :: any)(SharedFolder:WaitForChild("GeneticsSystem"))
local UIThemeAssets: any = (require :: any)(SharedFolder:WaitForChild("UIThemeAssets"))
local VFXAssets: any = (require :: any)(SharedFolder:WaitForChild("VFXAssets"))
local JuiceConfig: any = (require :: any)(SharedFolder:WaitForChild("JuiceConfig"))

local ClientModules = script.Parent:WaitForChild("Modules")
local UIHelpers: any = (require :: any)(ClientModules:WaitForChild("UIHelpers"))
local UISkinHelper: any = (require :: any)(ClientModules:WaitForChild("UISkinHelper"))
local PetSimMenuTheme: any = (require :: any)(ClientModules:WaitForChild("PetSimMenuTheme"))
local HudLayoutController: any = (require :: any)(ClientModules:WaitForChild("HudLayoutController"))
local VisualFXController: any = (require :: any)(ClientModules:WaitForChild("VisualFXController"))
local VFXManager: any = (require :: any)(ClientModules:WaitForChild("VFXManager"))
local ShopUI: any = (require :: any)(ClientModules:WaitForChild("ShopUI"))
local MachineUI: any = (require :: any)(ClientModules:WaitForChild("MachineUI"))
local CodexUI: any = (require :: any)(ClientModules:WaitForChild("CodexUI"))
local QuestsUI: any = (require :: any)(ClientModules:WaitForChild("QuestsUI"))
local RetentionUI: any = (require :: any)(ClientModules:WaitForChild("RetentionUI"))
local PlantInspectUI: any = (require :: any)(ClientModules:WaitForChild("PlantInspectUI"))
local WavePreviewUI: any = (require :: any)(ClientModules:WaitForChild("WavePreviewUI"))
local BossUI: any = (require :: any)(ClientModules:WaitForChild("BossUI"))
local LeaderboardUI: any = (require :: any)(ClientModules:WaitForChild("LeaderboardUI"))
local GameOverUI: any = (require :: any)(ClientModules:WaitForChild("GameOverUI"))
local WeatherVisuals: any = (require :: any)(ClientModules:WaitForChild("WeatherVisuals"))
local StealSeedUI: any = (require :: any)(ClientModules:WaitForChild("StealSeedUI"))
local PlotInteraction: any = (require :: any)(ClientModules:WaitForChild("PlotInteraction"))
local PlantAnimationController: any = (require :: any)(ClientModules:WaitForChild("PlantAnimationController"))
local ZombieAnimationController: any = (require :: any)(ClientModules:WaitForChild("ZombieAnimationController"))
local PlotDistanceCuller: any = (require :: any)(ClientModules:WaitForChild("PlotDistanceCuller"))
local TutorialController: any = (require :: any)(ClientModules:WaitForChild("TutorialController"))
local AudioManager: any = (require :: any)(ClientModules:WaitForChild("AudioManager"))
local SettingsUI: any = (require :: any)(ClientModules:WaitForChild("SettingsUI"))
local JuiceSwitcherUI: any = (require :: any)(ClientModules:WaitForChild("JuiceSwitcherUI"))
local ClientUIStore: any = (require :: any)(ClientModules:WaitForChild("ClientUIStore"))
local VideComboHud: any = (require :: any)(ClientModules:WaitForChild("VideComboHud"))
local DevInspectorUI: any = (require :: any)(ClientModules:WaitForChild("DevInspectorUI"))
local VFXCore: any = (require :: any)(ClientModules:WaitForChild("VFXCore"))

local COLORS = UIHelpers.COLORS

-- Préchargement unique et dédupliqué (non-bloquant) des PNG RGBA UI & VFX
task.spawn(function()
	pcall(function()
		local seenIds: { [string]: boolean } = {}
		local allIds: { string } = {}
		local function pushUnique(idList: { string }?)
			if type(idList) ~= "table" then
				return
			end
			for _, id in ipairs(idList) do
				if type(id) == "string" and id ~= "" and not seenIds[id] then
					seenIds[id] = true
					table.insert(allIds, id)
				end
			end
		end
		if UIThemeAssets and UIThemeAssets.GetAllAssetIds then
			pushUnique(UIThemeAssets.GetAllAssetIds())
		end
		if VFXAssets and VFXAssets.GetAllAssetIds then
			pushUnique(VFXAssets.GetAllAssetIds())
		end
		if #allIds > 0 then
			ContentProvider:PreloadAsync(allIds)
		end
	end)
end)

type GameState = {
	plotId: number?,
	cash: number?,
	organParts: number?,
	organInventory: { [string]: number }?,
	zombieDna: number?,
	rebirthCount: number?,
	rebirthMultiplier: number?,
	houseHp: number?,
	maxHouseHp: number?,
	wave: number?,
	currentWave: number?,
	bestWave: number?,
	waveActive: boolean?,
	inWave: boolean?,
	gameOver: boolean?,
	defeatInfo: any?,
	activeMutation: any?,
	activeMutations: any?,
	nextWavePreview: { [string]: any }?,
	autoWaveEnabled: boolean?,
	autoWaveUnlocked: boolean?,
	bossBar: { [string]: any }?,
	bossChest: { [string]: any }?,
	parcelTier: number?,
	unlockedParcelTier: number?,
	unlockedTier: number?,
	unlockedPlants: { any }?,
	customSeeds: { [string]: any }?,
	pendingSeedLoot: { any }?,
	discoveredRecipes: { [string]: boolean }?,
	maxCustomSeeds: number?,
	maxPendingLoot: number?,
	geneBank: { any }?,
	inventory: { fertilizer: number }?,
	tools: { [string]: boolean }?,
	quests: any?,
	retention: any?,
	tutorial: any?,
	codex: any?,
	settings: { [string]: any }?,
	shopCycleId: number?,
	shopNextRestockTime: number?,
	shopRestockRemaining: number?,
	shopOffers: { any }?,
	seedCooldowns: { [string]: number }?,
	freeMovesRemaining: number?,
	juiceGauge: number?,
	weedProgress: { [string]: any }?,
	tiles: { [any]: any }?,
	grid: { [any]: any }?,
}

-- Remotes
local RemotesFolder = ReplicatedStorage:WaitForChild("Remotes")

local function getRemote(name: string, waitSeconds: number?): RemoteEvent?
	local found = RemotesFolder:FindFirstChild(name)
	if not found and waitSeconds and waitSeconds > 0 then
		found = RemotesFolder:WaitForChild(name, waitSeconds)
	end
	if found and found:IsA("RemoteEvent") then
		return found
	end
	return nil
end

local function getFirstRemote(names: { string }, waitSeconds: number?): RemoteEvent?
	for _, name in ipairs(names) do
		local found = RemotesFolder:FindFirstChild(name)
		if found and found:IsA("RemoteEvent") then
			return found
		end
	end
	if waitSeconds and waitSeconds > 0 then
		local primary = RemotesFolder:WaitForChild(names[1], waitSeconds)
		if primary and primary:IsA("RemoteEvent") then
			return primary
		end
	end
	return nil
end

local restartPlotRemote = getFirstRemote({ "RestartPlot", "RestartGame", "ResetGame", "RestartWave" }, 2)

local Remotes: { [string]: any } = {
	GameStateUpdate = getRemote("GameStateUpdate", 10),
	VisualFX = getRemote("VisualFX", 10),
	PlantSeed = getRemote("PlantSeed", 5),
	MovePlant = getRemote("MovePlant", 5),
	TriggerJuiceBoost = getRemote("TriggerJuiceBoost", 5),
	HarvestPlot = getRemote("HarvestPlot", 5),
	UprootPlant = getRemote("UprootPlant", 5),
	BuyParcelTier = getRemote("BuyParcelTier", 5),
	UnlockPlant = getRemote("UnlockPlant", 5),
	BuyShopOffer = getRemote("BuyShopOffer", 5),
	UseGardenTool = getRemote("UseGardenTool", 5),
	ClaimQuestReward = getRemote("ClaimQuestReward", 5),
	ClaimDailyLogin = getRemote("ClaimDailyLogin", 5),
	TriggerRebirth = getRemote("TriggerRebirth", 5),
	ClaimOfflineHarvest = getRemote("ClaimOfflineHarvest", 5),
	MutateGene = getRemote("MutateGene", 5),
	ExtractGene = getRemote("ExtractGene", 5),
	HybridizeSeeds = getRemote("HybridizeSeeds", 5),
	GraftOrgan = getRemote("GraftOrgan", 5),
	ManageCustomSeed = getRemote("ManageCustomSeed", 5),
	InspectPlant = getRemote("InspectPlant", 5),
	UpgradePlacedPlant = getRemote("UpgradePlacedPlant", 5),
	StartWave = getFirstRemote({ "StartWave", "LaunchWave", "BeginWave" }, 3),
	RestartGame = restartPlotRemote,
	RestartPlot = restartPlotRemote,
	ClaimBossChest = getRemote("ClaimBossChest", 5),
	ToggleAutoWave = getRemote("ToggleAutoWave", 5),
	RequestLeaderboard = getRemote("RequestLeaderboard", 5),
	LeaderboardUpdate = getRemote("LeaderboardUpdate", 5),
	StealArenaAction = getRemote("StealArenaAction", 5),
	TeleportRequest = getRemote("TeleportRequest", 3),
	TutorialAction = getRemote("TutorialAction", 5),
	UpdateSettings = getRemote("UpdateSettings", 5),
	PlantAnimAction = (function(): BaseRemoteEvent?
		local found = RemotesFolder:FindFirstChild("PlantAnimAction")
		if not found then
			found = RemotesFolder:WaitForChild("PlantAnimAction", 5)
		end
		if found and found:IsA("BaseRemoteEvent") then
			return found
		end
		return nil
	end)(),
	CombatVFXBatch = (function(): BaseRemoteEvent?
		local found = RemotesFolder:FindFirstChild("CombatVFXBatch")
		if not found then
			found = RemotesFolder:WaitForChild("CombatVFXBatch", 5)
		end
		if found and found:IsA("BaseRemoteEvent") then
			return found
		end
		return nil
	end)(),
}

local function getStarterPlants(): { string }
	if typeof(GameConfig) == "table" then
		if typeof(GameConfig.STARTER_PLANT_IDS) == "table" then
			return GameConfig.STARTER_PLANT_IDS :: { string }
		end
		if typeof(GameConfig.STARTER_PLANTS) == "table" then
			return GameConfig.STARTER_PLANTS :: { string }
		end
		if typeof(GameConfig.PLANT_ORDER) == "table" and #(GameConfig.PLANT_ORDER :: { string }) >= 2 then
			local order = GameConfig.PLANT_ORDER :: { string }
			return { order[1], order[2] }
		end
	end
	return { "TournesolSkibidi", "PistoSigma" }
end

-- État client
local currentState: GameState = {
	cash = 75,
	organParts = 2,
	rebirthCount = 0,
	houseHp = 5,
	maxHouseHp = 5,
	wave = 0,
	parcelTier = 1,
	unlockedPlants = getStarterPlants(),
	customSeeds = {},
	geneBank = {},
}

local selectedSeedKey: string? = nil
local lastStartWaveTime = 0
local offlineToastShown = false
local lowPerfToastShown = false

-- Démarre le moteur Audio API 3D moderne avant l'initialisation du HUD et des contrôleurs
AudioManager.Init()

-- ============================================================================
-- CONSTRUCTION DU HUD PRINCIPAL : BrainrotGardenHUD + HudLayoutController
-- ============================================================================

local existingHud = PlayerGui:FindFirstChild("BrainrotGardenHUD")
if existingHud then
	existingHud:Destroy()
end

local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "BrainrotGardenHUD"
ScreenGui.ResetOnSpawn = false
ScreenGui.IgnoreGuiInset = false
ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
ScreenGui.Parent = PlayerGui

-- Contrôleurs client déclarés avant le câblage des callbacks
local vfx: any = nil
local vfxManager: any = nil
local shopUI: any = nil
local machineUI: any = nil
local codexUI: any = nil
local questsUI: any = nil
local retentionUI: any = nil
local plantInspectUI: any = nil
local wavePreviewUI: any = nil
local bossUI: any = nil
local leaderboardUI: any = nil
local gameOverUI: any = nil
local settingsUI: any = nil
local juiceSwitcherUI: any = nil
local plotInteraction: any = nil
local tutorialController: any = nil
local hud: any = nil

local setPanelOpen: (panelName: "Machine" | "Shop" | "Codex" | "Quests" | "Retention" | "Leaderboard" | "Settings" | nil) -> ()

local function isAnyModalOpen(): boolean
	return (machineUI ~= nil and machineUI.Panel.Visible)
		or (shopUI ~= nil and shopUI.Panel.Visible)
		or (codexUI ~= nil and codexUI.Panel.Visible)
		or (questsUI ~= nil and questsUI.Panel.Visible)
		or (retentionUI ~= nil and retentionUI.Panel.Visible)
		or (leaderboardUI ~= nil and leaderboardUI.Panel.Visible)
		or (settingsUI ~= nil and settingsUI.Panel.Visible)
		or (wavePreviewUI ~= nil and wavePreviewUI.IsOpen and wavePreviewUI.IsOpen())
		or (bossUI ~= nil and bossUI.IsChestOpen and bossUI.IsChestOpen())
		or (gameOverUI ~= nil and gameOverUI.IsOpen and gameOverUI.IsOpen())
		or (plotInteraction ~= nil and plotInteraction.IsConfirmOpen and plotInteraction.IsConfirmOpen())
end

local function showToast(message: string, accentColor: Color3?, duration: number?)
	if vfx and vfx.ShowToast then
		vfx.ShowToast(message, accentColor, duration)
	end
end

local function showBanner(titleText: string, subText: string?, accentColor: Color3?)
	if vfx and vfx.ShowBanner then
		vfx.ShowBanner(titleText, subText, accentColor)
	end
end

local function triggerStartOrRestartWave()
	local now = os.clock()
	if now - lastStartWaveTime < 0.3 then
		return
	end
	lastStartWaveTime = now

	local hp = currentState.houseHp or 5
	local isGameOver = (currentState.gameOver == true) or (hp <= 0)
	if isGameOver then
		local restartRemote = Remotes.RestartGame or Remotes.RestartPlot
		if restartRemote then
			restartRemote:FireServer("RetryWave")
		elseif Remotes.StartWave then
			Remotes.StartWave:FireServer()
		end
		return
	end

	if currentState.waveActive or currentState.inWave then
		showToast("⚔️ Une vague est déjà en cours !", COLORS.AccentOrange)
		return
	end

	if Remotes.StartWave then
		Remotes.StartWave:FireServer()
	end
end

local function teleportCharacterNear(target: Instance?): boolean
	local char = LocalPlayer.Character
	if not char or not target then
		return false
	end
	local pivot: CFrame
	if target:IsA("BasePart") then
		pivot = target.CFrame
	elseif target:IsA("Model") then
		pivot = target:GetPivot()
	else
		return false
	end
	char:PivotTo(pivot + Vector3.new(0, 5, 0))
	return true
end

local function teleportToGarden()
	if Remotes.TeleportRequest then
		Remotes.TeleportRequest:FireServer("Plot")
		return
	end
	local gameWorld = Workspace:FindFirstChild("GameWorld")
	local plotsFolder = if gameWorld then gameWorld:FindFirstChild("Plots") else Workspace:FindFirstChild("Plots")
	local plotInst = if plotsFolder and currentState.plotId
		then plotsFolder:FindFirstChild("Plot_" .. tostring(currentState.plotId))
		else nil
	if plotInst then
		local spawn = plotInst:FindFirstChild("PorchSpawn", true) or plotInst
		if teleportCharacterNear(spawn) then
			showToast("🏡 Retour à ta parcelle !", COLORS.AccentBlue, 1.8)
			return
		end
	end
	showToast("⚠️ Parcelle introuvable pour le moment.", COLORS.AccentOrange)
end

local function teleportToWeeds()
	if Remotes.TeleportRequest then
		Remotes.TeleportRequest:FireServer("Weeds")
		return
	end
	local found = Workspace:FindFirstChild("WeedZone", true)
	if found and teleportCharacterNear(found) then
		showToast("🌿 Arrache les mauvaises herbes pour gagner des $ !", COLORS.AccentGreen, 2.2)
		return
	end
	showToast("🌿 Cherche les mauvaises herbes autour du Hub pour gagner des $ !", COLORS.AccentGreen, 2.5)
end

local function teleportToStealArena()
	if Remotes.TeleportRequest then
		Remotes.TeleportRequest:FireServer("StealArena")
		return
	end
	local found = Workspace:FindFirstChild("StealArena", true)
	if found and teleportCharacterNear(found) then
		showToast("💎 Bienvenue dans l'Arène Steal a Seed !", Color3.fromRGB(228, 72, 210), 2.2)
		return
	end
	showToast("💎 Arène introuvable pour le moment.", COLORS.AccentOrange, 2.2)
end

local function toggleMachinePanel()
	setPanelOpen(if machineUI and machineUI.Panel.Visible then nil else "Machine")
end

local function toggleShopPanel()
	setPanelOpen(if shopUI and shopUI.Panel.Visible then nil else "Shop")
end

local function toggleCodexPanel()
	setPanelOpen(if codexUI and codexUI.Panel.Visible then nil else "Codex")
end

local function toggleQuestsPanel()
	setPanelOpen(if questsUI and questsUI.Panel.Visible then nil else "Quests")
end

local function toggleRetentionPanel()
	setPanelOpen(if retentionUI and retentionUI.Panel.Visible then nil else "Retention")
end

local function toggleLeaderboardPanel()
	setPanelOpen(if leaderboardUI and leaderboardUI.Panel.Visible then nil else "Leaderboard")
end

-- Ouvre ou ferme le menu Paramètres (`SettingsPanel`)
local function toggleSettingsPanel()
	setPanelOpen(if settingsUI and settingsUI.Panel.Visible then nil else "Settings")
end

-- Met à jour l'indicateur HUD discret sur mobile faible (sans jamais forcer le mode Léger)
local function syncLowPerfHint(show: boolean)
	if hud and hud.SetSettingsAttention then
		hud.SetSettingsAttention(show)
	end
	if show and not lowPerfToastShown then
		lowPerfToastShown = true
		showToast("📱 Mode Léger VFX conseillé — Ouvre ☰ > Paramètres", COLORS.AccentGold, 5.0)
	end
end

-- Initialisation du contrôleur HUD modulaire (TopBar, Colonne Gauche, Tiroir Menu, Hotbar, SeedInfoCard)
hud = HudLayoutController.Init({
	ScreenGui = ScreenGui,
	GameConfig = GameConfig,
	GeneticsSystem = GeneticsSystem,
	UIHelpers = UIHelpers,
	UISkinHelper = UISkinHelper,
	UIThemeAssets = UIThemeAssets,
	GetState = function()
		return currentState
	end,
	IsAnyModalOpen = isAnyModalOpen,
	IsTutorialActive = function(): boolean
		return tutorialController ~= nil and tutorialController.IsActive()
	end,
	Callbacks = {
		OnToggleMachine = toggleMachinePanel,
		OnToggleShop = toggleShopPanel,
		OnToggleRetention = toggleRetentionPanel,
		OnToggleQuests = toggleQuestsPanel,
		OnToggleCodex = toggleCodexPanel,
		OnToggleLeaderboard = toggleLeaderboardPanel,
		OnToggleSettings = toggleSettingsPanel,
		OnToggleWavePreview = function()
			if wavePreviewUI and wavePreviewUI.Toggle then
				if not (wavePreviewUI.IsOpen and wavePreviewUI.IsOpen()) then
					if setPanelOpen then
						setPanelOpen(nil)
					end
					wavePreviewUI.Open()
				else
					wavePreviewUI.Close()
				end
				hud.RefreshSeedInfoCard(currentState)
			end
		end,
		OnToggleMoveMode = function()
			if plotInteraction and plotInteraction.ToggleMoveMode then
				plotInteraction.ToggleMoveMode()
			end
		end,
		OnToggleJuiceAim = function()
			if plotInteraction and plotInteraction.ToggleJuiceAimMode then
				plotInteraction.ToggleJuiceAimMode()
			end
		end,
		OnTeleportStealArena = teleportToStealArena,
		OnTeleportWeeds = teleportToWeeds,
		OnTeleportGarden = teleportToGarden,
		OnStartOrRestartWave = triggerStartOrRestartWave,
		OnToggleAutoWave = function()
			if Remotes.ToggleAutoWave then
				Remotes.ToggleAutoWave:FireServer()
			end
		end,
		OnSelectionChanged = function(newSeedKey: string?)
			selectedSeedKey = newSeedKey
		end,
	},
})

-- ============================================================================
-- INITIALISATION DES MODULES CLIENT VIA ClientContext
-- ============================================================================

local ctx = {
	LocalPlayer = LocalPlayer,
	ScreenGui = ScreenGui,
	HpBadge = hud.HpBadge,
	QuestsBadge = hud.QuestsBadge,
	RetentionBadge = hud.RetentionBadge,
	GameConfig = GameConfig,
	GeneticsSystem = GeneticsSystem,
	UIHelpers = UIHelpers,
	UISkinHelper = UISkinHelper,
	UIThemeAssets = UIThemeAssets,
	Remotes = Remotes,
	GetState = function()
		return currentState
	end,
	GetSelectedSeedKey = function()
		return selectedSeedKey
	end,
	IsAnyModalOpen = isAnyModalOpen,
	CloseAllPanels = function()
		if setPanelOpen then
			setPanelOpen(nil)
		end
	end,
	SetTutorialHudStage = hud.SetTutorialHudStage,
	CloseMenuDrawer = hud.CloseMenuDrawer,
	IsMenuDrawerOpen = hud.IsMenuDrawerOpen,
	OnMenuDrawerToggled = hud.OnMenuDrawerToggled,
	ShowToast = showToast,
	ShowBanner = showBanner,
}

-- VisualFXController (2D HUD/Popups) puis VFXManager (3D Monde & unique écouteur CombatVFXBatch)
vfx = VisualFXController.Init(ctx)
vfxManager = VFXManager.Init({
	LocalPlayer = LocalPlayer,
	Remotes = Remotes,
	SpawnFloatingBillboard = vfx.SpawnFloatingBillboard,
	-- Relais optionnels M2/M3 avec garde-fous nil stricts pour compatibilité indépendante M1
	SpawnDamageNumber = function(worldPos: Vector3, amount: number, kind: string, element: string?)
		if vfx and type(vfx.SpawnDamageNumber) == "function" then
			vfx.SpawnDamageNumber(worldPos, amount, kind, element)
		end
	end,
	ShowBossVignette = function(color: Color3, peakAlpha: number, durationSec: number)
		if vfx and type(vfx.ShowBossVignette) == "function" then
			vfx.ShowBossVignette(color, peakAlpha, durationSec)
		end
	end,
	OnOrbHudCollect = function(kind: "Cash" | "Organ", amount: number, worldPos: Vector3)
		if hud and type(hud.PulseBadge) == "function" then
			hud.PulseBadge(kind)
		end
		if vfx and type(vfx.PlayOrbHudBurst) == "function" then
			vfx.PlayOrbHudBurst(kind, amount, worldPos)
		end
	end,
	OnBossStunPlant = function(targetPos: Vector3, durationSec: number)
		if PlantAnimationController and type(PlantAnimationController.TriggerStunAt) == "function" then
			PlantAnimationController.TriggerStunAt(targetPos, durationSec)
		end
	end,
})
vfx.SetVFXManager(vfxManager)
shopUI = ShopUI.Init(ctx)
machineUI = MachineUI.Init(ctx)
codexUI = CodexUI.Init(ctx)
questsUI = QuestsUI.Init(ctx)
retentionUI = RetentionUI.Init(ctx)
plantInspectUI = PlantInspectUI.Init(ctx)
wavePreviewUI = WavePreviewUI.Init(ctx)
bossUI = BossUI.Init({
	ScreenGui = ScreenGui,
	UIHelpers = UIHelpers,
	GameConfig = GameConfig,
	Remotes = Remotes,
	CloseAllPanels = ctx.CloseAllPanels,
	OnChestVisibilityChanged = function()
		hud.RefreshSeedInfoCard(currentState)
		if wavePreviewUI and wavePreviewUI.Refresh then
			wavePreviewUI.Refresh()
		end
	end,
})
leaderboardUI = LeaderboardUI.Init({
	ScreenGui = ScreenGui,
	UIHelpers = UIHelpers,
	Remotes = Remotes,
	OnClose = function()
		if setPanelOpen then
			setPanelOpen(nil)
		end
	end,
})
gameOverUI = GameOverUI.Init({
	ScreenGui = ScreenGui,
	GameConfig = GameConfig,
	UIHelpers = UIHelpers,
	UISkinHelper = UISkinHelper,
	UIThemeAssets = UIThemeAssets,
	Remotes = Remotes,
	GetState = ctx.GetState,
	CloseAllPanels = ctx.CloseAllPanels,
	OpenMachinePanel = function(counterSpec: any?)
		if setPanelOpen then
			setPanelOpen("Machine")
		end
		if counterSpec and machineUI and type(machineUI.OpenWithCounter) == "function" then
			machineUI.OpenWithCounter(counterSpec)
		end
	end,
})
-- Initialise le menu Paramètres (Audio 3D + Qualité VFX) et synchronise l'alerte mobile faible
settingsUI = SettingsUI.Init({
	ScreenGui = ScreenGui,
	UIHelpers = UIHelpers,
	UISkinHelper = UISkinHelper,
	UIThemeAssets = UIThemeAssets,
	AudioManager = AudioManager,
	VFXManager = vfxManager,
	Remotes = Remotes,
	GetState = ctx.GetState,
	OnClose = function()
		if setPanelOpen then
			setPanelOpen(nil)
		end
	end,
	OnLowPerfHintChanged = function(show: boolean)
		syncLowPerfHint(show)
	end,
})
if settingsUI and settingsUI.ShouldShowLowPerfHint then
	syncLowPerfHint(settingsUI.ShouldShowLowPerfHint())
end
-- Basculeur comparatif VFX/Animations A / B ★ (Niv. 4) / N5 (Niv. 5) 100 % client
-- Masqué par défaut même dans Roblox Studio ; activé uniquement si Studio + DevToolsEnabled == true
juiceSwitcherUI = JuiceSwitcherUI.Init({
	ScreenGui = ScreenGui,
	UIHelpers = UIHelpers,
	UISkinHelper = UISkinHelper,
	UIThemeAssets = UIThemeAssets,
	AudioManager = AudioManager,
	MachinePanel = if machineUI then machineUI.Panel else nil,
	SettingsPanel = if settingsUI then settingsUI.Panel else nil,
	OnModeSelected = function(mode: string)
		ClientUIStore.SetJuiceMode(mode)
		local profile = JuiceConfig.GetProfile(mode :: any)
		local accent = if mode == "B"
			then COLORS.AccentGold
			elseif mode == "L5" then COLORS.AccentPurple
			else COLORS.AccentGreen
		showToast("🧪 Juice : " .. tostring(profile.displayName), accent, 1.8)
		if juiceSwitcherUI and type(juiceSwitcherUI.Refresh) == "function" then
			juiceSwitcherUI.Refresh()
		end
	end,
})
local function syncJuiceSwitcherDevGate()
	if not juiceSwitcherUI or type(juiceSwitcherUI.SetVisible) ~= "function" then
		return
	end
	local devEnabled = RunService:IsStudio() == true and ReplicatedStorage:GetAttribute("DevToolsEnabled") == true
	juiceSwitcherUI.SetVisible(devEnabled)
end
syncJuiceSwitcherDevGate()
ReplicatedStorage:GetAttributeChangedSignal("DevToolsEnabled"):Connect(syncJuiceSwitcherDevGate)

-- Badge combo réactif flottant (Vide + Vide.spring + Charm) & inspecteur dev Studio (Iris F8)
VideComboHud.Init({
	ScreenGui = ScreenGui,
	ClientUIStore = ClientUIStore,
})
DevInspectorUI.Init({
	ScreenGui = ScreenGui,
	ClientUIStore = ClientUIStore,
	PetSimMenuTheme = PetSimMenuTheme,
	VFXCore = VFXCore,
	OnToggleReducedMotion = function(enabled: boolean)
		ClientUIStore.SetReducedMotion(enabled)
	end,
})
WeatherVisuals.Init({
	LocalPlayer = LocalPlayer,
	ScreenGui = ScreenGui,
	UIHelpers = UIHelpers,
	GameConfig = GameConfig,
	IsAnyModalOpen = isAnyModalOpen,
})
StealSeedUI.Init({
	LocalPlayer = LocalPlayer,
	ScreenGui = ScreenGui,
	UIHelpers = UIHelpers,
	GameConfig = GameConfig,
	Remotes = Remotes,
	GetState = function()
		return currentState
	end,
	IsAnyModalOpen = isAnyModalOpen,
})
plotInteraction = PlotInteraction.Init({
	LocalPlayer = ctx.LocalPlayer,
	ScreenGui = ctx.ScreenGui,
	GameConfig = ctx.GameConfig,
	UIHelpers = ctx.UIHelpers,
	UISkinHelper = UISkinHelper,
	UIThemeAssets = UIThemeAssets,
	Remotes = ctx.Remotes,
	GetState = ctx.GetState,
	GetSelectedSeedKey = ctx.GetSelectedSeedKey,
	IsAnyModalOpen = ctx.IsAnyModalOpen,
	ShowToast = ctx.ShowToast,
	OnMoveModeChanged = function(active: boolean, hasSource: boolean)
		if hud and hud.SetMoveModeState then
			hud.SetMoveModeState(active, hasSource)
		end
	end,
	OnJuiceAimChanged = function(active: boolean)
		if hud and hud.SetJuiceAimState then
			hud.SetJuiceAimState(active)
		end
	end,
	OnConfirmModalChanged = function()
		hud.RefreshSeedInfoCard(currentState)
		if tutorialController and tutorialController.Update then
			tutorialController.Update(currentState)
		end
		if wavePreviewUI and wavePreviewUI.Refresh then
			wavePreviewUI.Refresh()
		end
	end,
	GetTutorialTargetTile = function()
		return if tutorialController and tutorialController.GetRecommendedTile
			then tutorialController.GetRecommendedTile()
			else nil
	end,
})
tutorialController = TutorialController.Init({
	LocalPlayer = LocalPlayer,
	ScreenGui = ScreenGui,
	UIHelpers = UIHelpers,
	UISkinHelper = UISkinHelper,
	UIThemeAssets = UIThemeAssets,
	Remotes = Remotes,
	GetState = ctx.GetState,
	GetSelectedSeedKey = ctx.GetSelectedSeedKey,
	IsAnyModalOpen = isAnyModalOpen,
	SetTutorialHudStage = hud.SetTutorialHudStage,
	GetGuideTargets = function()
		return {
			StartWaveButton = hud.StartWaveButton,
			MachineButton = hud.MachineButton,
			GetHotbarButtonBySeedKey = hud.GetHotbarButtonBySeedKey,
			GetFirstHybridSeedKey = hud.GetFirstHybridSeedKey,
		}
	end,
})
PlantAnimationController.Init({
	LocalPlayer = LocalPlayer,
	ScreenGui = ScreenGui,
	PlantAnimAction = Remotes.PlantAnimAction,
	VisualFX = Remotes.VisualFX,
	VFXManager = vfxManager,
})
-- Démarre le lecteur squelettique 60 FPS des zombies 3D Blender (17 os Armature)
ZombieAnimationController.Init({
	LocalPlayer = LocalPlayer,
	VFXManager = vfxManager,
})
PlotDistanceCuller.Init({
	LocalPlayer = LocalPlayer,
	GetOwnPlotId = function(): number?
		return if typeof(currentState) == "table" then currentState.plotId else nil
	end,
})

-- Masque/réaffiche automatiquement WavePreviewCard lorsque le tiroir `☰ Menu` s'ouvre ou se ferme
hud.OnMenuDrawerToggled(function()
	if wavePreviewUI and wavePreviewUI.Refresh then
		wavePreviewUI.Refresh()
	end
	if vfx and type(vfx.RefreshWeedPill) == "function" then
		vfx.RefreshWeedPill()
	end
end)

-- Hook de benchmark A/B Étape 27 (réservé uniquement à Roblox Studio)
if RunService:IsStudio() then
	local existingBenchFn = PlayerGui:FindFirstChild("_Step27Benchmark")
	if existingBenchFn then
		existingBenchFn:Destroy()
	end
	local step27BenchFn = Instance.new("BindableFunction")
	step27BenchFn.Name = "_Step27Benchmark"
	step27BenchFn.Parent = PlayerGui
	step27BenchFn.OnInvoke = function(cmd: string, arg1: any, arg2: any): any
		if cmd == "setup" then
			return PlantAnimationController.SetupABShowcase()
		elseif cmd == "phase" then
			PlantAnimationController.SetABPhase(tostring(arg1 or "Idle"), arg2 == true)
			return true
		elseif cmd == "fps" then
			return PlantAnimationController.RunFPSBenchmark()
		elseif cmd == "cleanup" then
			PlantAnimationController.CleanupABShowcase()
			return true
		elseif cmd == "culling" then
			return {
				anim = PlantAnimationController.GetCullingStats(),
				plots = PlotDistanceCuller.GetStats(),
			}
		end
		return nil
	end
end

-- ============================================================================
-- NAVIGATION PANNEAUX MODAUX (Fermeture synchrone + Tween d'ouverture 0.88→1.0)
-- ============================================================================

local panelAnimTokens: { [GuiObject]: number } = {}
local activePanelTweens: { [GuiObject]: Tween } = {}

local function getOrCreateModalAnimScale(panel: GuiObject): UIScale
	local existing = panel:FindFirstChild("ModalAnimScale")
	if existing and existing:IsA("UIScale") then
		return existing
	end
	local scale = Instance.new("UIScale")
	scale.Name = "ModalAnimScale"
	scale.Scale = 1
	scale.Parent = panel
	return scale
end

-- Ouvre ou ferme un panneau avec fermeture synchrone (`Visible = false`) et ressort spr à l'ouverture
local function applyPanelVisibility(panel: GuiObject, shouldOpen: boolean)
	local wasVisible = panel.Visible
	local nextToken = (panelAnimTokens[panel] or 0) + 1
	panelAnimTokens[panel] = nextToken

	local prevTween = activePanelTweens[panel]
	if prevTween then
		prevTween:Cancel()
		activePanelTweens[panel] = nil
	end

	local animScale = getOrCreateModalAnimScale(panel)
	if PetSimMenuTheme and type(PetSimMenuTheme.SpringStop) == "function" then
		PetSimMenuTheme.SpringStop(animScale, "Scale")
	end
	if not shouldOpen then
		animScale.Scale = 1
		panel.Visible = false
		return
	end

	panel.Visible = true
	if wasVisible then
		animScale.Scale = 1
		return
	end

	local reduced = PetSimMenuTheme
		and type(PetSimMenuTheme.IsReducedMotion) == "function"
		and PetSimMenuTheme.IsReducedMotion()
	if reduced then
		animScale.Scale = 1
		return
	end

	-- Entrée modale ressort spr (repli TweenService Quart Out si indisponible)
	if PetSimMenuTheme and type(PetSimMenuTheme.AnimateModalOpen) == "function" then
		PetSimMenuTheme.AnimateModalOpen(animScale)
	else
		animScale.Scale = 0.96
		local tw = TweenService:Create(
			animScale,
			TweenInfo.new(0.22, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
			{ Scale = 1 }
		)
		activePanelTweens[panel] = tw
		tw.Completed:Connect(function()
			if activePanelTweens[panel] == tw then
				activePanelTweens[panel] = nil
			end
			if panelAnimTokens[panel] == nextToken then
				animScale.Scale = 1
			end
		end)
		tw:Play()
	end
end

setPanelOpen = function(
	panelName: "Machine" | "Shop" | "Codex" | "Quests" | "Retention" | "Leaderboard" | "Settings" | nil
)
	-- Ferme automatiquement le tiroir `☰ Menu`, l'inspection et la confirmation parcelle
	hud.CloseMenuDrawer()
	if plantInspectUI and plantInspectUI.Close then
		plantInspectUI.Close()
	end
	if plotInteraction and plotInteraction.CloseConfirm then
		plotInteraction.CloseConfirm()
	end
	if wavePreviewUI and wavePreviewUI.Close then
		wavePreviewUI.Close()
	end
	if panelName ~= nil and plotInteraction and plotInteraction.SetMoveMode then
		plotInteraction.SetMoveMode(false)
	end
	if panelName ~= nil and plotInteraction and plotInteraction.SetJuiceAimMode then
		plotInteraction.SetJuiceAimMode(false)
	end

	ClientUIStore.SetOpenPanel(panelName)
	applyPanelVisibility(machineUI.Panel, panelName == "Machine")
	applyPanelVisibility(shopUI.Panel, panelName == "Shop")
	applyPanelVisibility(codexUI.Panel, panelName == "Codex")
	applyPanelVisibility(questsUI.Panel, panelName == "Quests")
	applyPanelVisibility(retentionUI.Panel, panelName == "Retention")
	applyPanelVisibility(leaderboardUI.Panel, panelName == "Leaderboard")
	applyPanelVisibility(settingsUI.Panel, panelName == "Settings")

	if machineUI.Panel.Visible then
		machineUI.Refresh()
	elseif shopUI.Panel.Visible then
		shopUI.Refresh()
	elseif codexUI.Panel.Visible then
		codexUI.Refresh()
	elseif questsUI.Panel.Visible then
		questsUI.Refresh()
	elseif retentionUI.Panel.Visible then
		retentionUI.Refresh()
	elseif leaderboardUI.Panel.Visible then
		leaderboardUI.Refresh()
	elseif settingsUI.Panel.Visible then
		settingsUI.Refresh()
	end
	hud.RefreshSeedInfoCard(currentState)
	if tutorialController and tutorialController.Update then
		tutorialController.Update(currentState)
	end
	if hud and hud.SetMiniCompassSuppressed then
		hud.SetMiniCompassSuppressed("Tutorial", tutorialController ~= nil and tutorialController.IsActive())
	end
	if plotInteraction and plotInteraction.RefreshGhost then
		plotInteraction.RefreshGhost()
	end
	if wavePreviewUI and wavePreviewUI.Refresh then
		wavePreviewUI.Refresh()
	end
	if vfx and type(vfx.RefreshWeedPill) == "function" then
		vfx.RefreshWeedPill()
	end
end

-- ============================================================================
-- INPUTS : GardenContext + Clavier secours + ProximityPrompts
-- ============================================================================

local function connectGardenContext()
	local inputsFolder = ReplicatedStorage:FindFirstChild("Inputs") or ReplicatedStorage:WaitForChild("Inputs", 5)
	if not inputsFolder then
		return
	end
	local gardenContext = inputsFolder:FindFirstChild("GardenContext") or inputsFolder:WaitForChild("GardenContext", 5)
	if not gardenContext then
		return
	end

	if gardenContext:IsA("InputContext") then
		gardenContext.Enabled = true
	end

	for slotIndex = 1, 9 do
		local action = gardenContext:FindFirstChild("SelectSlot" .. tostring(slotIndex))
		if action and action:IsA("InputAction") then
			action.Pressed:Connect(function()
				if UserInputService:GetFocusedTextBox() then
					return
				end
				hud.SelectHotbarSlot(slotIndex)
			end)
		end
	end

	local startWaveAction = gardenContext:FindFirstChild("StartWaveAction")
	if startWaveAction and startWaveAction:IsA("InputAction") then
		startWaveAction.Pressed:Connect(function()
			if UserInputService:GetFocusedTextBox() then
				return
			end
			triggerStartOrRestartWave()
		end)
	end
end

task.spawn(connectGardenContext)

local KEY_TO_SLOT: { [Enum.KeyCode]: number } = {
	[Enum.KeyCode.One] = 1,
	[Enum.KeyCode.Two] = 2,
	[Enum.KeyCode.Three] = 3,
	[Enum.KeyCode.Four] = 4,
	[Enum.KeyCode.Five] = 5,
	[Enum.KeyCode.Six] = 6,
	[Enum.KeyCode.Seven] = 7,
	[Enum.KeyCode.Eight] = 8,
	[Enum.KeyCode.Nine] = 9,
}

UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessedEvent: boolean)
	if gameProcessedEvent or UserInputService:GetFocusedTextBox() then
		return
	end
	local slot = KEY_TO_SLOT[input.KeyCode]
	if slot then
		hud.SelectHotbarSlot(slot)
	elseif input.KeyCode == Enum.KeyCode.G then
		triggerStartOrRestartWave()
	elseif input.KeyCode == Enum.KeyCode.Escape then
		setPanelOpen(nil)
	end
end)

ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, playerWhoTriggered: Player)
	if playerWhoTriggered ~= LocalPlayer then
		return
	end
	if prompt.Name == "MachinePrompt" then
		toggleMachinePanel()
	elseif prompt.Name == "ShopPrompt" then
		toggleShopPanel()
	elseif prompt.Name == "LeaderboardPrompt" then
		toggleLeaderboardPanel()
	end
end)

-- ============================================================================
-- MISE À JOUR D'ÉTAT SERVEUR (GameStateUpdate)
-- ============================================================================

local function maybeShowOfflineHarvestToast()
	if offlineToastShown then
		return
	end
	if typeof(currentState.retention) == "table" then
		local off = (currentState.retention :: any).offlineHarvest
		if typeof(off) == "table" and off.canClaim == true then
			offlineToastShown = true
			showToast("💤 Récolte hors-ligne prête ! Ouvre 🎁 Bonus pour récupérer.", COLORS.AccentBlue, 4.5)
		end
	end
end

local function applyGameState(newState: any)
	if typeof(newState) ~= "table" then
		return
	end

	if newState._partial == true then
		-- Les champs optionnels effacés côté serveur arrivent avec la sentinelle `false`
		local clearableObjectFields = {
			bossBar = true,
			bossChest = true,
			localWeather = true,
			globalWeather = true,
			nextWavePreview = true,
			defeatInfo = true,
			seedCooldowns = true,
			weedProgress = true,
		}
		for key, val in pairs(newState) do
			if key ~= "_partial" then
				if val == false and clearableObjectFields[key] then
					(currentState :: any)[key] = nil
				else
					(currentState :: any)[key] = val
				end
			end
		end
		if typeof(currentState.plotId) == "number" then
			plotInteraction.AttachPlot(currentState.plotId)
		end
		if plotInteraction and plotInteraction.SyncState then
			plotInteraction.SyncState(currentState)
		end
		hud.RefreshTopBar(currentState)
		ClientUIStore.SyncFromGameState(currentState)
		maybeShowOfflineHarvestToast()
		if newState.quests ~= nil then
			local qReady = if typeof(currentState.quests) == "table" then (currentState.quests :: any).readyCount else 0
			questsUI.UpdateBadge(qReady)
			questsUI.Refresh()
		end
		local hasMachineStructuralDelta = newState.customSeeds ~= nil
			or newState.geneBank ~= nil
			or newState.pendingSeedLoot ~= nil
			or newState.unlockedPlants ~= nil
			or newState.organInventory ~= nil
			or newState.discoveredRecipes ~= nil
			or newState.weedProgress ~= nil
		if machineUI.Panel.Visible then
			if hasMachineStructuralDelta then
				machineUI.Refresh()
			else
				machineUI.UpdateCash(currentState.cash or 0, currentState.organParts)
			end
		elseif hasMachineStructuralDelta then
			machineUI.UpdateCash(currentState.cash or 0, currentState.organParts)
		end
		if typeof(newState.shopRestockRemaining) == "number" then
			shopUI.SetRestockRemaining(newState.shopRestockRemaining)
		end
		local hasShopStructuralDelta = newState.shopOffers ~= nil
			or newState.unlockedPlants ~= nil
			or newState.parcelTier ~= nil
			or newState.tools ~= nil
			or newState.inventory ~= nil
			or newState.rebirthCount ~= nil
		if shopUI.Panel.Visible then
			if hasShopStructuralDelta then
				shopUI.Refresh()
			else
				shopUI.UpdateCash(currentState.cash or 0, currentState.organParts)
			end
		elseif hasShopStructuralDelta then
			shopUI.UpdateCash(currentState.cash or 0, currentState.organParts)
		end
		if newState.retention ~= nil then
			retentionUI.Refresh()
		elseif retentionUI.Panel.Visible then
			if
				newState.organParts ~= nil
				or newState.rebirthCount ~= nil
				or newState.parcelTier ~= nil
				or newState.bestWave ~= nil
			then
				retentionUI.Refresh()
			else
				retentionUI.UpdateCash(currentState.cash or 0, currentState.organParts, currentState.rebirthCount)
			end
		end
		if plantInspectUI and plantInspectUI.UpdateCash then
			plantInspectUI.UpdateCash(currentState.cash or 0)
		end
		if plantInspectUI and plantInspectUI.RefreshJuiceButton then
			plantInspectUI.RefreshJuiceButton()
		end
		if bossUI then
			bossUI.UpdateBossBar(currentState.bossBar)
			bossUI.RefreshBossChest(currentState.bossChest)
		end
		if gameOverUI and gameOverUI.SyncFromState then
			gameOverUI.SyncFromState(currentState)
		end
		-- Synchronise les réglages reçus du serveur en respectant la protection anti-race des curseurs
		if newState.settings ~= nil and settingsUI and settingsUI.SyncState then
			settingsUI.SyncState(newState)
			if hud and hud.SetSettingsAttention and settingsUI.ShouldShowLowPerfHint then
				hud.SetSettingsAttention(settingsUI.ShouldShowLowPerfHint())
			end
		end
		hud.RefreshSeedInfoCard(currentState)
		if tutorialController and tutorialController.Update then
			tutorialController.Update(currentState)
		end
		if hud and hud.SetMiniCompassSuppressed then
			hud.SetMiniCompassSuppressed("Tutorial", tutorialController ~= nil and tutorialController.IsActive())
		end
		if plotInteraction and plotInteraction.RefreshGhost then
			plotInteraction.RefreshGhost()
		end
		if wavePreviewUI and wavePreviewUI.Refresh then
			wavePreviewUI.Refresh()
		end
		if newState.weedProgress ~= nil and vfx and type(vfx.RefreshWeedPill) == "function" then
			vfx.RefreshWeedPill()
		end
		return
	end

	if newState.defeatInfo == false then
		newState.defeatInfo = nil
	end
	if newState.weedProgress == false then
		newState.weedProgress = nil
	end
	currentState = newState :: GameState

	if typeof(newState.shopRestockRemaining) == "number" then
		shopUI.SetRestockRemaining(newState.shopRestockRemaining)
	end

	if typeof(currentState.plotId) == "number" then
		plotInteraction.AttachPlot(currentState.plotId)
	end
	if plotInteraction and plotInteraction.SyncState then
		plotInteraction.SyncState(currentState)
	end

	hud.RefreshTopBar(currentState)
	ClientUIStore.SyncFromGameState(currentState)
	maybeShowOfflineHarvestToast()
	hud.RebuildHotbarIfNeeded(currentState)
	local fullReady = if typeof(currentState.quests) == "table" then (currentState.quests :: any).readyCount else 0
	questsUI.UpdateBadge(fullReady)

	if machineUI.Panel.Visible then
		machineUI.Refresh()
	end
	if shopUI.Panel.Visible then
		shopUI.Refresh()
	end
	if codexUI.Panel.Visible then
		codexUI.Refresh()
	end
	questsUI.Refresh()
	retentionUI.Refresh()
	if plantInspectUI and plantInspectUI.UpdateCash then
		plantInspectUI.UpdateCash(currentState.cash or 0)
	end
	if bossUI then
		bossUI.UpdateBossBar(currentState.bossBar)
		bossUI.RefreshBossChest(currentState.bossChest)
	end
	if gameOverUI and gameOverUI.SyncFromState then
		gameOverUI.SyncFromState(currentState)
	end
	-- Synchronise les réglages complets depuis le profil serveur (respecte isDragging / pendingSyncUntil)
	if settingsUI and settingsUI.SyncState then
		settingsUI.SyncState(currentState)
		if hud and hud.SetSettingsAttention and settingsUI.ShouldShowLowPerfHint then
			hud.SetSettingsAttention(settingsUI.ShouldShowLowPerfHint())
		end
	end
	hud.RefreshSeedInfoCard(currentState)
	if tutorialController and tutorialController.Update then
		tutorialController.Update(currentState)
	end
	if hud and hud.SetMiniCompassSuppressed then
		hud.SetMiniCompassSuppressed("Tutorial", tutorialController ~= nil and tutorialController.IsActive())
	end
	if plotInteraction and plotInteraction.RefreshGhost then
		plotInteraction.RefreshGhost()
	end
	if wavePreviewUI and wavePreviewUI.Refresh then
		wavePreviewUI.Refresh()
	end
	if vfx and type(vfx.RefreshWeedPill) == "function" then
		vfx.RefreshWeedPill()
	end
end

if Remotes.GameStateUpdate then
	Remotes.GameStateUpdate.OnClientEvent:Connect(applyGameState)
end

-- Resynchronise automatiquement la graine ciblée, joue l'animation 3D du Labo et ouvre GameOverUI
if Remotes.VisualFX then
	Remotes.VisualFX.OnClientEvent:Connect(function(kind: any, payload: any)
		if kind == "SelectMachineSeed" and typeof(payload) == "table" and type(payload.seedKey) == "string" then
			if machineUI and machineUI.SelectSeed then
				machineUI.SelectSeed(payload.seedKey)
			end
		elseif kind == "LabFusion" and typeof(payload) == "table" then
			if machineUI and machineUI.PlayLabAnimation then
				machineUI.PlayLabAnimation(payload)
			end
		elseif kind == "GameOver" then
			if gameOverUI and gameOverUI.Show then
				gameOverUI.Show(if typeof(payload) == "table" then payload else nil)
			end
			hud.RefreshSeedInfoCard(currentState)
			if wavePreviewUI and wavePreviewUI.Refresh then
				wavePreviewUI.Refresh()
			end
		end
	end)
end

-- Initialisation HUD par défaut avant le premier GameStateUpdate
hud.RefreshTopBar(currentState)
hud.RebuildHotbarIfNeeded(currentState)

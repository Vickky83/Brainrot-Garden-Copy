--!strict
--[[
	================================================================================
	HudLayoutController.luau — Contrôleur HUD « PvZ Garden Warfare Moderne 2026 »
	================================================================================
	Rôle dans Brainrot Garden :
	  - Construit et pilote l'intégralité du HUD permanent dans `BrainrotGardenHUD`
	    selon la direction artistique GW2 Moderne 2026 (acier-menthe riveté,
	    ardoise mat profond, accents Or `#FFD859` et Vert `#49C652`, zéro fond blanc,
	    zéro bonbon glossy, zéro arc-en-ciel) :
	    1. TopBar UNIFIÉE acier-menthe (`Panel_GW2_Steel` + touches feuilles aux coins) :
	       * CashBadge (`Panel_GW2_Inset` + icône `Hud/BrainCash` 24×24 + valeur or)
	       * HpBadge (jauge verte proportionnelle `VIE JARDIN 5/5` + icône `Hud/Heart`)
	       * StartWaveButton (`Btn_GW2_Green` / `Muted` / `Danger` `"LANCER VAGUE"`)
	       * OrganPartsBadge (`Panel_GW2_Inset` + icône `Hud/OrganParts` 24×24)
	       * Onglet `WaveBadge` emboîté sous le centre (`Header_GW2_Slate` `"VAGUE 0 • #1"`)
	    2. Colonne Gauche (`LeftNavColumn`) : 3 tuiles ardoise unifiées `Slot_GW2_Slate`
	       (`Labo`, `Shop`, `Bonus` — `Bonus` bascule en `Slot_GW2_Gold` lorsqu'une
	       récompense est prête + pastille `RetentionBadge` contenue dans le coin).
	    3. Colonne Droite (`MenuButton` + `MenuDrawer` style *Garden Ops*) :
	       * Bouton `50×50` ardoise (`Slot_GW2_Slate` + icône `Hud/Menu` + `QuestsBadge`)
	       * Tiroir `Panel_GW2_Steel` avec liste unifiée `Btn_GW2_Slate` (icônes PNG
	         GW2 22×22 à gauche + texte blanc net, zéro emoji). Les entrées avec notif
	         (`Quêtes` prête) ou actives (`Auto-Vague` ON) passent en `Btn_GW2_Gold`
	         avec encre `GW2.TextOnGold`.
	    4. Hotbar bas-centre GW2 (`HotbarDock` en `Panel_GW2_Steel` + feuilles aux coins) :
	       * Cartes `74×84` (`Slot_GW2_Slate` par défaut ; `Slot_GW2_Gold` + surélévation
	         de `-8 px` quand sélectionnée), bandeau prix propre sans contour géant,
	         `RarityDiamond` discret en haut-droit sans collision.
	       * `SeedInfoCard` en pancarte bois `WoodPlank_GW2` (`GW2.WoodText`) + bannière
	         Thème Lot 4 à droite, et `HotbarFilterBar` compacte au-dessus si `> 4` items.
	    5. Hook Tutoriel Étape 30 (`SetTutorialHudStage`), `UIScale` responsive mobile,
	       préchargement des assets PNG et nettoyage intégral via `Trove`.
	================================================================================
]]

local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

-- Détecte un vrai pointeur souris capable de survol (protégé par pcall pour tests headless)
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

-- Vérifie si un clavier physique est actif (masque les badges 1-9 sur mobile tactile)
local function hasPhysicalKeyboard(): boolean
	local ok, enabled = pcall(function()
		return UserInputService.KeyboardEnabled
	end)
	return ok and enabled == true
end

local SharedFolder = ReplicatedStorage:WaitForChild("Shared")
local Trove = (require :: any)(SharedFolder:WaitForChild("Trove"))
local JuiceConfig = (require :: any)(SharedFolder:WaitForChild("JuiceConfig"))
local ConfigEconomyAndRetention = (require :: any)(SharedFolder:WaitForChild("ConfigEconomyAndRetention"))
local AudioManager: any = (require :: any)(script.Parent:WaitForChild("AudioManager"))
local GW2Components = (require :: any)(script.Parent:WaitForChild("GW2Components"))
local PetSimMenuTheme: any = (require :: any)(script.Parent:WaitForChild("PetSimMenuTheme"))
local ClientUIStore: any = nil
do
	local storeMod = script.Parent:FindFirstChild("ClientUIStore")
	if storeMod and storeMod:IsA("ModuleScript") then
		local ok, loaded = pcall(require, storeMod)
		if ok then
			ClientUIStore = loaded
		end
	end
end

-- Micro-enfoncement tactile 0.96 / retour 1.0 piloté par ressorts `spr` (nettoyé via Trove)
local function wireMicroPress(trove: any, btn: GuiButton)
	local existing = btn:FindFirstChild("MicroPressScale")
	local scaleObj: UIScale
	if existing and existing:IsA("UIScale") then
		scaleObj = existing
	else
		scaleObj = Instance.new("UIScale")
		scaleObj.Name = "MicroPressScale"
		scaleObj.Scale = 1
		scaleObj.Parent = btn
	end
	local function animateTo(target: number)
		if PetSimMenuTheme.IsReducedMotion() then
			if type(PetSimMenuTheme.SpringStop) == "function" then
				PetSimMenuTheme.SpringStop(scaleObj, "Scale")
			end
			scaleObj.Scale = target
			return
		end
		local cfg = PetSimMenuTheme.SpringConfig
		if type(PetSimMenuTheme.SpringTarget) == "function" and cfg then
			local damp = if target < 1 then cfg.PressDamping else cfg.ReleaseDamping
			local freq = if target < 1 then cfg.PressFrequency else cfg.ReleaseFrequency
			PetSimMenuTheme.SpringTarget(scaleObj, damp, freq, { Scale = target })
		else
			scaleObj.Scale = target
		end
	end
	trove:Add(function()
		if type(PetSimMenuTheme.SpringStop) == "function" then
			PetSimMenuTheme.SpringStop(scaleObj, "Scale")
		end
	end)
	trove:Connect(btn.MouseButton1Down, function()
		if btn.Active then
			animateTo(0.96)
		end
	end)
	trove:Connect(btn.MouseButton1Up, function()
		animateTo(1)
	end)
	trove:Connect(btn.MouseLeave, function()
		animateTo(1)
	end)
end

export type HotbarFilter = "All" | "Seeds" | "Hybrids" | "Tools"

export type HotbarEntry = {
	seedKey: string,
	label: string,
	costText: string,
	isShovel: boolean,
	isCustom: boolean,
	isTool: boolean,
	isFavorite: boolean,
	baseSpeciesId: string?,
	toolIconKey: string?,
	elementId: string,
	rarity: string,
	themeKey: string?,
	accentColor: Color3,
	subColor: Color3?,
}

export type HudCallbacks = {
	OnToggleMachine: () -> (),
	OnToggleShop: () -> (),
	OnToggleRetention: () -> (),
	OnToggleQuests: () -> (),
	OnToggleCodex: () -> (),
	OnToggleLeaderboard: () -> (),
	OnToggleSettings: (() -> ())?,
	OnToggleWavePreview: (() -> ())?,
	OnToggleMoveMode: (() -> ())?,
	OnToggleJuiceAim: (() -> ())?,
	OnTeleportStealArena: () -> (),
	OnTeleportWeeds: () -> (),
	OnTeleportGarden: () -> (),
	OnStartOrRestartWave: () -> (),
	OnToggleAutoWave: () -> (),
	OnSelectionChanged: (seedKey: string?) -> (),
}

export type HudInitContext = {
	ScreenGui: ScreenGui,
	GameConfig: any,
	GeneticsSystem: any,
	UIHelpers: any,
	UISkinHelper: any,
	UIThemeAssets: any,
	GetState: () -> any,
	IsAnyModalOpen: () -> boolean,
	IsTutorialActive: (() -> boolean)?,
	Callbacks: HudCallbacks,
}

export type HudController = {
	TopBar: Frame,
	HpBadge: Frame,
	QuestsBadge: Frame,
	RetentionBadge: Frame,
	LaboBadge: Frame,
	MiniCompass: Frame,
	MovePlantButton: TextButton,
	JuiceBoostBtn: TextButton,
	StartWaveButton: TextButton,
	NextWaveButton: TextButton?,
	MachineButton: TextButton,
	AutoWaveButton: TextButton,
	MenuButton: TextButton,
	MenuDrawer: Frame,
	SeedInfoCard: Frame,
	RefreshTopBar: (state: any) -> (),
	PulseBadge: (kind: "Cash" | "Organ", customScale: number?) -> (),
	RebuildHotbarIfNeeded: (state: any, forceRebuild: boolean?) -> (),
	RefreshSeedInfoCard: (state: any) -> (),
	SelectHotbarSlot: (slotIndex: number) -> (),
	GetSelectedSeedKey: () -> string?,
	GetHotbarButtonBySeedKey: (seedKey: string) -> GuiObject?,
	GetFirstHybridSeedKey: () -> string?,
	SetTutorialHudStage: (stage: number) -> (),
	SetSettingsAttention: (show: boolean) -> (),
	SetMiniCompassSuppressed: (reason: string, flag: boolean) -> (),
	IsMiniCompassVisible: () -> boolean,
	SetMoveModeState: (active: boolean, hasSource: boolean) -> (),
	SetJuiceAimState: (active: boolean) -> (),
	CloseMenuDrawer: () -> (),
	IsMenuDrawerOpen: () -> boolean,
	OnMenuDrawerToggled: (listener: (isOpen: boolean) -> ()) -> () -> (),
	Destroy: () -> (),
}

type GW2Palette = GW2Components.GW2Palette

type SlotVisualRef = {
	seedKey: string,
	holder: Frame,
	button: TextButton,
	priceBand: Frame,
	costLabel: TextLabel,
	cooldownOverlay: Frame,
	cooldownTint: Frame,
	cooldownBar: Frame,
}

local HudLayoutController = {}

-- Correspondance exacte clé interne outil -> clé d'icône PNG dans UIThemeAssets.Tools
local TOOL_ICON_KEYS: { [string]: string } = {
	WateringCan = "Arrosoir",
	Fertilizer = "Engrais",
	Inspect = "Inspecter",
	Shovel = "Pelle",
}

-- Dimensions constantes de la Hotbar GW2 (cartes 74×84 + surélévation -8 px sur sélection + outils épinglés)
local SLOT_WIDTH = 74
local SLOT_HEIGHT = 84
local TOOL_SLOT_WIDTH = 62
local TOOL_SLOT_GAP = 6
local SELECTED_LIFT = 8
local SLOT_GAP = 8
local HOTBAR_SIDE_PAD = 8
local HOTBAR_DOCK_PAD = 8
local HOTBAR_DOCK_HEIGHT = 100
local HOTBAR_WRAPPER_HEIGHT = 108
local MAX_UNSCROLLED_SEED_SLOTS = 7

-- Résout dynamiquement la rareté d'une plante depuis `GameConfig.PLANTS` (sans table statique limitée aux 6 plantes)
local function resolvePlantRarityDynamic(baseDef: { [string]: any }?): string
	if typeof(baseDef) == "table" then
		if type(baseDef.rarity) == "string" and baseDef.rarity ~= "" then
			return baseDef.rarity
		end
		if tonumber(baseDef.requiresRebirth) and (tonumber(baseDef.requiresRebirth) :: number) > 0 then
			return "Brainrot"
		end
		local unlockCost = tonumber(baseDef.unlockCost or baseDef.shopPrice or baseDef.price) or 0
		if unlockCost >= 3000 then
			return "Legendaire"
		elseif unlockCost >= 1500 then
			return "Legendaire"
		elseif unlockCost >= 450 then
			return "Epique"
		elseif unlockCost >= 150 then
			return "Rare"
		end
	end
	return "Commun"
end

-- Ajoute un contour discret de glyphes (`Contextual`) pour garder un contraste net sur ardoise/vert
local function addTextOutline(label: TextLabel, thickness: number?, color: Color3?, transparency: number?): UIStroke
	return GW2Components.AddTextStroke(label, color, thickness or 1.5, transparency or 0.16, "GW2TextOutline")
end

-- Retire l'emoji pois cassé (U+1FAD8) qui peut venir de GameConfig/UIHelpers
local function sanitizeBrokenEmoji(text: string): string
	local cleaned = string.gsub(text, "\u{1FAD8}%s*", "")
	return cleaned
end

-- Formate les mutations actives de la vague pour `WaveBadge` sans troncature `...`
local function formatActiveMutations(state: any): string
	local mut = state.activeMutations or state.activeMutation
	if mut == nil or mut == "" or mut == false then
		return ""
	end
	if typeof(mut) == "table" then
		local parts: { string } = {}
		for _, v in ipairs(mut) do
			table.insert(parts, tostring(v))
		end
		if #parts == 0 then
			for k, v in pairs(mut) do
				if v then
					table.insert(parts, if typeof(v) == "string" then v else tostring(k))
				end
			end
		end
		if #parts > 1 then
			return string.format(" • %d Mut.", #parts)
		elseif #parts == 1 then
			return " • " .. parts[1]
		end
		return ""
	end
	local raw = tostring(mut)
	local count = 0
	for _ in string.gmatch(raw, "[^,]+") do
		count += 1
	end
	if count > 1 then
		return string.format(" • %d Mut.", count)
	end
	return " • " .. raw
end

-- Détermine l'espèce de base pour le portrait 3D PNG d'une graine (pure ou hybride custom)
local function resolveBaseSpeciesId(state: any, UIThemeAssets: any, seedKey: string): string
	local customSeeds = if typeof(state) == "table" then state.customSeeds else nil
	local candidate = seedKey
	if typeof(customSeeds) == "table" and typeof(customSeeds[seedKey]) == "table" then
		local custom = customSeeds[seedKey]
		candidate = tostring(custom.primaryId or custom.basePlantId or custom.plantId or "PistoSigma")
	end
	if UIThemeAssets.GetIconSpec("Portraits", candidate) ~= nil then
		return candidate
	end
	return "PistoSigma"
end

-- Détermine la clé de bannière Thème Lot 4 pour une plante ou graine custom (lecture dynamique GameConfig.PLANTS)
local function resolveSeedThemeKey(state: any, GameConfig: any, UIThemeAssets: any, seedKey: string): string?
	if TOOL_ICON_KEYS[seedKey] ~= nil then
		return nil
	end
	local customSeeds = if typeof(state) == "table" then state.customSeeds else nil
	if typeof(customSeeds) == "table" and typeof(customSeeds[seedKey]) == "table" then
		local cat = customSeeds[seedKey].category
		if type(cat) == "string" and cat ~= "" and UIThemeAssets.GetThemeSpec(cat) ~= nil then
			return cat
		end
	end
	local plantsMap = if typeof(GameConfig) == "table" then GameConfig.PLANTS else nil
	local baseDef = if typeof(plantsMap) == "table" then plantsMap[seedKey] else nil
	if
		typeof(baseDef) == "table"
		and type(baseDef.category) == "string"
		and UIThemeAssets.GetThemeSpec(baseDef.category) ~= nil
	then
		return baseDef.category
	end
	if UIThemeAssets.GetThemeSpec("BrainrotCore") ~= nil then
		return "BrainrotCore"
	end
	return nil
end

-- Compte les plantes posées sur la parcelle du joueur pour la carte d'objectif
local function getOwnPlantCount(state: any): number
	if typeof(state) == "table" and typeof(state.plantCount) == "number" then
		return math.max(0, math.floor(state.plantCount))
	end
	local plotId = if typeof(state) == "table" then state.plotId else nil
	if typeof(plotId) ~= "number" then
		return 0
	end
	local gw = Workspace:FindFirstChild("GameWorld")
	local plots = if gw then gw:FindFirstChild("Plots") else Workspace:FindFirstChild("Plots")
	local plotModel = if plots then plots:FindFirstChild("Plot_" .. tostring(plotId)) else nil
	local pf = if plotModel then plotModel:FindFirstChild("Plants") else nil
	if not pf then
		return 0
	end
	return #pf:GetChildren()
end

-- Raccourcit proprement les intitulés de quêtes longs pour éviter tout débordement sur téléphone
local function formatCompassObjectiveTitle(rawTitle: string, isCompact: boolean): string
	local s = sanitizeBrokenEmoji(rawTitle)
	if not isCompact then
		return s
	end
	s = string.gsub(s, "Méga%-Zombie Boss", "Boss")
	s = string.gsub(s, "Mauvaises herbes", "Herbes")
	s = string.gsub(s, "mauvaises herbes", "herbes")
	s = string.gsub(s, "Élimine", "Bats")
	s = string.gsub(s, "Termine la ", "")
	if #s > 22 then
		local trimmed = string.sub(s, 1, 22)
		local lastSpace = string.match(trimmed, "^(.*)%s+[^%s]*$")
		if lastSpace and #lastSpace >= 10 then
			s = lastSpace
		else
			s = trimmed
		end
	end
	return s
end

-- Sélectionne l'objectif non réclamé le plus proche d'être terminé, ou le prochain palier vague/greffe
local function resolveClosestObjective(screenGui: ScreenGui, state: any): (string, number, string, boolean)
	local cam = Workspace.CurrentCamera
	local vpY = if cam and cam.ViewportSize.Y > 0 then cam.ViewportSize.Y else screenGui.AbsoluteSize.Y
	local isCompact = vpY > 0 and vpY < 450

	local econ = if typeof(ConfigEconomyAndRetention) == "table"
			and typeof(ConfigEconomyAndRetention.ECONOMY) == "table"
		then ConfigEconomyAndRetention.ECONOMY
		else nil
	local graftCashCost = math.max(1, tonumber(econ and econ.ORGAN_GRAFT_COST) or 65)
	local graftPartsCost = math.max(1, tonumber(econ and econ.ORGAN_GRAFT_PARTS_COST) or 1)

	local questsState = if typeof(state) == "table" then state.quests else nil
	if typeof(questsState) == "table" then
		local bestEntry: { [string]: any }? = nil
		local bestScore = -1
		local bestOrder = 999

		local function scanList(list: any, listPriority: number)
			if typeof(list) ~= "table" then
				return
			end
			for idx, entry in ipairs(list) do
				if typeof(entry) == "table" and entry.claimed ~= true then
					local target = math.max(1, math.floor(tonumber(entry.target) or 1))
					local progress = math.clamp(math.floor(tonumber(entry.progress) or 0), 0, target)
					local ratio = math.clamp(progress / target, 0, 1)
					local isReady = (entry.canClaim == true) or (progress >= target)
					local score = if isReady then 2.0 else ratio
					local order = listPriority * 100 + idx
					if score > bestScore or (math.abs(score - bestScore) < 0.0001 and order < bestOrder) then
						bestScore = score
						bestOrder = order
						bestEntry = entry
					end
				end
			end
		end

		scanList(questsState.daily, 0)
		scanList(questsState.achievements, 1)

		if bestEntry then
			local target = math.max(1, math.floor(tonumber(bestEntry.target) or 1))
			local progress = math.clamp(math.floor(tonumber(bestEntry.progress) or 0), 0, target)
			local ratio = math.clamp(progress / target, 0, 1)
			local isReady = (bestEntry.canClaim == true) or (progress >= target)
			local shortTitle = formatCompassObjectiveTitle(tostring(bestEntry.title or "Objectif"), isCompact)
			local labelText = if isReady
				then string.format("✅ %s (%d/%d)", shortTitle, progress, target)
				else string.format("🎯 %s (%d/%d)", shortTitle, progress, target)

			local cashReward = math.max(0, math.floor(tonumber(bestEntry.reward) or 0))
			local partsReward = math.max(
				0,
				math.floor(
					tonumber(bestEntry.organPartsReward or bestEntry.rewardOrganParts or bestEntry.organParts) or 0
				)
			)
			local rewardPartsList: { string } = {}
			if cashReward > 0 then
				table.insert(rewardPartsList, string.format("+%d$", cashReward))
			end
			if partsReward > 0 then
				table.insert(rewardPartsList, string.format("+%d⚙️", partsReward))
			end
			local rewardText = table.concat(rewardPartsList, " ")
			return labelText, ratio, rewardText, isReady
		end
	end

	local wave = math.max(0, math.floor(tonumber(state.wave or state.currentWave) or 0))
	local isWaveActive = (state.waveActive == true) or (state.inWave == true)
	local organParts = math.max(0, math.floor(tonumber(state.organParts) or 0))
	local cash = math.floor(tonumber(state.cash) or 0)
	local juiceGauge = math.clamp(math.floor(tonumber(state.juiceGauge) or 0), 0, 100)
	local plantCount = getOwnPlantCount(state)

	local targetWave = if isWaveActive then math.max(1, wave) else (wave + 1)
	local waveBase = tonumber(econ and econ.WAVE_CLEAR_BONUS_BASE) or 25
	local wavePer = tonumber(econ and econ.WAVE_CLEAR_BONUS_PER_WAVE) or 12
	local estWaveCash = waveBase + targetWave * wavePer
	local estWaveParts = if typeof(ConfigEconomyAndRetention) == "table"
			and type(ConfigEconomyAndRetention.GetWaveOrganPartsReward) == "function"
		then ConfigEconomyAndRetention.GetWaveOrganPartsReward(targetWave)
		else 1
	local waveRewardText = string.format("+%d$ +%d⚙️", estWaveCash, estWaveParts)

	if plantCount == 0 then
		return "🌱 Pose une plante (0/1)", 0, "+60$", false
	elseif organParts >= graftPartsCost and cash >= graftCashCost then
		return if isCompact then "⚙️ Greffe prête (1/1)" else "⚙️ Greffe prête au Labo (1/1)",
			1,
			"Prêt !",
			true
	elseif isWaveActive then
		if juiceGauge >= 100 then
			return "⚡ Coup de Jus prêt (100%)", 1, waveRewardText, true
		end
		return string.format("⚔️ Vague %d • Jus %d%%", math.max(1, wave), juiceGauge),
			math.clamp(juiceGauge / 100, 0, 1),
			waveRewardText,
			false
	elseif wave == 0 then
		return "🚀 Lance Vague 1 (0/1)", 0.5, waveRewardText, false
	else
		local graftRatio = math.clamp(
			(math.min(cash / graftCashCost, 1) * 0.5) + (math.min(organParts / graftPartsCost, 1) * 0.5),
			0,
			1
		)
		return string.format(
			if isCompact then "🚀 Vague %d (%d/%d$)" else "🚀 Prochaine Vague %d (%d/%d$)",
			targetWave,
			math.min(cash, graftCashCost),
			graftCashCost
		),
			graftRatio,
			waveRewardText,
			false
	end
end

local FILTER_DEFS: { { id: HotbarFilter, label: string, width: number } } = {
	{ id = "All", label = "Tout", width = 62 },
	{ id = "Seeds", label = "Graines", width = 76 },
	{ id = "Hybrids", label = "Hybrides", width = 82 },
	{ id = "Tools", label = "Outils", width = 68 },
}

local function formatCompactSeedInfo(GameConfig: any, UIHelpers: any, state: any, seedKey: string): string
	if seedKey == "Shovel" then
		return "Pelle • Rembourse 50%"
	elseif seedKey == "WateringCan" then
		return "Arrosoir • -35% récolte"
	elseif seedKey == "Inspect" then
		return "Inspecter • Stats & +1"
	elseif seedKey == "Fertilizer" then
		local fertCount = if typeof(state) == "table" and typeof(state.inventory) == "table"
			then math.max(0, math.floor(tonumber(state.inventory.fertilizer) or 0))
			else 0
		return string.format("Engrais (x%d) • +15%% & x2 $", fertCount)
	end

	local displayName = sanitizeBrokenEmoji(UIHelpers.getSeedDisplayName(state, GameConfig, seedKey))
	local cost = UIHelpers.getSeedPlantCost(state, GameConfig, seedKey)
	local customSeeds = if typeof(state) == "table" then state.customSeeds else nil
	local customEntry = if typeof(customSeeds) == "table" then customSeeds[seedKey] else nil
	local prefix = if typeof(customEntry) == "table" and customEntry.isFavorite == true
		then "[FAV] "
		elseif typeof(customEntry) == "table" then "[HYB] "
		else ""
	return string.format("%s%s • %s", prefix, displayName, UIHelpers.formatCash(cost))
end

local function setStatPlateVisible(frame: Frame, showPlate: boolean, UISkinHelper: any, UIThemeAssets: any)
	local compactCorner = frame:FindFirstChild("__CompactStatCorner")
	local compactStroke = frame:FindFirstChild("__CompactStatStroke")
	if compactStroke and compactStroke:IsA("UIStroke") then
		compactStroke.Enabled = false
	end
	if compactCorner and compactCorner:IsA("UICorner") then
		compactCorner.CornerRadius = UDim.new(0, 0)
	end
	if showPlate then
		UISkinHelper.ApplyInsetSkin(frame, { sliceScale = 0.34 })
		local skinBg = frame:FindFirstChild("__UISkinBg")
		if skinBg and skinBg:IsA("GuiObject") then
			skinBg.Visible = UIThemeAssets.IsSkinEnabled()
		end
	else
		-- Style Candidat A / Pet Simulator 99 : zéro boîte grise derrière les compteurs, icônes + chiffres contourés 2.8 px
		frame.BackgroundTransparency = 1
		local skinBg = frame:FindFirstChild("__UISkinBg")
		if skinBg and skinBg:IsA("GuiObject") then
			skinBg.Visible = false
		end
		local fbStroke = frame:FindFirstChild("__UISkinFallbackStroke")
		if fbStroke and fbStroke:IsA("UIStroke") then
			fbStroke.Enabled = false
		end
	end
end

local function applyLeftTileCandidatAChrome(
	btn: TextButton,
	lbl: TextLabel,
	outline: UIStroke,
	_GW2: GW2Palette,
	_UISkinHelper: any,
	_UIThemeAssets: any,
	isCompactMode: boolean,
	isGoldTile: boolean,
	_isLaboTile: boolean
)
	local grad = btn:FindFirstChild("__CandidatATileGrad") :: UIGradient?
	local corner = btn:FindFirstChild("__CandidatATileCorner") :: UICorner?
	local stroke = btn:FindFirstChild("__CandidatATileStroke") :: UIStroke?
	local icon = btn:FindFirstChild("ActionIcon")

	-- Style flottant transparent Pet Simulator 99 (Mobile ET PC : ZERO boîte grise derrière les icônes, hitbox tactile >= 44 px conservée)
	btn.Size = if isCompactMode then UDim2.fromOffset(65, 66) else UDim2.fromOffset(68, 70)
	btn.BackgroundTransparency = 1
	local skinBg = btn:FindFirstChild("__UISkinBg")
	if skinBg and skinBg:IsA("GuiObject") then
		skinBg.Visible = false
	end
	local fbStroke = btn:FindFirstChild("__UISkinFallbackStroke")
	if fbStroke and fbStroke:IsA("UIStroke") then
		fbStroke.Enabled = false
	end
	if grad then
		grad.Enabled = false
	end
	if stroke then
		stroke.Enabled = false
	end
	if icon and icon:IsA("GuiObject") then
		if isCompactMode then
			icon.Size = UDim2.fromOffset(40, 40)
			icon.Position = UDim2.new(0.5, 0, 0, 4)
		else
			icon.Size = UDim2.fromOffset(44, 44)
			icon.Position = UDim2.new(0.5, 0, 0, 4)
		end
	end
	lbl.Position = UDim2.new(0.5, 0, 1, -3)
	lbl.Size = UDim2.new(1, 10, 0, 17)
	lbl.TextColor3 = if isGoldTile then Color3.fromRGB(255, 224, 92) else Color3.new(1, 1, 1)
	outline.Enabled = true
	outline.Thickness = 2.6
	outline.Transparency = 0
	outline.Color = Color3.fromRGB(9, 14, 20)
	local _ = corner
end

local IGNORED_COMPASS_REASONS: { [string]: boolean } = {
	Tutorial = true,
	Boss = true,
	Banner = true,
	Toast = true,
}

local MODAL_CONTAINER_NAMES: { [string]: boolean } = {
	MachinePanel = true,
	ShopPanel = true,
	CodexPanel = true,
	QuestsPanel = true,
	RetentionPanel = true,
	LeaderboardPanel = true,
	SettingsPanel = true,
	BossChestPanel = true,
	GameOverBackdrop = true,
	ParcelConfirmBackdrop = true,
	MenuDrawer = true,
}

local function isNamedOverlayVisible(screenGui: ScreenGui, frameName: string): boolean
	local inst = screenGui:FindFirstChild(frameName)
	return inst ~= nil and inst:IsA("GuiObject") and inst.Visible == true
end

-- Suppression des utilitaires devenus inutiles en mode 3 zones

local function buildTopAndCenterSection(
	ui: { [string]: any },
	ScreenGui: ScreenGui,
	rootTrove: any,
	UIHelpers: any,
	UISkinHelper: any,
	UIThemeAssets: any,
	GW2: GW2Palette,
	callbacks: HudCallbacks
)
	-- ========================================================================
	-- 1. TOP BAR UNIFIÉE GW2 (Acier-menthe riveté + feuilles aux coins)
	-- ========================================================================
	local TopBar = Instance.new("Frame")
	TopBar.Name = "TopBar"
	TopBar.AnchorPoint = Vector2.new(0, 0)
	TopBar.Position = UDim2.fromOffset(18, 74)
	TopBar.AutomaticSize = Enum.AutomaticSize.XY
	TopBar.Size = UDim2.fromOffset(0, 0)
	TopBar.BackgroundTransparency = 1
	TopBar.BorderSizePixel = 0
	TopBar.ClipsDescendants = false
	TopBar.ZIndex = 10
	TopBar.Parent = ScreenGui
	rootTrove:Add(TopBar)

	-- Touches organiques conservées (masquées en mode 3 zones Pet Sim 99)
	local topBarLeafLeft = UISkinHelper.AttachCornerLeaves(TopBar, {
		name = "TopBarLeafLeft",
		position = UDim2.new(0, -6, 0.5, 4),
		size = UDim2.fromOffset(30, 30),
		rotation = -30,
		zIndex = 9,
	})
	local topBarLeafRight = UISkinHelper.AttachCornerLeaves(TopBar, {
		name = "TopBarLeafRight",
		position = UDim2.new(1, 6, 0.5, 4),
		size = UDim2.fromOffset(30, 30),
		rotation = 30,
		zIndex = 9,
	})
	topBarLeafLeft.Visible = false
	topBarLeafRight.Visible = false

	-- Conteneur interne horizontal ultra-épuré (croquis Victoria : Temps/Vague + Argent)
	local TopBarContent = Instance.new("Frame")
	TopBarContent.Name = "Content"
	TopBarContent.BackgroundTransparency = 1
	TopBarContent.AutomaticSize = Enum.AutomaticSize.XY
	TopBarContent.Size = UDim2.fromOffset(0, 0)
	TopBarContent.ZIndex = 12
	TopBarContent.Parent = TopBar
	local topBarPadding = UIHelpers.addPadding(TopBarContent, 4, 14, 4, 14)

	local topBarLayout = Instance.new("UIListLayout")
	topBarLayout.FillDirection = Enum.FillDirection.Horizontal
	topBarLayout.SortOrder = Enum.SortOrder.LayoutOrder
	topBarLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	topBarLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	topBarLayout.Padding = UDim.new(0, 10)
	topBarLayout.Parent = TopBarContent

	local topBarGrad = Instance.new("UIGradient")
	topBarGrad.Name = "__CandidatATopGrad"
	topBarGrad.Rotation = 90
	topBarGrad.Color = ColorSequence.new(Color3.fromRGB(43, 65, 88), Color3.fromRGB(21, 34, 49))
	topBarGrad.Enabled = true
	topBarGrad.Parent = TopBar

	do
		local topBarCorner = Instance.new("UICorner")
		topBarCorner.Name = "__CandidatATopCorner"
		topBarCorner.CornerRadius = UDim.new(0, 10)
		topBarCorner.Parent = TopBar
	end

	local topBarStroke = Instance.new("UIStroke")
	topBarStroke.Name = "__CandidatATopStroke"
	topBarStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	topBarStroke.Color = Color3.fromRGB(169, 189, 196)
	topBarStroke.Thickness = 1.8
	topBarStroke.Enabled = true
	topBarStroke.Parent = TopBar

	-- Fabrique une plaque sombre encastrée (`Panel_GW2_Inset`) avec icône 24×24 et valeur non tronquée
	local function createTopInsetStat(
		name: string,
		order: number,
		hudIconKey: string,
		textColor: Color3,
		minWidth: number
	): (Frame, TextLabel, UISizeConstraint, UIStroke)
		local inset = Instance.new("Frame")
		inset.Name = name
		inset.LayoutOrder = order
		inset.AutomaticSize = Enum.AutomaticSize.X
		inset.Size = UDim2.fromOffset(0, 40)
		inset.BackgroundTransparency = 1
		inset.BorderSizePixel = 0
		inset.ZIndex = 13
		inset.Parent = TopBarContent
		UISkinHelper.ApplyInsetSkin(inset, { sliceScale = 0.34 })

		local sizeConstraint = Instance.new("UISizeConstraint")
		sizeConstraint.MinSize = Vector2.new(minWidth, 40)
		sizeConstraint.Parent = inset

		local content = Instance.new("Frame")
		content.Name = "Content"
		content.BackgroundTransparency = 1
		content.AutomaticSize = Enum.AutomaticSize.X
		content.Size = UDim2.fromScale(0, 1)
		content.ZIndex = 14
		content.Parent = inset
		UIHelpers.addPadding(content, 0, 2, 0, 0)

		local rowLayout = Instance.new("UIListLayout")
		rowLayout.FillDirection = Enum.FillDirection.Horizontal
		rowLayout.SortOrder = Enum.SortOrder.LayoutOrder
		rowLayout.HorizontalAlignment = Enum.HorizontalAlignment.Left
		rowLayout.VerticalAlignment = Enum.VerticalAlignment.Center
		rowLayout.Padding = UDim.new(0, 6)
		rowLayout.Parent = content

		UISkinHelper.CreateIcon("Hud", hudIconKey, {
			name = "BadgeIcon",
			size = UDim2.fromOffset(22, 22),
			layoutOrder = 1,
			zIndex = 15,
			parent = content,
		})

		local lbl = Instance.new("TextLabel")
		lbl.Name = "Label"
		lbl.LayoutOrder = 2
		lbl.BackgroundTransparency = 1
		lbl.AutomaticSize = Enum.AutomaticSize.X
		lbl.Size = UDim2.fromScale(0, 1)
		lbl.Font = Enum.Font.GothamBlack
		lbl.TextSize = 16
		lbl.TextColor3 = textColor
		lbl.TextTruncate = Enum.TextTruncate.None
		lbl.Text = ""
		lbl.ZIndex = 15
		lbl.Parent = content
		local outline = addTextOutline(lbl, 2.0, GW2.InkOutline, 0.04)

		return inset, lbl, sizeConstraint, outline
	end

	-- Bloc 0 (gauche de la barre haut) : Temps / Vague courant (croquis Victoria)
	local WaveTimeStat = Instance.new("Frame")
	WaveTimeStat.Name = "WaveTimeStat"
	WaveTimeStat.LayoutOrder = 1
	WaveTimeStat.AutomaticSize = Enum.AutomaticSize.X
	WaveTimeStat.Size = UDim2.fromOffset(0, 28)
	WaveTimeStat.BackgroundTransparency = 1
	WaveTimeStat.BorderSizePixel = 0
	WaveTimeStat.ZIndex = 13
	WaveTimeStat.Parent = TopBarContent

	local WaveTimeLabel = Instance.new("TextLabel")
	WaveTimeLabel.Name = "Label"
	WaveTimeLabel.BackgroundTransparency = 1
	WaveTimeLabel.AutomaticSize = Enum.AutomaticSize.X
	WaveTimeLabel.Size = UDim2.fromScale(0, 1)
	WaveTimeLabel.Font = Enum.Font.GothamBlack
	WaveTimeLabel.TextSize = 18
	WaveTimeLabel.TextColor3 = GW2.TextPrimary
	WaveTimeLabel.TextTruncate = Enum.TextTruncate.None
	WaveTimeLabel.Text = "⏱️ Vague 1 prête"
	WaveTimeLabel.ZIndex = 15
	WaveTimeLabel.Parent = WaveTimeStat
	local WaveTimeOutline = addTextOutline(WaveTimeLabel, 2.0, GW2.InkOutline, 0.06)

	local TopBarDivider = Instance.new("Frame")
	TopBarDivider.Name = "TopBarDivider"
	TopBarDivider.LayoutOrder = 2
	TopBarDivider.Size = UDim2.fromOffset(2, 20)
	TopBarDivider.BackgroundColor3 = Color3.fromRGB(169, 189, 196)
	TopBarDivider.BackgroundTransparency = 0.45
	TopBarDivider.BorderSizePixel = 0
	TopBarDivider.ZIndex = 14
	TopBarDivider.Parent = TopBarContent

	-- Bloc 1 (droite de la barre haut) : BrainCash (argent uniquement sur HUD principal)
	local CashBadge, CashLabel, cashBadgeConstraint, CashOutline =
		createTopInsetStat("CashBadge", 3, "BrainCash", GW2.GoldText, 72)
	CashLabel.Text = "75 $"

	local cashPulseScale = Instance.new("UIScale")
	cashPulseScale.Name = "GainPulseScale"
	cashPulseScale.Scale = 1
	cashPulseScale.Parent = CashBadge

	-- Bloc 2 (caché sur HUD principal ultra-minimaliste, visible dans le Labo) : OrganParts
	local OrganPartsBadge, OrganPartsLabel, organBadgeConstraint, OrganPartsOutline =
		createTopInsetStat("OrganPartsBadge", 5, "OrganParts", GW2.TextPrimary, 54)
	OrganPartsLabel.Text = "2"
	OrganPartsBadge.Visible = false

	local organPulseScale = Instance.new("UIScale")
	organPulseScale.Name = "GainPulseScale"
	organPulseScale.Scale = 1
	organPulseScale.Parent = OrganPartsBadge

	-- Bloc 3 (affiché discrètement UNIQUEMENT si le jardin a subi des dégâts : hp < maxHp)
	local HpBadge = Instance.new("Frame")
	HpBadge.Name = "HpBadge"
	HpBadge.LayoutOrder = 4
	HpBadge.Size = UDim2.fromOffset(82, 28)
	HpBadge.BackgroundTransparency = 1
	HpBadge.BorderSizePixel = 0
	HpBadge.ClipsDescendants = false
	HpBadge.Visible = false
	HpBadge.ZIndex = 13
	HpBadge.Parent = TopBarContent

	local HpTrack = Instance.new("Frame")
	HpTrack.Name = "HpTrack"
	HpTrack.Position = UDim2.fromOffset(5, 5)
	HpTrack.Size = UDim2.new(1, -10, 1, -10)
	HpTrack.BackgroundColor3 = GW2.SlateDeep
	HpTrack.BackgroundTransparency = 0.12
	HpTrack.BorderSizePixel = 0
	HpTrack.ClipsDescendants = true
	HpTrack.ZIndex = 14
	HpTrack.Parent = HpBadge
	UIHelpers.addCorner(HpTrack, 6)

	local HpFill = Instance.new("Frame")
	HpFill.Name = "HpFill"
	HpFill.Position = UDim2.fromScale(0, 0)
	HpFill.Size = UDim2.fromScale(1, 1)
	HpFill.BackgroundColor3 = GW2.GreenBg
	HpFill.BorderSizePixel = 0
	HpFill.ZIndex = 15
	HpFill.Parent = HpTrack
	UIHelpers.addCorner(HpFill, 6)

	do
		local hpFillGrad = Instance.new("UIGradient")
		hpFillGrad.Rotation = 90
		hpFillGrad.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(196, 224, 198)),
		})
		hpFillGrad.Parent = HpFill
	end

	local HpOverlay = Instance.new("Frame")
	HpOverlay.Name = "Content"
	HpOverlay.BackgroundTransparency = 1
	HpOverlay.Size = UDim2.fromScale(1, 1)
	HpOverlay.ZIndex = 16
	HpOverlay.Parent = HpBadge

	local hpHeartIcon = UISkinHelper.CreateIcon("Hud", "Heart", {
		name = "HeartIcon",
		size = UDim2.fromOffset(20, 20),
		position = UDim2.new(0, 10, 0.5, 0),
		anchorPoint = Vector2.new(0, 0.5),
		zIndex = 17,
		parent = HpOverlay,
	})

	local HpLabel = Instance.new("TextLabel")
	HpLabel.Name = "Label"
	HpLabel.BackgroundTransparency = 1
	HpLabel.Position = UDim2.fromOffset(30, 0)
	HpLabel.Size = UDim2.new(1, -36, 1, 0)
	HpLabel.Font = Enum.Font.GothamBlack
	HpLabel.TextSize = 13
	HpLabel.TextXAlignment = Enum.TextXAlignment.Center
	HpLabel.TextTruncate = Enum.TextTruncate.None
	HpLabel.TextColor3 = GW2.TextPrimary
	HpLabel.Text = "VIE JARDIN 5/5"
	HpLabel.ZIndex = 17
	HpLabel.Parent = HpOverlay
	local HpOutline = addTextOutline(HpLabel, 2.0, GW2.InkOutline, 0.04)

	-- Bloc d'action unique à droite (placé dans RightHudStack en inter-vague sans bonus / début / GameOver)
	local StartWaveButton = Instance.new("TextButton")
	StartWaveButton.Name = "StartWaveButton"
	StartWaveButton.LayoutOrder = 1
	StartWaveButton.Size = UDim2.fromOffset(186, 50)
	StartWaveButton.AutoButtonColor = false
	StartWaveButton.Text = ""
	StartWaveButton.Selectable = true
	StartWaveButton.Visible = false
	StartWaveButton.ZIndex = 14
	StartWaveButton.Parent = ScreenGui

	local startWaveConstraint = Instance.new("UISizeConstraint")
	startWaveConstraint.MinSize = Vector2.new(124, 44)
	startWaveConstraint.MaxSize = Vector2.new(238, 56)
	startWaveConstraint.Parent = StartWaveButton

	local startWaveContent = Instance.new("Frame")
	startWaveContent.Name = "Content"
	startWaveContent.BackgroundTransparency = 1
	startWaveContent.Size = UDim2.fromScale(1, 1)
	startWaveContent.ZIndex = 14
	startWaveContent.Parent = StartWaveButton
	local startWavePadding = UIHelpers.addPadding(startWaveContent, 0, 8, 0, 8)

	do
		local startWaveLayout = Instance.new("UIListLayout")
		startWaveLayout.FillDirection = Enum.FillDirection.Horizontal
		startWaveLayout.SortOrder = Enum.SortOrder.LayoutOrder
		startWaveLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
		startWaveLayout.VerticalAlignment = Enum.VerticalAlignment.Center
		startWaveLayout.Padding = UDim.new(0, 5)
		startWaveLayout.Parent = startWaveContent
	end

	local startWaveIcon = UISkinHelper.CreateIcon("Hud", "Vague", {
		name = "WaveIcon",
		size = UDim2.fromOffset(18, 18),
		layoutOrder = 1,
		zIndex = 15,
		parent = startWaveContent,
	})

	local StartWaveLabel = Instance.new("TextLabel")
	StartWaveLabel.Name = "Label"
	StartWaveLabel.LayoutOrder = 2
	StartWaveLabel.BackgroundTransparency = 1
	StartWaveLabel.AutomaticSize = Enum.AutomaticSize.X
	StartWaveLabel.Size = UDim2.fromScale(0, 1)
	StartWaveLabel.Font = Enum.Font.GothamBlack
	StartWaveLabel.TextScaled = true
	StartWaveLabel.TextSize = 15
	StartWaveLabel.TextTruncate = Enum.TextTruncate.None
	StartWaveLabel.TextColor3 = GW2.TextPrimary
	StartWaveLabel.Text = "LANCER VAGUE"
	StartWaveLabel.ZIndex = 15
	StartWaveLabel.Parent = startWaveContent
	local StartWaveTextConstraint = Instance.new("UITextSizeConstraint")
	StartWaveTextConstraint.MinTextSize = 12
	StartWaveTextConstraint.MaxTextSize = 15
	StartWaveTextConstraint.Parent = StartWaveLabel
	local StartWaveOutline = addTextOutline(StartWaveLabel, 2.0, GW2.InkOutline, 0.04)

	local startWaveCompactGradient = Instance.new("UIGradient")
	startWaveCompactGradient.Name = "CandidatAGreenGradient"
	startWaveCompactGradient.Rotation = 90
	startWaveCompactGradient.Color = ColorSequence.new(Color3.fromRGB(95, 232, 104), Color3.fromRGB(42, 164, 54))
	startWaveCompactGradient.Enabled = false
	startWaveCompactGradient.Parent = StartWaveButton

	local startWaveCompactStroke = Instance.new("UIStroke")
	startWaveCompactStroke.Name = "CandidatAStroke"
	startWaveCompactStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	startWaveCompactStroke.Color = Color3.fromRGB(13, 22, 34)
	startWaveCompactStroke.Thickness = 2
	startWaveCompactStroke.Enabled = false
	startWaveCompactStroke.Parent = StartWaveButton

	do
		local c = Instance.new("UICorner")
		c.Name = "CandidatACorner"
		c.CornerRadius = UDim.new(0, 10)
		c.Parent = StartWaveButton
	end

	UISkinHelper.ApplyButtonSkin(StartWaveButton, "Green", { sliceScale = 0.36 })
	wireMicroPress(rootTrove, StartWaveButton)

	rootTrove:Connect(StartWaveButton.MouseButton1Click, function()
		AudioManager.PlayUI("Click")
		callbacks.OnStartOrRestartWave()
	end)

	-- WaveBadge conservé caché en mode 3 zones Pet Sim 99 (pour compatibilité d'API)
	local WaveBadge = Instance.new("Frame")
	WaveBadge.Name = "WaveBadge"
	WaveBadge.AnchorPoint = Vector2.new(0.5, 0)
	WaveBadge.Position = UDim2.new(0.5, 0, 0, 62)
	WaveBadge.AutomaticSize = Enum.AutomaticSize.X
	WaveBadge.Size = UDim2.fromOffset(0, 26)
	WaveBadge.BackgroundTransparency = 1
	WaveBadge.BorderSizePixel = 0
	WaveBadge.Visible = false
	WaveBadge.ZIndex = 11
	WaveBadge.Parent = ScreenGui
	rootTrove:Add(WaveBadge)
	UISkinHelper.ApplyHeaderSkin(WaveBadge, { sliceScale = 0.34 })

	do
		local waveBadgeConstraint = Instance.new("UISizeConstraint")
		waveBadgeConstraint.MinSize = Vector2.new(118, 26)
		waveBadgeConstraint.MaxSize = Vector2.new(300, 26)
		waveBadgeConstraint.Parent = WaveBadge
	end

	local WaveBadgeContent = Instance.new("Frame")
	WaveBadgeContent.Name = "Content"
	WaveBadgeContent.BackgroundTransparency = 1
	WaveBadgeContent.AutomaticSize = Enum.AutomaticSize.X
	WaveBadgeContent.Size = UDim2.fromScale(0, 1)
	WaveBadgeContent.ZIndex = 12
	WaveBadgeContent.Parent = WaveBadge
	UIHelpers.addPadding(WaveBadgeContent, 0, 14, 0, 14)

	local WaveLabel = Instance.new("TextLabel")
	WaveLabel.Name = "Label"
	WaveLabel.BackgroundTransparency = 1
	WaveLabel.AutomaticSize = Enum.AutomaticSize.X
	WaveLabel.Size = UDim2.fromScale(0, 1)
	WaveLabel.Font = Enum.Font.GothamBlack
	WaveLabel.TextSize = 12
	WaveLabel.TextXAlignment = Enum.TextXAlignment.Center
	WaveLabel.TextTruncate = Enum.TextTruncate.None
	WaveLabel.TextColor3 = GW2.TextPrimary
	WaveLabel.Text = "VAGUE 0 • #1"
	WaveLabel.ZIndex = 13
	WaveLabel.Parent = WaveBadgeContent
	addTextOutline(WaveLabel, 1.5, GW2.InkOutline, 0.12)

	do
		local waveLabelConstraint = Instance.new("UISizeConstraint")
		waveLabelConstraint.MaxSize = Vector2.new(272, 26)
		waveLabelConstraint.Parent = WaveLabel
	end

	-- Carte d'objectif permanente GW2 (`290×30` compact / `340×40` PC) avec libellé à gauche et récompense ancrée à droite
	local MiniCompass = Instance.new("Frame")
	MiniCompass.Name = "MiniCompass"
	MiniCompass.AnchorPoint = Vector2.new(0.5, 0)
	MiniCompass.Position = UDim2.new(0.5, 0, 0, 96)
	MiniCompass.AutomaticSize = Enum.AutomaticSize.None
	MiniCompass.Size = UDim2.fromOffset(340, 40)
	MiniCompass.BackgroundTransparency = 1
	MiniCompass.BorderSizePixel = 0
	MiniCompass.Visible = true
	MiniCompass.ZIndex = 11
	MiniCompass.Parent = ScreenGui
	rootTrove:Add(MiniCompass)
	UISkinHelper.ApplyInsetSkin(MiniCompass, {
		sliceScale = 0.34,
		fallbackColor = Color3.fromRGB(28, 43, 58), -- #1C2B3A (GW2 sombre)
		fallbackStroke = Color3.fromRGB(169, 189, 196), -- #A9BDC4 (acier riveté)
	})

	local miniCompassConstraint = Instance.new("UISizeConstraint")
	miniCompassConstraint.MinSize = Vector2.new(260, 30)
	miniCompassConstraint.MaxSize = Vector2.new(380, 40)
	miniCompassConstraint.Parent = MiniCompass

	local MiniCompassContent = Instance.new("Frame")
	MiniCompassContent.Name = "Content"
	MiniCompassContent.BackgroundTransparency = 1
	MiniCompassContent.AutomaticSize = Enum.AutomaticSize.None
	MiniCompassContent.Size = UDim2.fromScale(1, 1)
	MiniCompassContent.ZIndex = 12
	MiniCompassContent.Parent = MiniCompass
	local miniCompassPadding = UIHelpers.addPadding(MiniCompassContent, 5, 10, 5, 10)

	local miniCompassGradient = Instance.new("UIGradient")
	miniCompassGradient.Name = "CandidatAGradient"
	miniCompassGradient.Rotation = 90
	miniCompassGradient.Color = ColorSequence.new(Color3.fromRGB(43, 65, 88), Color3.fromRGB(21, 34, 49))
	miniCompassGradient.Enabled = false
	miniCompassGradient.Parent = MiniCompass

	local miniCompassBorderStroke = Instance.new("UIStroke")
	miniCompassBorderStroke.Name = "CandidatAStroke"
	miniCompassBorderStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	miniCompassBorderStroke.Color = Color3.fromRGB(169, 189, 196)
	miniCompassBorderStroke.Thickness = 2
	miniCompassBorderStroke.Enabled = false
	miniCompassBorderStroke.Parent = MiniCompass

	do
		local c = Instance.new("UICorner")
		c.Name = "CandidatACorner"
		c.CornerRadius = UDim.new(0, 10)
		c.Parent = MiniCompass
	end

	local miniCompassColLayout = Instance.new("UIListLayout")
	miniCompassColLayout.FillDirection = Enum.FillDirection.Vertical
	miniCompassColLayout.SortOrder = Enum.SortOrder.LayoutOrder
	miniCompassColLayout.HorizontalAlignment = Enum.HorizontalAlignment.Left
	miniCompassColLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	miniCompassColLayout.Padding = UDim.new(0, 3)
	miniCompassColLayout.Parent = MiniCompassContent

	-- Ligne haute : libellé ancré à gauche (`1, -70`) + badge récompense ancré dur à droite (0 vide inutile)
	local MiniCompassTopRow = Instance.new("Frame")
	MiniCompassTopRow.Name = "TopRow"
	MiniCompassTopRow.LayoutOrder = 1
	MiniCompassTopRow.BackgroundTransparency = 1
	MiniCompassTopRow.AutomaticSize = Enum.AutomaticSize.None
	MiniCompassTopRow.Size = UDim2.new(1, 0, 0, 18)
	MiniCompassTopRow.ZIndex = 12
	MiniCompassTopRow.Parent = MiniCompassContent

	local MiniCompassLabel = Instance.new("TextLabel")
	MiniCompassLabel.Name = "Label"
	MiniCompassLabel.BackgroundTransparency = 1
	MiniCompassLabel.AnchorPoint = Vector2.new(0, 0.5)
	MiniCompassLabel.Position = UDim2.fromScale(0, 0.5)
	MiniCompassLabel.AutomaticSize = Enum.AutomaticSize.None
	MiniCompassLabel.Size = UDim2.new(1, -70, 1, 0)
	MiniCompassLabel.Font = Enum.Font.GothamBlack
	MiniCompassLabel.TextScaled = true
	MiniCompassLabel.TextSize = 14
	MiniCompassLabel.TextXAlignment = Enum.TextXAlignment.Left
	MiniCompassLabel.TextTruncate = Enum.TextTruncate.None
	MiniCompassLabel.TextColor3 = Color3.fromRGB(234, 244, 255)
	MiniCompassLabel.Text = "🌱 Pose une plante (0/1)"
	MiniCompassLabel.ZIndex = 13
	MiniCompassLabel.Parent = MiniCompassTopRow
	local miniCompassLblTextConstraint = Instance.new("UITextSizeConstraint")
	miniCompassLblTextConstraint.MinTextSize = 10
	miniCompassLblTextConstraint.MaxTextSize = 14
	miniCompassLblTextConstraint.Parent = MiniCompassLabel
	local miniCompassLblOutline = addTextOutline(MiniCompassLabel, 2.4, Color3.fromRGB(9, 14, 20), 0)

	-- Badge de récompense exacte ancré à droite (+250$) avec dégradé or brillant Candidat A
	local MiniCompassRewardBadge = Instance.new("Frame")
	MiniCompassRewardBadge.Name = "RewardBadge"
	MiniCompassRewardBadge.AnchorPoint = Vector2.new(1, 0.5)
	MiniCompassRewardBadge.Position = UDim2.fromScale(1, 0.5)
	MiniCompassRewardBadge.AutomaticSize = Enum.AutomaticSize.X
	MiniCompassRewardBadge.Size = UDim2.fromOffset(0, 18)
	MiniCompassRewardBadge.BackgroundColor3 = Color3.new(1, 1, 1)
	MiniCompassRewardBadge.BorderSizePixel = 0
	MiniCompassRewardBadge.Visible = true
	MiniCompassRewardBadge.ZIndex = 13
	MiniCompassRewardBadge.Parent = MiniCompassTopRow
	UIHelpers.addCorner(MiniCompassRewardBadge, 6)
	local miniCompassRewardStroke = UIHelpers.addStroke(MiniCompassRewardBadge, Color3.fromRGB(108, 66, 8), 1.4)
	UIHelpers.addPadding(MiniCompassRewardBadge, 0, 7, 0, 7)

	do
		local miniCompassRewardGrad = Instance.new("UIGradient")
		miniCompassRewardGrad.Name = "GoldPillGradient"
		miniCompassRewardGrad.Rotation = 90
		miniCompassRewardGrad.Color = ColorSequence.new(Color3.fromRGB(255, 226, 106), Color3.fromRGB(222, 155, 30))
		miniCompassRewardGrad.Parent = MiniCompassRewardBadge
	end

	local MiniCompassRewardLabel = Instance.new("TextLabel")
	MiniCompassRewardLabel.Name = "RewardLabel"
	MiniCompassRewardLabel.BackgroundTransparency = 1
	MiniCompassRewardLabel.AutomaticSize = Enum.AutomaticSize.X
	MiniCompassRewardLabel.Size = UDim2.fromScale(0, 1)
	MiniCompassRewardLabel.Font = Enum.Font.GothamBlack
	MiniCompassRewardLabel.TextSize = 12
	MiniCompassRewardLabel.TextXAlignment = Enum.TextXAlignment.Center
	MiniCompassRewardLabel.TextTruncate = Enum.TextTruncate.None
	MiniCompassRewardLabel.TextColor3 = Color3.new(1, 1, 1)
	MiniCompassRewardLabel.Text = "+60$"
	MiniCompassRewardLabel.ZIndex = 14
	MiniCompassRewardLabel.Parent = MiniCompassRewardBadge
	local miniCompassRewardOutline = addTextOutline(MiniCompassRewardLabel, 2.4, Color3.fromRGB(9, 14, 20), 0)

	-- Mini-barre de progression pleine largeur (6 px dans gouttière #0E1824)
	local MiniCompassProgressFill = Instance.new("Frame")
	do
		local MiniCompassProgressTrack = Instance.new("Frame")
		MiniCompassProgressTrack.Name = "ProgressTrack"
		MiniCompassProgressTrack.LayoutOrder = 2
		MiniCompassProgressTrack.Size = UDim2.new(1, 0, 0, 6)
		MiniCompassProgressTrack.BackgroundColor3 = Color3.fromRGB(14, 24, 36) -- #0E1824
		MiniCompassProgressTrack.BorderSizePixel = 0
		MiniCompassProgressTrack.ClipsDescendants = true
		MiniCompassProgressTrack.ZIndex = 12
		MiniCompassProgressTrack.Parent = MiniCompassContent
		UIHelpers.addCorner(MiniCompassProgressTrack, 3)

		MiniCompassProgressFill.Name = "ProgressFill"
		MiniCompassProgressFill.Size = UDim2.fromScale(0, 1)
		MiniCompassProgressFill.BackgroundColor3 = Color3.fromRGB(255, 216, 89) -- #FFD859
		MiniCompassProgressFill.BorderSizePixel = 0
		MiniCompassProgressFill.ZIndex = 13
		MiniCompassProgressFill.Parent = MiniCompassProgressTrack
		UIHelpers.addCorner(MiniCompassProgressFill, 3)
	end

	-- Conteneur discipliné unique à droite pour mobile (`UIListLayout` vertical 5 px, 0 chevauchement)
	local RightHudStack = Instance.new("Frame")
	RightHudStack.Name = "RightHudStack"
	RightHudStack.AnchorPoint = Vector2.new(1, 0)
	RightHudStack.Position = UDim2.new(1, -10, 0, 48)
	RightHudStack.AutomaticSize = Enum.AutomaticSize.XY
	RightHudStack.Size = UDim2.fromOffset(0, 0)
	RightHudStack.BackgroundTransparency = 1
	RightHudStack.BorderSizePixel = 0
	RightHudStack.Visible = false
	RightHudStack.ZIndex = 12
	RightHudStack.Parent = ScreenGui
	rootTrove:Add(RightHudStack)

	do
		local rightHudStackLayout = Instance.new("UIListLayout")
		rightHudStackLayout.FillDirection = Enum.FillDirection.Vertical
		rightHudStackLayout.SortOrder = Enum.SortOrder.LayoutOrder
		rightHudStackLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
		rightHudStackLayout.VerticalAlignment = Enum.VerticalAlignment.Top
		rightHudStackLayout.Padding = UDim.new(0, 5)
		rightHudStackLayout.Parent = RightHudStack
	end

	-- Gros bouton vert inter-vagues « Vague suivante (+10 % de pièces d’or) » (dégradé brillant Candidat A sur mobile)
	local NextWaveButton = Instance.new("TextButton")
	NextWaveButton.Name = "NextWaveButton"
	NextWaveButton.LayoutOrder = 2
	NextWaveButton.AnchorPoint = Vector2.new(1, 0.5)
	NextWaveButton.Position = UDim2.new(1, -18, 0.5, 0)
	NextWaveButton.Size = UDim2.fromOffset(238, 54)
	NextWaveButton.AutoButtonColor = false
	NextWaveButton.Text = ""
	NextWaveButton.Selectable = true
	NextWaveButton.Visible = false
	NextWaveButton.ZIndex = 15
	NextWaveButton.Parent = RightHudStack
	rootTrove:Add(NextWaveButton)
	UISkinHelper.ApplyButtonSkin(NextWaveButton, "Green", {
		sliceScale = 0.36,
		fallbackColor = Color3.fromRGB(73, 198, 82), -- #49C652
		fallbackStroke = Color3.fromRGB(22, 68, 28),
	})

	local nextWaveCompactGrad = Instance.new("UIGradient")
	nextWaveCompactGrad.Name = "CandidatAGreenGradient"
	nextWaveCompactGrad.Rotation = 90
	nextWaveCompactGrad.Color = ColorSequence.new(Color3.fromRGB(94, 230, 102), Color3.fromRGB(43, 166, 54))
	nextWaveCompactGrad.Enabled = false
	nextWaveCompactGrad.Parent = NextWaveButton

	do
		local nextWaveCompactCorner = Instance.new("UICorner")
		nextWaveCompactCorner.Name = "CandidatACorner"
		nextWaveCompactCorner.CornerRadius = UDim.new(0, 10)
		nextWaveCompactCorner.Parent = NextWaveButton
	end

	local nextWaveCompactStroke = Instance.new("UIStroke")
	nextWaveCompactStroke.Name = "CandidatAStroke"
	nextWaveCompactStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	nextWaveCompactStroke.Color = Color3.fromRGB(13, 22, 34)
	nextWaveCompactStroke.Thickness = 2
	nextWaveCompactStroke.Enabled = false
	nextWaveCompactStroke.Parent = NextWaveButton

	local nextWaveHighlight = Instance.new("Frame")
	nextWaveHighlight.Name = "TopHighlight"
	nextWaveHighlight.AnchorPoint = Vector2.new(0.5, 0)
	nextWaveHighlight.Position = UDim2.new(0.5, 0, 0, 2)
	nextWaveHighlight.Size = UDim2.new(1, -14, 0, 2)
	nextWaveHighlight.BackgroundColor3 = Color3.new(1, 1, 1)
	nextWaveHighlight.BackgroundTransparency = 0.78
	nextWaveHighlight.BorderSizePixel = 0
	nextWaveHighlight.Visible = false
	nextWaveHighlight.ZIndex = 16
	nextWaveHighlight.Parent = NextWaveButton
	UIHelpers.addCorner(nextWaveHighlight, 1)
	wireMicroPress(rootTrove, NextWaveButton)
	rootTrove:Connect(NextWaveButton.MouseEnter, function()
		if not UIThemeAssets.IsSkinEnabled() and hasHoverPointer() and NextWaveButton.Active then
			NextWaveButton.BackgroundColor3 = Color3.fromRGB(92, 217, 101) -- #5CD965
		end
	end)
	rootTrove:Connect(NextWaveButton.MouseLeave, function()
		if not UIThemeAssets.IsSkinEnabled() then
			NextWaveButton.BackgroundColor3 = Color3.fromRGB(73, 198, 82) -- #49C652
		end
	end)

	local NextWaveLabel = Instance.new("TextLabel")
	do
		local NextWaveContent = Instance.new("Frame")
		NextWaveContent.Name = "Content"
		NextWaveContent.BackgroundTransparency = 1
		NextWaveContent.Size = UDim2.fromScale(1, 1)
		NextWaveContent.ZIndex = 16
		NextWaveContent.Parent = NextWaveButton
		UIHelpers.addPadding(NextWaveContent, 4, 8, 4, 8)

		NextWaveLabel.Name = "Label"
		NextWaveLabel.BackgroundTransparency = 1
		NextWaveLabel.Size = UDim2.fromScale(1, 1)
		NextWaveLabel.Font = Enum.Font.GothamBlack
		NextWaveLabel.TextWrapped = true
		NextWaveLabel.TextScaled = true
		NextWaveLabel.TextColor3 = GW2.TextPrimary
		NextWaveLabel.Text = "Vague suivante (+10 % de pièces d’or)"
		NextWaveLabel.ZIndex = 17
		NextWaveLabel.Parent = NextWaveContent
	end
	local nextWaveTextConstraint = Instance.new("UITextSizeConstraint")
	nextWaveTextConstraint.MinTextSize = 10
	nextWaveTextConstraint.MaxTextSize = 14
	nextWaveTextConstraint.Parent = NextWaveLabel
	addTextOutline(NextWaveLabel, 1.5, Color3.fromRGB(16, 62, 22), 0.14)
	ScreenGui:SetAttribute("NextWaveButtonBottomY", 0)

	ui.TopBar = TopBar
	ui.topBarLeafLeft = topBarLeafLeft
	ui.topBarLeafRight = topBarLeafRight
	ui.topBarPadding = topBarPadding
	ui.topBarLayout = topBarLayout
	ui.WaveTimeStat = WaveTimeStat
	ui.WaveTimeLabel = WaveTimeLabel
	ui.WaveTimeOutline = WaveTimeOutline
	ui.TopBarDivider = TopBarDivider
	ui.CashBadge = CashBadge
	ui.CashLabel = CashLabel
	ui.cashBadgeConstraint = cashBadgeConstraint
	ui.CashOutline = CashOutline
	ui.cashPulseScale = cashPulseScale
	ui.HpBadge = HpBadge
	ui.HpTrack = HpTrack
	ui.HpFill = HpFill
	ui.hpHeartIcon = hpHeartIcon
	ui.HpLabel = HpLabel
	ui.HpOutline = HpOutline
	ui.StartWaveButton = StartWaveButton
	ui.startWaveConstraint = startWaveConstraint
	ui.startWaveContent = startWaveContent
	ui.startWavePadding = startWavePadding
	ui.startWaveIcon = startWaveIcon
	ui.StartWaveLabel = StartWaveLabel
	ui.StartWaveTextConstraint = StartWaveTextConstraint
	ui.StartWaveOutline = StartWaveOutline
	ui.startWaveCompactGradient = startWaveCompactGradient
	ui.startWaveCompactStroke = startWaveCompactStroke
	ui.OrganPartsBadge = OrganPartsBadge
	ui.OrganPartsLabel = OrganPartsLabel
	ui.organBadgeConstraint = organBadgeConstraint
	ui.OrganPartsOutline = OrganPartsOutline
	ui.organPulseScale = organPulseScale
	ui.WaveBadge = WaveBadge
	ui.WaveLabel = WaveLabel
	ui.MiniCompass = MiniCompass
	ui.miniCompassConstraint = miniCompassConstraint
	ui.miniCompassPadding = miniCompassPadding
	ui.miniCompassGradient = miniCompassGradient
	ui.miniCompassBorderStroke = miniCompassBorderStroke
	ui.miniCompassColLayout = miniCompassColLayout
	ui.MiniCompassTopRow = MiniCompassTopRow
	ui.MiniCompassLabel = MiniCompassLabel
	ui.miniCompassLblOutline = miniCompassLblOutline
	ui.miniCompassLblTextConstraint = miniCompassLblTextConstraint
	ui.MiniCompassRewardBadge = MiniCompassRewardBadge
	ui.miniCompassRewardStroke = miniCompassRewardStroke
	ui.MiniCompassRewardLabel = MiniCompassRewardLabel
	ui.miniCompassRewardOutline = miniCompassRewardOutline
	ui.MiniCompassProgressFill = MiniCompassProgressFill
	ui.RightHudStack = RightHudStack
	ui.NextWaveButton = NextWaveButton
	ui.nextWaveCompactGrad = nextWaveCompactGrad
	ui.nextWaveCompactStroke = nextWaveCompactStroke
	ui.nextWaveHighlight = nextWaveHighlight
	ui.NextWaveLabel = NextWaveLabel
	ui.nextWaveTextConstraint = nextWaveTextConstraint
end

local function buildLeftAndMenuSection(
	ui: { [string]: any },
	ScreenGui: ScreenGui,
	rootTrove: any,
	UIHelpers: any,
	UISkinHelper: any,
	UIThemeAssets: any,
	GW2: GW2Palette,
	callbacks: HudCallbacks,
	menuToggleListeners: { (boolean) -> () },
	menuState: {
		isMenuDrawerOpen: boolean,
		lastQuestsGoldState: boolean,
		lastAutoWaveVariant: string,
	}
)
	-- ========================================================================
	-- 2. COLONNE GAUCHE : 3 TUILES ARDOISE UNIFIÉES (`Slot_GW2_Slate`)
	-- ========================================================================
	local LeftNavColumn = Instance.new("Frame")
	LeftNavColumn.Name = "LeftNavColumn"
	LeftNavColumn.AnchorPoint = Vector2.new(0, 0.5)
	LeftNavColumn.Position = UDim2.new(0, 12, 0.38, 0)
	LeftNavColumn.AutomaticSize = Enum.AutomaticSize.XY
	LeftNavColumn.Size = UDim2.fromOffset(0, 0)
	LeftNavColumn.BackgroundTransparency = 1
	LeftNavColumn.ClipsDescendants = false
	LeftNavColumn.ZIndex = 10
	LeftNavColumn.Parent = ScreenGui
	rootTrove:Add(LeftNavColumn)

	local leftNavLayout = Instance.new("UIListLayout")
	leftNavLayout.FillDirection = Enum.FillDirection.Horizontal
	leftNavLayout.SortOrder = Enum.SortOrder.LayoutOrder
	leftNavLayout.HorizontalAlignment = Enum.HorizontalAlignment.Left
	leftNavLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	leftNavLayout.Padding = UDim.new(0, 8)
	leftNavLayout.Parent = LeftNavColumn

	-- 2e colonne compacte mobile (vpY < 450) : héberge Déplacer & Coup de Jus en haut-gauche sans toucher le Thumbstick
	local LeftActionColumn = Instance.new("Frame")
	LeftActionColumn.Name = "LeftActionColumn"
	LeftActionColumn.AnchorPoint = Vector2.new(0, 0)
	LeftActionColumn.Position = UDim2.fromOffset(64, 10)
	LeftActionColumn.AutomaticSize = Enum.AutomaticSize.XY
	LeftActionColumn.Size = UDim2.fromOffset(0, 0)
	LeftActionColumn.BackgroundTransparency = 1
	LeftActionColumn.ClipsDescendants = false
	LeftActionColumn.Visible = false
	LeftActionColumn.ZIndex = 10
	LeftActionColumn.Parent = ScreenGui
	rootTrove:Add(LeftActionColumn)

	do
		local leftActionLayout = Instance.new("UIListLayout")
		leftActionLayout.FillDirection = Enum.FillDirection.Vertical
		leftActionLayout.SortOrder = Enum.SortOrder.LayoutOrder
		leftActionLayout.HorizontalAlignment = Enum.HorizontalAlignment.Left
		leftActionLayout.Padding = UDim.new(0, 4)
		leftActionLayout.Parent = LeftActionColumn
	end

	local function createLeftActionTile(
		name: string,
		order: number,
		iconKey: string,
		labelText: string
	): (TextButton, TextLabel, UIStroke)
		local btn = Instance.new("TextButton")
		btn.Name = name
		btn.LayoutOrder = order
		btn.Size = UDim2.fromOffset(66, 68)
		btn.AutoButtonColor = false
		btn.Text = ""
		btn.ClipsDescendants = false
		btn.Selectable = true
		btn.ZIndex = 11
		btn.Parent = LeftNavColumn

		UISkinHelper.ApplySlotSkin(btn, false, { sliceScale = 0.38 })

		UISkinHelper.CreateIcon("Hud", iconKey, {
			name = "ActionIcon",
			size = UDim2.fromOffset(36, 36),
			position = UDim2.new(0.5, 0, 0, 7),
			anchorPoint = Vector2.new(0.5, 0),
			zIndex = 12,
			parent = btn,
		})

		local lbl = Instance.new("TextLabel")
		lbl.Name = "ActionLabel"
		lbl.BackgroundTransparency = 1
		lbl.AnchorPoint = Vector2.new(0.5, 1)
		lbl.Position = UDim2.new(0.5, 0, 1, -5)
		lbl.Size = UDim2.new(1, -8, 0, 17)
		lbl.Font = Enum.Font.GothamBlack
		lbl.TextScaled = true
		lbl.TextSize = 12
		lbl.TextColor3 = GW2.TextPrimary
		lbl.Text = labelText
		lbl.ZIndex = 13
		lbl.Parent = btn
		local lblConstraint = Instance.new("UITextSizeConstraint")
		lblConstraint.MinTextSize = 11
		lblConstraint.MaxTextSize = 12
		lblConstraint.Parent = lbl
		local outline = addTextOutline(lbl, 1.4, GW2.InkOutline, 0.2)

		return btn, lbl, outline
	end

	local MachineButton, MachineLabel, MachineLabelOutline = createLeftActionTile("MachineButton", 1, "Labo", "Labo")

	local LaboProgressFill = Instance.new("Frame")
	do
		local LaboProgressTrack = Instance.new("Frame")
		LaboProgressTrack.Name = "LaboProgressTrack"
		LaboProgressTrack.AnchorPoint = Vector2.new(0.5, 0)
		LaboProgressTrack.Position = UDim2.new(0.5, 0, 1, 1)
		LaboProgressTrack.Size = UDim2.new(1, -12, 0, 5)
		LaboProgressTrack.BackgroundColor3 = Color3.fromRGB(13, 22, 34) -- #0D1622
		LaboProgressTrack.BorderSizePixel = 0
		LaboProgressTrack.ClipsDescendants = false
		LaboProgressTrack.ZIndex = 14
		LaboProgressTrack.Parent = MachineButton
		UIHelpers.addCorner(LaboProgressTrack, 3)

		LaboProgressFill.Name = "LaboProgressFill"
		LaboProgressFill.Size = UDim2.fromScale(0.08, 1)
		LaboProgressFill.BackgroundColor3 = Color3.fromRGB(255, 216, 89) -- #FFD859
		LaboProgressFill.BorderSizePixel = 0
		LaboProgressFill.ZIndex = 15
		LaboProgressFill.Parent = LaboProgressTrack
		UIHelpers.addCorner(LaboProgressFill, 3)
	end

	-- Pastille GW2 `LaboBadge` (`⚙️`) sur `MachineButton` dès `organParts >= 1`
	local LaboBadge = Instance.new("Frame")
	LaboBadge.Name = "LaboBadge"
	LaboBadge.AnchorPoint = Vector2.new(1, 0)
	LaboBadge.Position = UDim2.new(1, -4, 0, 4)
	LaboBadge.Size = UDim2.fromOffset(20, 20)
	LaboBadge.BackgroundColor3 = GW2.GreenBg
	LaboBadge.Visible = false
	LaboBadge.ZIndex = 16
	LaboBadge.Parent = MachineButton
	UIHelpers.addCorner(LaboBadge, 10)
	UIHelpers.addStroke(LaboBadge, GW2.TextPrimary, 1.5)

	local LaboBadgeText = Instance.new("TextLabel")
	LaboBadgeText.Name = "Count"
	LaboBadgeText.BackgroundTransparency = 1
	LaboBadgeText.Size = UDim2.fromScale(1, 1)
	LaboBadgeText.Font = Enum.Font.GothamBlack
	LaboBadgeText.TextSize = 11
	LaboBadgeText.TextColor3 = GW2.TextPrimary
	LaboBadgeText.Text = "⚙️"
	LaboBadgeText.ZIndex = 17
	LaboBadgeText.Parent = LaboBadge

	local ShopButton, ShopLabel, ShopLabelOutline = createLeftActionTile("ShopButton", 2, "Boutique", "Shop")
	local RetentionButton, RetentionLabel, RetentionLabelOutline =
		createLeftActionTile("RetentionButton", 3, "Bonus", "Bonus")

	-- Pilule compacte inter-vagues `Déplacer (1 gratuit)` dans la colonne gauche (0 chevauchement 800×360)
	local MovePlantButton = Instance.new("TextButton")
	MovePlantButton.Name = "MovePlantButton"
	MovePlantButton.LayoutOrder = 4
	MovePlantButton.Size = UDim2.fromOffset(138, 36)
	MovePlantButton.AutoButtonColor = false
	MovePlantButton.Text = ""
	MovePlantButton.ClipsDescendants = false
	MovePlantButton.Selectable = true
	MovePlantButton.Visible = false
	MovePlantButton.ZIndex = 11
	MovePlantButton.Parent = LeftNavColumn
	UISkinHelper.ApplyButtonSkin(MovePlantButton, "Slate", { sliceScale = 0.34 })

	local MovePlantLabel = Instance.new("TextLabel")
	do
		local MovePlantContent = Instance.new("Frame")
		MovePlantContent.Name = "Content"
		MovePlantContent.BackgroundTransparency = 1
		MovePlantContent.Size = UDim2.fromScale(1, 1)
		MovePlantContent.ZIndex = 12
		MovePlantContent.Parent = MovePlantButton
		UIHelpers.addPadding(MovePlantContent, 2, 6, 2, 6)

		MovePlantLabel.Name = "Label"
		MovePlantLabel.BackgroundTransparency = 1
		MovePlantLabel.Size = UDim2.fromScale(1, 1)
		MovePlantLabel.Font = Enum.Font.GothamBlack
		MovePlantLabel.TextScaled = true
		MovePlantLabel.TextWrapped = true
		MovePlantLabel.TextColor3 = GW2.TextPrimary
		MovePlantLabel.Text = "🔄 Déplacer (1 gratuit)"
		MovePlantLabel.ZIndex = 13
		MovePlantLabel.Parent = MovePlantContent

		local moveTextConstraint = Instance.new("UITextSizeConstraint")
		moveTextConstraint.MinTextSize = 10
		moveTextConstraint.MaxTextSize = 14
		moveTextConstraint.Parent = MovePlantLabel
	end
	local MovePlantOutline = addTextOutline(MovePlantLabel, 1.3, GW2.InkOutline, 0.2)

	-- Pilule GW2 Coup de Jus / Survoltage 4 s (`JuiceBoostBtn`, LayoutOrder 4 dans RightHudStack sur mobile)
	local JuiceBoostBtn = Instance.new("TextButton")
	JuiceBoostBtn.Name = "JuiceBoostBtn"
	JuiceBoostBtn.LayoutOrder = 4
	JuiceBoostBtn.Size = UDim2.fromOffset(138, 40)
	JuiceBoostBtn.AutoButtonColor = false
	JuiceBoostBtn.Text = ""
	JuiceBoostBtn.ClipsDescendants = true
	JuiceBoostBtn.Selectable = true
	JuiceBoostBtn.Visible = false
	JuiceBoostBtn.ZIndex = 11
	JuiceBoostBtn.Parent = LeftNavColumn
	UISkinHelper.ApplyButtonSkin(JuiceBoostBtn, "Muted", { sliceScale = 0.34 })

	local juiceCompactGrad = Instance.new("UIGradient")
	juiceCompactGrad.Name = "CandidatAJuiceGradient"
	juiceCompactGrad.Rotation = 90
	juiceCompactGrad.Color = ColorSequence.new(Color3.fromRGB(42, 64, 88), Color3.fromRGB(23, 37, 51))
	juiceCompactGrad.Enabled = false
	juiceCompactGrad.Parent = JuiceBoostBtn

	do
		local juiceCompactCorner = Instance.new("UICorner")
		juiceCompactCorner.Name = "CandidatACorner"
		juiceCompactCorner.CornerRadius = UDim.new(0, 10)
		juiceCompactCorner.Parent = JuiceBoostBtn
	end

	local juiceCompactStroke = Instance.new("UIStroke")
	juiceCompactStroke.Name = "CandidatAStroke"
	juiceCompactStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	juiceCompactStroke.Color = Color3.fromRGB(13, 22, 34)
	juiceCompactStroke.Thickness = 2
	juiceCompactStroke.Enabled = false
	juiceCompactStroke.Parent = JuiceBoostBtn

	local JuiceGaugeFill = Instance.new("Frame")
	do
		local JuiceGaugeBg = Instance.new("Frame")
		JuiceGaugeBg.Name = "GaugeBg"
		JuiceGaugeBg.AnchorPoint = Vector2.new(0, 1)
		JuiceGaugeBg.Position = UDim2.new(0, 6, 1, -5)
		JuiceGaugeBg.Size = UDim2.new(1, -12, 0, 6)
		JuiceGaugeBg.BackgroundColor3 = Color3.fromRGB(13, 22, 34) -- #0D1622
		JuiceGaugeBg.BorderSizePixel = 0
		JuiceGaugeBg.ClipsDescendants = true
		JuiceGaugeBg.ZIndex = 12
		JuiceGaugeBg.Parent = JuiceBoostBtn
		UIHelpers.addCorner(JuiceGaugeBg, 3)

		JuiceGaugeFill.Name = "GaugeFill"
		JuiceGaugeFill.Size = UDim2.fromScale(0, 1)
		JuiceGaugeFill.BackgroundColor3 = Color3.fromRGB(255, 224, 85) -- #FFE055
		JuiceGaugeFill.BorderSizePixel = 0
		JuiceGaugeFill.ZIndex = 13
		JuiceGaugeFill.Parent = JuiceGaugeBg
		UIHelpers.addCorner(JuiceGaugeFill, 3)
	end

	local JuiceBoostLabel = Instance.new("TextLabel")
	do
		local JuiceBoostContent = Instance.new("Frame")
		JuiceBoostContent.Name = "Content"
		JuiceBoostContent.BackgroundTransparency = 1
		JuiceBoostContent.Size = UDim2.new(1, 0, 1, -11)
		JuiceBoostContent.ZIndex = 12
		JuiceBoostContent.Parent = JuiceBoostBtn
		UIHelpers.addPadding(JuiceBoostContent, 2, 6, 1, 6)

		JuiceBoostLabel.Name = "Label"
		JuiceBoostLabel.BackgroundTransparency = 1
		JuiceBoostLabel.Size = UDim2.fromScale(1, 1)
		JuiceBoostLabel.Font = Enum.Font.GothamBlack
		JuiceBoostLabel.TextScaled = true
		JuiceBoostLabel.TextWrapped = true
		JuiceBoostLabel.TextColor3 = Color3.fromRGB(255, 224, 85)
		JuiceBoostLabel.Text = "⚡ JUS 0%"
		JuiceBoostLabel.ZIndex = 13
		JuiceBoostLabel.Parent = JuiceBoostContent

		local juiceTextConstraint = Instance.new("UITextSizeConstraint")
		juiceTextConstraint.MinTextSize = 11
		juiceTextConstraint.MaxTextSize = 14
		juiceTextConstraint.Parent = JuiceBoostLabel
	end
	local JuiceBoostOutline = addTextOutline(JuiceBoostLabel, 2.0, Color3.fromRGB(13, 22, 34), 0.04)

	-- Pastille rouge propre bien contenue dans le coin haut-droit du bouton Bonus
	local RetentionBadge = Instance.new("Frame")
	RetentionBadge.Name = "RetentionBadge"
	RetentionBadge.AnchorPoint = Vector2.new(1, 0)
	RetentionBadge.Position = UDim2.new(1, -4, 0, 4)
	RetentionBadge.Size = UDim2.fromOffset(20, 20)
	RetentionBadge.BackgroundColor3 = GW2.RedBg
	RetentionBadge.Visible = false
	RetentionBadge.ZIndex = 16
	RetentionBadge.Parent = RetentionButton
	UIHelpers.addCorner(RetentionBadge, 10)
	UIHelpers.addStroke(RetentionBadge, GW2.TextPrimary, 1.5)

	local RetentionBadgeCount = Instance.new("TextLabel")
	RetentionBadgeCount.Name = "Count"
	RetentionBadgeCount.BackgroundTransparency = 1
	RetentionBadgeCount.Size = UDim2.fromScale(1, 1)
	RetentionBadgeCount.Font = Enum.Font.GothamBlack
	RetentionBadgeCount.TextSize = 10
	RetentionBadgeCount.TextColor3 = GW2.TextPrimary
	RetentionBadgeCount.Text = "1"
	RetentionBadgeCount.ZIndex = 17
	RetentionBadgeCount.Parent = RetentionBadge

	-- ========================================================================
	-- 3. COLONNE DROITE : `MenuButton` + `MenuDrawer` UNIFIÉ STYLE GARDEN OPS
	-- ========================================================================
	local MenuButton = Instance.new("TextButton")
	MenuButton.Name = "MenuButton"
	MenuButton.AnchorPoint = Vector2.new(1, 0)
	MenuButton.Position = UDim2.new(1, -12, 0, 12)
	MenuButton.Size = UDim2.fromOffset(50, 50)
	MenuButton.AutoButtonColor = false
	MenuButton.Text = ""
	MenuButton.ClipsDescendants = false
	MenuButton.Selectable = true
	MenuButton.ZIndex = 14
	MenuButton.Parent = ScreenGui
	rootTrove:Add(MenuButton)
	UISkinHelper.ApplySlotSkin(MenuButton, false, { sliceScale = 0.36 })

	UISkinHelper.CreateIcon("Hud", "Menu", {
		name = "MenuIcon",
		size = UDim2.fromOffset(28, 28),
		position = UDim2.fromScale(0.5, 0.5),
		anchorPoint = Vector2.new(0.5, 0.5),
		zIndex = 15,
		parent = MenuButton,
	})

	-- Pastille rouge contenue dans le coin haut-droit de `MenuButton` (pilotée par QuestsUI)
	local QuestsBadge = Instance.new("Frame")
	QuestsBadge.Name = "QuestsBadge"
	QuestsBadge.AnchorPoint = Vector2.new(1, 0)
	QuestsBadge.Position = UDim2.new(1, -2, 0, 2)
	QuestsBadge.Size = UDim2.fromOffset(20, 20)
	QuestsBadge.BackgroundColor3 = GW2.RedBg
	QuestsBadge.Visible = false
	QuestsBadge.ZIndex = 18
	QuestsBadge.Parent = MenuButton
	UIHelpers.addCorner(QuestsBadge, 10)
	UIHelpers.addStroke(QuestsBadge, GW2.TextPrimary, 1.5)

	local QuestsBadgeCount = Instance.new("TextLabel")
	QuestsBadgeCount.Name = "Count"
	QuestsBadgeCount.BackgroundTransparency = 1
	QuestsBadgeCount.Size = UDim2.fromScale(1, 1)
	QuestsBadgeCount.Font = Enum.Font.GothamBlack
	QuestsBadgeCount.TextSize = 10
	QuestsBadgeCount.TextColor3 = GW2.TextPrimary
	QuestsBadgeCount.Text = "1"
	QuestsBadgeCount.ZIndex = 19
	QuestsBadgeCount.Parent = QuestsBadge

	-- Pastille discrète en haut-gauche de `MenuButton` signalant le conseil mode Léger sur mobile faible
	local SettingsAttentionDot = Instance.new("Frame")
	SettingsAttentionDot.Name = "SettingsAttentionDot"
	SettingsAttentionDot.AnchorPoint = Vector2.new(0, 0)
	SettingsAttentionDot.Position = UDim2.fromOffset(3, 3)
	SettingsAttentionDot.Size = UDim2.fromOffset(11, 11)
	SettingsAttentionDot.BackgroundColor3 = GW2.GoldBg
	SettingsAttentionDot.BorderSizePixel = 0
	SettingsAttentionDot.Visible = false
	SettingsAttentionDot.ZIndex = 18
	SettingsAttentionDot.Parent = MenuButton
	UIHelpers.addCorner(SettingsAttentionDot, 999)
	UIHelpers.addStroke(SettingsAttentionDot, GW2.InkOutline, 1.5)

	-- Tiroir vertical dépliable Pet Sim 99 (bouton `☰` parent reste flottant transparent v298)
	local MenuDrawer = Instance.new("Frame")
	MenuDrawer.Name = "MenuDrawer"
	MenuDrawer.AnchorPoint = Vector2.new(1, 0)
	MenuDrawer.Position = UDim2.new(1, -12, 0, 70)
	MenuDrawer.Size = UDim2.fromOffset(192, 320)
	MenuDrawer.AutomaticSize = Enum.AutomaticSize.None
	MenuDrawer.ClipsDescendants = false
	MenuDrawer.Visible = false
	MenuDrawer.ZIndex = 16
	MenuDrawer.Parent = ScreenGui
	rootTrove:Add(MenuDrawer)
	local MenuThemePalette = PetSimMenuTheme.GetPalette()
	PetSimMenuTheme.ApplyPanelFrame(MenuDrawer, {
		cornerRadius = 16,
		strokeThickness = 3.0,
		withShadow = false,
	})

	-- Conteneur interne défilant dédié au layout + padding
	local MenuDrawerContent = Instance.new("ScrollingFrame")
	MenuDrawerContent.Name = "Content"
	MenuDrawerContent.BackgroundTransparency = 1
	MenuDrawerContent.BorderSizePixel = 0
	MenuDrawerContent.Size = UDim2.fromScale(1, 1)
	MenuDrawerContent.AutomaticSize = Enum.AutomaticSize.None
	MenuDrawerContent.AutomaticCanvasSize = Enum.AutomaticSize.Y
	MenuDrawerContent.CanvasSize = UDim2.new(0, 0, 0, 0)
	MenuDrawerContent.ScrollingDirection = Enum.ScrollingDirection.Y
	MenuDrawerContent.ScrollBarThickness = 3
	MenuDrawerContent.ScrollBarImageColor3 = MenuThemePalette.InsetBorder
	MenuDrawerContent.ZIndex = 17
	MenuDrawerContent.Parent = MenuDrawer
	UIHelpers.addPadding(MenuDrawerContent, 10, 10, 10, 10)

	local drawerLayout = Instance.new("UIListLayout")
	drawerLayout.FillDirection = Enum.FillDirection.Vertical
	drawerLayout.SortOrder = Enum.SortOrder.LayoutOrder
	drawerLayout.Padding = UDim.new(0, 6)
	drawerLayout.Parent = MenuDrawerContent

	local drawerRowButtons: { TextButton } = {}

	local function notifyMenuDrawerListeners(openState: boolean)
		for _, listener in ipairs(table.clone(menuToggleListeners)) do
			pcall(listener, openState)
		end
	end

	-- UIScale dédié sur MenuDrawerContent (laisse ResponsiveScale intact sur MenuDrawer)
	local drawerAnimScale = Instance.new("UIScale")
	drawerAnimScale.Name = "DrawerAnimScale"
	drawerAnimScale.Scale = 1
	drawerAnimScale.Parent = MenuDrawerContent
	local activeDrawerTween: Tween? = nil

	local function setMenuDrawerOpen(openState: boolean)
		local nextOpen = openState == true
		if menuState.isMenuDrawerOpen == nextOpen then
			return
		end
		menuState.isMenuDrawerOpen = nextOpen
		if activeDrawerTween then
			activeDrawerTween:Cancel()
			activeDrawerTween = nil
		end
		if type(PetSimMenuTheme.SpringStop) == "function" then
			PetSimMenuTheme.SpringStop(drawerAnimScale, "Scale")
		end
		MenuDrawer.Visible = nextOpen
		if nextOpen and not PetSimMenuTheme.IsReducedMotion() then
			if type(PetSimMenuTheme.AnimatePopoverOpen) == "function" then
				PetSimMenuTheme.AnimatePopoverOpen(drawerAnimScale)
			else
				drawerAnimScale.Scale = 0.95
				local tw = TweenService:Create(
					drawerAnimScale,
					TweenInfo.new(0.18, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
					{ Scale = 1 }
				)
				activeDrawerTween = tw
				tw.Completed:Connect(function()
					if activeDrawerTween == tw then
						activeDrawerTween = nil
					end
					drawerAnimScale.Scale = 1
				end)
				tw:Play()
			end
		else
			drawerAnimScale.Scale = 1
		end
		-- Garde `☰ Menu` flottant sans boîte grise (simple teinte or quand ouvert)
		local menuIcon = MenuButton:FindFirstChild("MenuIcon")
		if menuIcon and menuIcon:IsA("ImageLabel") then
			menuIcon.ImageColor3 = if nextOpen then Color3.fromRGB(255, 216, 89) else Color3.new(1, 1, 1)
		end
		notifyMenuDrawerListeners(nextOpen)
	end

	local function closeMenuDrawer()
		setMenuDrawerOpen(false)
	end

	rootTrove:Connect(MenuButton.MouseButton1Click, function()
		AudioManager.PlayUI("Click")
		setMenuDrawerOpen(not menuState.isMenuDrawerOpen)
	end)

	-- Applique la variante Pet Sim 99 lumineuse (`InactiveTab` / `Gold` / `Muted`) sur une ligne du tiroir
	local function applyDrawerRowStyle(
		btn: TextButton,
		label: TextLabel,
		outline: UIStroke,
		variant: "Slate" | "Gold" | "Muted"
	)
		if variant == "Gold" then
			PetSimMenuTheme.ApplyChunkyButton(btn, "Gold", {
				label = label,
				cornerRadius = 10,
				strokeThickness = 2.2,
				enableBounce = true,
			})
			label.TextColor3 = MenuThemePalette.TextDark
			outline.Enabled = false
		elseif variant == "Muted" then
			PetSimMenuTheme.ApplyChunkyButton(btn, "Muted", {
				label = label,
				cornerRadius = 10,
				strokeThickness = 1.8,
				enableBounce = false,
			})
			label.TextColor3 = MenuThemePalette.TextWhite
			outline.Enabled = true
		else
			PetSimMenuTheme.ApplyChunkyButton(btn, "InactiveTab", {
				label = label,
				cornerRadius = 10,
				strokeThickness = 2.0,
				enableBounce = true,
			})
			label.TextColor3 = MenuThemePalette.TextDark
			outline.Enabled = false
		end
	end

	-- Fabrique une ligne unifiée Garden Ops (icône GW2 22×22 à gauche + texte propre à droite, zéro emoji)
	local function createDrawerRow(
		name: string,
		order: number,
		labelText: string,
		hudIconKey: string
	): (TextButton, TextLabel, UIStroke)
		local btn = Instance.new("TextButton")
		btn.Name = name
		btn.LayoutOrder = order
		btn.Size = UDim2.new(1, 0, 0, 38)
		btn.AutoButtonColor = false
		btn.Text = ""
		btn.Selectable = true
		btn.ZIndex = 18
		btn.Parent = MenuDrawerContent

		local content = Instance.new("Frame")
		content.Name = "Content"
		content.BackgroundTransparency = 1
		content.Size = UDim2.fromScale(1, 1)
		content.ZIndex = 19
		content.Parent = btn
		UIHelpers.addPadding(content, 0, 10, 0, 10)

		local rowLayout = Instance.new("UIListLayout")
		rowLayout.FillDirection = Enum.FillDirection.Horizontal
		rowLayout.SortOrder = Enum.SortOrder.LayoutOrder
		rowLayout.HorizontalAlignment = Enum.HorizontalAlignment.Left
		rowLayout.VerticalAlignment = Enum.VerticalAlignment.Center
		rowLayout.Padding = UDim.new(0, 9)
		rowLayout.Parent = content

		UISkinHelper.CreateIcon("Hud", hudIconKey, {
			name = "RowIcon",
			size = UDim2.fromOffset(22, 22),
			layoutOrder = 1,
			zIndex = 20,
			parent = content,
		})

		local lbl = Instance.new("TextLabel")
		lbl.Name = "RowLabel"
		lbl.LayoutOrder = 2
		lbl.BackgroundTransparency = 1
		lbl.AutomaticSize = Enum.AutomaticSize.X
		lbl.Size = UDim2.fromScale(0, 1)
		lbl.Font = Enum.Font.GothamBlack
		lbl.TextSize = 14
		lbl.TextXAlignment = Enum.TextXAlignment.Left
		lbl.TextTruncate = Enum.TextTruncate.None
		lbl.TextColor3 = GW2.TextPrimary
		lbl.Text = labelText
		lbl.ZIndex = 20
		lbl.Parent = content
		local outline = addTextOutline(lbl, 1.3, GW2.InkOutline, 0.22)

		applyDrawerRowStyle(btn, lbl, outline, "Slate")
		table.insert(drawerRowButtons, btn)
		return btn, lbl, outline
	end

	local AutoWaveButton: TextButton, AutoWaveRowLabel: TextLabel, AutoWaveRowOutline: UIStroke
	local setSettingsAttention: (show: boolean) -> ()
	do
		local QuestsButton, QuestsRowLabel, QuestsRowOutline = createDrawerRow("QuestsButton", 1, "Quêtes", "Quetes")

		-- Pastille compteur Quêtes bien contenue à droite à l'intérieur du bouton
		local DrawerQuestsPill = Instance.new("Frame")
		DrawerQuestsPill.Name = "DrawerQuestsPill"
		DrawerQuestsPill.AnchorPoint = Vector2.new(1, 0.5)
		DrawerQuestsPill.Position = UDim2.new(1, -8, 0.5, 0)
		DrawerQuestsPill.Size = UDim2.fromOffset(22, 20)
		DrawerQuestsPill.BackgroundColor3 = GW2.RedBg
		DrawerQuestsPill.Visible = false
		DrawerQuestsPill.ZIndex = 21
		DrawerQuestsPill.Parent = QuestsButton
		UIHelpers.addCorner(DrawerQuestsPill, 10)
		UIHelpers.addStroke(DrawerQuestsPill, GW2.TextPrimary, 1.4)

		local DrawerQuestsPillCount = Instance.new("TextLabel")
		DrawerQuestsPillCount.Name = "Count"
		DrawerQuestsPillCount.BackgroundTransparency = 1
		DrawerQuestsPillCount.Size = UDim2.fromScale(1, 1)
		DrawerQuestsPillCount.Font = Enum.Font.GothamBlack
		DrawerQuestsPillCount.TextSize = 10
		DrawerQuestsPillCount.TextColor3 = GW2.TextPrimary
		DrawerQuestsPillCount.Text = "1"
		DrawerQuestsPillCount.ZIndex = 22
		DrawerQuestsPillCount.Parent = DrawerQuestsPill

		-- Passe la ligne `Quêtes` en or GW2 dès qu'une récompense est prête à réclamer
		local function syncDrawerQuestsState()
			local hasNotif = QuestsBadge.Visible
			DrawerQuestsPill.Visible = hasNotif
			DrawerQuestsPillCount.Text = QuestsBadgeCount.Text
			if hasNotif ~= menuState.lastQuestsGoldState then
				menuState.lastQuestsGoldState = hasNotif
				applyDrawerRowStyle(
					QuestsButton,
					QuestsRowLabel,
					QuestsRowOutline,
					if hasNotif then "Gold" else "Slate"
				)
			end
		end
		rootTrove:Connect(QuestsBadge:GetPropertyChangedSignal("Visible"), syncDrawerQuestsState)
		rootTrove:Connect(QuestsBadgeCount:GetPropertyChangedSignal("Text"), syncDrawerQuestsState)

		local CodexButton = createDrawerRow("CodexButton", 2, "Codex", "Codex")
		local LeaderboardButton = createDrawerRow("LeaderboardButton", 3, "Top", "Top")
		local StealArenaButton = createDrawerRow("StealArenaButton", 4, "Arène", "Arene")
		local WeedsButton = createDrawerRow("WeedsButton", 5, "Herbes", "Herbes")
		local GardenButton = createDrawerRow("GardenButton", 6, "Jardin", "Jardin")
		local AutoWaveButtonRow, AutoWaveRowLabelLocal, AutoWaveRowOutlineLocal =
			createDrawerRow("AutoWaveButton", 7, "Auto (V3)", "AutoWave")
		AutoWaveButton = AutoWaveButtonRow
		AutoWaveRowLabel = AutoWaveRowLabelLocal
		AutoWaveRowOutline = AutoWaveRowOutlineLocal
		applyDrawerRowStyle(AutoWaveButton, AutoWaveRowLabel, AutoWaveRowOutline, "Muted")
		menuState.lastAutoWaveVariant = "Muted"

		local WavePreviewDrawerBtn = createDrawerRow("WavePreviewButton", 8, "Aperçu Vague", "Vague")

		local SettingsButton, SettingsRowLabel, SettingsRowOutline =
			createDrawerRow("SettingsButton", 9, "Paramètres", "Settings")

		local SettingsAttentionPill = Instance.new("Frame")
		SettingsAttentionPill.Name = "SettingsAttentionPill"
		SettingsAttentionPill.AnchorPoint = Vector2.new(1, 0.5)
		SettingsAttentionPill.Position = UDim2.new(1, -8, 0.5, 0)
		SettingsAttentionPill.Size = UDim2.fromOffset(20, 18)
		SettingsAttentionPill.BackgroundColor3 = GW2.GoldBg
		SettingsAttentionPill.Visible = false
		SettingsAttentionPill.ZIndex = 21
		SettingsAttentionPill.Parent = SettingsButton
		UIHelpers.addCorner(SettingsAttentionPill, 9)
		UIHelpers.addStroke(SettingsAttentionPill, GW2.InkOutline, 1.4)

		do
			local SettingsAttentionText = Instance.new("TextLabel")
			SettingsAttentionText.Name = "Mark"
			SettingsAttentionText.BackgroundTransparency = 1
			SettingsAttentionText.Size = UDim2.fromScale(1, 1)
			SettingsAttentionText.Font = Enum.Font.GothamBlack
			SettingsAttentionText.TextSize = 11
			SettingsAttentionText.TextColor3 = GW2.TextOnGold
			SettingsAttentionText.Text = "!"
			SettingsAttentionText.ZIndex = 22
			SettingsAttentionText.Parent = SettingsAttentionPill
		end

		setSettingsAttention = function(show: boolean)
			local shouldShow = show == true
			SettingsAttentionDot.Visible = shouldShow
			SettingsAttentionPill.Visible = shouldShow
			applyDrawerRowStyle(
				SettingsButton,
				SettingsRowLabel,
				SettingsRowOutline,
				if shouldShow then "Gold" else "Slate"
			)
		end

		-- Bouton discret de test A/B du skin PNG RGBA réservé exclusivement à Roblox Studio
		if RunService:IsStudio() then
			local SkinToggleButton, SkinRowLabel, SkinRowOutline =
				createDrawerRow("SkinToggleButton", 10, "Skin: ON", "OrganParts")
			local function refreshSkinToggleBtn(enabled: boolean)
				SkinRowLabel.Text = if enabled then "Skin: ON" else "Skin: OFF"
				applyDrawerRowStyle(
					SkinToggleButton,
					SkinRowLabel,
					SkinRowOutline,
					if enabled then "Slate" else "Muted"
				)
			end
			refreshSkinToggleBtn(UIThemeAssets.IsSkinEnabled())
			rootTrove:Connect(SkinToggleButton.MouseButton1Click, function()
				AudioManager.PlayUI("Click")
				UIThemeAssets.SetSkinEnabled(not UIThemeAssets.IsSkinEnabled())
			end)
			local unsubSkin = UIThemeAssets.OnSkinToggleChanged(refreshSkinToggleBtn)
			rootTrove:Add(unsubSkin)
		end

		-- Câblage des actions (chaque clic ferme automatiquement le tiroir `MenuDrawer`)
		rootTrove:Connect(MachineButton.MouseButton1Click, function()
			AudioManager.PlayUI("Click")
			closeMenuDrawer()
			callbacks.OnToggleMachine()
		end)
		rootTrove:Connect(ShopButton.MouseButton1Click, function()
			AudioManager.PlayUI("Click")
			closeMenuDrawer()
			callbacks.OnToggleShop()
		end)
		rootTrove:Connect(RetentionButton.MouseButton1Click, function()
			AudioManager.PlayUI("Click")
			closeMenuDrawer()
			callbacks.OnToggleRetention()
		end)
		rootTrove:Connect(MovePlantButton.MouseButton1Click, function()
			AudioManager.PlayUI("Click")
			closeMenuDrawer()
			if callbacks.OnToggleMoveMode then
				callbacks.OnToggleMoveMode()
			end
		end)
		wireMicroPress(rootTrove, JuiceBoostBtn)
		rootTrove:Connect(JuiceBoostBtn.MouseButton1Click, function()
			AudioManager.PlayUI("Click")
			closeMenuDrawer()
			if callbacks.OnToggleJuiceAim then
				callbacks.OnToggleJuiceAim()
			end
		end)
		rootTrove:Connect(QuestsButton.MouseButton1Click, function()
			AudioManager.PlayUI("Click")
			closeMenuDrawer()
			callbacks.OnToggleQuests()
		end)
		rootTrove:Connect(CodexButton.MouseButton1Click, function()
			AudioManager.PlayUI("Click")
			closeMenuDrawer()
			callbacks.OnToggleCodex()
		end)
		rootTrove:Connect(LeaderboardButton.MouseButton1Click, function()
			AudioManager.PlayUI("Click")
			closeMenuDrawer()
			callbacks.OnToggleLeaderboard()
		end)
		rootTrove:Connect(StealArenaButton.MouseButton1Click, function()
			AudioManager.PlayUI("Click")
			closeMenuDrawer()
			callbacks.OnTeleportStealArena()
		end)
		rootTrove:Connect(WeedsButton.MouseButton1Click, function()
			AudioManager.PlayUI("Click")
			closeMenuDrawer()
			callbacks.OnTeleportWeeds()
		end)
		rootTrove:Connect(GardenButton.MouseButton1Click, function()
			AudioManager.PlayUI("Click")
			closeMenuDrawer()
			callbacks.OnTeleportGarden()
		end)
		rootTrove:Connect(AutoWaveButton.MouseButton1Click, function()
			AudioManager.PlayUI("Click")
			closeMenuDrawer()
			callbacks.OnToggleAutoWave()
		end)
		rootTrove:Connect(WavePreviewDrawerBtn.MouseButton1Click, function()
			AudioManager.PlayUI("Click")
			closeMenuDrawer()
			if callbacks.OnToggleWavePreview then
				callbacks.OnToggleWavePreview()
			end
		end)
		rootTrove:Connect(SettingsButton.MouseButton1Click, function()
			AudioManager.PlayUI("Click")
			closeMenuDrawer()
			if callbacks.OnToggleSettings then
				callbacks.OnToggleSettings()
			end
		end)
	end

	ui.LeftNavColumn = LeftNavColumn
	ui.leftNavLayout = leftNavLayout
	ui.LeftActionColumn = LeftActionColumn
	ui.MachineButton = MachineButton
	ui.MachineLabel = MachineLabel
	ui.MachineLabelOutline = MachineLabelOutline
	ui.LaboProgressFill = LaboProgressFill
	ui.LaboBadge = LaboBadge
	ui.LaboBadgeText = LaboBadgeText
	ui.ShopButton = ShopButton
	ui.ShopLabel = ShopLabel
	ui.ShopLabelOutline = ShopLabelOutline
	ui.RetentionButton = RetentionButton
	ui.RetentionLabel = RetentionLabel
	ui.RetentionLabelOutline = RetentionLabelOutline
	ui.RetentionBadge = RetentionBadge
	ui.RetentionBadgeCount = RetentionBadgeCount
	ui.MovePlantButton = MovePlantButton
	ui.MovePlantLabel = MovePlantLabel
	ui.MovePlantOutline = MovePlantOutline
	ui.JuiceBoostBtn = JuiceBoostBtn
	ui.juiceCompactGrad = juiceCompactGrad
	ui.juiceCompactStroke = juiceCompactStroke
	ui.JuiceGaugeFill = JuiceGaugeFill
	ui.JuiceBoostLabel = JuiceBoostLabel
	ui.JuiceBoostOutline = JuiceBoostOutline
	ui.MenuButton = MenuButton
	ui.QuestsBadge = QuestsBadge
	ui.MenuDrawer = MenuDrawer
	ui.drawerLayout = drawerLayout
	ui.drawerRowButtons = drawerRowButtons
	ui.AutoWaveButton = AutoWaveButton
	ui.AutoWaveRowLabel = AutoWaveRowLabel
	ui.AutoWaveRowOutline = AutoWaveRowOutline
	ui.closeMenuDrawer = closeMenuDrawer
	ui.applyDrawerRowStyle = applyDrawerRowStyle
	ui.setSettingsAttention = setSettingsAttention
end

local function buildHotbarStaticSection(
	ui: { [string]: any },
	ScreenGui: ScreenGui,
	rootTrove: any,
	UIHelpers: any,
	UISkinHelper: any,
	GW2: GW2Palette
)
	-- ========================================================================
	-- 4. HOTBAR BAS-CENTRE GW2 + PANCARTE BOIS (`SeedInfoCard`) + FILTRES
	-- ========================================================================
	local HotbarWrapper = Instance.new("Frame")
	HotbarWrapper.Name = "HotbarWrapper"
	HotbarWrapper.AnchorPoint = Vector2.new(0.5, 1)
	HotbarWrapper.Position = UDim2.new(0.5, 0, 1, -8)
	HotbarWrapper.Size = UDim2.fromOffset(332, HOTBAR_WRAPPER_HEIGHT)
	HotbarWrapper.BackgroundTransparency = 1
	HotbarWrapper.BorderSizePixel = 0
	HotbarWrapper.ClipsDescendants = false
	HotbarWrapper.ZIndex = 10
	HotbarWrapper.Parent = ScreenGui
	rootTrove:Add(HotbarWrapper)

	-- Dock acier-menthe riveté encadrant la Hotbar avec 2 petites touches feuilles aux coins bas
	local HotbarDock = Instance.new("Frame")
	HotbarDock.Name = "HotbarDock"
	HotbarDock.AnchorPoint = Vector2.new(0.5, 1)
	HotbarDock.Position = UDim2.fromScale(0.5, 1)
	HotbarDock.Size = UDim2.new(1, 0, 0, HOTBAR_DOCK_HEIGHT)
	HotbarDock.BackgroundTransparency = 1
	HotbarDock.BorderSizePixel = 0
	HotbarDock.ClipsDescendants = false
	HotbarDock.ZIndex = 10
	HotbarDock.Parent = HotbarWrapper
	UISkinHelper.ApplyPanelSkin(HotbarDock, { sliceScale = 0.38 })

	local hotbarLeafLeft = UISkinHelper.AttachCornerLeaves(HotbarDock, {
		name = "HotbarLeafLeft",
		position = UDim2.new(0, -6, 1, -14),
		size = UDim2.fromOffset(32, 32),
		rotation = -26,
		zIndex = 9,
	})
	local hotbarLeafRight = UISkinHelper.AttachCornerLeaves(HotbarDock, {
		name = "HotbarLeafRight",
		position = UDim2.new(1, 6, 1, -14),
		size = UDim2.fromOffset(32, 32),
		rotation = 26,
		zIndex = 9,
	})

	-- Zone interne défilante des graines (laisse la carte sélectionnée dépasser de -8 px + barre de scroll dessous sans couper)
	local HotbarFrame = Instance.new("ScrollingFrame")
	HotbarFrame.Name = "Hotbar"
	HotbarFrame.AnchorPoint = Vector2.new(0, 1)
	HotbarFrame.Position = UDim2.new(0, HOTBAR_DOCK_PAD, 1, -2)
	HotbarFrame.Size = UDim2.new(1, -(HOTBAR_DOCK_PAD * 2), 0, SLOT_HEIGHT + SELECTED_LIFT + 8)
	HotbarFrame.ScrollingDirection = Enum.ScrollingDirection.X
	HotbarFrame.ElasticBehavior = Enum.ElasticBehavior.WhenScrollable
	HotbarFrame.AutomaticCanvasSize = Enum.AutomaticSize.None
	HotbarFrame.CanvasSize = UDim2.fromOffset(0, 0)
	HotbarFrame.ScrollBarThickness = 0
	HotbarFrame.ScrollBarImageColor3 = GW2.SteelLight
	HotbarFrame.ScrollingEnabled = false
	HotbarFrame.ClipsDescendants = true
	HotbarFrame.BorderSizePixel = 0
	HotbarFrame.BackgroundTransparency = 1
	HotbarFrame.ZIndex = 12
	HotbarFrame.Parent = HotbarWrapper
	UIHelpers.addPadding(HotbarFrame, 2, HOTBAR_SIDE_PAD, 6, HOTBAR_SIDE_PAD)

	local hotbarLayout = Instance.new("UIListLayout")
	hotbarLayout.FillDirection = Enum.FillDirection.Horizontal
	hotbarLayout.SortOrder = Enum.SortOrder.LayoutOrder
	hotbarLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	hotbarLayout.VerticalAlignment = Enum.VerticalAlignment.Top
	hotbarLayout.Padding = UDim.new(0, SLOT_GAP)
	hotbarLayout.Parent = HotbarFrame

	-- Séparateur vertical subtil entre la bande graines scrollable et les outils toujours épinglés à droite
	local HotbarDivider = Instance.new("Frame")
	HotbarDivider.Name = "HotbarDivider"
	HotbarDivider.AnchorPoint = Vector2.new(1, 1)
	HotbarDivider.Position = UDim2.new(1, -140, 1, -14)
	HotbarDivider.Size = UDim2.fromOffset(2, 68)
	HotbarDivider.BackgroundColor3 = GW2.SteelDark
	HotbarDivider.BackgroundTransparency = 0.25
	HotbarDivider.BorderSizePixel = 0
	HotbarDivider.Visible = false
	HotbarDivider.ZIndex = 12
	HotbarDivider.Parent = HotbarWrapper
	UIHelpers.addCorner(HotbarDivider, 1)

	-- Zone outils toujours accessible à droite (`Arrosoir`, `Engrais`, `Stats`, `Pelle`) même avec 21 plantes
	local HotbarToolsFrame = Instance.new("Frame")
	HotbarToolsFrame.Name = "HotbarTools"
	HotbarToolsFrame.AnchorPoint = Vector2.new(1, 1)
	HotbarToolsFrame.Position = UDim2.new(1, -HOTBAR_DOCK_PAD, 1, -6)
	HotbarToolsFrame.Size = UDim2.fromOffset(0, SLOT_HEIGHT + SELECTED_LIFT + 4)
	HotbarToolsFrame.BackgroundTransparency = 1
	HotbarToolsFrame.ClipsDescendants = false
	HotbarToolsFrame.Visible = false
	HotbarToolsFrame.ZIndex = 12
	HotbarToolsFrame.Parent = HotbarWrapper

	do
		local hotbarToolsLayout = Instance.new("UIListLayout")
		hotbarToolsLayout.FillDirection = Enum.FillDirection.Horizontal
		hotbarToolsLayout.SortOrder = Enum.SortOrder.LayoutOrder
		hotbarToolsLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
		hotbarToolsLayout.VerticalAlignment = Enum.VerticalAlignment.Bottom
		hotbarToolsLayout.Padding = UDim.new(0, TOOL_SLOT_GAP)
		hotbarToolsLayout.Parent = HotbarToolsFrame
	end

	-- Pilule ardoise Candidat A `SeedInfoCard` juste au-dessus de la Hotbar
	local SeedInfoCard = Instance.new("Frame")
	SeedInfoCard.Name = "SeedInfoCard"
	SeedInfoCard.AnchorPoint = Vector2.new(0.5, 1)
	SeedInfoCard.Position = UDim2.new(0.5, 0, 1, -118)
	SeedInfoCard.AutomaticSize = Enum.AutomaticSize.X
	SeedInfoCard.Size = UDim2.fromOffset(0, 34)
	SeedInfoCard.BackgroundColor3 = Color3.new(1, 1, 1)
	SeedInfoCard.BackgroundTransparency = 0.02
	SeedInfoCard.ZIndex = 11
	SeedInfoCard.Parent = ScreenGui
	rootTrove:Add(SeedInfoCard)
	do
		local seedGrad = Instance.new("UIGradient")
		seedGrad.Name = "__CandidatASeedGrad"
		seedGrad.Rotation = 90
		seedGrad.Color = ColorSequence.new(Color3.fromRGB(43, 65, 88), Color3.fromRGB(21, 34, 49))
		seedGrad.Parent = SeedInfoCard
		local seedCorner = Instance.new("UICorner")
		seedCorner.Name = "__CandidatASeedCorner"
		seedCorner.CornerRadius = UDim.new(0, 10)
		seedCorner.Parent = SeedInfoCard
		local seedStroke = Instance.new("UIStroke")
		seedStroke.Name = "__CandidatASeedStroke"
		seedStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		seedStroke.Color = Color3.fromRGB(169, 189, 196)
		seedStroke.Thickness = 1.8
		seedStroke.Parent = SeedInfoCard
	end

	do
		local seedInfoConstraint = Instance.new("UISizeConstraint")
		seedInfoConstraint.MinSize = Vector2.new(148, 34)
		seedInfoConstraint.MaxSize = Vector2.new(500, 34)
		seedInfoConstraint.Parent = SeedInfoCard
	end

	-- Conteneur interne paddé afin que `__UISkinBg` couvre 100 % de la pancarte bois
	local SeedInfoContent = Instance.new("Frame")
	SeedInfoContent.Name = "Content"
	SeedInfoContent.BackgroundTransparency = 1
	SeedInfoContent.AutomaticSize = Enum.AutomaticSize.X
	SeedInfoContent.Size = UDim2.fromScale(0, 1)
	SeedInfoContent.ZIndex = 12
	SeedInfoContent.Parent = SeedInfoCard
	UIHelpers.addPadding(SeedInfoContent, 0, 12, 0, 14)

	do
		local seedInfoLayout = Instance.new("UIListLayout")
		seedInfoLayout.FillDirection = Enum.FillDirection.Horizontal
		seedInfoLayout.SortOrder = Enum.SortOrder.LayoutOrder
		seedInfoLayout.VerticalAlignment = Enum.VerticalAlignment.Center
		seedInfoLayout.Padding = UDim.new(0, 8)
		seedInfoLayout.Parent = SeedInfoContent
	end

	local SeedInfoTitle = Instance.new("TextLabel")
	SeedInfoTitle.Name = "Title"
	SeedInfoTitle.LayoutOrder = 1
	SeedInfoTitle.BackgroundTransparency = 1
	SeedInfoTitle.AutomaticSize = Enum.AutomaticSize.X
	SeedInfoTitle.Size = UDim2.fromScale(0, 1)
	SeedInfoTitle.Font = Enum.Font.GothamBlack
	SeedInfoTitle.TextSize = 14
	SeedInfoTitle.TextXAlignment = Enum.TextXAlignment.Left
	SeedInfoTitle.TextTruncate = Enum.TextTruncate.None
	SeedInfoTitle.TextColor3 = Color3.new(1, 1, 1)
	SeedInfoTitle.Text = "Tournesol Skibidi • 50 $"
	SeedInfoTitle.ZIndex = 13
	SeedInfoTitle.Parent = SeedInfoContent
	addTextOutline(SeedInfoTitle, 2.0, Color3.fromRGB(13, 22, 34), 0.04)

	local seedTitleConstraint = Instance.new("UISizeConstraint")
	seedTitleConstraint.MaxSize = Vector2.new(350, 34)
	seedTitleConstraint.Parent = SeedInfoTitle

	-- Bannière Thème Lot 4 élargie (118×24) pour afficher "BRAINROT" en entier sur PC
	local SeedThemeBanner = Instance.new("Frame")
	SeedThemeBanner.Name = "SeedThemeBanner"
	SeedThemeBanner.LayoutOrder = 2
	SeedThemeBanner.Size = UDim2.fromOffset(118, 24)
	SeedThemeBanner.Visible = false
	SeedThemeBanner.ZIndex = 13
	SeedThemeBanner.Parent = SeedInfoContent

	-- Pilules de filtres compacts `Slate` / `Gold` (actif) au-dessus de la pancarte bois si `> 4` items
	local HotbarFilterBar = Instance.new("Frame")
	HotbarFilterBar.Name = "HotbarFilterBar"
	HotbarFilterBar.AnchorPoint = Vector2.new(0.5, 1)
	HotbarFilterBar.Position = UDim2.new(0.5, 0, 1, -156)
	HotbarFilterBar.AutomaticSize = Enum.AutomaticSize.X
	HotbarFilterBar.Size = UDim2.fromOffset(0, 26)
	HotbarFilterBar.BackgroundTransparency = 1
	HotbarFilterBar.Visible = false
	HotbarFilterBar.ZIndex = 11
	HotbarFilterBar.Parent = ScreenGui
	rootTrove:Add(HotbarFilterBar)

	do
		local filterBarLayout = Instance.new("UIListLayout")
		filterBarLayout.FillDirection = Enum.FillDirection.Horizontal
		filterBarLayout.SortOrder = Enum.SortOrder.LayoutOrder
		filterBarLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
		filterBarLayout.VerticalAlignment = Enum.VerticalAlignment.Center
		filterBarLayout.Padding = UDim.new(0, 6)
		filterBarLayout.Parent = HotbarFilterBar
	end

	local filterButtons: { [HotbarFilter]: TextButton } = {}

	ui.HotbarWrapper = HotbarWrapper
	ui.HotbarDock = HotbarDock
	ui.hotbarLeafLeft = hotbarLeafLeft
	ui.hotbarLeafRight = hotbarLeafRight
	ui.HotbarFrame = HotbarFrame
	ui.hotbarLayout = hotbarLayout
	ui.HotbarDivider = HotbarDivider
	ui.HotbarToolsFrame = HotbarToolsFrame
	ui.SeedInfoCard = SeedInfoCard
	ui.SeedInfoTitle = SeedInfoTitle
	ui.seedTitleConstraint = seedTitleConstraint
	ui.SeedThemeBanner = SeedThemeBanner
	ui.HotbarFilterBar = HotbarFilterBar
	ui.filterButtons = filterButtons
end

function HudLayoutController.Init(ctx: HudInitContext): HudController
	local ScreenGui = ctx.ScreenGui
	-- Active la zone sûre système tout en libérant le ciel en haut (style Pet Simulator 99 mobile)
	ScreenGui.IgnoreGuiInset = true
	pcall(function()
		(ScreenGui :: any).ScreenInsets = (Enum :: any).ScreenInsets.DeviceSafeInsets
	end)
	local GameConfig = ctx.GameConfig
	local GeneticsSystem = ctx.GeneticsSystem
	local UIHelpers = ctx.UIHelpers
	local UISkinHelper = ctx.UISkinHelper
	local UIThemeAssets = ctx.UIThemeAssets
	local GW2: GW2Palette = GW2Components.GetPalette(UIThemeAssets)
	local callbacks = ctx.Callbacks

	-- Trove racine du HUD + sous-Trove recyclé à chaque reconstruction des cartes Hotbar
	local rootTrove = Trove.new()
	local hotbarSlotsTrove = rootTrove:Extend()

	local selectedSeedKey: string? = nil
	local activeFilter: HotbarFilter = "All"
	local hotbarEntries: { HotbarEntry } = {}
	local hotbarSlotRefs: { [number]: SlotVisualRef } = {}
	local hotbarSignature = ""
	local totalOwnedItemsCount = 0

	local menuToggleListeners: { (isOpen: boolean) -> () } = {}
	local currentTutorialStage = 4
	local currentHudScale = 1

	-- Suivi léger du chrono de vague côté client (affiché dans la fine barre haut)
	local waveStartedAt: number? = nil
	local lastKnownWaveActive = false
	local waveTimerAccum = 0

	-- Mémorisation des variantes actives pour éviter les ré-applications redondantes
	local lastRetentionGoldState: boolean = false
	local lastLaboGoldState: boolean = false

	-- État du mode Déplacement gratuit inter-vagues, Coup de Jus 4s & Mini-Boussole & Cooldowns Hotbar
	local isMoveModeActive = false
	local isMoveModeHasSource = false
	local lastFreeMovesRemaining = 0
	local isJuiceAimActive = false
	local lastJuiceGauge = 0
	local lastJuiceWaveActive = false
	local lastJuiceBtnVariant = ""
	local miniCompassSuppressReasons: { [string]: boolean } = {}
	local activeCooldowns: { [string]: { expiry: number, duration: number } } = {}

	-- Suivi des boutons texte natifs (ex. filtres Hotbar) pour harmoniser le miroir `__UISkinText`
	local trackedSkinnedTextButtons: { [TextButton]: boolean } = {}

	local function syncSkinnedTextButtonStyle(btn: TextButton, useGoldInk: boolean)
		trackedSkinnedTextButtons[btn] = useGoldInk
		btn.TextColor3 = if useGoldInk then GW2.TextOnGold else GW2.TextPrimary
		local mirror = btn:FindFirstChild("__UISkinText")
		if mirror and mirror:IsA("TextLabel") then
			mirror.TextColor3 = btn.TextColor3
			local stroke = mirror:FindFirstChildOfClass("UIStroke")
			if stroke then
				if useGoldInk then
					stroke.Enabled = false
				else
					stroke.Enabled = true
					stroke.Color = GW2.InkOutline
					stroke.Thickness = 1.4
					stroke.Transparency = 0.2
				end
			end
		end
	end

	-- Callback optionnel pour re-masquer le fond TopBar sur mobile compact après un toggle skin Studio
	local syncTopBarCompactChrome: (() -> ())? = nil
	local refreshJuiceBoostStyleHook: (() -> ())? = nil

	-- Resynchronise les styles texte dès que le skin global est basculé ON/OFF
	if UIThemeAssets and UIThemeAssets.OnSkinToggleChanged then
		local unsubMirrorSync = UIThemeAssets.OnSkinToggleChanged(function()
			for btn, isGoldInk in pairs(trackedSkinnedTextButtons) do
				if btn.Parent ~= nil then
					syncSkinnedTextButtonStyle(btn, isGoldInk)
				else
					trackedSkinnedTextButtons[btn] = nil
				end
			end
			if syncTopBarCompactChrome then
				syncTopBarCompactChrome()
			end
			if refreshJuiceBoostStyleHook then
				refreshJuiceBoostStyleHook()
			end
		end)
		rootTrove:Add(unsubMirrorSync)
	end

	local ui: { [string]: any } = {}
	local menuState = {
		isMenuDrawerOpen = false,
		lastQuestsGoldState = false,
		lastAutoWaveVariant = "Muted",
	}
	buildTopAndCenterSection(ui, ScreenGui, rootTrove, UIHelpers, UISkinHelper, UIThemeAssets, GW2, callbacks)
	buildLeftAndMenuSection(
		ui,
		ScreenGui,
		rootTrove,
		UIHelpers,
		UISkinHelper,
		UIThemeAssets,
		GW2,
		callbacks,
		menuToggleListeners,
		menuState
	)
	buildHotbarStaticSection(ui, ScreenGui, rootTrove, UIHelpers, UISkinHelper, GW2)

	local function refreshFilterButtonsVisuals()
		for _, def in ipairs(FILTER_DEFS) do
			local btn = ui.filterButtons[def.id]
			if btn then
				local isActive = (activeFilter == def.id)
				if isActive then
					UISkinHelper.ApplyButtonSkin(btn, "Gold", { sliceScale = 0.28 })
					syncSkinnedTextButtonStyle(btn, true)
				else
					UISkinHelper.ApplyButtonSkin(btn, "Slate", { sliceScale = 0.28 })
					syncSkinnedTextButtonStyle(btn, false)
				end
			end
		end
	end

	-- ========================================================================
	-- POSITIONNEMENT DYNAMIQUE BAS D'ÉCRAN & AUTO-AJUSTEMENT DU DOCK HOTBAR
	-- ========================================================================

	local function updateBottomPositions()
		local sc = currentHudScale
		local seedInfoOffset = 8 + math.round((HOTBAR_WRAPPER_HEIGHT + 2) * sc)
		ui.SeedInfoCard.Position = UDim2.new(0.5, 0, 1, -seedInfoOffset)
		if ui.SeedInfoCard.Visible then
			ui.HotbarFilterBar.Position = UDim2.new(0.5, 0, 1, -(seedInfoOffset + math.round(38 * sc)))
		else
			-- Collé juste au-dessus de HotbarDock (2 px de marge)
			ui.HotbarFilterBar.Position = UDim2.new(0.5, 0, 1, -seedInfoOffset)
		end

		-- Croquis Victoria : bouton Menu `☰` collé immédiatement à gauche de la barre des plantes
		local camBottom = Workspace.CurrentCamera
		local vpXNow = if camBottom and camBottom.ViewportSize.X > 0
			then camBottom.ViewportSize.X
			elseif ScreenGui.AbsoluteSize.X > 0 then ScreenGui.AbsoluteSize.X
			else 1280
		local vpYNow = if camBottom and camBottom.ViewportSize.Y > 0
			then camBottom.ViewportSize.Y
			elseif ScreenGui.AbsoluteSize.Y > 0 then ScreenGui.AbsoluteSize.Y
			else 720
		local isUltraCompactBottom = vpYNow > 0 and vpYNow < 390
		local isCompactBottom = vpYNow > 0 and vpYNow < 450
		local halfDockPx = math.round((ui.HotbarWrapper.Size.X.Offset * sc) * 0.5)
		local menuBaseSize = if isUltraCompactBottom then 62 elseif isCompactBottom then 56 else 54
		ui.MenuButton.AnchorPoint = Vector2.new(1, 1)
		ui.MenuButton.Size = UDim2.fromOffset(menuBaseSize, menuBaseSize)
		ui.MenuButton.Position = UDim2.new(0.5, -(halfDockPx + 8), 1, -10)

		-- Tiroir MenuDrawer s'ouvre vers le HAUT juste au-dessus du bouton `☰`
		local menuVisW = math.round(menuBaseSize * sc)
		local menuVisH = math.round(menuBaseSize * sc)
		local desiredLeftX = math.max(8, math.round(vpXNow * 0.5 - halfDockPx - 8 - menuVisW))
		ui.MenuDrawer.AnchorPoint = Vector2.new(0, 1)
		ui.MenuDrawer.Position = UDim2.new(0, desiredLeftX, 1, -(10 + menuVisH + 8))
	end

	-- Adapte la largeur exacte du dock acier GW2 (bande graines scrollable bornée + outils épinglés à droite sans débordement `800×360`)
	local function updateHotbarContainerLayout()
		local cam = Workspace.CurrentCamera
		local vpX = if cam and cam.ViewportSize.X > 0 then cam.ViewportSize.X else 1280
		local vpY = if cam and cam.ViewportSize.Y > 0 then cam.ViewportSize.Y else 720
		local isUltraCompactViewport = vpY > 0 and vpY < 390
		local isCompactViewport = vpY > 0 and vpY < 450
		local safeScale = math.max(0.5, currentHudScale)

		-- Marge sûre sur mobile `800×360` : laisse la place à `☰ Menu` à gauche et `Lancer vague`/Saut à droite
		local widthRatio = if isCompactViewport then 0.54 else 0.72
		local hardCap = if isUltraCompactViewport
			then 440
			elseif isCompactViewport then 480
			elseif vpY >= 1300 then 920
			else 860
		local maxUnscaledWidth = math.min(hardCap, math.max(240, math.floor((vpX * widthRatio) / safeScale)))

		local seedCount = 0
		local toolCount = 0
		local separateTools = (activeFilter ~= "Tools")
		for _, entry in ipairs(hotbarEntries) do
			if separateTools and entry.isTool then
				toolCount += 1
			else
				seedCount += 1
			end
		end

		local effectiveMainSlotWidth = if activeFilter == "Tools" then TOOL_SLOT_WIDTH else SLOT_WIDTH
		local effectiveMainGap = if activeFilter == "Tools" then TOOL_SLOT_GAP else SLOT_GAP
		local mainInnerWidth = if seedCount > 0
			then (seedCount * effectiveMainSlotWidth + math.max(0, seedCount - 1) * effectiveMainGap + HOTBAR_SIDE_PAD * 2)
			else 220

		local hasPinnedTools = separateTools and toolCount > 0 and seedCount > 0
		local pinnedToolsWidth = if hasPinnedTools
			then (toolCount * TOOL_SLOT_WIDTH + math.max(0, toolCount - 1) * TOOL_SLOT_GAP)
			else 0
		local dividerReserved = if hasPinnedTools then 14 else 0

		local neededDockWidth = (HOTBAR_DOCK_PAD * 2) + mainInnerWidth + dividerReserved + pinnedToolsWidth
		local targetDockWidth = math.min(maxUnscaledWidth, math.max(240, neededDockWidth))
		local availableMainWidth =
			math.max(110, targetDockWidth - (HOTBAR_DOCK_PAD * 2) - dividerReserved - pinnedToolsWidth)
		local needsScroll = (seedCount > MAX_UNSCROLLED_SEED_SLOTS) or (mainInnerWidth > availableMainWidth)

		ui.HotbarWrapper.Size = UDim2.fromOffset(targetDockWidth, HOTBAR_WRAPPER_HEIGHT)

		if hasPinnedTools then
			ui.HotbarToolsFrame.Visible = true
			ui.HotbarToolsFrame.Size = UDim2.fromOffset(pinnedToolsWidth, SLOT_HEIGHT + SELECTED_LIFT + 4)
			-- Zéro séparateur gris : les cartes plantes & outils flottent librement (style Pet Simulator 99)
			ui.HotbarDivider.Visible = false
		else
			ui.HotbarToolsFrame.Visible = false
			ui.HotbarDivider.Visible = false
		end

		ui.HotbarFrame.Position = UDim2.new(0, HOTBAR_DOCK_PAD, 1, -2)
		ui.HotbarFrame.Size = UDim2.fromOffset(availableMainWidth, SLOT_HEIGHT + SELECTED_LIFT + 8)

		-- Met à jour la largeur de la barre et recale `MenuButton` + `MenuDrawer` juste à gauche
		if needsScroll then
			ui.HotbarFrame.ClipsDescendants = true
			ui.HotbarFrame.ScrollingEnabled = true
			ui.HotbarFrame.ScrollBarThickness = 4
			ui.HotbarFrame.AutomaticCanvasSize = Enum.AutomaticSize.None
			ui.HotbarFrame.CanvasSize = UDim2.fromOffset(mainInnerWidth, 0)
			ui.hotbarLayout.HorizontalAlignment = Enum.HorizontalAlignment.Left
		else
			ui.HotbarFrame.ClipsDescendants = false
			ui.HotbarFrame.ScrollingEnabled = false
			ui.HotbarFrame.ScrollBarThickness = 0
			ui.HotbarFrame.AutomaticCanvasSize = Enum.AutomaticSize.None
			ui.HotbarFrame.CanvasSize = UDim2.fromOffset(0, 0)
			ui.HotbarFrame.CanvasPosition = Vector2.new(0, 0)
			ui.hotbarLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
		end
		updateBottomPositions()
	end

	-- ========================================================================
	-- LOGIQUE DE RAFRAÎCHISSEMENT : SEED INFO CARD, HOTBAR & TOPBAR
	-- ========================================================================

	local function refreshSeedInfoCard(state: any)
		local camSeed = Workspace.CurrentCamera
		local vpYSeed = if camSeed and camSeed.ViewportSize.Y > 0
			then camSeed.ViewportSize.Y
			else ScreenGui.AbsoluteSize.Y
		local isCompactSeed = vpYSeed > 0 and vpYSeed < 450
		-- Masquée sur mobile compact (redondante avec les cartes Hotbar, style Candidat A)
		local shouldShow = not isCompactSeed and not ctx.IsAnyModalOpen() and selectedSeedKey ~= nil
		local visibilityChanged = (ui.SeedInfoCard.Visible ~= shouldShow)
		if not shouldShow or not selectedSeedKey then
			ui.SeedInfoCard.Visible = false
			if visibilityChanged then
				updateBottomPositions()
			end
			return
		end

		ui.SeedInfoCard.Visible = true
		ui.SeedInfoTitle.Text = formatCompactSeedInfo(GameConfig, UIHelpers, state, selectedSeedKey)

		local themeKey = resolveSeedThemeKey(state, GameConfig, UIThemeAssets, selectedSeedKey)
		if themeKey then
			ui.SeedThemeBanner.Visible = true
			ui.seedTitleConstraint.MaxSize = Vector2.new(350, 34)
			UISkinHelper.ApplyThemeBanner(ui.SeedThemeBanner, themeKey, {
				textSize = 10,
				sliceScale = 0.22,
			})
		else
			ui.SeedThemeBanner.Visible = false
			ui.seedTitleConstraint.MaxSize = Vector2.new(476, 34)
		end

		if visibilityChanged then
			updateBottomPositions()
		end
	end

	-- Met à jour le skin or/ardoise, la surélévation de -8 px et le bandeau prix de chaque carte
	local function updateHotbarSelectionVisuals(state: any)
		for i, ref in pairs(hotbarSlotRefs) do
			local entry = hotbarEntries[i]
			local isSelected = entry ~= nil and entry.seedKey == selectedSeedKey
			UISkinHelper.ApplySlotSkin(ref.button, isSelected, { sliceScale = 0.36 })

			local targetPos = UDim2.fromOffset(0, if isSelected then 0 else SELECTED_LIFT)
			if not PetSimMenuTheme.IsReducedMotion() and type(PetSimMenuTheme.SpringTarget) == "function" then
				PetSimMenuTheme.SpringTarget(ref.button, 0.78, 7.0, { Position = targetPos })
			else
				if type(PetSimMenuTheme.SpringStop) == "function" then
					PetSimMenuTheme.SpringStop(ref.button, "Position")
				end
				ref.button.Position = targetPos
			end

			-- Bandeau prix toujours ardoise sombre + blanc pur détouré (corrige le bavure illisible `50 $` sur carte or)
			ref.priceBand.BackgroundColor3 = Color3.fromRGB(19, 32, 46) -- #13202E
			ref.priceBand.BackgroundTransparency = 0.08
			ref.costLabel.TextColor3 = Color3.new(1, 1, 1)
		end
		refreshSeedInfoCard(state)
	end

	local function selectHotbarSlot(slotIndex: number)
		local entry = hotbarEntries[slotIndex]
		if not entry then
			return
		end
		selectedSeedKey = entry.seedKey
		callbacks.OnSelectionChanged(selectedSeedKey)
		updateHotbarSelectionVisuals(ctx.GetState())

		-- Fait défiler la bande Hotbar si la case sélectionnée est en dehors de la fenêtre visible (normalisé par `currentHudScale`)
		local ref = hotbarSlotRefs[slotIndex]
		if ref and ref.holder.Parent == ui.HotbarFrame and ui.HotbarFrame.ScrollingEnabled then
			local safeScale = math.max(0.01, currentHudScale)
			local slotX = ref.holder.Position.X.Offset
			local absLeft = ((ref.holder.AbsolutePosition.X - ui.HotbarFrame.AbsolutePosition.X) / safeScale)
				+ ui.HotbarFrame.CanvasPosition.X
			local viewW = ui.HotbarFrame.AbsoluteSize.X / safeScale
			if viewW > 0 then
				local targetLeft = if absLeft > 0 or slotIndex == 1 then absLeft else slotX
				local curX = ui.HotbarFrame.CanvasPosition.X
				if targetLeft < curX then
					ui.HotbarFrame.CanvasPosition = Vector2.new(math.max(0, targetLeft - HOTBAR_SIDE_PAD), 0)
				elseif targetLeft + SLOT_WIDTH > curX + viewW then
					ui.HotbarFrame.CanvasPosition =
						Vector2.new(math.max(0, targetLeft + SLOT_WIDTH + HOTBAR_SIDE_PAD - viewW), 0)
				end
			end
		end
	end

	-- Construit la liste complète des entrées selon l'état serveur + filtre actif
	local function buildHotbarEntries(state: any): ({ HotbarEntry }, { HotbarEntry }, string)
		local allEntries: { HotbarEntry } = {}
		local seen: { [string]: boolean } = {}

		local customMap: { [string]: any } = if typeof(state.customSeeds) == "table"
			then state.customSeeds :: { [string]: any }
			else {}
		local favoriteCustomKeys: { string } = {}
		local normalCustomKeys: { string } = {}
		for seedKey, custom in pairs(customMap) do
			if typeof(custom) == "table" and custom.isFavorite == true then
				table.insert(favoriteCustomKeys, seedKey)
			else
				table.insert(normalCustomKeys, seedKey)
			end
		end

		local function sortCustomKeys(a: string, b: string): boolean
			local ca = customMap[a]
			local cb = customMap[b]
			local ta = if typeof(ca) == "table" and typeof(ca.createdAt) == "number" then ca.createdAt else 0
			local tb = if typeof(cb) == "table" and typeof(cb.createdAt) == "number" then cb.createdAt else 0
			if ta ~= tb then
				return ta > tb
			end
			return a < b
		end
		table.sort(favoriteCustomKeys, sortCustomKeys)
		table.sort(normalCustomKeys, sortCustomKeys)

		local function makeSeedEntry(seedKey: string, isCustom: boolean, isFavorite: boolean): HotbarEntry
			local stats, baseDef, _, customRarity, customCategory =
				UIHelpers.computeSeedStatsSafe(state, GameConfig, GeneticsSystem, seedKey)
			local cost = UIHelpers.getSeedPlantCost(state, GameConfig, seedKey)
			local label = sanitizeBrokenEmoji(UIHelpers.getSeedDisplayName(state, GameConfig, seedKey))
			local speciesId = resolveBaseSpeciesId(state, UIThemeAssets, seedKey)
			local elemId = if stats and type(stats.element) == "string"
				then stats.element
				elseif baseDef and type(baseDef.defaultElement) == "string" then baseDef.defaultElement
				elseif baseDef and type(baseDef.element) == "string" then baseDef.element
				else "Neutre"
			local rarity = if isCustom then (customRarity or "Rare") else resolvePlantRarityDynamic(baseDef)
			local themeKey = if isCustom
					and type(customCategory) == "string"
					and customCategory ~= ""
				then customCategory
				elseif baseDef and type(baseDef.category) == "string" and baseDef.category ~= "" then baseDef.category
				else "BrainrotCore"
			local accent = if isFavorite
				then GW2.GoldText
				elseif isCustom then GW2.CyanText
				elseif baseDef and typeof(baseDef.accentColor) == "Color3" then baseDef.accentColor :: Color3
				else GW2.GreenText

			return {
				seedKey = seedKey,
				label = label,
				costText = UIHelpers.formatCash(cost),
				isShovel = false,
				isCustom = isCustom,
				isTool = false,
				isFavorite = isFavorite,
				baseSpeciesId = speciesId,
				toolIconKey = nil,
				elementId = elemId,
				rarity = rarity,
				themeKey = themeKey,
				accentColor = accent,
			}
		end

		-- 1) Graines Favorites en tête de Hotbar
		for _, seedKey in ipairs(favoriteCustomKeys) do
			seen[seedKey] = true
			table.insert(allEntries, makeSeedEntry(seedKey, true, true))
		end

		-- 2) Plantes de base débloquées
		for _, plantId in ipairs(UIHelpers.getPlantOrder(GameConfig)) do
			if UIHelpers.isPlantUnlocked(state, plantId) and not seen[plantId] then
				seen[plantId] = true
				table.insert(allEntries, makeSeedEntry(plantId, false, false))
			end
		end

		if typeof(state.unlockedPlants) == "table" then
			for k, v in pairs(state.unlockedPlants) do
				local plantId = if typeof(k) == "number" and typeof(v) == "string"
					then v
					elseif typeof(k) == "string" and v == true then k
					else nil
				if plantId and not seen[plantId] then
					seen[plantId] = true
					table.insert(allEntries, makeSeedEntry(plantId, false, false))
				end
			end
		end

		-- 3) Graines custom / hybrides non-favorites
		for _, seedKey in ipairs(normalCustomKeys) do
			if not seen[seedKey] then
				seen[seedKey] = true
				table.insert(allEntries, makeSeedEntry(seedKey, true, false))
			end
		end

		-- 4) Outils de jardinier (icônes PNG dans UIThemeAssets.Tools)
		local hasWateringCan = typeof(state.tools) == "table" and state.tools.WateringCan == true
		if hasWateringCan then
			table.insert(allEntries, {
				seedKey = "WateringCan",
				label = "Arrosoir",
				costText = "-35%",
				isShovel = false,
				isCustom = false,
				isTool = true,
				isFavorite = false,
				baseSpeciesId = nil,
				toolIconKey = TOOL_ICON_KEYS.WateringCan,
				elementId = "Neutre",
				rarity = "Commun",
				themeKey = nil,
				accentColor = GW2.CyanText,
				subColor = GW2.CyanText,
			})
		end

		local fertCount = if typeof(state.inventory) == "table"
			then math.max(0, math.floor(tonumber(state.inventory.fertilizer) or 0))
			else 0
		if fertCount > 0 then
			table.insert(allEntries, {
				seedKey = "Fertilizer",
				label = "Engrais",
				costText = string.format("x%d", fertCount),
				isShovel = false,
				isCustom = false,
				isTool = true,
				isFavorite = false,
				baseSpeciesId = nil,
				toolIconKey = TOOL_ICON_KEYS.Fertilizer,
				elementId = "Neutre",
				rarity = "Commun",
				themeKey = nil,
				accentColor = GW2.GoldText,
				subColor = GW2.GoldText,
			})
		end

		table.insert(allEntries, {
			seedKey = "Inspect",
			label = "Inspecter",
			costText = "Stats",
			isShovel = false,
			isCustom = false,
			isTool = true,
			isFavorite = false,
			baseSpeciesId = nil,
			toolIconKey = TOOL_ICON_KEYS.Inspect,
			elementId = "Neutre",
			rarity = "Commun",
			themeKey = nil,
			accentColor = GW2.CyanText,
			subColor = GW2.CyanText,
		})

		table.insert(allEntries, {
			seedKey = "Shovel",
			label = "Pelle",
			costText = "Pelle",
			isShovel = true,
			isCustom = false,
			isTool = true,
			isFavorite = false,
			baseSpeciesId = nil,
			toolIconKey = TOOL_ICON_KEYS.Shovel,
			elementId = "Neutre",
			rarity = "Commun",
			themeKey = nil,
			accentColor = GW2.RedText,
			subColor = GW2.RedText,
		})

		-- Si le joueur possède `<= 4` items, on repasse sur `All` pour ne jamais rester bloqué sur un filtre caché
		if #allEntries <= 4 and activeFilter ~= "All" then
			activeFilter = "All"
			refreshFilterButtonsVisuals()
		end

		local filtered: { HotbarEntry } = {}
		local sigParts: { string } = { "F=" .. activeFilter, "T=" .. tostring(#allEntries) }
		for _, entry in ipairs(allEntries) do
			local keep = if activeFilter == "All"
				then true
				elseif activeFilter == "Seeds" then (not entry.isCustom and not entry.isTool)
				elseif activeFilter == "Hybrids" then entry.isCustom
				else entry.isTool
			if keep then
				table.insert(filtered, entry)
				table.insert(
					sigParts,
					table.concat({
						entry.seedKey,
						entry.label,
						entry.costText,
						entry.elementId,
						entry.rarity,
						if entry.isFavorite then "1" else "0",
					}, ":")
				)
			end
		end

		return filtered, allEntries, table.concat(sigParts, "|")
	end

	local function rebuildHotbarIfNeeded(state: any, forceRebuild: boolean?)
		local newEntries, allEntries, newSig = buildHotbarEntries(state)

		-- Masque automatiquement la barre de filtres si le joueur a `<= 4` items au total
		local shouldShowFilters = #allEntries > 4
		if totalOwnedItemsCount ~= #allEntries or ui.HotbarFilterBar.Visible ~= shouldShowFilters then
			totalOwnedItemsCount = #allEntries
			ui.HotbarFilterBar.Visible = shouldShowFilters
			updateBottomPositions()
		end

		if not forceRebuild and newSig == hotbarSignature and #hotbarEntries == #newEntries then
			updateHotbarSelectionVisuals(state)
			return
		end

		hotbarSignature = newSig
		hotbarEntries = newEntries
		table.clear(hotbarSlotRefs)
		hotbarSlotsTrove:Clean()

		-- Vérifie si la sélection actuelle reste valide dans l'inventaire global
		local selectionStillOwned = false
		if selectedSeedKey then
			for _, entry in ipairs(allEntries) do
				if entry.seedKey == selectedSeedKey then
					selectionStillOwned = true
					break
				end
			end
		end
		if not selectionStillOwned then
			if #hotbarEntries > 0 then
				selectedSeedKey = hotbarEntries[1].seedKey
			elseif #allEntries > 0 then
				selectedSeedKey = allEntries[1].seedKey
			else
				selectedSeedKey = nil
			end
			callbacks.OnSelectionChanged(selectedSeedKey)
		end

		-- Ajuste largeur & mode scroll du dock acier GW2 selon le nombre réel de cartes
		updateHotbarContainerLayout()

		-- Message discret sur carte ardoise si un filtre est vide (ex. aucun hybride avant le 1er Labo)
		if #hotbarEntries == 0 then
			local emptyCard = Instance.new("Frame")
			emptyCard.Name = "EmptyFilterCard"
			emptyCard.Size = UDim2.fromOffset(284, 56)
			emptyCard.BackgroundTransparency = 1
			emptyCard.ZIndex = 13
			emptyCard.Parent = ui.HotbarFrame
			hotbarSlotsTrove:Add(emptyCard)
			UISkinHelper.ApplyInsetSkin(emptyCard, { sliceScale = 0.34 })

			local emptyLabel = Instance.new("TextLabel")
			emptyLabel.Name = "EmptyFilterLabel"
			emptyLabel.BackgroundTransparency = 1
			emptyLabel.Size = UDim2.new(1, -16, 1, 0)
			emptyLabel.Position = UDim2.fromOffset(8, 0)
			emptyLabel.Font = Enum.Font.GothamBold
			emptyLabel.TextSize = 12
			emptyLabel.TextColor3 = GW2.TextSecondary
			emptyLabel.TextWrapped = true
			emptyLabel.Text = if activeFilter == "Hybrids"
				then "Aucun hybride — ouvre le Labo pour greffer !"
				else "Aucun élément dans cette catégorie."
			emptyLabel.ZIndex = 14
			emptyLabel.Parent = emptyCard

			refreshSeedInfoCard(state)
			return
		end

		local separateTools = (activeFilter ~= "Tools") and (ui.HotbarToolsFrame.Visible == true)
		for index, entry in ipairs(hotbarEntries) do
			local isPinnedTool = separateTools and entry.isTool
			local targetParent: Instance = if isPinnedTool then ui.HotbarToolsFrame else ui.HotbarFrame
			local cardWidth = if entry.isTool then TOOL_SLOT_WIDTH else SLOT_WIDTH

			-- Gabarit externe permettant la surélévation de -8 px sans gêner `UIListLayout`
			local slotHolder = Instance.new("Frame")
			slotHolder.Name = "SlotHolder_" .. tostring(index)
			slotHolder.LayoutOrder = index
			slotHolder.Size = UDim2.fromOffset(cardWidth, SLOT_HEIGHT + SELECTED_LIFT)
			slotHolder.BackgroundTransparency = 1
			slotHolder.ClipsDescendants = false
			slotHolder.ZIndex = 12
			slotHolder.Parent = targetParent
			hotbarSlotsTrove:Add(slotHolder)

			local slotBtn = Instance.new("TextButton")
			slotBtn.Name = "Slot_" .. tostring(index)
			slotBtn.Position = UDim2.fromOffset(0, SELECTED_LIFT)
			slotBtn.Size = UDim2.fromOffset(cardWidth, SLOT_HEIGHT)
			slotBtn.AutoButtonColor = false
			slotBtn.Text = ""
			slotBtn.Selectable = true
			slotBtn.ClipsDescendants = false
			slotBtn.ZIndex = 13
			slotBtn.Parent = slotHolder

			-- Portrait 3D plante (`48×48`) ou icône outil (`38×38`) centré au-dessus du bandeau prix
			if entry.isTool and entry.toolIconKey then
				UISkinHelper.CreateIcon("Tools", entry.toolIconKey, {
					name = "ToolIcon",
					size = UDim2.fromOffset(38, 38),
					position = UDim2.new(0.5, 0, 0, 12),
					anchorPoint = Vector2.new(0.5, 0),
					zIndex = 14,
					parent = slotBtn,
				})
			elseif entry.baseSpeciesId then
				UISkinHelper.CreateIcon("Portraits", entry.baseSpeciesId, {
					name = "PortraitIcon",
					size = UDim2.fromOffset(48, 48),
					position = UDim2.new(0.5, 0, 0, 6),
					anchorPoint = Vector2.new(0.5, 0),
					zIndex = 14,
					parent = slotBtn,
				})
			end

			-- Numéro de raccourci `1–9` discret en coin haut-gauche (masqué sur mobile tactile sans clavier)
			local showKeyBadge = index <= 9 and hasPhysicalKeyboard()
			if showKeyBadge then
				local keyBadge = Instance.new("TextLabel")
				keyBadge.Name = "KeyBadge"
				keyBadge.Position = UDim2.fromOffset(5, 5)
				keyBadge.Size = UDim2.fromOffset(15, 15)
				keyBadge.BackgroundColor3 = GW2.SlateDeep
				keyBadge.BackgroundTransparency = 0.16
				keyBadge.Font = Enum.Font.GothamBlack
				keyBadge.TextSize = 10
				keyBadge.TextColor3 = GW2.TextSecondary
				keyBadge.Text = tostring(index)
				keyBadge.ZIndex = 17
				keyBadge.Parent = slotBtn
				UIHelpers.addCorner(keyBadge, 4)
			end

			-- Marqueur discret Favori / Hybride sous la touche (zéro tofu sur mobile)
			if entry.isFavorite or entry.isCustom then
				local tagLbl = Instance.new("TextLabel")
				tagLbl.Name = "CustomTag"
				tagLbl.Position = UDim2.fromOffset(5, if showKeyBadge then 22 else 5)
				tagLbl.Size = if entry.isFavorite then UDim2.fromOffset(24, 14) else UDim2.fromOffset(16, 14)
				tagLbl.BackgroundColor3 = if entry.isFavorite then GW2.GoldBg else GW2.SlateDeep
				tagLbl.BackgroundTransparency = if entry.isFavorite then 0.08 else 0.18
				tagLbl.Font = Enum.Font.GothamBlack
				tagLbl.TextSize = 10
				tagLbl.TextColor3 = if entry.isFavorite then GW2.TextOnGold else GW2.CyanText
				tagLbl.Text = if entry.isFavorite then "FAV" else "H"
				tagLbl.ZIndex = 17
				tagLbl.Parent = slotBtn
				UIHelpers.addCorner(tagLbl, 4)
			end

			-- Badges discrets sur les plantes : Losange Rareté haut-droit + Rond Élément dessous (zéro collision)
			if not entry.isTool then
				UISkinHelper.CreateRarityDiamond(entry.rarity, {
					name = "RarityDiamond",
					size = UDim2.fromOffset(11, 11),
					anchorPoint = Vector2.new(1, 0),
					position = UDim2.new(1, -5, 0, 5),
					zIndex = 17,
					parent = slotBtn,
				})

				if entry.elementId ~= "" and entry.elementId ~= "Neutre" then
					UISkinHelper.CreateElementCircle(entry.elementId, {
						name = "ElemBadge",
						size = UDim2.fromOffset(16, 16),
						anchorPoint = Vector2.new(1, 0),
						position = UDim2.new(1, -4, 0, 20),
						zIndex = 17,
						parent = slotBtn,
					})
				end
			end

			-- Bandeau prix/action net en bas de la carte (`GothamBold 15` + contour léger 0.7 px pour éviter l'effet baveux)
			local priceBand = Instance.new("Frame")
			priceBand.Name = "PriceBand"
			priceBand.AnchorPoint = Vector2.new(0.5, 1)
			priceBand.Position = UDim2.new(0.5, 0, 1, -4)
			priceBand.Size = UDim2.new(1, -6, 0, 23)
			priceBand.BackgroundColor3 = GW2.SlateDeep
			priceBand.BackgroundTransparency = 0.10
			priceBand.BorderSizePixel = 0
			priceBand.ZIndex = 15
			priceBand.Parent = slotBtn
			UIHelpers.addCorner(priceBand, 5)

			local costLabel = Instance.new("TextLabel")
			costLabel.Name = "Cost"
			costLabel.BackgroundTransparency = 1
			costLabel.AnchorPoint = Vector2.new(0.5, 0.5)
			costLabel.Position = UDim2.fromScale(0.5, 0.5)
			costLabel.Size = UDim2.new(1, -6, 1, 0)
			costLabel.Font = Enum.Font.GothamBold
			costLabel.TextSize = 15
			costLabel.TextTruncate = Enum.TextTruncate.None
			costLabel.TextColor3 = GW2.TextPrimary
			costLabel.Text = entry.costText
			costLabel.ZIndex = 16
			costLabel.Parent = priceBand
			addTextOutline(costLabel, 0.7, Color3.fromRGB(9, 14, 20), 0.45)

			-- Surcouche non-bloquante de cooldown de pose (~0.8 s) synchronisée avec state.seedCooldowns
			local cooldownOverlay = Instance.new("Frame")
			cooldownOverlay.Name = "CooldownOverlay"
			cooldownOverlay.Size = UDim2.fromScale(1, 1)
			cooldownOverlay.BackgroundTransparency = 1
			cooldownOverlay.BorderSizePixel = 0
			cooldownOverlay.ClipsDescendants = true
			cooldownOverlay.Active = false
			cooldownOverlay.Visible = false
			cooldownOverlay.ZIndex = 18
			cooldownOverlay.Parent = slotBtn
			UIHelpers.addCorner(cooldownOverlay, 8)

			local cooldownTint = Instance.new("Frame")
			cooldownTint.Name = "CooldownTint"
			cooldownTint.AnchorPoint = Vector2.new(0, 1)
			cooldownTint.Position = UDim2.fromScale(0, 1)
			cooldownTint.Size = UDim2.fromScale(1, 0)
			cooldownTint.BackgroundColor3 = Color3.fromRGB(12, 22, 34)
			cooldownTint.BackgroundTransparency = 0.44
			cooldownTint.BorderSizePixel = 0
			cooldownTint.Active = false
			cooldownTint.ZIndex = 18
			cooldownTint.Parent = cooldownOverlay

			local cooldownBar = Instance.new("Frame")
			cooldownBar.Name = "CooldownBar"
			cooldownBar.AnchorPoint = Vector2.new(0, 1)
			cooldownBar.Position = UDim2.fromScale(0, 1)
			cooldownBar.Size = UDim2.fromOffset(0, 4)
			cooldownBar.BackgroundColor3 = GW2.CyanText
			cooldownBar.BorderSizePixel = 0
			cooldownBar.Active = false
			cooldownBar.ZIndex = 19
			cooldownBar.Parent = cooldownOverlay

			hotbarSlotsTrove:Connect(slotBtn.MouseButton1Click, function()
				AudioManager.PlayUI("Tab")
				selectHotbarSlot(index)
			end)

			hotbarSlotRefs[index] = {
				seedKey = entry.seedKey,
				holder = slotHolder,
				button = slotBtn,
				priceBand = priceBand,
				costLabel = costLabel,
				cooldownOverlay = cooldownOverlay,
				cooldownTint = cooldownTint,
				cooldownBar = cooldownBar,
			}
		end

		updateHotbarSelectionVisuals(state)
	end

	-- Création des 4 pilules de filtres compacts (`Slate` / `Gold` actif)
	for idx, def in ipairs(FILTER_DEFS) do
		local btn = Instance.new("TextButton")
		btn.Name = "Filter_" .. def.id
		btn.LayoutOrder = idx
		btn.Size = UDim2.fromOffset(def.width, 26)
		btn.AutoButtonColor = false
		btn.Font = Enum.Font.GothamBlack
		btn.TextSize = 11
		btn.TextColor3 = GW2.TextPrimary
		btn.Text = def.label
		btn.Selectable = true
		btn.ZIndex = 12
		btn.Parent = ui.HotbarFilterBar
		ui.filterButtons[def.id] = btn

		rootTrove:Connect(btn.MouseButton1Click, function()
			if activeFilter == def.id then
				return
			end
			AudioManager.PlayUI("Tab")
			activeFilter = def.id
			refreshFilterButtonsVisuals()
			rebuildHotbarIfNeeded(ctx.GetState(), true)
		end)
	end
	refreshFilterButtonsVisuals()

	-- ========================================================================
	-- 5. RAFRAÎCHISSEMENT TOPBAR & HOOK TUTORIEL (ÉTAPE 30)
	-- ========================================================================

	local lastCashAmount: number? = nil
	local lastOrganPartsAmount: number? = nil
	local activeBadgePulseTweens: { [UIScale]: Tween } = {}
	local lastBadgePulseTime: { [UIScale]: number } = {}

	-- Pulse TweenService unifié sur un badge TopBar avec garde anti-double-pulse (orbes + refreshTopBar)
	local function pulseGainBadge(scaleObj: UIScale, peakScale: number, isStateSync: boolean?)
		local now = os.clock()
		if isStateSync == true then
			local lastAt = lastBadgePulseTime[scaleObj]
			if lastAt and (now - lastAt) < 0.24 then
				return
			end
		end
		lastBadgePulseTime[scaleObj] = now

		local prev = activeBadgePulseTweens[scaleObj]
		if prev then
			prev:Cancel()
			activeBadgePulseTweens[scaleObj] = nil
		end
		local clampedPeak = math.clamp(peakScale, 1.04, 1.26)
		if type(PetSimMenuTheme.AnimateCounterPulse) == "function" then
			PetSimMenuTheme.AnimateCounterPulse(scaleObj, clampedPeak)
			return
		end
		scaleObj.Scale = clampedPeak
		local tw = TweenService:Create(
			scaleObj,
			TweenInfo.new(0.24, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ Scale = 1 }
		)
		activeBadgePulseTweens[scaleObj] = tw
		tw.Completed:Connect(function()
			if activeBadgePulseTweens[scaleObj] == tw then
				activeBadgePulseTweens[scaleObj] = nil
				scaleObj.Scale = 1
			end
		end)
		tw:Play()
	end

	-- Déclenche un pulse badge TopBar piloté par JuiceConfig (appelé à l'arrivée d'un orbe joueur)
	local function pulseBadge(kind: "Cash" | "Organ", customScale: number?)
		local profile = JuiceConfig.GetEffectiveProfile(nil, "Eleve")
		local targetPeak = if type(customScale) == "number"
			then customScale
			else (tonumber(profile.hudBadgePulseScale) or 1.26)
		local scaleObj = if kind == "Organ" then ui.organPulseScale else ui.cashPulseScale
		pulseGainBadge(scaleObj, targetPeak, false)
	end

	local function refreshJuiceBoostButtonStyle()
		local cam = Workspace.CurrentCamera
		local vpY = if cam and cam.ViewportSize.Y > 0 then cam.ViewportSize.Y else ScreenGui.AbsoluteSize.Y
		local isCompact = vpY > 0 and vpY < 450
		local pct = math.clamp(math.floor(lastJuiceGauge), 0, 100)
		local isReady = lastJuiceWaveActive and pct >= 100

		local fillRatio = if pct <= 0 then 0 else math.clamp(pct / 100, 0.08, 1)
		ui.JuiceGaugeFill.Size = UDim2.fromScale(fillRatio, 1)

		local targetVariant: string
		if isJuiceAimActive and isReady then
			targetVariant = "Gold"
			ui.juiceCompactGrad.Enabled = false
			ui.juiceCompactStroke.Enabled = false
			local skinBg = ui.JuiceBoostBtn:FindFirstChild("__UISkinBg")
			if skinBg and skinBg:IsA("GuiObject") then
				skinBg.Visible = UIThemeAssets.IsSkinEnabled()
			end
			ui.JuiceGaugeFill.BackgroundColor3 = Color3.fromRGB(73, 198, 82) -- #49C652
			ui.JuiceBoostLabel.TextColor3 = GW2.TextOnGold
			ui.JuiceBoostOutline.Enabled = false
			ui.JuiceBoostLabel.Text = if isCompact then "⚡ VISE !" else "⚡ Choisis une plante !"
			if targetVariant ~= lastJuiceBtnVariant then
				lastJuiceBtnVariant = targetVariant
				UISkinHelper.ApplyButtonSkin(ui.JuiceBoostBtn, "Gold", { sliceScale = 0.34 })
			end
		else
			-- Pilule vibrante Candidat A unifiée sur Mobile ET PC
			targetVariant = if isReady
				then "CompactReady"
				elseif lastJuiceWaveActive then "CompactActive"
				else "CompactIdle"
			ui.JuiceBoostBtn.BackgroundColor3 = Color3.new(1, 1, 1)
			ui.JuiceBoostBtn.BackgroundTransparency = 0
			local skinBg = ui.JuiceBoostBtn:FindFirstChild("__UISkinBg")
			if skinBg and skinBg:IsA("GuiObject") then
				skinBg.Visible = false
			end
			local fbStroke = ui.JuiceBoostBtn:FindFirstChild("__UISkinFallbackStroke")
			if fbStroke and fbStroke:IsA("UIStroke") then
				fbStroke.Enabled = false
			end
			ui.juiceCompactGrad.Enabled = true
			ui.juiceCompactStroke.Enabled = true
			if isReady then
				ui.juiceCompactGrad.Color = ColorSequence.new(Color3.fromRGB(105, 235, 88), Color3.fromRGB(55, 174, 50)) -- #69EB58 -> #37AE32
				ui.juiceCompactStroke.Color = Color3.fromRGB(13, 22, 34)
				ui.JuiceGaugeFill.BackgroundColor3 = Color3.fromRGB(255, 224, 85)
				ui.JuiceBoostLabel.TextColor3 = Color3.new(1, 1, 1)
				ui.JuiceBoostLabel.Text = if isCompact then "⚡ JUS PRÊT!" else "⚡ Coup de Jus PRÊT !"
			elseif lastJuiceWaveActive then
				ui.juiceCompactGrad.Color = ColorSequence.new(Color3.fromRGB(42, 64, 88), Color3.fromRGB(23, 37, 51)) -- #2A4058 -> #172533
				ui.juiceCompactStroke.Color = Color3.fromRGB(169, 189, 196)
				ui.JuiceGaugeFill.BackgroundColor3 = Color3.fromRGB(255, 224, 85) -- #FFE055
				ui.JuiceBoostLabel.TextColor3 = Color3.fromRGB(255, 224, 85)
				ui.JuiceBoostLabel.Text = if isCompact
					then string.format("⚡ JUS %d%%", pct)
					else string.format("⚡ Coup de Jus %d%%", pct)
			else
				ui.juiceCompactGrad.Color = ColorSequence.new(Color3.fromRGB(42, 64, 88), Color3.fromRGB(23, 37, 51)) -- #2A4058 -> #172533
				ui.juiceCompactStroke.Color = Color3.fromRGB(122, 144, 168)
				ui.JuiceGaugeFill.BackgroundColor3 = Color3.fromRGB(255, 216, 89)
				ui.JuiceBoostLabel.TextColor3 = Color3.fromRGB(210, 224, 240)
				ui.JuiceBoostLabel.Text = if isCompact
					then string.format("⚡ JUS %d%%", pct)
					else string.format("⚡ Jus %d%% (En vague)", pct)
			end
			ui.JuiceBoostOutline.Enabled = true
			ui.JuiceBoostOutline.Thickness = 2.0
			ui.JuiceBoostOutline.Color = Color3.fromRGB(13, 22, 34)
			lastJuiceBtnVariant = targetVariant
		end
	end
	refreshJuiceBoostStyleHook = function()
		lastJuiceBtnVariant = ""
		refreshJuiceBoostButtonStyle()
	end

	local function refreshMovePlantButtonStyle()
		local cam = Workspace.CurrentCamera
		local vpY = if cam then cam.ViewportSize.Y else 1080
		local isCompact = vpY > 0 and vpY < 450
		local countTxt = tostring(math.max(1, lastFreeMovesRemaining))
		ui.MovePlantLabel.TextWrapped = not isCompact
		if isMoveModeActive then
			UISkinHelper.ApplyButtonSkin(ui.MovePlantButton, "Gold", { sliceScale = 0.34 })
			ui.MovePlantLabel.TextColor3 = GW2.TextOnGold
			ui.MovePlantOutline.Enabled = false
			if isMoveModeHasSource then
				ui.MovePlantLabel.Text = if isCompact then "📍 Case" else "📍 Choisis une case libre"
			else
				ui.MovePlantLabel.Text = if isCompact then "❌ Dépl." else "🔄 Annuler (clique plante)"
			end
		else
			UISkinHelper.ApplyButtonSkin(ui.MovePlantButton, "Slate", { sliceScale = 0.34 })
			ui.MovePlantLabel.TextColor3 = GW2.TextPrimary
			ui.MovePlantOutline.Enabled = true
			ui.MovePlantLabel.Text = if isCompact
				then ("↔️ " .. countTxt)
				else string.format("🔄 Déplacer (%s gratuit)", countTxt)
		end
	end

	-- Cooldown de pose Hotbar (`state.seedCooldowns` comparé à `Workspace:GetServerTimeNow()`)
	local function syncHotbarCooldownVisuals()
		local nowServer = Workspace:GetServerTimeNow()
		local anyActive = false
		for seedKey, rec in pairs(activeCooldowns) do
			if rec.expiry <= nowServer then
				activeCooldowns[seedKey] = nil
			else
				anyActive = true
			end
		end

		for _, ref in pairs(hotbarSlotRefs) do
			local rec = activeCooldowns[ref.seedKey]
			if rec and rec.expiry > nowServer then
				local rem = rec.expiry - nowServer
				local ratio = math.clamp(rem / math.max(0.15, rec.duration), 0, 1)
				ref.cooldownOverlay.Visible = true
				ref.cooldownTint.Size = UDim2.fromScale(1, ratio)
				ref.cooldownBar.Size = UDim2.new(ratio, 0, 0, 4)
			else
				ref.cooldownOverlay.Visible = false
			end
		end

		return anyActive
	end

	local function ingestSeedCooldowns(state: any)
		if typeof(state) ~= "table" or typeof(state.seedCooldowns) ~= "table" then
			table.clear(activeCooldowns)
			syncHotbarCooldownVisuals()
			return
		end
		local nowServer = Workspace:GetServerTimeNow()
		local seenKeys: { [string]: boolean } = {}
		for seedKey, rawExpiry in pairs(state.seedCooldowns) do
			if type(seedKey) == "string" and type(rawExpiry) == "number" and rawExpiry > nowServer then
				seenKeys[seedKey] = true
				local existing = activeCooldowns[seedKey]
				if not existing or math.abs(existing.expiry - rawExpiry) > 0.05 then
					activeCooldowns[seedKey] = {
						expiry = rawExpiry,
						duration = math.clamp(rawExpiry - nowServer, 0.25, 10),
					}
				end
			end
		end
		for seedKey in pairs(activeCooldowns) do
			if not seenKeys[seedKey] then
				activeCooldowns[seedKey] = nil
			end
		end
		syncHotbarCooldownVisuals()
	end

	rootTrove:Connect(RunService.RenderStepped, function()
		if next(activeCooldowns) ~= nil then
			syncHotbarCooldownVisuals()
		end
	end)

	-- Mini-Boussole objectif : sélection depuis helper module pour économiser des registres locaux

	local isHudDestroyed = false
	local setMenuOpenRemote: RemoteEvent? = nil
	local lastSentMenuOpen: boolean? = nil
	local lastMenuOpenFireAt = -1
	local pendingMenuDeferredThread: thread? = nil
	local pendingMenuDelayThread: thread? = nil
	local nextWavePending = false
	local lastNextWaveClickAt = 0
	local nextWaveSafetyThread: thread? = nil

	-- Détermine si au moins un menu, panneau modal ou tiroir ☰ Menu est actuellement ouvert
	local function computeIsAnyMenuOpen(): boolean
		if menuState.isMenuDrawerOpen or ctx.IsAnyModalOpen() then
			return true
		end
		for containerName in pairs(MODAL_CONTAINER_NAMES) do
			if isNamedOverlayVisible(ScreenGui, containerName) then
				return true
			end
		end
		return false
	end

	-- Carte d'objectif permanente : ignore Tutorial/Boss/Banner/Toast, ne se masque que devant une modale ou GameOver
	local function shouldShowMiniCompass(): boolean
		for reason, active in pairs(miniCompassSuppressReasons) do
			if active and not IGNORED_COMPASS_REASONS[reason] then
				return false
			end
		end
		if ctx.IsAnyModalOpen() or isNamedOverlayVisible(ScreenGui, "GameOverBackdrop") then
			return false
		end
		return true
	end

	local function updateMiniCompassVisibility()
		ui.MiniCompass.Visible = shouldShowMiniCompass()
	end

	local function applyLeftActionUnusedCleanup() end
	applyLeftActionUnusedCleanup()

	-- Retourne true lorsque NextWaveButton doit être affiché (utilisé aussi pour l'empilement droite sans collision)
	local function computeShouldShowNextWave(st: any, isCompact: boolean): boolean
		local wave = if typeof(st) == "table"
			then math.max(0, math.floor(tonumber(st.wave or st.currentWave) or 0))
			else 0
		local isWaveActive = typeof(st) == "table" and ((st.waveActive == true) or (st.inWave == true))
		local hp = if typeof(st) == "table" then math.max(0, math.floor(tonumber(st.houseHp) or 5)) else 5
		local isGameOver = (typeof(st) == "table" and st.gameOver == true) or (hp <= 0)
		local canClaim = typeof(st) == "table" and (st.canClaimNextWaveBonus == true)
		local isAnyMenuOpen = computeIsAnyMenuOpen()
		local tutVisibleOnCompact = isCompact and isNamedOverlayVisible(ScreenGui, "TutorialBanner")
		return canClaim
			and wave >= 1
			and not isWaveActive
			and not isGameOver
			and not isAnyMenuOpen
			and not tutVisibleOnCompact
	end

	-- Architecture 3 zones Pet Sim 99 : EXCLUSIVITÉ STRICTE à droite (`NextWaveButton` XOR `StartWaveButton` XOR `JuiceBoostBtn`)
	local function syncRightActionExclusive(st: any)
		local cam = Workspace.CurrentCamera
		local vpY = if cam and cam.ViewportSize.Y > 0 then cam.ViewportSize.Y else ScreenGui.AbsoluteSize.Y
		local isCompact = vpY > 0 and vpY < 450
		local stateTbl = if typeof(st) == "table" then st else ctx.GetState()
		local wave = if typeof(stateTbl) == "table"
			then math.max(0, math.floor(tonumber(stateTbl.wave or stateTbl.currentWave) or 0))
			else 0
		local isWaveActive = typeof(stateTbl) == "table"
			and ((stateTbl.waveActive == true) or (stateTbl.inWave == true))
		local hp = if typeof(stateTbl) == "table" then math.max(0, math.floor(tonumber(stateTbl.houseHp) or 5)) else 5
		local isGameOver = (typeof(stateTbl) == "table" and stateTbl.gameOver == true) or (hp <= 0)
		local showNextWave = computeShouldShowNextWave(stateTbl, isCompact)
		local isAnyMenuOpen = computeIsAnyMenuOpen()

		-- Ensure all 3 action buttons live cleanly inside RightHudStack
		if ui.StartWaveButton.Parent ~= ui.RightHudStack then
			ui.StartWaveButton.Parent = ui.RightHudStack
		end
		ui.StartWaveButton.LayoutOrder = 1
		if ui.NextWaveButton.Parent ~= ui.RightHudStack then
			ui.NextWaveButton.Parent = ui.RightHudStack
		end
		ui.NextWaveButton.LayoutOrder = 2
		if ui.JuiceBoostBtn.Parent ~= ui.RightHudStack then
			ui.JuiceBoostBtn.Parent = ui.RightHudStack
		end
		ui.JuiceBoostBtn.LayoutOrder = 3

		local swWidth = if isCompact then 148 else 186
		local swHeight = if isCompact then 44 else 50
		ui.StartWaveButton.AutomaticSize = Enum.AutomaticSize.None
		ui.StartWaveButton.Size = UDim2.fromOffset(swWidth, swHeight)
		ui.startWaveConstraint.MinSize = Vector2.new(swWidth, swHeight)
		ui.startWaveConstraint.MaxSize = Vector2.new(238, 56)

		ui.JuiceBoostBtn.Size = if isCompact then UDim2.fromOffset(132, 44) else UDim2.fromOffset(186, 50)
		ui.NextWaveButton.Size = if isCompact then UDim2.fromOffset(188, 46) else UDim2.fromOffset(238, 54)

		local targetWaveVariant: "Green" | "Muted" | "Danger"
		if isGameOver then
			ui.StartWaveLabel.Text = "↻ Rejouer"
			ui.StartWaveButton.Active = true
			targetWaveVariant = "Danger"
		elseif isWaveActive then
			ui.StartWaveLabel.Text = string.format("⚔️ Vague %d", math.max(1, wave))
			ui.StartWaveButton.Active = false
			targetWaveVariant = "Muted"
		else
			ui.StartWaveLabel.Text = string.format("▶ Vague %d", wave + 1)
			ui.StartWaveButton.Active = true
			targetWaveVariant = "Green"
		end
		ui.StartWaveLabel.TextColor3 = Color3.new(1, 1, 1)
		ui.StartWaveOutline.Enabled = true
		ui.startWaveIcon.Visible = false
		ui.StartWaveButton.BackgroundColor3 = Color3.new(1, 1, 1)
		ui.StartWaveButton.BackgroundTransparency = 0
		local swSkinBg = ui.StartWaveButton:FindFirstChild("__UISkinBg")
		if swSkinBg and swSkinBg:IsA("GuiObject") then
			swSkinBg.Visible = false
		end
		local swFbStroke = ui.StartWaveButton:FindFirstChild("__UISkinFallbackStroke")
		if swFbStroke and swFbStroke:IsA("UIStroke") then
			swFbStroke.Enabled = false
		end
		ui.startWaveCompactGradient.Enabled = true
		ui.startWaveCompactStroke.Enabled = true
		if targetWaveVariant == "Green" then
			ui.startWaveCompactGradient.Color =
				ColorSequence.new(Color3.fromRGB(95, 232, 104), Color3.fromRGB(42, 164, 54))
		elseif targetWaveVariant == "Danger" then
			ui.startWaveCompactGradient.Color =
				ColorSequence.new(Color3.fromRGB(235, 82, 82), Color3.fromRGB(168, 36, 44))
		else
			ui.startWaveCompactGradient.Color =
				ColorSequence.new(Color3.fromRGB(64, 88, 114), Color3.fromRGB(36, 52, 72))
		end

		if showNextWave then
			ui.NextWaveButton.Visible = true
			ui.StartWaveButton.Visible = false
			ui.JuiceBoostBtn.Visible = false
		elseif not isWaveActive then
			ui.NextWaveButton.Visible = false
			ui.StartWaveButton.Visible = not isAnyMenuOpen or currentTutorialStage <= 2
			ui.JuiceBoostBtn.Visible = false
		else
			ui.NextWaveButton.Visible = false
			ui.StartWaveButton.Visible = false
			ui.JuiceBoostBtn.Visible = not isAnyMenuOpen and not isGameOver
		end
		ScreenGui:SetAttribute("NextWaveButtonBottomY", 0)
	end

	-- Maintien du nom interne `layoutCompactJuiceButton` pour les listeners existants
	local function layoutCompactJuiceButton()
		syncRightActionExclusive(ctx.GetState())
	end

	-- Met à jour le style brillant Candidat A et l'exclusivité du bouton vert « Vague suivante (+10 % de pièces d’or) »
	local function updateNextWaveButtonLayoutAndVisibility(state: any)
		local cam = Workspace.CurrentCamera
		local vpY = if cam and cam.ViewportSize.Y > 0 then cam.ViewportSize.Y else ScreenGui.AbsoluteSize.Y
		local isCompact = vpY > 0 and vpY < 450

		ui.NextWaveButton.BackgroundColor3 = Color3.new(1, 1, 1)
		ui.NextWaveButton.BackgroundTransparency = 0
		ui.nextWaveCompactGrad.Enabled = true
		ui.nextWaveCompactStroke.Enabled = true
		ui.nextWaveHighlight.Visible = true
		local nwSkinBg = ui.NextWaveButton:FindFirstChild("__UISkinBg")
		if nwSkinBg and nwSkinBg:IsA("GuiObject") then
			nwSkinBg.Visible = false
		end
		local nwFbStroke = ui.NextWaveButton:FindFirstChild("__UISkinFallbackStroke")
		if nwFbStroke and nwFbStroke:IsA("UIStroke") then
			nwFbStroke.Enabled = false
		end
		ui.NextWaveLabel.Text = "▶ Vague suivante\n(+10 % de pièces d'or)"
		if isCompact then
			ui.nextWaveTextConstraint.MinTextSize = 11
			ui.nextWaveTextConstraint.MaxTextSize = 13
		else
			ui.nextWaveTextConstraint.MinTextSize = 11
			ui.nextWaveTextConstraint.MaxTextSize = 15
		end
		syncRightActionExclusive(state)
	end

	-- Envoie `SetMenuOpen` en respectant la cadence serveur (>= 0.065 s) sans jamais perdre une transition même frame
	local function flushMenuOpenToServer()
		if isHudDestroyed or setMenuOpenRemote == nil then
			return
		end
		local isNowOpen = computeIsAnyMenuOpen()
		if lastSentMenuOpen == isNowOpen then
			if pendingMenuDelayThread then
				pcall(task.cancel, pendingMenuDelayThread)
				pendingMenuDelayThread = nil
			end
			return
		end

		local now = os.clock()
		local elapsed = now - lastMenuOpenFireAt
		if lastMenuOpenFireAt >= 0 and elapsed < 0.065 then
			if not pendingMenuDelayThread then
				local waitSec = math.max(0.01, (0.065 - elapsed) + 0.005)
				pendingMenuDelayThread = task.delay(waitSec, function()
					pendingMenuDelayThread = nil
					flushMenuOpenToServer()
				end)
			end
			return
		end

		if pendingMenuDelayThread then
			pcall(task.cancel, pendingMenuDelayThread)
			pendingMenuDelayThread = nil
		end
		lastMenuOpenFireAt = now
		lastSentMenuOpen = isNowOpen
		setMenuOpenRemote:FireServer(isNowOpen)
	end

	-- Coalesce par `task.defer` les fermetures/ouvertures simultanées (ex. MenuDrawer -> Quests, GameOver -> Labo)
	local function syncMenuOpenAndNextWave()
		updateMiniCompassVisibility()
		updateNextWaveButtonLayoutAndVisibility(ctx.GetState())
		layoutCompactJuiceButton()
		if pendingMenuDeferredThread then
			pcall(task.cancel, pendingMenuDeferredThread)
			pendingMenuDeferredThread = nil
		end
		pendingMenuDeferredThread = task.defer(function()
			pendingMenuDeferredThread = nil
			flushMenuOpenToServer()
		end)
	end

	-- Résolution asynchrone non bloquante du RemoteEvent `SetMenuOpen` (flush initial dès disponibilité)
	task.spawn(function()
		local remotesFolder = ReplicatedStorage:FindFirstChild("Remotes")
			or ReplicatedStorage:WaitForChild("Remotes", 5)
		if isHudDestroyed or not remotesFolder then
			return
		end
		local found = remotesFolder:FindFirstChild("SetMenuOpen") or remotesFolder:WaitForChild("SetMenuOpen", 5)
		if not isHudDestroyed and found and found:IsA("RemoteEvent") then
			setMenuOpenRemote = found
			flushMenuOpenToServer()
		end
	end)

	-- Clic 1-coup sur `NextWaveButton` avec protection anti-double-clic (0.8 s + sécurité 1.5 s)
	rootTrove:Connect(ui.NextWaveButton.Activated, function()
		local now = os.clock()
		if nextWavePending or (now - lastNextWaveClickAt) < 0.8 then
			return
		end
		local st = ctx.GetState()
		if typeof(st) ~= "table" then
			return
		end
		local wave = math.max(0, math.floor(tonumber(st.wave or st.currentWave) or 0))
		local isWaveActive = (st.waveActive == true) or (st.inWave == true)
		local hp = math.max(0, math.floor(tonumber(st.houseHp) or 5))
		local isGameOver = (st.gameOver == true) or (hp <= 0)
		if st.canClaimNextWaveBonus ~= true or wave < 1 or isWaveActive or isGameOver then
			return
		end
		if computeIsAnyMenuOpen() then
			return
		end

		nextWavePending = true
		lastNextWaveClickAt = now
		ui.NextWaveButton.Active = false
		if nextWaveSafetyThread then
			pcall(task.cancel, nextWaveSafetyThread)
			nextWaveSafetyThread = nil
		end
		nextWaveSafetyThread = task.delay(1.5, function()
			nextWaveSafetyThread = nil
			if not isHudDestroyed then
				nextWavePending = false
				ui.NextWaveButton.Active = true
				updateNextWaveButtonLayoutAndVisibility(ctx.GetState())
			end
		end)

		AudioManager.PlayUI("Click")
		callbacks.OnStartOrRestartWave()
	end)

	local function refreshMiniCompassText(state: any)
		local labelText, ratio, rewardText, isReady = resolveClosestObjective(ScreenGui, state)
		local brightText = Color3.fromRGB(234, 244, 255) -- #EAF4FF
		local goldHighlight = Color3.fromRGB(255, 232, 133) -- #FFE885
		local isComplete = isReady or ratio >= 1

		ui.MiniCompassLabel.Text = labelText
		ui.MiniCompassLabel.TextColor3 = if isComplete then goldHighlight else brightText

		local fillRatio = if ratio <= 0 then 0 else math.clamp(math.max(0.12, ratio), 0.12, 1)
		ui.MiniCompassProgressFill.Size = UDim2.fromScale(fillRatio, 1)
		ui.MiniCompassProgressFill.BackgroundColor3 = if isComplete
			then Color3.fromRGB(73, 198, 82) -- #49C652
			else Color3.fromRGB(255, 216, 89) -- #FFD859

		if rewardText ~= "" then
			ui.MiniCompassRewardBadge.Visible = true
			ui.MiniCompassRewardLabel.Text = rewardText
			ui.MiniCompassRewardLabel.TextColor3 = if isComplete then Color3.fromRGB(116, 236, 118) else GW2.GoldText
			ui.miniCompassRewardStroke.Color = if isComplete then Color3.fromRGB(73, 198, 82) else GW2.GoldBg
		else
			ui.MiniCompassRewardBadge.Visible = false
		end

		updateMiniCompassVisibility()
	end

	-- Observe les panneaux modaux, MenuDrawer, TutorialBanner et WavePreviewCard pour synchroniser `SetMenuOpen`, Juice et NextWaveButton
	local watchedOverlays: { [Instance]: boolean } = {}
	local function onWavePreviewChanged()
		layoutCompactJuiceButton()
		updateNextWaveButtonLayoutAndVisibility(ctx.GetState())
	end
	local function hookWavePreviewBody(body: Instance?)
		if body and body:IsA("GuiObject") and not watchedOverlays[body] then
			watchedOverlays[body] = true
			rootTrove:Connect(body:GetPropertyChangedSignal("Visible"), onWavePreviewChanged)
			onWavePreviewChanged()
		end
	end
	local function watchPreviewSubtreeForBody(node: Instance)
		if node.Name == "WavePreviewBody" then
			hookWavePreviewBody(node)
			return
		end
		if not watchedOverlays[node] then
			watchedOverlays[node] = true
			rootTrove:Connect(node.ChildAdded, watchPreviewSubtreeForBody)
			for _, sub in ipairs(node:GetChildren()) do
				watchPreviewSubtreeForBody(sub)
			end
		end
	end
	local function watchOverlayInstance(inst: Instance)
		if watchedOverlays[inst] then
			return
		end
		if MODAL_CONTAINER_NAMES[inst.Name] and inst:IsA("GuiObject") then
			watchedOverlays[inst] = true
			rootTrove:Connect(inst:GetPropertyChangedSignal("Visible"), syncMenuOpenAndNextWave)
		elseif inst.Name == "TutorialBanner" and inst:IsA("GuiObject") then
			watchedOverlays[inst] = true
			rootTrove:Connect(inst:GetPropertyChangedSignal("Visible"), function()
				updateNextWaveButtonLayoutAndVisibility(ctx.GetState())
			end)
		elseif inst.Name == "WeatherHudContainer" and inst:IsA("GuiObject") then
			watchedOverlays[inst] = true
			rootTrove:Connect(inst:GetPropertyChangedSignal("Visible"), onWavePreviewChanged)
			local function watchWeatherBadge(badge: Instance)
				if
					(badge.Name == "LocalWeatherBadge" or badge.Name == "GlobalWeatherBadge")
					and badge:IsA("GuiObject")
					and not watchedOverlays[badge]
				then
					watchedOverlays[badge] = true
					rootTrove:Connect(badge:GetPropertyChangedSignal("Visible"), onWavePreviewChanged)
				end
			end
			rootTrove:Connect(inst.ChildAdded, watchWeatherBadge)
			for _, sub in ipairs(inst:GetChildren()) do
				watchWeatherBadge(sub)
			end
			onWavePreviewChanged()
		elseif inst.Name == "WavePreviewCard" and inst:IsA("GuiObject") then
			watchedOverlays[inst] = true
			rootTrove:Connect(inst:GetPropertyChangedSignal("Visible"), onWavePreviewChanged)
			rootTrove:Connect(inst:GetPropertyChangedSignal("AbsoluteSize"), onWavePreviewChanged)
			rootTrove:Connect(inst.ChildAdded, watchPreviewSubtreeForBody)
			for _, sub in ipairs(inst:GetChildren()) do
				watchPreviewSubtreeForBody(sub)
			end
			hookWavePreviewBody(inst:FindFirstChild("WavePreviewBody", true))
			onWavePreviewChanged()
		end
	end
	for _, existingChild in ipairs(ScreenGui:GetChildren()) do
		watchOverlayInstance(existingChild)
	end
	rootTrove:Connect(ScreenGui.ChildAdded, watchOverlayInstance)
	rootTrove:Connect(ui.RightHudStack.ChildAdded, watchOverlayInstance)
	rootTrove:Connect(ScreenGui:GetAttributeChangedSignal("MiniCompassBottomY"), function()
		updateNextWaveButtonLayoutAndVisibility(ctx.GetState())
	end)
	rootTrove:Connect(ScreenGui:GetAttributeChangedSignal("BossBarBottomY"), function()
		updateNextWaveButtonLayoutAndVisibility(ctx.GetState())
	end)
	rootTrove:Connect(ScreenGui:GetAttributeChangedSignal("TutorialBannerBottomY"), function()
		updateNextWaveButtonLayoutAndVisibility(ctx.GetState())
	end)
	rootTrove:Connect(ScreenGui:GetAttributeChangedSignal("StealBannerBottomY"), function()
		onWavePreviewChanged()
	end)

	local function refreshTopBar(state: any)
		local cash = math.floor(tonumber(state.cash) or 0)
		local organParts = math.max(0, math.floor(tonumber(state.organParts) or 0))
		local rebirthCount = math.max(0, math.floor(tonumber(state.rebirthCount) or 0))
		local hp = math.max(0, math.floor(tonumber(state.houseHp) or 5))
		local maxHp = math.max(1, math.floor(tonumber(state.maxHouseHp) or 5))
		local wave = math.max(0, math.floor(tonumber(state.wave or state.currentWave) or 0))
		local isWaveActive = (state.waveActive == true) or (state.inWave == true)
		local isGameOver = (state.gameOver == true) or (hp <= 0)
		local badgePulsePeak = tonumber(JuiceConfig.GetEffectiveProfile(nil, "Eleve").hudBadgePulseScale) or 1.14

		if isWaveActive or isGameOver or state.canClaimNextWaveBonus ~= true then
			if nextWavePending then
				nextWavePending = false
				ui.NextWaveButton.Active = true
				if nextWaveSafetyThread then
					pcall(task.cancel, nextWaveSafetyThread)
					nextWaveSafetyThread = nil
				end
			end
		end

		if lastCashAmount ~= nil and cash > lastCashAmount then
			pulseGainBadge(ui.cashPulseScale, badgePulsePeak, true)
		end
		lastCashAmount = cash

		if lastOrganPartsAmount ~= nil and organParts > lastOrganPartsAmount then
			pulseGainBadge(ui.organPulseScale, badgePulsePeak, true)
		end
		lastOrganPartsAmount = organParts

		ui.CashLabel.Text = UIHelpers.formatCash(cash)
		ui.OrganPartsLabel.Text = tostring(organParts)

		-- Chrono / état de vague dans la fine barre ultra-minimaliste en haut (croquis Victoria)
		if isWaveActive and not isGameOver then
			if not lastKnownWaveActive or waveStartedAt == nil then
				waveStartedAt = os.clock()
			end
			local elapsed = math.max(0, math.floor(os.clock() - (waveStartedAt :: number)))
			local mins = math.floor(elapsed / 60)
			local secs = elapsed % 60
			ui.WaveTimeLabel.Text = string.format("⚔️ V%d • %d:%02d", math.max(1, wave), mins, secs)
		else
			waveStartedAt = nil
			if isGameOver then
				ui.WaveTimeLabel.Text = "💀 Jardin perdu"
			elseif wave >= 1 then
				ui.WaveTimeLabel.Text = string.format("⏱️ V%d finie", wave)
			else
				ui.WaveTimeLabel.Text = "⏱️ Vague 1 prête"
			end
		end
		lastKnownWaveActive = isWaveActive and not isGameOver

		local camTop = Workspace.CurrentCamera
		local vpYTop = if camTop and camTop.ViewportSize.Y > 0 then camTop.ViewportSize.Y else ScreenGui.AbsoluteSize.Y
		local isCompactTop = vpYTop > 0 and vpYTop < 450

		-- Jauge verte proportionnelle : masquée à plein PV, affichée discrètement si le jardin subit des dégâts
		local hpRatio = math.clamp(hp / maxHp, 0, 1)
		ui.HpFill.Size = UDim2.fromScale(hpRatio, 1)
		if hpRatio <= 0.25 then
			ui.HpFill.BackgroundColor3 = GW2.RedBg
		elseif hpRatio <= 0.5 then
			ui.HpFill.BackgroundColor3 = GW2.GoldBg
		else
			ui.HpFill.BackgroundColor3 = GW2.GreenBg
		end
		ui.HpLabel.Text = string.format("%d/%d", hp, maxHp)
		ui.HpBadge.Visible = hp < maxHp
		ui.OrganPartsBadge.Visible = false

		-- Onglet sombre emboîté `WaveBadge` : VAGUE X • R# • #plotId
		local waveParts: { string } = { string.format("VAGUE %d", wave) }
		if rebirthCount > 0 then
			table.insert(waveParts, string.format("R%d", rebirthCount))
		end
		if typeof(state.plotId) == "number" then
			table.insert(waveParts, "#" .. tostring(state.plotId))
		end
		ui.WaveLabel.Text = table.concat(waveParts, " • ") .. formatActiveMutations(state)

		-- Pastille GW2 `LaboBadge` + mini-barre de progression vers la prochaine greffe (65$ + 1⚙️)
		local econCfg = if typeof(ConfigEconomyAndRetention) == "table"
				and typeof(ConfigEconomyAndRetention.ECONOMY) == "table"
			then ConfigEconomyAndRetention.ECONOMY
			else nil
		local graftCashCost = math.max(1, tonumber(econCfg and econCfg.ORGAN_GRAFT_COST) or 65)
		local graftPartsCost = math.max(1, tonumber(econCfg and econCfg.ORGAN_GRAFT_PARTS_COST) or 1)
		local hasOrganParts = organParts >= graftPartsCost
		local canAffordGraft = hasOrganParts and cash >= graftCashCost
		-- LaboBadge et surbrillance verte/or uniquement lorsque la greffe est 100 % prête (65$ + 1⚙️)
		ui.LaboBadge.Visible = canAffordGraft
		ui.LaboBadge.BackgroundColor3 = GW2.GreenBg
		ui.LaboBadgeText.TextColor3 = GW2.TextPrimary

		local cashProgress = math.clamp(cash / graftCashCost, 0, 1)
		local partsProgress = math.clamp(organParts / graftPartsCost, 0, 1)
		local laboRatio = if canAffordGraft
			then 1
			else math.clamp((cashProgress * 0.5) + (partsProgress * 0.5), 0.08, 0.96)
		ui.LaboProgressFill.Size = UDim2.fromScale(laboRatio, 1)
		ui.LaboProgressFill.BackgroundColor3 = if canAffordGraft
			then Color3.fromRGB(74, 232, 90) -- #4AE85A vert lime vif
			else Color3.fromRGB(255, 216, 89) -- #FFD859

		if canAffordGraft ~= lastLaboGoldState then
			lastLaboGoldState = canAffordGraft
			ui.MachineLabel.Text = if canAffordGraft then "Labo Prêt" else "Labo"
			applyLeftTileCandidatAChrome(
				ui.MachineButton,
				ui.MachineLabel,
				ui.MachineLabelOutline,
				GW2,
				UISkinHelper,
				UIThemeAssets,
				isCompactTop,
				canAffordGraft,
				true
			)
		end

		-- Bouton Déplacer : masqué sur mobile ET PC tant que le mode déplacement n'est pas activé
		local freeMoves = math.max(0, math.floor(tonumber(state.freeMovesRemaining) or 0))
		lastFreeMovesRemaining = freeMoves
		local canShowMoveBtn = not isWaveActive and not isGameOver and (freeMoves > 0) and isMoveModeActive
		ui.MovePlantButton.Visible = canShowMoveBtn
		if canShowMoveBtn then
			refreshMovePlantButtonStyle()
		end

		-- Pilule Coup de Jus 0–100 % : pilotée exclusivement par syncRightActionExclusive (visible en vague uniquement)
		local juiceVal = math.clamp(tonumber(state.juiceGauge) or 0, 0, 100)
		lastJuiceGauge = juiceVal
		lastJuiceWaveActive = isWaveActive and not isGameOver
		if not lastJuiceWaveActive or juiceVal < 100 then
			isJuiceAimActive = false
		end
		refreshJuiceBoostButtonStyle()

		-- Cooldowns Hotbar + Carte d'objectif permanente + Bouton d'action unique à droite
		ingestSeedCooldowns(state)
		refreshMiniCompassText(state)
		syncMenuOpenAndNextWave()

		-- Pastille rouge RetentionBadge + mise en valeur Or sur Desktop uniquement (sur mobile garde la tuile ardoise Candidat A)
		local retReady = if typeof(state.retention) == "table"
			then math.max(0, math.floor(tonumber((state.retention :: any).readyCount) or 0))
			else 0
		local hasRetentionReady = retReady > 0
		ui.RetentionBadge.Visible = hasRetentionReady
		ui.RetentionBadgeCount.Text = if retReady > 9 then "9+" else tostring(retReady)

		if hasRetentionReady ~= lastRetentionGoldState then
			lastRetentionGoldState = hasRetentionReady
			applyLeftTileCandidatAChrome(
				ui.RetentionButton,
				ui.RetentionLabel,
				ui.RetentionLabelOutline,
				GW2,
				UISkinHelper,
				UIThemeAssets,
				isCompactTop,
				hasRetentionReady,
				false
			)
		end

		-- Bouton d'action unique (StartWaveButton / NextWaveButton / JuiceBoostBtn) déjà synchronisé dans syncRightActionExclusive

		-- Ligne Auto-Vague dans `MenuDrawer` (`Gold` quand actif, `Slate` disponible, `Muted` verrouillé)
		local bestWave = tonumber(state.bestWave) or 0
		local autoUnlocked = (state.autoWaveUnlocked == true) or (bestWave >= 3)
		local autoOn = state.autoWaveEnabled == true
		local targetAutoVariant: "Slate" | "Gold" | "Muted"
		if not autoUnlocked then
			ui.AutoWaveRowLabel.Text = "Auto (V3)"
			targetAutoVariant = "Muted"
		elseif autoOn then
			ui.AutoWaveRowLabel.Text = "Auto : ON"
			targetAutoVariant = "Gold"
		else
			ui.AutoWaveRowLabel.Text = "Auto-Vague"
			targetAutoVariant = "Slate"
		end
		if targetAutoVariant ~= menuState.lastAutoWaveVariant then
			menuState.lastAutoWaveVariant = targetAutoVariant
			ui.applyDrawerRowStyle(ui.AutoWaveButton, ui.AutoWaveRowLabel, ui.AutoWaveRowOutline, targetAutoVariant)
		end
	end

	-- Hook progressif réservé au Tutoriel Étape 30 (stages 1..4+)
	local function setTutorialHudStage(stage: number)
		local normalized = math.floor(tonumber(stage) or 4)
		currentTutorialStage = normalized
		if normalized <= 2 then
			ui.MachineButton.Visible = false
			ui.ShopButton.Visible = false
			ui.RetentionButton.Visible = false
			ui.MenuButton.Visible = false
			ui.closeMenuDrawer()
		elseif normalized == 3 then
			ui.MachineButton.Visible = true
			ui.ShopButton.Visible = false
			ui.RetentionButton.Visible = false
			ui.MenuButton.Visible = false
			ui.closeMenuDrawer()
		else
			ui.MachineButton.Visible = true
			ui.ShopButton.Visible = true
			ui.RetentionButton.Visible = true
			ui.MenuButton.Visible = true
		end
		-- Synchronisation MovePlant & bouton d'action unique à droite
		if normalized <= 3 then
			ui.MovePlantButton.Visible = false
		else
			local st = ctx.GetState()
			if typeof(st) == "table" then
				local isWaveActive = (st.waveActive == true) or (st.inWave == true)
				local hp = math.max(0, math.floor(tonumber(st.houseHp) or 5))
				local isGameOver = (st.gameOver == true) or (hp <= 0)
				local freeMoves = math.max(0, math.floor(tonumber(st.freeMovesRemaining) or 0))
				ui.MovePlantButton.Visible = not isWaveActive
					and not isGameOver
					and (freeMoves > 0)
					and isMoveModeActive
				if ui.MovePlantButton.Visible then
					refreshMovePlantButtonStyle()
				end
			end
		end
		syncRightActionExclusive(ctx.GetState())
		updateMiniCompassVisibility()
	end

	-- Mise à l'échelle responsive mobile-first : exclut MiniCompass & RightHudStack pour garder >= 44 px effectifs
	local responsiveScales: { UIScale } = {}
	for _, hudPart in ipairs({
		ui.TopBar,
		ui.WaveBadge,
		ui.LeftNavColumn,
		ui.LeftActionColumn,
		ui.MenuButton,
		ui.MenuDrawer,
		ui.HotbarWrapper,
		ui.HotbarFilterBar,
		ui.SeedInfoCard,
	}) do
		local sc = Instance.new("UIScale")
		sc.Name = "ResponsiveScale"
		sc.Scale = 1
		sc.Parent = hudPart
		table.insert(responsiveScales, sc)
	end

	-- Échelle additionnelle sur très grands écrans (PC 27" QHD >= 1300 px) pour MiniCompass & RightHudStack
	local desktopLargeScales: { UIScale } = {}
	for _, largePart in ipairs({ ui.MiniCompass, ui.RightHudStack }) do
		local sc = Instance.new("UIScale")
		sc.Name = "DesktopLargeScale"
		sc.Scale = 1
		sc.Parent = largePart
		table.insert(desktopLargeScales, sc)
	end

	-- Sur Mobile ET PC, applique la charte flottante Candidat A / Pet Sim 99 unifiée sur TopBar, WaveBadge, MiniCompass, MenuButton et colonne gauche
	local function applyTopBarChrome(isCompactMode: boolean)
		local topGrad = ui.TopBar:FindFirstChild("__CandidatATopGrad") :: UIGradient?
		local topStroke = ui.TopBar:FindFirstChild("__CandidatATopStroke") :: UIStroke?
		local skinBg = ui.TopBar:FindFirstChild("__UISkinBg")
		local fbStroke = ui.TopBar:FindFirstChild("__UISkinFallbackStroke")

		-- Style flottant transparent Pet Simulator 99 (Mobile ET PC : ZERO boîte grise autour des zones HUD)
		ui.TopBar.BackgroundTransparency = 1
		if topGrad then
			topGrad.Enabled = false
		end
		if topStroke then
			topStroke.Enabled = false
		end
		if skinBg and skinBg:IsA("GuiObject") then
			skinBg.Visible = false
		end
		if fbStroke and fbStroke:IsA("UIStroke") then
			fbStroke.Enabled = false
		end

		setStatPlateVisible(ui.CashBadge, false, UISkinHelper, UIThemeAssets)
		setStatPlateVisible(ui.HpBadge, false, UISkinHelper, UIThemeAssets)
		setStatPlateVisible(ui.OrganPartsBadge, false, UISkinHelper, UIThemeAssets)
		ui.OrganPartsBadge.Visible = false
		ui.HpTrack.Visible = false

		-- Barre des plantes flottante : masque le grand bloc acier riveté autour des cartes
		ui.HotbarDock.BackgroundTransparency = 1
		local hdSkinBg = ui.HotbarDock:FindFirstChild("__UISkinBg")
		if hdSkinBg and hdSkinBg:IsA("GuiObject") then
			hdSkinBg.Visible = false
		end
		local hdFbStroke = ui.HotbarDock:FindFirstChild("__UISkinFallbackStroke")
		if hdFbStroke and hdFbStroke:IsA("UIStroke") then
			hdFbStroke.Enabled = false
		end
		ui.hotbarLeafLeft.Visible = false
		ui.hotbarLeafRight.Visible = false

		-- Pilule ardoise Candidat A sur WaveBadge (conservée cachée)
		ui.WaveBadge.BackgroundColor3 = Color3.new(1, 1, 1)
		ui.WaveBadge.BackgroundTransparency = 0
		local wbSkinBg = ui.WaveBadge:FindFirstChild("__UISkinBg")
		if wbSkinBg and wbSkinBg:IsA("GuiObject") then
			wbSkinBg.Visible = false
		end
		local wbFbStroke = ui.WaveBadge:FindFirstChild("__UISkinFallbackStroke")
		if wbFbStroke and wbFbStroke:IsA("UIStroke") then
			wbFbStroke.Enabled = false
		end

		-- Bouton Menu ☰ flottant transparent (aucune boîte grise, icône agrandie pour lecture immédiate)
		ui.MenuButton.BackgroundTransparency = 1
		local mbSkinBg = ui.MenuButton:FindFirstChild("__UISkinBg")
		if mbSkinBg and mbSkinBg:IsA("GuiObject") then
			mbSkinBg.Visible = false
		end
		local mbFbStroke = ui.MenuButton:FindFirstChild("__UISkinFallbackStroke")
		if mbFbStroke and mbFbStroke:IsA("UIStroke") then
			mbFbStroke.Enabled = false
		end
		local mbGrad = ui.MenuButton:FindFirstChild("__CandidatAMenuGrad")
		if mbGrad and mbGrad:IsA("UIGradient") then
			mbGrad.Enabled = false
		end
		local mbStroke = ui.MenuButton:FindFirstChild("__CandidatAMenuStroke")
		if mbStroke and mbStroke:IsA("UIStroke") then
			mbStroke.Enabled = false
		end
		local mbIcon = ui.MenuButton:FindFirstChild("MenuIcon")
		if mbIcon and mbIcon:IsA("GuiObject") then
			mbIcon.Size = if isCompactMode then UDim2.fromOffset(38, 38) else UDim2.fromOffset(34, 34)
		end

		-- Objectif MiniCompass flottant transparent en haut à droite (style quêtes Pet Simulator 99)
		ui.MiniCompass.BackgroundTransparency = 1
		ui.miniCompassGradient.Enabled = false
		ui.miniCompassBorderStroke.Enabled = false
		local mcSkinBg = ui.MiniCompass:FindFirstChild("__UISkinBg")
		if mcSkinBg and mcSkinBg:IsA("GuiObject") then
			mcSkinBg.Visible = false
		end
		local mcFbStroke = ui.MiniCompass:FindFirstChild("__UISkinFallbackStroke")
		if mcFbStroke and mcFbStroke:IsA("UIStroke") then
			mcFbStroke.Enabled = false
		end
		ui.MiniCompassRewardBadge.BackgroundTransparency = 1
		ui.miniCompassRewardStroke.Enabled = false
		local rewardGrad = ui.MiniCompassRewardBadge:FindFirstChild("GoldPillGradient")
		if rewardGrad and rewardGrad:IsA("UIGradient") then
			rewardGrad.Enabled = false
		end
		ui.MiniCompassRewardLabel.TextColor3 = Color3.fromRGB(255, 224, 92)
		ui.miniCompassRewardOutline.Enabled = true
		ui.miniCompassRewardOutline.Thickness = 2.4
		ui.miniCompassRewardOutline.Transparency = 0
		ui.miniCompassRewardOutline.Color = Color3.fromRGB(9, 14, 20)
		ui.MiniCompassLabel.TextXAlignment = Enum.TextXAlignment.Right
		ui.miniCompassLblOutline.Enabled = true
		ui.miniCompassLblOutline.Thickness = 2.4
		ui.miniCompassLblOutline.Transparency = 0
		ui.miniCompassLblOutline.Color = Color3.fromRGB(9, 14, 20)

		applyLeftTileCandidatAChrome(
			ui.MachineButton,
			ui.MachineLabel,
			ui.MachineLabelOutline,
			GW2,
			UISkinHelper,
			UIThemeAssets,
			isCompactMode,
			lastLaboGoldState,
			true
		)
		applyLeftTileCandidatAChrome(
			ui.ShopButton,
			ui.ShopLabel,
			ui.ShopLabelOutline,
			GW2,
			UISkinHelper,
			UIThemeAssets,
			isCompactMode,
			false,
			false
		)
		applyLeftTileCandidatAChrome(
			ui.RetentionButton,
			ui.RetentionLabel,
			ui.RetentionLabelOutline,
			GW2,
			UISkinHelper,
			UIThemeAssets,
			isCompactMode,
			lastRetentionGoldState,
			false
		)
	end

	local function applyResponsiveHudScale()
		local cam = Workspace.CurrentCamera
		local vpY = if cam and cam.ViewportSize.Y > 0 then cam.ViewportSize.Y else ScreenGui.AbsoluteSize.Y
		local vpX = if cam and cam.ViewportSize.X > 0 then cam.ViewportSize.X else ScreenGui.AbsoluteSize.X
		if vpY <= 0 then
			vpY = 1080
		end
		if vpX <= 0 then
			vpX = 1920
		end
		local isUltraCompact = vpY < 390
		local isCompact = vpY < 450
		local isLargeDesktop = vpY >= 1300
		local scale = if isUltraCompact
			then 0.72
			elseif isCompact then 0.84
			elseif vpY < 640 then 0.90
			elseif isLargeDesktop then 1.24
			elseif vpY >= 900 then 1.12
			else 1
		currentHudScale = scale
		if ClientUIStore and type(ClientUIStore.SetHudScale) == "function" then
			ClientUIStore.SetHudScale(scale)
		end
		for _, sc in ipairs(responsiveScales) do
			sc.Scale = scale
		end
		local desktopLargeScale = if isLargeDesktop then 1.16 else 1
		for _, sc in ipairs(desktopLargeScales) do
			sc.Scale = desktopLargeScale
		end

		local topInset = 0
		pcall(function()
			local tlInset, _ = GuiService:GetGuiInset()
			if typeof(tlInset) == "Vector2" then
				topInset = math.max(0, tlInset.Y)
			end
		end)
		if topInset <= 0 then
			pcall(function()
				local tbRect = (GuiService :: any).TopbarInset
				if tbRect and typeof(tbRect.Max) == "Vector2" and tbRect.Max.Y > 0 then
					topInset = tbRect.Max.Y
				end
			end)
		end

		applyTopBarChrome(isCompact)

		local cashIcon = ui.CashBadge:FindFirstChild("BadgeIcon", true)
		local organIcon = ui.OrganPartsBadge:FindFirstChild("BadgeIcon", true)

		if isCompact then
			-- CROQUIS VICTORIA — MOBILE (`800×360` ultra-compact & `956×440` iPhone 17 Pro Max)
			ui.topBarLeafLeft.Visible = false
			ui.topBarLeafRight.Visible = false
			ui.hotbarLeafLeft.Visible = false
			ui.hotbarLeafRight.Visible = false

			-- 1) HAUT-CENTRE : fine pilule unique Temps/Vague + Argent (à droite des icônes Roblox)
			ui.TopBar.AnchorPoint = Vector2.new(0.5, 0)
			ui.TopBar.AutomaticSize = Enum.AutomaticSize.X
			ui.TopBar.Size = UDim2.fromOffset(0, 36)
			ui.TopBar.Position = UDim2.new(0.5, 18, 0, 4)
			ui.topBarPadding.PaddingTop = UDim.new(0, 3)
			ui.topBarPadding.PaddingBottom = UDim.new(0, 3)
			ui.topBarPadding.PaddingLeft = UDim.new(0, 14)
			ui.topBarPadding.PaddingRight = UDim.new(0, 14)
			ui.topBarLayout.Padding = UDim.new(0, 10)
			ui.WaveTimeLabel.TextSize = 18
			ui.WaveTimeOutline.Color = Color3.fromRGB(9, 14, 20)
			ui.WaveTimeOutline.Thickness = 2.4
			ui.WaveTimeOutline.Transparency = 0
			ui.TopBarDivider.Size = UDim2.fromOffset(2, 18)
			if cashIcon and cashIcon:IsA("GuiObject") then
				cashIcon.Size = UDim2.fromOffset(22, 22)
			end
			if organIcon and organIcon:IsA("GuiObject") then
				organIcon.Size = UDim2.fromOffset(22, 22)
			end
			ui.cashBadgeConstraint.MinSize = Vector2.new(54, 24)
			ui.CashBadge.Size = UDim2.fromOffset(0, 24)
			ui.CashLabel.TextSize = 20
			ui.CashOutline.Color = Color3.fromRGB(9, 14, 20)
			ui.CashOutline.Thickness = 2.6
			ui.CashOutline.Transparency = 0
			ui.organBadgeConstraint.MinSize = Vector2.new(44, 24)
			ui.OrganPartsBadge.Size = UDim2.fromOffset(0, 24)
			ui.OrganPartsBadge.Visible = false
			ui.OrganPartsLabel.TextSize = 18
			ui.OrganPartsOutline.Color = Color3.fromRGB(9, 14, 20)
			ui.OrganPartsOutline.Thickness = 2.4
			ui.OrganPartsOutline.Transparency = 0
			ui.HpBadge.Size = UDim2.fromOffset(74, 24)
			ui.hpHeartIcon.Visible = true
			ui.hpHeartIcon.Size = UDim2.fromOffset(20, 20)
			ui.hpHeartIcon.Position = UDim2.fromScale(0, 0.5)
			ui.HpLabel.Position = UDim2.fromOffset(24, 0)
			ui.HpLabel.Size = UDim2.new(1, -24, 1, 0)
			ui.HpLabel.TextXAlignment = Enum.TextXAlignment.Left
			ui.HpLabel.TextSize = 18
			ui.HpOutline.Color = Color3.fromRGB(9, 14, 20)
			ui.HpOutline.Thickness = 2.4
			ui.HpOutline.Transparency = 0

			-- 2) HAUT-GAUCHE : Labo / Shop / Bonus dégagés hors de DynamicThumbstickFrame
			ui.leftNavLayout.FillDirection = Enum.FillDirection.Horizontal
			ui.leftNavLayout.Padding = UDim.new(0, 6)
			ui.LeftNavColumn.AnchorPoint = Vector2.new(0, 0)
			ui.LeftNavColumn.Position = UDim2.fromOffset(8, if isUltraCompact then 48 else 60)
			ui.LeftActionColumn.Visible = false
			ui.MovePlantButton.Parent = ui.LeftActionColumn
			ui.MovePlantButton.Size = UDim2.fromOffset(56, 44)

			-- OBJECTIF flottant transparent en haut à droite (style Pet Simulator 99), centre libre pour Boss
			ui.WaveBadge.Visible = false
			ui.MiniCompass.AnchorPoint = Vector2.new(1, 0)
			ui.MiniCompass.Position = UDim2.new(1, -10, 0, 6)
			ui.MiniCompass.Size = UDim2.fromOffset(224, 28)
			ui.miniCompassConstraint.MinSize = Vector2.new(180, 26)
			ui.miniCompassConstraint.MaxSize = Vector2.new(248, 30)
			ui.miniCompassPadding.PaddingTop = UDim.new(0, 2)
			ui.miniCompassPadding.PaddingBottom = UDim.new(0, 2)
			ui.miniCompassPadding.PaddingLeft = UDim.new(0, 4)
			ui.miniCompassPadding.PaddingRight = UDim.new(0, 4)
			ui.miniCompassColLayout.Padding = UDim.new(0, 2)
			ui.MiniCompassTopRow.Size = UDim2.new(1, 0, 0, 15)
			ui.MiniCompassLabel.Size = UDim2.new(1, -60, 1, 0)
			ui.MiniCompassLabel.TextSize = 12
			ui.miniCompassLblTextConstraint.MinTextSize = 11
			ui.miniCompassLblTextConstraint.MaxTextSize = 12
			ui.MiniCompassRewardBadge.Size = UDim2.fromOffset(0, 16)
			ui.MiniCompassRewardLabel.TextSize = 12
			ScreenGui:SetAttribute("MiniCompassBottomY", 34)

			-- 3) BAS-DROITE : 1 seul bouton d'action exclusif juste au-dessus du bouton Saut mobile
			ui.RightHudStack.Visible = true
			ui.RightHudStack.AnchorPoint = Vector2.new(1, 1)
			ui.RightHudStack.Position = UDim2.new(1, -16, 1, -108)
			ui.StartWaveLabel.AutomaticSize = Enum.AutomaticSize.None
			ui.StartWaveLabel.Size = UDim2.fromScale(1, 1)
			ui.StartWaveLabel.TextScaled = true
			ui.StartWaveLabel.TextSize = 14
			ui.StartWaveTextConstraint.MinTextSize = 12
			ui.StartWaveTextConstraint.MaxTextSize = 15
			ui.startWaveContent.AutomaticSize = Enum.AutomaticSize.None
			ui.startWaveContent.Size = UDim2.fromScale(1, 1)
			ui.startWavePadding.PaddingLeft = UDim.new(0, 10)
			ui.startWavePadding.PaddingRight = UDim.new(0, 10)
			ui.startWaveIcon.Visible = false
			syncRightActionExclusive(ctx.GetState())
		else
			-- CROQUIS VICTORIA — PC `1920×1080` / `2560×1440` (même organisation épurée partout)
			ui.topBarLeafLeft.Visible = false
			ui.topBarLeafRight.Visible = false
			ui.hotbarLeafLeft.Visible = false
			ui.hotbarLeafRight.Visible = false

			-- 1) HAUT-CENTRE : fine pilule unique Temps/Vague + Argent
			ui.TopBar.AnchorPoint = Vector2.new(0.5, 0)
			ui.TopBar.AutomaticSize = Enum.AutomaticSize.X
			ui.TopBar.Size = UDim2.fromOffset(0, 38)
			ui.TopBar.Position = UDim2.new(0.5, 0, 0, if isLargeDesktop then 14 else 10)
			ui.topBarPadding.PaddingTop = UDim.new(0, 4)
			ui.topBarPadding.PaddingBottom = UDim.new(0, 4)
			ui.topBarPadding.PaddingLeft = UDim.new(0, 16)
			ui.topBarPadding.PaddingRight = UDim.new(0, 16)
			ui.topBarLayout.Padding = UDim.new(0, 12)
			ui.WaveTimeLabel.TextSize = 19
			ui.WaveTimeOutline.Color = Color3.fromRGB(9, 14, 20)
			ui.WaveTimeOutline.Thickness = 2.6
			ui.WaveTimeOutline.Transparency = 0
			ui.TopBarDivider.Size = UDim2.fromOffset(2, 20)
			if cashIcon and cashIcon:IsA("GuiObject") then
				cashIcon.Size = UDim2.fromOffset(24, 24)
			end
			if organIcon and organIcon:IsA("GuiObject") then
				organIcon.Size = UDim2.fromOffset(24, 24)
			end
			ui.cashBadgeConstraint.MinSize = Vector2.new(72, 28)
			ui.CashBadge.Size = UDim2.fromOffset(0, 28)
			ui.CashLabel.TextSize = 21
			ui.CashOutline.Color = Color3.fromRGB(9, 14, 20)
			ui.CashOutline.Thickness = 2.8
			ui.CashOutline.Transparency = 0
			ui.organBadgeConstraint.MinSize = Vector2.new(58, 28)
			ui.OrganPartsBadge.Size = UDim2.fromOffset(0, 28)
			ui.OrganPartsBadge.Visible = false
			ui.OrganPartsLabel.TextSize = 19
			ui.OrganPartsOutline.Color = Color3.fromRGB(9, 14, 20)
			ui.OrganPartsOutline.Thickness = 2.6
			ui.OrganPartsOutline.Transparency = 0
			ui.HpBadge.Size = UDim2.fromOffset(82, 28)
			ui.hpHeartIcon.Visible = true
			ui.hpHeartIcon.Size = UDim2.fromOffset(22, 22)
			ui.hpHeartIcon.Position = UDim2.fromScale(0, 0.5)
			ui.HpLabel.Position = UDim2.fromOffset(26, 0)
			ui.HpLabel.Size = UDim2.new(1, -26, 1, 0)
			ui.HpLabel.TextXAlignment = Enum.TextXAlignment.Left
			ui.HpLabel.TextSize = 19
			ui.HpOutline.Color = Color3.fromRGB(9, 14, 20)
			ui.HpOutline.Thickness = 2.6
			ui.HpOutline.Transparency = 0

			-- 2) MILIEU-GAUCHE : Labo / Shop / Bonus en ligne horizontale
			ui.leftNavLayout.FillDirection = Enum.FillDirection.Horizontal
			ui.leftNavLayout.Padding = UDim.new(0, 8)
			ui.LeftNavColumn.AnchorPoint = Vector2.new(0, 0.5)
			ui.LeftNavColumn.Position = UDim2.new(0, 18, 0.44, 0)
			ui.LeftActionColumn.Visible = false
			ui.MovePlantButton.Parent = ui.LeftNavColumn
			ui.MovePlantButton.Size = UDim2.fromOffset(138, 38)

			-- OBJECTIF flottant transparent en haut à droite (style Pet Simulator 99), centre libre pour Boss
			ui.WaveBadge.Visible = false
			ui.MiniCompass.AnchorPoint = Vector2.new(1, 0)
			ui.MiniCompass.Position = UDim2.new(1, -18, 0, if isLargeDesktop then 16 else 12)
			ui.MiniCompass.Size = UDim2.fromOffset(310, 36)
			ui.miniCompassConstraint.MinSize = Vector2.new(240, 32)
			ui.miniCompassConstraint.MaxSize = Vector2.new(350, 38)
			ui.miniCompassPadding.PaddingTop = UDim.new(0, 2)
			ui.miniCompassPadding.PaddingBottom = UDim.new(0, 2)
			ui.miniCompassPadding.PaddingLeft = UDim.new(0, 4)
			ui.miniCompassPadding.PaddingRight = UDim.new(0, 4)
			ui.miniCompassColLayout.Padding = UDim.new(0, 3)
			ui.MiniCompassTopRow.Size = UDim2.new(1, 0, 0, 18)
			ui.MiniCompassLabel.Size = UDim2.new(1, -72, 1, 0)
			ui.MiniCompassLabel.TextSize = 14
			ui.miniCompassLblTextConstraint.MinTextSize = 11
			ui.miniCompassLblTextConstraint.MaxTextSize = 14
			ui.MiniCompassRewardBadge.Size = UDim2.fromOffset(0, 18)
			ui.MiniCompassRewardLabel.TextSize = 13
			ScreenGui:SetAttribute("MiniCompassBottomY", math.round(54 * desktopLargeScale))

			-- 3) BAS-DROITE : 1 seul bouton d'action exclusif aligné en bas à droite
			ui.RightHudStack.Visible = true
			ui.RightHudStack.AnchorPoint = Vector2.new(1, 1)
			ui.RightHudStack.Position = UDim2.new(1, -24, 1, -24)
			ui.StartWaveLabel.AutomaticSize = Enum.AutomaticSize.None
			ui.StartWaveLabel.Size = UDim2.fromScale(1, 1)
			ui.StartWaveLabel.TextScaled = true
			ui.StartWaveLabel.TextSize = 16
			ui.StartWaveTextConstraint.MinTextSize = 12
			ui.StartWaveTextConstraint.MaxTextSize = 16
			ui.startWaveContent.AutomaticSize = Enum.AutomaticSize.None
			ui.startWaveContent.Size = UDim2.fromScale(1, 1)
			ui.startWavePadding.PaddingLeft = UDim.new(0, 12)
			ui.startWavePadding.PaddingRight = UDim.new(0, 12)
			ui.startWaveIcon.Visible = false
			syncRightActionExclusive(ctx.GetState())
		end
		refreshMovePlantButtonStyle()
		refreshJuiceBoostButtonStyle()
		local stNow = ctx.GetState()
		if typeof(stNow) == "table" then
			local hpVal = math.max(0, math.floor(tonumber(stNow.houseHp) or 5))
			local maxHpVal = math.max(1, math.floor(tonumber(stNow.maxHouseHp) or 5))
			local wActive = (stNow.waveActive == true) or (stNow.inWave == true)
			local gOver = (stNow.gameOver == true) or (hpVal <= 0)
			local freeMv = math.max(0, math.floor(tonumber(stNow.freeMovesRemaining) or 0))
			local jVal = math.clamp(tonumber(stNow.juiceGauge) or 0, 0, 100)
			lastJuiceGauge = jVal
			lastJuiceWaveActive = wActive and not gOver
			lastFreeMovesRemaining = freeMv
			ui.MovePlantButton.Visible = not wActive and not gOver and (freeMv > 0) and isMoveModeActive
			ui.HpLabel.Text = string.format("%d/%d", hpVal, maxHpVal)
			ui.HpBadge.Visible = hpVal < maxHpVal
			ui.OrganPartsBadge.Visible = false
			refreshMiniCompassText(stNow)
			refreshSeedInfoCard(stNow)
		end
		-- Garantit >= 44 px effectifs sur tactile (Galaxy A06 0.72×62=44.6, iPhone 17 PM 0.84×54=45.4, iPad 1.0×44=44)
		local rowHeight = if isUltraCompact then 62 elseif isCompact then 54 else 44
		local rowGap = if isCompact then 4 else 6
		ui.drawerLayout.Padding = UDim.new(0, rowGap)
		for _, rowBtn in ipairs(ui.drawerRowButtons) do
			rowBtn.Size = UDim2.new(1, 0, 0, rowHeight)
		end
		local rowCount = #ui.drawerRowButtons
		local neededHeight = 20 + rowCount * rowHeight + math.max(0, rowCount - 1) * rowGap
		local maxDrawerHeight = math.max(150, math.floor((vpY - 120) / scale))
		ui.MenuDrawer.Size = UDim2.fromOffset(192, math.min(neededHeight, maxDrawerHeight))
		updateHotbarContainerLayout()
		updateBottomPositions()
		updateNextWaveButtonLayoutAndVisibility(ctx.GetState())
	end
	syncTopBarCompactChrome = function()
		local cam = Workspace.CurrentCamera
		local vpY = if cam and cam.ViewportSize.Y > 0 then cam.ViewportSize.Y else ScreenGui.AbsoluteSize.Y
		applyTopBarChrome(vpY > 0 and vpY < 450)
	end

	applyResponsiveHudScale()
	local camViewportConn: RBXScriptConnection? = nil
	local function hookHudCameraViewport()
		if camViewportConn then
			camViewportConn:Disconnect()
			camViewportConn = nil
		end
		local camRef = Workspace.CurrentCamera
		if camRef then
			camViewportConn =
				rootTrove:Connect(camRef:GetPropertyChangedSignal("ViewportSize"), applyResponsiveHudScale)
		end
	end
	hookHudCameraViewport()
	rootTrove:Connect(Workspace:GetPropertyChangedSignal("CurrentCamera"), function()
		hookHudCameraViewport()
		applyResponsiveHudScale()
	end)
	rootTrove:Connect(ScreenGui:GetPropertyChangedSignal("AbsoluteSize"), applyResponsiveHudScale)

	-- Rafraîchissement léger du chrono de vague toutes les 0,5 s pendant une vague active
	rootTrove:Connect(RunService.Heartbeat, function(dt: number)
		if not lastKnownWaveActive or waveStartedAt == nil then
			waveTimerAccum = 0
			return
		end
		waveTimerAccum += dt
		if waveTimerAccum < 0.5 then
			return
		end
		waveTimerAccum = 0
		local st = ctx.GetState()
		local w = if typeof(st) == "table" then math.max(1, math.floor(tonumber(st.wave or st.currentWave) or 1)) else 1
		local elapsed = math.max(0, math.floor(os.clock() - (waveStartedAt :: number)))
		local mins = math.floor(elapsed / 60)
		local secs = elapsed % 60
		ui.WaveTimeLabel.Text = string.format("⚔️ V%d • %d:%02d", w, mins, secs)
	end)

	-- Par défaut hors tutoriel : tous les accès HUD sont visibles
	setTutorialHudStage(currentTutorialStage)

	return {
		TopBar = ui.TopBar,
		HpBadge = ui.HpBadge,
		QuestsBadge = ui.QuestsBadge,
		RetentionBadge = ui.RetentionBadge,
		LaboBadge = ui.LaboBadge,
		MiniCompass = ui.MiniCompass,
		MovePlantButton = ui.MovePlantButton,
		JuiceBoostBtn = ui.JuiceBoostBtn,
		StartWaveButton = ui.StartWaveButton,
		NextWaveButton = ui.NextWaveButton,
		MachineButton = ui.MachineButton,
		AutoWaveButton = ui.AutoWaveButton,
		MenuButton = ui.MenuButton,
		MenuDrawer = ui.MenuDrawer,
		RightHudStack = ui.RightHudStack,
		SeedInfoCard = ui.SeedInfoCard,
		RefreshTopBar = refreshTopBar,
		PulseBadge = pulseBadge,
		RebuildHotbarIfNeeded = function(state: any, forceRebuild: boolean?)
			rebuildHotbarIfNeeded(state, forceRebuild)
			ingestSeedCooldowns(state)
		end,
		RefreshSeedInfoCard = function(state: any)
			refreshSeedInfoCard(state)
			syncMenuOpenAndNextWave()
		end,
		SelectHotbarSlot = selectHotbarSlot,
		GetSelectedSeedKey = function(): string?
			return selectedSeedKey
		end,
		GetHotbarButtonBySeedKey = function(seedKey: string): GuiObject?
			for idx, entry in ipairs(hotbarEntries) do
				if entry.seedKey == seedKey then
					local ref = hotbarSlotRefs[idx]
					return if ref then ref.button else nil
				end
			end
			return nil
		end,
		GetFirstHybridSeedKey = function(): string?
			for _, entry in ipairs(hotbarEntries) do
				if entry.isCustom then
					return entry.seedKey
				end
			end
			return nil
		end,
		SetTutorialHudStage = setTutorialHudStage,
		SetSettingsAttention = ui.setSettingsAttention,
		SetMiniCompassSuppressed = function(reason: string, flag: boolean)
			if type(reason) ~= "string" or reason == "" then
				return
			end
			if flag then
				miniCompassSuppressReasons[reason] = true
			else
				miniCompassSuppressReasons[reason] = nil
			end
			updateMiniCompassVisibility()
		end,
		IsMiniCompassVisible = function(): boolean
			return ui.MiniCompass.Visible
		end,
		SetMoveModeState = function(active: boolean, hasSource: boolean)
			isMoveModeActive = active == true
			isMoveModeHasSource = hasSource == true
			refreshMovePlantButtonStyle()
		end,
		SetJuiceAimState = function(active: boolean)
			isJuiceAimActive = active == true
			refreshJuiceBoostButtonStyle()
		end,
		CloseMenuDrawer = ui.closeMenuDrawer,
		IsMenuDrawerOpen = function(): boolean
			return menuState.isMenuDrawerOpen
		end,
		OnMenuDrawerToggled = function(listener: (isOpen: boolean) -> ()): () -> ()
			table.insert(menuToggleListeners, listener)
			local disconnected = false
			return function()
				if disconnected then
					return
				end
				disconnected = true
				local idx = table.find(menuToggleListeners, listener)
				if idx then
					table.remove(menuToggleListeners, idx)
				end
			end
		end,
		Destroy = function()
			isHudDestroyed = true
			if pendingMenuDeferredThread then
				pcall(task.cancel, pendingMenuDeferredThread)
				pendingMenuDeferredThread = nil
			end
			if pendingMenuDelayThread then
				pcall(task.cancel, pendingMenuDelayThread)
				pendingMenuDelayThread = nil
			end
			if nextWaveSafetyThread then
				pcall(task.cancel, nextWaveSafetyThread)
				nextWaveSafetyThread = nil
			end
			for _, tw in pairs(activeBadgePulseTweens) do
				tw:Cancel()
			end
			table.clear(activeBadgePulseTweens)
			table.clear(lastBadgePulseTime)
			ui.cashPulseScale.Scale = 1
			ui.organPulseScale.Scale = 1
			table.clear(watchedOverlays)
			table.clear(menuToggleListeners)
			table.clear(trackedSkinnedTextButtons)
			table.clear(hotbarSlotRefs)
			rootTrove:Clean()
		end,
	}
end

return HudLayoutController

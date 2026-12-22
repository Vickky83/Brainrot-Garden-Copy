--!strict
--[[
	================================================================================
	ClientUIStore.luau — Store Réactif Client (Charm + RbxUtil/Signal)
	================================================================================
	Centralise l'état UI léger côté client via des atomes `Charm` :
	  - Synchronisé avec `GameStateUpdate` (`GardenClient.client.luau`).
	  - Consommé par `VideComboHud.luau` (badge combo réactif) et
	    `DevInspectorUI.luau` (inspecteur temps réel Iris `F8`).
	  - Reste 100 % compatible en mode headless (chargement `pcall` des packages).
	================================================================================
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SharedFolder = ReplicatedStorage:WaitForChild("Shared")
local PackagesFolder = SharedFolder:FindFirstChild("Packages")

local Charm: any = nil
local Signal: any = nil
if PackagesFolder then
	local charmMod = PackagesFolder:FindFirstChild("Charm")
	if charmMod and charmMod:IsA("ModuleScript") then
		local ok, loaded = pcall(require, charmMod)
		if ok then
			Charm = loaded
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

-- Fallback minimal si Charm n'est pas disponible (tests unitaires isolés)
local function makeAtom<T>(initialValue: T): any
	if Charm and type(Charm.atom) == "function" then
		return Charm.atom(initialValue)
	end
	local current: any = initialValue
	return function(nextValue: any): any
		if nextValue ~= nil then
			current = nextValue
		end
		return current
	end
end

local ClientUIStore = {
	Cash = makeAtom(0),
	OrganParts = makeAtom(0),
	HouseHp = makeAtom(5),
	MaxHouseHp = makeAtom(5),
	Wave = makeAtom(0),
	WaveActive = makeAtom(false),
	Combo = makeAtom(0),
	HudScale = makeAtom(1),
	ReducedMotion = makeAtom(false),
	OpenPanel = makeAtom(""),
	JuiceMode = makeAtom("B"),
	LastShakePreset = makeAtom("Aucun"),
	StateChanged = if Signal and type(Signal.new) == "function" then Signal.new() else nil,
}

local _comboResetToken = 0

--- Synchronise les atomes `Charm` depuis le dernier état serveur `GameStateUpdate`.
function ClientUIStore.SyncFromGameState(state: any): ()
	if typeof(state) ~= "table" then
		return
	end
	local function commit()
		ClientUIStore.Cash(math.max(0, math.floor(tonumber(state.cash) or 0)))
		ClientUIStore.OrganParts(math.max(0, math.floor(tonumber(state.organParts) or 0)))
		ClientUIStore.HouseHp(math.max(0, math.floor(tonumber(state.houseHp) or 5)))
		ClientUIStore.MaxHouseHp(math.max(1, math.floor(tonumber(state.maxHouseHp) or 5)))
		ClientUIStore.Wave(math.max(0, math.floor(tonumber(state.wave or state.currentWave) or 0)))
		ClientUIStore.WaveActive(state.waveActive == true or state.inWave == true)
		if type(state.comboCount) == "number" then
			ClientUIStore.Combo(math.max(0, math.floor(state.comboCount)))
		end
	end
	if Charm and type(Charm.batch) == "function" then
		Charm.batch(commit)
	else
		commit()
	end
	if ClientUIStore.StateChanged then
		pcall(function()
			ClientUIStore.StateChanged:Fire(state)
		end)
	end
end

--- Met à jour le panneau modal ouvert ("" si aucun).
function ClientUIStore.SetOpenPanel(panelName: string?): ()
	ClientUIStore.OpenPanel(if type(panelName) == "string" then panelName else "")
end

--- Met à jour l'échelle HUD active (utilisée par `DevInspectorUI` / `VideComboHud`).
function ClientUIStore.SetHudScale(scale: number): ()
	ClientUIStore.HudScale(scale)
end

--- Met à jour le drapeau « Effets réduits ».
function ClientUIStore.SetReducedMotion(enabled: boolean): ()
	ClientUIStore.ReducedMotion(enabled == true)
end

--- Met à jour le mode Juice affiché dans l'inspecteur.
function ClientUIStore.SetJuiceMode(mode: string): ()
	ClientUIStore.JuiceMode(mode)
end

--- Enregistre le dernier preset `RbxCameraShaker` déclenché.
function ClientUIStore.SetLastShakePreset(presetName: string): ()
	ClientUIStore.LastShakePreset(presetName)
end

--- Déclenche ou incrémente le badge de combo (`VideComboHud`) avec décroissance auto.
function ClientUIStore.TriggerCombo(count: number, holdSec: number?): ()
	_comboResetToken += 1
	local token = _comboResetToken
	local clamped = math.max(0, math.floor(count))
	ClientUIStore.Combo(clamped)
	if clamped > 0 then
		task.delay(holdSec or 3.2, function()
			if _comboResetToken == token then
				ClientUIStore.Combo(0)
			end
		end)
	end
end

--- S'abonne à un atome `Charm` et renvoie une fonction de nettoyage (compatible `Trove`).
function ClientUIStore.Subscribe(atomRef: any, callback: (newVal: any, oldVal: any) -> ()): () -> ()
	if Charm and type(Charm.subscribe) == "function" then
		local unsub = Charm.subscribe(atomRef, callback)
		return function()
			if type(unsub) == "function" then
				unsub()
			end
		end
	end
	return function() end
end

-- Synchronise automatiquement l'atome ReducedMotion avec PetSimMenuTheme si chargé
do
	local themeMod = script.Parent:FindFirstChild("PetSimMenuTheme")
	if themeMod and themeMod:IsA("ModuleScript") then
		local ok, theme = pcall(require, themeMod)
		if ok and theme then
			if type(theme.IsReducedMotion) == "function" then
				ClientUIStore.ReducedMotion(theme.IsReducedMotion())
			end
			if theme.ReducedMotionChanged and type(theme.ReducedMotionChanged.Connect) == "function" then
				theme.ReducedMotionChanged:Connect(function(enabled: boolean)
					ClientUIStore.ReducedMotion(enabled == true)
				end)
			end
		end
	end
end

return ClientUIStore

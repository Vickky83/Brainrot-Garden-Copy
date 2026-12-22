--!strict
--[[
	================================================================================
	DevInspectorUI.luau — Inspecteur Dev Studio Live (Iris + Charm + spr)
	================================================================================
	Rôle dans Brainrot Garden :
	  - Strictement réservé à Roblox Studio (`RunService:IsStudio()`) ou à l'attribut
	    `ReplicatedStorage:GetAttribute("DevToolsEnabled") == true`.
	  - Ouvert / fermé par la touche `F8`.
	  - Affiche les métriques temps réel de `ClientUIStore` (Charm), permet de
	    régler en direct les ressorts `spr` de `PetSimMenuTheme.SpringConfig`,
	    de déclencher les presets `RbxCameraShaker` (`BossArrival`, `BossStomp`,
	    `Explosion`), de tester le badge combo `Vide`, et de basculer
	    `Effets réduits`.
	================================================================================
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local SharedFolder = ReplicatedStorage:WaitForChild("Shared")
local Trove = (require :: any)(SharedFolder:WaitForChild("Trove"))

local PackagesFolder = SharedFolder:FindFirstChild("Packages")
local Iris: any = nil
if PackagesFolder then
	local irisMod = PackagesFolder:FindFirstChild("Iris")
	if irisMod then
		local ok, loaded = pcall(require, irisMod)
		if ok then
			Iris = loaded
		end
	end
end

export type DevInspectorContext = {
	ScreenGui: ScreenGui?,
	ClientUIStore: any?,
	PetSimMenuTheme: any?,
	VFXCore: any?,
	OnToggleReducedMotion: ((enabled: boolean) -> ())?,
}

local DevInspectorUI = {}

function DevInspectorUI.Init(ctx: DevInspectorContext): { Destroy: () -> (), SetOpen: (open: boolean) -> () }
	local trove = Trove.new()
	local isOpen = false
	local initialized = false

	local function isDevAllowed(): boolean
		return RunService:IsStudio() == true or ReplicatedStorage:GetAttribute("DevToolsEnabled") == true
	end

	local function ensureIrisStarted()
		if initialized or not Iris or not isDevAllowed() then
			return
		end
		initialized = true

		local okInit = pcall(function()
			Iris.Init()
			local windowOpen = Iris.State(false)
			local pressDamp = Iris.State(
				if ctx.PetSimMenuTheme and ctx.PetSimMenuTheme.SpringConfig
					then ctx.PetSimMenuTheme.SpringConfig.PressDamping
					else 1.0
			)
			local releaseDamp = Iris.State(
				if ctx.PetSimMenuTheme and ctx.PetSimMenuTheme.SpringConfig
					then ctx.PetSimMenuTheme.SpringConfig.ReleaseDamping
					else 0.72
			)
			local releaseFreq = Iris.State(
				if ctx.PetSimMenuTheme and ctx.PetSimMenuTheme.SpringConfig
					then ctx.PetSimMenuTheme.SpringConfig.ReleaseFrequency
					else 6.0
			)
			local modalDamp = Iris.State(
				if ctx.PetSimMenuTheme and ctx.PetSimMenuTheme.SpringConfig
					then ctx.PetSimMenuTheme.SpringConfig.ModalDamping
					else 0.78
			)
			local modalFreq = Iris.State(
				if ctx.PetSimMenuTheme and ctx.PetSimMenuTheme.SpringConfig
					then ctx.PetSimMenuTheme.SpringConfig.ModalFrequency
					else 5.2
			)
			local reducedState = Iris.State(
				if ctx.PetSimMenuTheme and type(ctx.PetSimMenuTheme.IsReducedMotion) == "function"
					then ctx.PetSimMenuTheme.IsReducedMotion()
					else false
			)

			-- Référence interne pour ouvrir/fermer la fenêtre Iris depuis F8
			local syncFn = function(nextOpen: boolean)
				windowOpen:set(nextOpen)
			end
			trove:Add(function()
				pcall(function()
					if Iris and Iris.Internal and Iris.Internal._shutdown then
						Iris.Internal._shutdown()
					end
				end)
			end)

			Iris.Connect(function()
				if windowOpen.value ~= isOpen then
					windowOpen:set(isOpen)
				end
				if not isOpen or not isDevAllowed() then
					return
				end

				Iris.Window({ "Brainrot Garden • Inspecteur Iris (F8)" }, { isOpened = windowOpen })
				do
					if not windowOpen.value then
						isOpen = false
					end

					local store = ctx.ClientUIStore
					local cash = if store and store.Cash then store.Cash() else 0
					local organs = if store and store.OrganParts then store.OrganParts() else 0
					local wave = if store and store.Wave then store.Wave() else 0
					local combo = if store and store.Combo then store.Combo() else 0
					local hudScale = if store and store.HudScale then store.HudScale() else 1
					local openPanel = if store and store.OpenPanel then store.OpenPanel() else ""
					local lastShake = if store and store.LastShakePreset then store.LastShakePreset() else "-"

					Iris.Text({ "=== État Réactif (Charm) ===" })
					Iris.Text({ string.format("BrainCash: %d $ | Organes: %d", cash, organs) })
					Iris.Text({ string.format("Vague: %d | Combo: x%d | HUD: %.2fx", wave, combo, hudScale) })
					Iris.Text({
						string.format(
							"Panneau: %s | Secousse: %s",
							if openPanel ~= "" then openPanel else "HUD",
							lastShake
						),
					})

					Iris.Separator()
					Iris.Text({ "=== Ressorts UI (spr) ===" })

					if ctx.PetSimMenuTheme and ctx.PetSimMenuTheme.SpringConfig then
						local cfg = ctx.PetSimMenuTheme.SpringConfig
						local sPress = Iris.SliderNum({ "Press Damping", 0.05, 0.3, 1.5 }, { number = pressDamp })
						if sPress.numberChanged() then
							cfg.PressDamping = pressDamp.value
						end
						local sRelD = Iris.SliderNum({ "Release Damping", 0.05, 0.3, 1.5 }, { number = releaseDamp })
						if sRelD.numberChanged() then
							cfg.ReleaseDamping = releaseDamp.value
						end
						local sRelF = Iris.SliderNum({ "Release Freq", 0.2, 2.0, 12.0 }, { number = releaseFreq })
						if sRelF.numberChanged() then
							cfg.ReleaseFrequency = releaseFreq.value
						end
						local sModD = Iris.SliderNum({ "Modal Damping", 0.05, 0.4, 1.5 }, { number = modalDamp })
						if sModD.numberChanged() then
							cfg.ModalDamping = modalDamp.value
						end
						local sModF = Iris.SliderNum({ "Modal Freq", 0.2, 2.0, 10.0 }, { number = modalFreq })
						if sModF.numberChanged() then
							cfg.ModalFrequency = modalFreq.value
						end
					end

					Iris.Separator()
					Iris.Text({ "=== Secousses (RbxCameraShaker) ===" })
					if Iris.Button({ "Tester BossArrival" }).clicked() then
						if ctx.VFXCore and ctx.VFXCore.TriggerPresetShake then
							ctx.VFXCore.TriggerPresetShake("BossArrival")
						end
						if store and store.SetLastShakePreset then
							store.SetLastShakePreset("BossArrival")
						end
					end
					if Iris.Button({ "Tester BossStomp" }).clicked() then
						if ctx.VFXCore and ctx.VFXCore.TriggerPresetShake then
							ctx.VFXCore.TriggerPresetShake("BossStomp")
						end
						if store and store.SetLastShakePreset then
							store.SetLastShakePreset("BossStomp")
						end
					end
					if Iris.Button({ "Tester Explosion" }).clicked() then
						if ctx.VFXCore and ctx.VFXCore.TriggerPresetShake then
							ctx.VFXCore.TriggerPresetShake("Explosion")
						end
						if store and store.SetLastShakePreset then
							store.SetLastShakePreset("Explosion")
						end
					end

					Iris.Separator()
					Iris.Text({ "=== Tests HUD (Vide / Confort) ===" })
					if Iris.Button({ "Tester Combo Vide x5" }).clicked() then
						if store and store.TriggerCombo then
							store.TriggerCombo(5, 3.2)
						end
					end
					local reducedCb = Iris.Checkbox({ "Effets réduits" }, { isChecked = reducedState })
					if reducedCb.checked() then
						if ctx.PetSimMenuTheme and ctx.PetSimMenuTheme.SetReducedMotion then
							ctx.PetSimMenuTheme.SetReducedMotion(true)
						end
						if ctx.OnToggleReducedMotion then
							ctx.OnToggleReducedMotion(true)
						end
					elseif reducedCb.unchecked() then
						if ctx.PetSimMenuTheme and ctx.PetSimMenuTheme.SetReducedMotion then
							ctx.PetSimMenuTheme.SetReducedMotion(false)
						end
						if ctx.OnToggleReducedMotion then
							ctx.OnToggleReducedMotion(false)
						end
					end
				end
				Iris.End()
			end)

			-- Évite l'avertissement de variable non utilisée
			syncFn(isOpen)
		end)

		if not okInit then
			initialized = false
		end
	end

	local function setOpen(open: boolean)
		if open and not isDevAllowed() then
			isOpen = false
			return
		end
		isOpen = open
		if isOpen then
			ensureIrisStarted()
		end
	end

	trove:Connect(UserInputService.InputBegan, function(input: InputObject, gameProcessed: boolean)
		if gameProcessed then
			return
		end
		if input.KeyCode == Enum.KeyCode.F8 and isDevAllowed() then
			setOpen(not isOpen)
		end
	end)

	return {
		Destroy = function()
			trove:Destroy()
		end,
		SetOpen = setOpen,
	}
end

return DevInspectorUI

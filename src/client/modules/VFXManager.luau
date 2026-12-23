--!strict
--[[
	================================================================================
	VFXManager.luau — Routeur Client Unique des VFX 3D Monde (Façade Modulaire)
	================================================================================
	Rôle dans Brainrot Garden :
	  - Façade publique préservant 100 % de l'API de `VFXManager` tout en
	    orchestrant les 6 sous-modules spécialisés :
	      1. `VFXCore`                     : état, culling, budget, caches & primitives.
	      2. `VFXCombatImpacts`            : impacts, flashs bouche, traînées, poussière.
	      3. `VFXZombieStatus`             : états élémentaires, flashs, morts & Boss.
	      4. `VFXAbilities`                : capacités Plantes/Zombies, Coup de Jus, Labo.
	      5. `VFXOrbFlightAndPlotWatchers` : orbes aimantés, cimetières & parcelles.
	      6. `VFXWeedController`           : 10 Herbes Criardes réactives & arrachage.
	  - Unique écouteur client de `CombatVFXBatch` (`UnreliableRemoteEvent`) et
	    unique boucle centrale `RenderStepped` + `Heartbeat` (`0.75 s`).
	================================================================================
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local SharedFolder = ReplicatedStorage:WaitForChild("Shared")
local Trove = (require :: any)(SharedFolder:WaitForChild("Trove"))
local VFXAssets = (require :: any)(SharedFolder:WaitForChild("VFXAssets"))
local AudioConfig = (require :: any)(SharedFolder:WaitForChild("AudioConfig"))
local AudioManager = (require :: any)(script.Parent:WaitForChild("AudioManager"))

local VFXCore = (require :: any)(script.Parent:WaitForChild("VFXCore"))
local VFXCombatImpacts = (require :: any)(script.Parent:WaitForChild("VFXCombatImpacts"))
local VFXZombieStatus = (require :: any)(script.Parent:WaitForChild("VFXZombieStatus"))
local VFXAbilities = (require :: any)(script.Parent:WaitForChild("VFXAbilities"))
local VFXOrbFlightAndPlotWatchers = (require :: any)(script.Parent:WaitForChild("VFXOrbFlightAndPlotWatchers"))
local VFXWeedController = (require :: any)(script.Parent:WaitForChild("VFXWeedController"))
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

local COMBO_WINDOW_SEC = 3.0
local _combatComboCount = 0
local _combatComboLastClock = 0

local function recordCombatComboHit()
	if not ClientUIStore or type(ClientUIStore.TriggerCombo) ~= "function" then
		return
	end
	local now = os.clock()
	if (now - _combatComboLastClock) > COMBO_WINDOW_SEC then
		_combatComboCount = 1
	else
		_combatComboCount += 1
	end
	_combatComboLastClock = now
	if _combatComboCount >= 3 then
		ClientUIStore.TriggerCombo(_combatComboCount, 3.2)
	end
end

export type VFXQuality = VFXCore.VFXQuality
export type CombatVFXEvent = VFXCore.CombatVFXEvent
export type VFXManagerContext = VFXCore.VFXManagerContext

export type VFXManagerHandle = {
	SetQuality: (mode: VFXQuality) -> (),
	GetQuality: () -> VFXQuality,
	GetActiveVFXCount: () -> number,
	PlayImpact: (worldPos: Vector3, element: string?, speciesId: string?, color: Color3?, kind: string?) -> (),
	PlayMuzzleFlash: (model: Model, socketTag: string?, element: string?, speciesId: string?) -> (),
	PlayCombatEvent: (ev: CombatVFXEvent) -> (),
	PlayWorldEvent: (fxType: string, data: { [string]: any }) -> (),
	SpawnOrganOrbFlight: (originPos: Vector3, organParts: number) -> (),
	PlaySprintDust: (worldPos: Vector3) -> (),
	PlayJumpDust: (worldPos: Vector3) -> (),
	Destroy: () -> (),
}

local S = VFXCore.State
local VFXManager = {}

-- API Publique : bascule la qualité VFX en direct ("Eleve" ou "Leger")
function VFXManager.SetQuality(mode: VFXQuality)
	if mode ~= "Eleve" and mode ~= "Leger" then
		return
	end
	S.currentQuality = mode
	VFXOrbFlightAndPlotWatchers.refreshAllGraveyardSparks()
	VFXOrbFlightAndPlotWatchers.refreshAllHarvestGlows()
end

function VFXManager.GetQuality(): VFXQuality
	return S.currentQuality
end

function VFXManager.GetActiveVFXCount(): number
	local now = os.clock()
	local n = 0
	for _, ts in ipairs(S.rateWindowTimestamps) do
		if (now - ts) < 1.0 then
			n += 1
		end
	end
	return n
end

function VFXManager.PlayImpact(worldPos: Vector3, element: string?, speciesId: string?, color: Color3?, kind: string?)
	VFXCombatImpacts.PlayImpact(worldPos, element, speciesId, color, kind)
end

function VFXManager.PlayMuzzleFlash(model: Model, socketTag: string?, element: string?, speciesId: string?)
	VFXCombatImpacts.PlayMuzzleFlash(model, socketTag, element, speciesId)
end

function VFXManager.SpawnOrganOrbFlight(originPos: Vector3, organParts: number)
	VFXOrbFlightAndPlotWatchers.SpawnOrganOrbFlight(originPos, organParts)
end

function VFXManager.PlaySprintDust(worldPos: Vector3)
	VFXCombatImpacts.PlaySprintDust(worldPos)
end

function VFXManager.PlayJumpDust(worldPos: Vector3)
	VFXCombatImpacts.PlayJumpDust(worldPos)
end

function VFXManager.PlayCombatEvent(ev: CombatVFXEvent)
	if type(ev) ~= "table" then
		return
	end
	local pos: Vector3? = if typeof(ev.p) == "Vector3"
		then ev.p
		elseif type(ev.x) == "number" and type(ev.y) == "number" and type(ev.z) == "number" then Vector3.new(
			ev.x,
			ev.y,
			ev.z :: number
		)
		else nil
	if not pos then
		return
	end
	local kind = tostring(ev.k or ev.t or "H")
	local zTypeStr = if type(ev.z) == "string" then ev.z else nil
	local profile = VFXCore.getJuiceProfile()

	if kind == "ZAB" or ev.t == "ZAB" then
		if not VFXCore.isWithinDistance(pos) then
			return
		end
		local ab = tostring(ev.ab or "")
		local zModel = if typeof(ev.zModel) == "Instance" and ev.zModel:IsA("Model") then ev.zModel else nil
		if ab == "Heal" then
			VFXCore.triggerZombieAnimSafe(zModel, "ZHealCast")

			local sourcePos = pos
			if zModel and zModel.Parent then
				sourcePos = VFXCore.getCachedNamedSocketPosition(zModel, "Muzzle_Heal", pos)
			end

			local targetPos = if type(ev.tx) == "number"
					and type(ev.ty) == "number"
					and type(ev.tz) == "number"
				then Vector3.new(ev.tx, ev.ty, ev.tz)
				else pos

			local nowClock = os.clock()
			if (nowClock - S.lastHealAudioClock) >= 0.12 then
				S.lastHealAudioClock = nowClock
				if AudioConfig.GetSound("Zombie_InfirmierHeal") then
					AudioManager.Play3D("Zombie_InfirmierHeal", sourcePos)
				else
					AudioManager.PlayZombieEvent("capacite_speciale", "ZombieInfirmier", sourcePos)
				end
			end

			VFXAbilities.playZombieHealVFX(sourcePos, targetPos)
		elseif ab == "Lob" then
			VFXCore.triggerZombieAnimSafe(zModel, "ZLobThrow")
			local sourcePos = pos
			if zModel and zModel.Parent then
				sourcePos = VFXCore.getCachedNamedSocketPosition(zModel, "Muzzle_Lob", pos)
			end
			local targetPos = if type(ev.tx) == "number"
					and type(ev.ty) == "number"
					and type(ev.tz) == "number"
				then Vector3.new(ev.tx, ev.ty, ev.tz)
				else (sourcePos + Vector3.new(-16, 0, 0))
			local nowClock = os.clock()
			if (nowClock - S.lastZombieAbilityAudioClock) >= 0.12 then
				S.lastZombieAbilityAudioClock = nowClock
				if AudioConfig.GetSound("Zombie_CatapulteLob") then
					AudioManager.Play3D("Zombie_CatapulteLob", sourcePos)
				else
					AudioManager.PlayZombieEvent("capacite_speciale", "ZombieCatapulte", sourcePos)
				end
			end
			VFXAbilities.playCatapultLobProjectileFX(sourcePos, targetPos, ev.dur)
		elseif ab == "Vault" then
			VFXCore.triggerZombieAnimSafe(zModel, "ZPoleVault")
			local targetPos = if type(ev.tx) == "number"
					and type(ev.ty) == "number"
					and type(ev.tz) == "number"
				then Vector3.new(ev.tx, ev.ty, ev.tz)
				else (pos + Vector3.new(-5.5, 0, 0))
			local nowClock = os.clock()
			if (nowClock - S.lastZombieAbilityAudioClock) >= 0.12 then
				S.lastZombieAbilityAudioClock = nowClock
				if AudioConfig.GetSound("Zombie_ParkourVault") then
					AudioManager.Play3D("Zombie_ParkourVault", pos)
				else
					AudioManager.PlayZombieEvent("capacite_speciale", "ZombieParkour", pos)
				end
			end
			VFXAbilities.playParkourVaultFX(pos, targetPos, zModel, ev.dur)
		else
			local targetPos = if type(ev.tx) == "number"
					and type(ev.ty) == "number"
					and type(ev.tz) == "number"
				then Vector3.new(ev.tx, ev.ty, ev.tz)
				else pos
			VFXAbilities.playLot23ZombieAbilityVFX(ab, pos, targetPos, zModel, ev.dur)
		end
		return
	elseif kind == "PAB" or ev.t == "PAB" then
		if VFXCore.isWithinDistance(pos) then
			VFXAbilities.playPlantAbilityVFX(pos, tostring(ev.sp or ""), tostring(ev.ab or ""), ev.tx, ev.ty, ev.tz)
		end
		return
	elseif kind == "JB" or ev.t == "JB" then
		if VFXCore.isWithinDistance(pos) then
			VFXAbilities.playJuiceBoostAuraFX(pos, ev)
		end
		return
	elseif kind == "SYN" or ev.t == "SYN" then
		if VFXCore.isWithinDistance(pos) then
			VFXAbilities.playSynergyVFX(pos, ev)
		end
		return
	end

	if kind == "S" then
		if not VFXCore.isWithinDistance(pos) then
			return
		end
		local broken = ev.b == true
		AudioManager.PlayCombatEvent("S", pos, { b = broken, e = ev.e, sp = ev.sp, z = zTypeStr, r = ev.r })
		VFXZombieStatus.flashZombieNearPos(pos, "Shield")
		if VFXCore.tryAcquireBudget(broken) then
			VFXCombatImpacts.playShieldBlockOrShatter(pos, broken)
		end
		if S.currentContext.SpawnFloatingBillboard then
			local label = if broken then "💥 Bouclier brisé !" else "🛡️ Bloqué !"
			local col = if broken then Color3.fromRGB(255, 215, 70) else Color3.fromRGB(80, 215, 255)
			S.currentContext.SpawnFloatingBillboard(pos + Vector3.new(0, 1.8, 0), label, col, 18, 2.2, 0.9, broken)
		end
	elseif kind == "X" then
		if not VFXCore.isWithinDistance(pos) then
			return
		end
		recordCombatComboHit()
		AudioManager.PlayCombatEvent("X", pos, { e = ev.e, sp = ev.sp, z = zTypeStr, r = ev.r })
		VFXZombieStatus.flashZombieNearPos(pos, "Crit")
		if
			type(ev.d) == "number"
			and ev.d > 0
			and profile.damagePopScale > 0
			and S.currentContext.SpawnDamageNumber
		then
			S.currentContext.SpawnDamageNumber(pos, ev.d, "X", ev.e)
		end
		if not VFXCore.tryAcquireBudget(true) then
			return
		end
		local style = VFXCore.resolveElementStyle(ev.e, ev.sp, ev.c)
		VFXCombatImpacts.playStandardOrElementalImpact(pos, style, "X", ev.r)
	elseif kind == "Crit" then
		if not VFXCore.isWithinDistance(pos) then
			return
		end
		recordCombatComboHit()
		AudioManager.PlayCombatEvent("Crit", pos, { e = ev.e, sp = ev.sp, z = zTypeStr })
		VFXZombieStatus.flashZombieNearPos(pos, "Crit")
		if
			type(ev.d) == "number"
			and ev.d > 0
			and profile.damagePopScale > 0
			and S.currentContext.SpawnDamageNumber
		then
			S.currentContext.SpawnDamageNumber(pos, ev.d, "Crit", ev.e)
		end
		if not VFXCore.tryAcquireBudget(true) then
			return
		end
		local style = VFXCore.resolveElementStyle("Brainrot", ev.sp, ev.c)
		VFXCombatImpacts.playStandardOrElementalImpact(pos, style, "Crit", nil)
	elseif kind == "D" then
		if not VFXCore.isWithinDistance(pos) then
			return
		end
		recordCombatComboHit()
		AudioManager.PlayCombatEvent("D", pos, { e = ev.e, sp = ev.sp, z = zTypeStr })
		if not VFXCore.tryAcquireBudget(true) then
			return
		end
		VFXZombieStatus.playZombieDeathFX(pos, zTypeStr)
	elseif kind == "B" or kind == "T" then
		if not VFXCore.isWithinDistance(pos) then
			return
		end
		AudioManager.PlayCombatEvent(kind, pos, { e = ev.e, sp = ev.sp, z = zTypeStr })
		if kind == "T" then
			VFXZombieStatus.flashZombieNearPos(pos, "Normal")
			if
				type(ev.d) == "number"
				and ev.d > 0
				and profile.damagePopScale > 0
				and S.currentContext.SpawnDamageNumber
			then
				S.currentContext.SpawnDamageNumber(pos, ev.d, "T", ev.e)
			end
		end
		if not VFXCore.tryAcquireBudget(false) then
			return
		end
		VFXCombatImpacts.playBiteOrThornsFX(pos, kind)
	elseif kind == "J" then
		VFXManager.PlayJumpDust(pos)
	elseif kind == "P" then
		if VFXCore.isWithinDistance(pos) then
			AudioManager.PlayCombatEvent("P", pos, { sp = ev.sp })
			VFXManager.PlayImpact(pos, ev.e, ev.sp, ev.c, "P")
		end
	elseif kind == "W" then
		if VFXCore.isWithinDistance(pos) then
			local wId = ev.sp or zTypeStr
			local EVOLVED_WEED_SOUND_KEYS: { [string]: string } = {
				Paniquille = "Weed_PaniquilleScream",
				PitiePousse = "Weed_PitiePousseScream",
				RonflHerbe = "Weed_RonflHerbeScream",
				RougiPousse = "Weed_RougiPousseScream",
				RigolHerbe = "Weed_RigolHerbeScream",
				RonceRage = "Weed_RonceRageScream",
				CramponPousse = "Weed_CramponPousseScream",
				ChocRacine = "Weed_ChocRacineScream",
				DivaFleur = "Weed_DivaFleurScream",
				TruffeRoi = "Weed_TruffeRoiScream",
			}
			local screamSoundKey = if type(wId) == "string" then EVOLVED_WEED_SOUND_KEYS[wId] else nil
			if screamSoundKey and AudioConfig.GetSound(screamSoundKey) then
				local nowClock = os.clock()
				if (nowClock - S.lastWeedScreamAudioClock) >= 0.18 then
					S.lastWeedScreamAudioClock = nowClock
					AudioManager.Play3D(screamSoundKey, pos)
				end
			else
				AudioManager.PlayWeedScream(ev.sp, zTypeStr, pos)
			end
		end
	else
		if VFXCore.isWithinDistance(pos) then
			AudioManager.PlayCombatEvent(kind, pos, { e = ev.e, sp = ev.sp, z = zTypeStr, r = ev.r })
			if kind == "H" then
				VFXZombieStatus.flashZombieNearPos(pos, "Normal")
				if
					type(ev.d) == "number"
					and ev.d > 0
					and profile.damagePopScale > 0
					and S.currentContext.SpawnDamageNumber
				then
					S.currentContext.SpawnDamageNumber(pos, ev.d, "H", ev.e)
				end
			end
		end
		VFXManager.PlayImpact(pos, ev.e, ev.sp, ev.c, kind)
	end
end

-- Résout la machine ADN la plus proche (Hub GeneticsMachine ou PorchMachine de parcelle, repli joueur)

function VFXManager.PlayWorldEvent(fxType: string, data: { [string]: any })
	local posVal = data.position or data.pos or data.worldPosition
	local worldPos: Vector3? = if typeof(posVal) == "Vector3"
		then posVal :: Vector3
		elseif typeof(posVal) == "CFrame" then (posVal :: CFrame).Position
		elseif fxType == "LabFusion" then VFXAbilities.resolveLabFusionPosition()
		else nil

	if not worldPos then
		return
	end
	if not VFXCore.isWithinDistance(worldPos) then
		return
	end

	local isPriority = (fxType == "BossShockwave" or fxType == "LabFusion" or fxType == "GoldenHarvest")
	if not VFXCore.tryAcquireBudget(isPriority) then
		return
	end

	if fxType == "BurstRing" then
		local col = if typeof(data.color) == "Color3" then data.color :: Color3 else Color3.fromRGB(255, 215, 65)
		local startSize = tonumber(data.startSize) or 0.8
		local endSize = tonumber(data.endSize) or 4.0
		local duration = tonumber(data.duration) or 0.35
		VFXCore.spawnSimpleBurstRing(worldPos, col, startSize, endSize, duration)
	elseif fxType == "HitSpark" then
		local col = if typeof(data.color) == "Color3" then data.color :: Color3 else nil
		VFXManager.PlayImpact(
			worldPos,
			if type(data.element) == "string" then data.element else nil,
			if type(data.species) == "string" then data.species else nil,
			col,
			"H"
		)
	elseif fxType == "LabFusion" then
		VFXAbilities.playLabFusionFX(worldPos, data)
	elseif fxType == "CashPop" then
		VFXCore.spawnCoreFlash(worldPos + Vector3.new(0, 1.0, 0), Color3.fromRGB(255, 224, 54), 0.4, 1.5, 0.20)
		local _, att = VFXCore.createVFXAnchor("VFXCashPop", worldPos + Vector3.new(0, 1.1, 0), 0.36)
		local pop = Instance.new("ParticleEmitter")
		pop.Name = "CashPopSparkles"
		pop.Color = ColorSequence.new(Color3.fromRGB(255, 245, 175), Color3.fromRGB(255, 224, 54))
		pop.Size = NumberSequence.new(0.36, 0.06)
		pop.Transparency = NumberSequence.new(0.05, 1)
		pop.Lifetime = NumberRange.new(0.20, 0.32)
		pop.Speed = NumberRange.new(2.5, 5.0)
		pop.SpreadAngle = Vector2.new(90, 90)
		pop.LightEmission = 0.85
		pop.Enabled = false
		VFXCore.applyFlipbookIfAvailable(pop, "SparkleBubble")
		pop.Parent = att
		pop:Emit(VFXCore.scaleCount(4))
	elseif fxType == "PlantPlaced" then
		VFXCore.spawnSimpleBurstRing(worldPos + Vector3.new(0, 0.35, 0), Color3.fromRGB(115, 245, 95), 0.8, 3.6, 0.35)
		local _, att = VFXCore.createVFXAnchor("VFXPlantPlaced", worldPos + Vector3.new(0, 0.8, 0), 0.38)
		local leafPop = Instance.new("ParticleEmitter")
		leafPop.Name = "PlantPlacedPop"
		leafPop.Color = ColorSequence.new(Color3.fromRGB(205, 255, 185), Color3.fromRGB(115, 245, 95))
		leafPop.Size = NumberSequence.new(0.35, 0.06)
		leafPop.Transparency = NumberSequence.new(0.05, 1)
		leafPop.Lifetime = NumberRange.new(0.20, 0.34)
		leafPop.Speed = NumberRange.new(3.0, 6.0)
		leafPop.SpreadAngle = Vector2.new(85, 85)
		leafPop.EmissionDirection = Enum.NormalId.Top
		leafPop.LightEmission = 0.7
		leafPop.Enabled = false
		VFXCore.applyFlipbookIfAvailable(leafPop, "SparkleBubble")
		leafPop.Parent = att
		leafPop:Emit(VFXCore.scaleCount(5))
	elseif fxType == "PlantGrown" then
		VFXCore.spawnSimpleBurstRing(worldPos + Vector3.new(0, 0.9, 0), Color3.fromRGB(255, 215, 65), 0.7, 3.6, 0.42)
	elseif fxType == "PlantWatered" then
		-- Gouttelettes d'eau fraîches (#5FD7FF + blanc), sans sphères bleues
		VFXCore.spawnShockRingMesh(
			Vector3.new(worldPos.X, math.max(1.12, worldPos.Y + 0.12), worldPos.Z),
			Color3.fromRGB(95, 215, 255),
			0.8,
			4.2,
			0.38
		)
		local _, att = VFXCore.createVFXAnchor("VFXWatered", worldPos + Vector3.new(0, 2.2, 0), 0.50)
		local drops = Instance.new("ParticleEmitter")
		drops.Name = "WaterSplash"
		drops.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(95, 215, 255))
		drops.Size = NumberSequence.new(0.32, 0.08)
		drops.Transparency = NumberSequence.new(0.08, 1)
		drops.Lifetime = NumberRange.new(0.28, 0.44)
		drops.Speed = NumberRange.new(3.5, 6.5)
		drops.SpreadAngle = Vector2.new(65, 65)
		drops.Acceleration = Vector3.new(0, -16, 0)
		drops.LightEmission = 0.75
		drops.Enabled = false
		VFXCore.applyFlipbookIfAvailable(drops, "AcidSplash")
		drops.Parent = att
		drops:Emit(VFXCore.scaleCount(10))
	elseif fxType == "PlantFertilized" or fxType == "GoldenHarvest" then
		local isGold = (fxType == "GoldenHarvest")
		local endSz = if isGold then 5.8 else 4.6
		local goldCol = Color3.fromRGB(255, 224, 54)
		VFXCore.spawnSimpleBurstRing(worldPos + Vector3.new(0, 0.8, 0), goldCol, 0.9, endSz, 0.45)
		if isGold then
			VFXCore.spawnImpactBurstMesh(worldPos + Vector3.new(0, 1.4, 0), goldCol, 0.45, 1.65, 0.28)
		end
		local _, att = VFXCore.createVFXAnchor(
			if isGold then "VFXGoldenHarvest" else "VFXFertilized",
			worldPos + Vector3.new(0, 1.5, 0),
			0.55
		)
		local stars = Instance.new("ParticleEmitter")
		stars.Name = "GoldenSparkles"
		stars.Color = ColorSequence.new(Color3.fromRGB(255, 248, 180), goldCol)
		stars.Size = NumberSequence.new(if isGold then 0.54 else 0.40, 0.06)
		stars.Transparency = NumberSequence.new(0.04, 1)
		stars.Lifetime = NumberRange.new(0.30, 0.50)
		stars.Speed = NumberRange.new(4, if isGold then 10 else 7)
		stars.SpreadAngle = Vector2.new(120, 120)
		stars.EmissionDirection = Enum.NormalId.Top
		stars.LightEmission = 0.85
		stars.Enabled = false
		VFXCore.applyFlipbookIfAvailable(stars, "SparkleBubble")
		stars.Parent = att
		stars:Emit(VFXCore.scaleCount(if isGold then 12 else 7))
	elseif fxType == "PlantUpgraded" then
		VFXCore.spawnSimpleBurstRing(worldPos + Vector3.new(0, 1.0, 0), Color3.fromRGB(185, 85, 255), 1.0, 5.2, 0.45)
		local _, att = VFXCore.createVFXAnchor("VFXPlantUpgraded", worldPos + Vector3.new(0, 1.5, 0), 0.50)
		local upg = Instance.new("ParticleEmitter")
		upg.Name = "UpgradeSparkles"
		upg.Color = ColorSequence.new(Color3.fromRGB(255, 224, 54), Color3.fromRGB(185, 85, 255))
		upg.Size = NumberSequence.new(0.45, 0.08)
		upg.Transparency = NumberSequence.new(0.05, 1)
		upg.Lifetime = NumberRange.new(0.28, 0.46)
		upg.Speed = NumberRange.new(4, 8)
		upg.EmissionDirection = Enum.NormalId.Top
		upg.SpreadAngle = Vector2.new(55, 55)
		upg.LightEmission = 0.85
		upg.Enabled = false
		VFXCore.applyFlipbookIfAvailable(upg, "SparkleBubble")
		upg.Parent = att
		upg:Emit(VFXCore.scaleCount(8))
	elseif fxType == "ZombieSummon" then
		VFXCombatImpacts.playZombieSummonFX(worldPos)
	elseif fxType == "WeedScream" then
		VFXWeedController.playWeedScreamFX(worldPos, data)
	elseif fxType == "PlantAbility" then
		VFXAbilities.playPlantAbilityVFX(
			worldPos,
			tostring(data.species or data.sp or ""),
			tostring(data.ability or data.ab or ""),
			tonumber(data.tx),
			tonumber(data.ty),
			tonumber(data.tz)
		)
	elseif fxType == "ParcelUnlocked" then
		local cyan = Color3.fromRGB(75, 195, 255)
		local gold = Color3.fromRGB(255, 224, 54)
		VFXCore.spawnSimpleBurstRing(worldPos, cyan, 1.2, 7.2, 0.52)
		VFXCore.spawnShockRingMesh(
			Vector3.new(worldPos.X, math.max(1.14, worldPos.Y + 0.14), worldPos.Z),
			gold,
			0.9,
			5.4,
			0.42
		)
		local _, att = VFXCore.createVFXAnchor("VFXParcelUnlocked", worldPos + Vector3.new(0, 1.5, 0), 0.55)
		local burst = Instance.new("ParticleEmitter")
		burst.Name = "ParcelCelebrate"
		burst.Color = ColorSequence.new(gold, cyan)
		burst.Size = NumberSequence.new(0.55, 0.08)
		burst.Transparency = NumberSequence.new(0.05, 1)
		burst.Lifetime = NumberRange.new(0.32, 0.52)
		burst.Speed = NumberRange.new(5, 11)
		burst.EmissionDirection = Enum.NormalId.Top
		burst.SpreadAngle = Vector2.new(120, 120)
		burst.LightEmission = 0.85
		burst.Enabled = false
		VFXCore.applyFlipbookIfAvailable(burst, "SparkleBubble")
		burst.Parent = att
		burst:Emit(VFXCore.scaleCount(10))
	elseif fxType == "ShieldBlock" then
		VFXCombatImpacts.playShieldBlockOrShatter(worldPos, data.broken == true)
	elseif fxType == "ZombieGlitch" then
		if typeof(data.fromPosition) == "Vector3" and VFXCore.isWithinDistance(data.fromPosition :: Vector3) then
			VFXCombatImpacts.playGlitchBurstAt(data.fromPosition :: Vector3)
		end
		VFXCombatImpacts.playGlitchBurstAt(worldPos)
	elseif fxType == "BossShockwave" then
		local explicitBoss = if typeof(data.bossPosition) == "Vector3"
			then data.bossPosition :: Vector3
			elseif typeof(data.fromPosition) == "Vector3" then data.fromPosition :: Vector3
			else nil
		local explicitPlant = if typeof(data.targetPosition) == "Vector3"
			then data.targetPosition :: Vector3
			elseif typeof(data.plantPosition) == "Vector3" then data.plantPosition :: Vector3
			else nil
		local bossPos = explicitBoss or worldPos
		local targetPos = explicitPlant or (if explicitBoss then worldPos else nil)
		local stunDur = tonumber(data.duration) or 2.0
		VFXZombieStatus.playBossShockwaveAndStun(bossPos, targetPos, stunDur)
	elseif fxType == "LootCapsule" or fxType == "BossChestReady" then
		local col = if typeof(data.color) == "Color3" then data.color :: Color3 else Color3.fromRGB(255, 215, 65)
		VFXCore.spawnSimpleBurstRing(worldPos + Vector3.new(0, 1.0, 0), col, 0.9, 6.2, 0.52)
		VFXCore.spawnImpactBurstMesh(worldPos + Vector3.new(0, 1.4, 0), col, 0.45, 1.8, 0.30)

		if fxType == "LootCapsule" and S.moduleTrove then
			-- Faisceau vertical lumineux (~2.5 s) + étincelles SparkleBubble (zéro Highlight)
			local beamLifetime = 2.5
			local beamAnchor, attBottom =
				VFXCore.createVFXAnchor("VFXLootCapsuleBeam", worldPos + Vector3.new(0, 0.25, 0), beamLifetime + 0.15)
			local attTop = Instance.new("Attachment")
			attTop.Name = "VFXBeamTop"
			attTop.Position = Vector3.new(0, 26, 0)
			attTop.Parent = beamAnchor

			local beam = Instance.new("Beam")
			beam.Name = "LootCapsuleBeam"
			beam.Attachment0 = attBottom
			beam.Attachment1 = attTop
			beam.FaceCamera = true
			beam.Color = ColorSequence.new(Color3.new(1, 1, 1), col)
			beam.Width0 = 2.3
			beam.Width1 = 0.85
			beam.LightEmission = 0.9
			beam.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.15),
				NumberSequenceKeypoint.new(0.65, 0.45),
				NumberSequenceKeypoint.new(1, 1),
			})
			local beamTex = VFXAssets.Trails.EnergyRibbon
			if type(beamTex) ~= "string" or beamTex == "" then
				beamTex = VFXAssets.Trails.AcidDrip
			end
			if type(beamTex) == "string" and beamTex ~= "" then
				beam.Texture = beamTex
				beam.TextureSpeed = 1.8
				beam.TextureLength = 8
			end
			beam.Parent = beamAnchor

			local capSparkles = Instance.new("ParticleEmitter")
			capSparkles.Name = "LootCapsuleSparkles"
			capSparkles.Color = ColorSequence.new(Color3.new(1, 1, 1), col)
			capSparkles.Size = NumberSequence.new(0.52, 0.06)
			capSparkles.Transparency = NumberSequence.new(0.06, 1)
			capSparkles.Lifetime = NumberRange.new(0.45, 0.85)
			capSparkles.Rate = if S.currentQuality == "Leger" then 6 else 12
			capSparkles.Speed = NumberRange.new(3.5, 7.5)
			capSparkles.EmissionDirection = Enum.NormalId.Top
			capSparkles.SpreadAngle = Vector2.new(38, 38)
			capSparkles.LightEmission = 0.9
			VFXCore.applyFlipbookIfAvailable(capSparkles, "SparkleBubble")
			capSparkles.Parent = attBottom

			local ownerModuleTrove = S.moduleTrove
			local capTrove = ownerModuleTrove:Extend()
			capTrove:Add(beamAnchor)
			task.delay(beamLifetime - 0.35, function()
				if capSparkles.Parent then
					capSparkles.Enabled = false
				end
				if beam.Parent then
					beam.Transparency = NumberSequence.new(0.75, 1)
				end
			end)
			task.delay(beamLifetime, function()
				if S.moduleTrove == ownerModuleTrove and S.moduleTrove ~= nil then
					S.moduleTrove:Pop(capTrove)
				end
				capTrove:Destroy()
			end)
		end
	elseif
		fxType == "StealSpawned"
		or fxType == "StealPickedUp"
		or fxType == "StealIntercept"
		or fxType == "StealBlocked"
		or fxType == "StealShield"
		or fxType == "StealDelivered"
		or fxType == "StealDropped"
	then
		local col = if typeof(data.color) == "Color3"
			then data.color :: Color3
			elseif fxType == "StealBlocked" or fxType == "StealShield" then Color3.fromRGB(80, 225, 255)
			elseif fxType == "StealIntercept" then Color3.fromRGB(255, 95, 180)
			elseif fxType == "StealDropped" then Color3.fromRGB(255, 145, 55)
			else Color3.fromRGB(255, 215, 65)
		VFXCore.spawnSimpleBurstRing(worldPos + Vector3.new(0, 1.1, 0), col, 0.9, 6.6, 0.45)
		if fxType == "StealSpawned" or fxType == "StealIntercept" or fxType == "StealDelivered" then
			VFXCore.spawnImpactBurstMesh(worldPos + Vector3.new(0, 1.5, 0), col, 0.45, 1.9, 0.30)
		end
		local _, att = VFXCore.createVFXAnchor("VFX" .. fxType, worldPos + Vector3.new(0, 1.4, 0), 0.48)
		local arenaFX = Instance.new("ParticleEmitter")
		arenaFX.Name = "ArenaSparkles"
		arenaFX.Color = ColorSequence.new(Color3.new(1, 1, 1), col)
		arenaFX.Size = NumberSequence.new(0.48, 0.08)
		arenaFX.Transparency = NumberSequence.new(0.05, 1)
		arenaFX.Lifetime = NumberRange.new(0.24, 0.42)
		arenaFX.Speed = NumberRange.new(4, 10)
		arenaFX.SpreadAngle = Vector2.new(125, 125)
		arenaFX.LightEmission = 0.85
		arenaFX.Enabled = false
		local fbKey = if fxType == "StealBlocked" or fxType == "StealShield" then "IceShatter" else "SparkleBubble"
		VFXCore.applyFlipbookIfAvailable(arenaFX, fbKey)
		arenaFX.Parent = att
		arenaFX:Emit(VFXCore.scaleCount(8))
	end
end

-- API Publique : génère des orbes cyan ⚙️ (max 3) volant en courbe 60 FPS vers le joueur (arrachage d'herbe)

-- Boucle RenderStepped centrale unique (O(1) quand aucune tâche active)
local function stepAllRenderTasks(dt: number)
	local clampedDt = math.min(dt, 0.05)
	local nowClock = os.clock()

	VFXCore.StepCameraShake(nowClock)
	VFXWeedController.StepWeedHold(nowClock)
	VFXCore.StepRenderJobs(clampedDt, nowClock)

	if next(S.reactiveWeedEntries) ~= nil then
		VFXWeedController.stepReactiveWeeds(nowClock)
	end
end

-- API Publique : nettoie intégralement les connexions Trove et les effets actifs
function VFXManager.Destroy()
	VFXWeedController.DestroyAll()
	for zModel in pairs(table.clone(S.zombieFlashStates)) do
		VFXZombieStatus.restoreZombieFlashColors(zModel)
	end
	table.clear(S.zombieFlashStates)
	for _, job in ipairs(S.activeRenderJobs) do
		if job.onCleanup then
			job.onCleanup()
		end
	end
	table.clear(S.activeRenderJobs)
	S.activeShakeToken += 1
	if S.activeShakeState and S.activeShakeState.hum.Parent then
		S.activeShakeState.hum.CameraOffset = Vector3.zero
	end
	S.activeShakeState = nil
	local player = S.currentContext.LocalPlayer or Players.LocalPlayer
	local char = if player then player.Character else nil
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	if hum then
		hum.CameraOffset = Vector3.zero
	end
	for model in pairs(table.clone(S.socketCleanupConns)) do
		VFXCore.clearModelCaches(model)
	end
	table.clear(S.socketCache)
	table.clear(S.socketCleanupConns)
	table.clear(S.zombieFlashTargetsCache)
	table.clear(S.zombieVisiblePartsCache)
	if S.moduleTrove then
		S.moduleTrove:Destroy()
		S.moduleTrove = nil
	end
	table.clear(S.rateWindowTimestamps)
	table.clear(S.graveyardEntries)
	table.clear(S.harvestGlowEntries)
	table.clear(S.hookedInstances)
	table.clear(S.watchedZombieModels)
	table.clear(S.announcedBossModels)
	table.clear(S.announcedBossArrivalVFX)
	S.graveyardRefreshAcc = 0
	local existing = Workspace:FindFirstChild(VFXCore.VFX_ROOT_NAME)
	if existing then
		existing:Destroy()
	end
	S.vfxRootFolder = nil
end

-- API Publique : initialise l'unique moteur 3D VFX client et l'écouteur `CombatVFXBatch`
function VFXManager.Init(ctx: VFXManagerContext): VFXManagerHandle
	VFXManager.Destroy()

	S.currentContext = ctx or {}
	S.moduleTrove = Trove.new()
	VFXCore.ensureVFXRoot()

	-- Unique connexion RenderStepped centrale pour toutes les animations/effets 60 FPS du module
	S.moduleTrove:Connect(RunService.RenderStepped, stepAllRenderTasks)

	-- Écouteur UNIQUE de `CombatVFXBatch` (UnreliableRemoteEvent <= 95 st, batch 0.06 s)
	local combatVFXRemote = if S.currentContext.Remotes then S.currentContext.Remotes.CombatVFXBatch else nil
	if combatVFXRemote and combatVFXRemote:IsA("BaseRemoteEvent") then
		S.moduleTrove:Connect(combatVFXRemote.OnClientEvent, function(batch: any)
			if type(batch) ~= "table" then
				return
			end
			for _, ev in ipairs(batch) do
				if type(ev) == "table" then
					VFXManager.PlayCombatEvent(ev :: CombatVFXEvent)
				end
			end
		end)
	end

	-- Observateurs de parcelles (projectiles, orbes, cimetières, HarvestReady)
	VFXOrbFlightAndPlotWatchers.AttachPlotsRoot()

	-- Rafraîchissement périodique (~0.75 s) des étincelles de cimetière & lueurs HarvestReady
	S.graveyardRefreshAcc = 0
	S.moduleTrove:Connect(RunService.Heartbeat, function(dt: number)
		S.graveyardRefreshAcc += dt
		if S.graveyardRefreshAcc < 0.75 then
			return
		end
		S.graveyardRefreshAcc = 0
		if #S.graveyardEntries > 0 then
			local hasActiveWave = false
			for _, entry in ipairs(S.graveyardEntries) do
				if entry.plot.Parent and entry.plot:GetAttribute("WaveActive") == true then
					hasActiveWave = true
					break
				end
			end
			if hasActiveWave then
				VFXOrbFlightAndPlotWatchers.refreshAllGraveyardSparks()
			end
		end
		if #S.harvestGlowEntries > 0 then
			VFXOrbFlightAndPlotWatchers.refreshAllHarvestGlows()
		end
	end)

	-- Herbes criardes réactives & anticipation d'arrachage
	VFXWeedController.BindWeedZoneAndPrompts()

	return {
		SetQuality = VFXManager.SetQuality,
		GetQuality = VFXManager.GetQuality,
		GetActiveVFXCount = VFXManager.GetActiveVFXCount,
		PlayImpact = VFXManager.PlayImpact,
		PlayMuzzleFlash = VFXManager.PlayMuzzleFlash,
		PlayCombatEvent = VFXManager.PlayCombatEvent,
		PlayWorldEvent = VFXManager.PlayWorldEvent,
		SpawnOrganOrbFlight = VFXManager.SpawnOrganOrbFlight,
		PlaySprintDust = VFXManager.PlaySprintDust,
		PlayJumpDust = VFXManager.PlayJumpDust,
		Destroy = VFXManager.Destroy,
	}
end

return VFXManager

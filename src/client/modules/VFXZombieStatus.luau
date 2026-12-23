--!strict
--[[
	================================================================================
	VFXZombieStatus.luau — États Élémentaires, Flashs, Mort & Boss 3D des Zombies
	================================================================================
	Rôle dans Brainrot Garden :
	  - Gère les auras d'états élémentaires sur les zombies (Feu, Gel, Acide,
	    Brainrot) via `syncZombieElementStateFX`.
	  - Gère le flash d'impact non destructif (`flashZombieNearPos` /
	    `restoreZombieFlashColors` avec cache de cibles), le shrink-pop de mort
	    (`scheduleZombieDeathShrinkPop` / `playZombieDeathFX`), l'arrivée 3D et
	    l'onde de choc du Boss (`playBossArrival3D` / `playBossShockwaveAndStun`),
	    ainsi que la surveillance `watchZombieModel`.
	================================================================================
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SharedFolder = ReplicatedStorage:WaitForChild("Shared")
local VFXAssets = (require :: any)(SharedFolder:WaitForChild("VFXAssets"))
local VFXConfig = (require :: any)(SharedFolder:WaitForChild("VFXConfig"))
local AudioManager = (require :: any)(script.Parent:WaitForChild("AudioManager"))
local VFXCore = (require :: any)(script.Parent:WaitForChild("VFXCore"))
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

type ZombieFlashTarget = VFXCore.ZombieFlashTarget
type ZombieFlashState = VFXCore.ZombieFlashState

local S = VFXCore.State
local VFXZombieStatus = {}

function VFXZombieStatus.getZombieTorsoAttachPart(zombieModel: Model): BasePart?
	-- Priorité au corps continu M2 (Mesh_Body) puis aux anciens noms de torse
	local torso = zombieModel:FindFirstChild("Mesh_Body")
		or zombieModel:FindFirstChild("Mesh_Torso")
		or zombieModel:FindFirstChild("Torso")
		or zombieModel.PrimaryPart
		or zombieModel:FindFirstChildWhichIsA("BasePart", true)
	if torso and torso:IsA("BasePart") then
		return torso
	end
	return nil
end

function VFXZombieStatus.syncZombieElementStateFX(zombieModel: Model)
	if not zombieModel.Parent then
		return
	end
	local attachPart = VFXZombieStatus.getZombieTorsoAttachPart(zombieModel)
	if not attachPart then
		return
	end
	local withinRange = VFXCore.isWithinDistance(attachPart.Position, VFXConfig.CULL_DISTANCE_STUDS)
	local isBurning = withinRange and zombieModel:GetAttribute("IsBurning") == true
	local isFrozen = withinRange and zombieModel:GetAttribute("IsFrozen") == true

	local burnAtt = attachPart:FindFirstChild("_VFXBurnAtt")
	if isBurning then
		if not burnAtt then
			local att = Instance.new("Attachment")
			att.Name = "_VFXBurnAtt"
			att.Position = Vector3.new(0, 0.5, 0)
			att.Parent = attachPart

			local embers = Instance.new("ParticleEmitter")
			embers.Name = "_VFXBurnFX"
			embers.Color = ColorSequence.new(Color3.fromRGB(255, 240, 168), Color3.fromRGB(255, 105, 40))
			embers.Size = NumberSequence.new(0.42, 0.08)
			embers.Transparency = NumberSequence.new(0.1, 1)
			embers.Lifetime = NumberRange.new(0.28, 0.44)
			embers.Rate = if S.currentQuality == "Leger" then 5 else 9
			embers.Speed = NumberRange.new(1.4, 3.0)
			embers.SpreadAngle = Vector2.new(35, 35)
			embers.EmissionDirection = Enum.NormalId.Top
			embers.LightEmission = 0.85
			VFXCore.applyFlipbookIfAvailable(embers, "CartoonFireBlast")
			embers.Parent = att
		end
	elseif burnAtt then
		burnAtt:Destroy()
	end

	local freezeAtt = attachPart:FindFirstChild("_VFXFreezeAtt")
	if isFrozen then
		if not freezeAtt then
			local att = Instance.new("Attachment")
			att.Name = "_VFXFreezeAtt"
			att.Position = Vector3.new(0, 0.35, 0)
			att.Parent = attachPart

			local frost = Instance.new("ParticleEmitter")
			frost.Name = "_VFXFreezeFX"
			frost.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), Color3.fromRGB(115, 225, 255))
			frost.Size = NumberSequence.new(0.36, 0.06)
			frost.Transparency = NumberSequence.new(0.15, 1)
			frost.Lifetime = NumberRange.new(0.30, 0.50)
			frost.Rate = if S.currentQuality == "Leger" then 4 else 8
			frost.Speed = NumberRange.new(0.4, 1.4)
			frost.SpreadAngle = Vector2.new(60, 60)
			frost.LightEmission = 0.65
			VFXCore.applyFlipbookIfAvailable(frost, "IceShatter")
			frost.Parent = att
		end
	elseif freezeAtt then
		freezeAtt:Destroy()
	end
end

-- Collecte une seule fois les cibles tintables (SurfaceAppearance / BasePart) d'un zombie
function VFXZombieStatus.getOrBuildZombieFlashTargets(zModel: Model): { ZombieFlashTarget }
	local cached = S.zombieFlashTargetsCache[zModel]
	if cached then
		return cached
	end
	local targets: { ZombieFlashTarget } = {}
	for _, desc in ipairs(zModel:GetDescendants()) do
		if desc:IsA("BasePart") and desc.Transparency < 0.9 then
			local n = desc.Name
			if n ~= "Root" and n ~= "RootPart" and n ~= "FrontShield" and string.sub(n, 1, 9) ~= "_Mutation" then
				local sa = desc:FindFirstChildWhichIsA("SurfaceAppearance")
				if sa then
					table.insert(targets, { inst = sa, orig = sa.Color })
				else
					table.insert(targets, { inst = desc, orig = desc.Color })
				end
			end
		end
	end
	S.zombieFlashTargetsCache[zModel] = targets
	if not S.socketCleanupConns[zModel] then
		S.socketCleanupConns[zModel] = zModel.Destroying:Connect(function()
			VFXCore.clearModelCaches(zModel)
		end)
	end
	return targets
end

-- Restaure instantanément les couleurs d'origine (SurfaceAppearance.Color / BasePart.Color) d'un zombie
function VFXZombieStatus.restoreZombieFlashColors(zombieModel: Model)
	local state = S.zombieFlashStates[zombieModel]
	if not state then
		return
	end
	-- Ne jamais annuler la coroutine courante si restoreZombieFlashColors est appelé depuis le timer lui-même
	if state.timerThread and state.timerThread ~= coroutine.running() then
		pcall(task.cancel, state.timerThread)
	end
	state.timerThread = nil
	for _, target in ipairs(state.targets) do
		local inst = target.inst
		if inst.Parent and (inst:IsA("SurfaceAppearance") or inst:IsA("BasePart")) then
			(inst :: any).Color = target.orig
		end
	end
	S.zombieFlashStates[zombieModel] = nil
end

-- Trouve le zombie le plus proche de `worldPos` parmi les modèles surveillés (<= maxDist studs)
function VFXZombieStatus.findNearestZombieModel(worldPos: Vector3, maxDist: number, includeDead: boolean?): Model?
	local bestModel: Model? = nil
	local bestDist = maxDist
	for zModel in pairs(S.watchedZombieModels) do
		if zModel.Parent then
			if includeDead == true or zModel:GetAttribute("IsDead") ~= true then
				local root = zModel.PrimaryPart or zModel:FindFirstChildWhichIsA("BasePart")
				local zPos = if root then root.Position else zModel:GetPivot().Position
				local d = (zPos - worldPos).Magnitude
				if d <= bestDist then
					bestDist = d
					bestModel = zModel
				end
			end
		end
	end
	return bestModel
end

-- Flash teinté court sur SurfaceAppearance.Color (0 Highlight, 0 GetDescendants après le 1er hit)
function VFXZombieStatus.flashZombieNearPos(worldPos: Vector3, tintKind: "Normal" | "Crit" | "Shield")
	local profile = VFXCore.getJuiceProfile()
	local alpha = tonumber(profile.zombieHitFlashAlpha) or 0
	local dur = tonumber(profile.zombieHitFlashSec) or 0
	if alpha <= 0.001 or dur <= 0.001 then
		return
	end

	local zModel = VFXZombieStatus.findNearestZombieModel(worldPos, 4.8, false)
	if not zModel then
		return
	end

	local tintColor: Color3 = VFXConfig.IMPACT_TINT_COLORS[tintKind] or VFXConfig.IMPACT_TINT_COLORS.Normal
	local state = S.zombieFlashStates[zModel]
	if not state then
		state = {
			token = 0,
			targets = VFXZombieStatus.getOrBuildZombieFlashTargets(zModel),
			timerThread = nil,
		}
		S.zombieFlashStates[zModel] = state
	end

	state.token += 1
	local myToken = state.token
	-- Ne jamais annuler la coroutine courante si restoreZombieFlashColors est appelé depuis le timer lui-même
	if state.timerThread and state.timerThread ~= coroutine.running() then
		pcall(task.cancel, state.timerThread)
	end
	state.timerThread = nil

	local clampedAlpha = math.clamp(alpha, 0, 1)
	for _, target in ipairs(state.targets) do
		local inst = target.inst
		if inst.Parent then
			(inst :: any).Color = target.orig:Lerp(tintColor, clampedAlpha)
		end
	end

	state.timerThread = task.delay(dur, function()
		local cur = S.zombieFlashStates[zModel]
		if cur and cur.token == myToken then
			cur.timerThread = nil
			VFXZombieStatus.restoreZombieFlashColors(zModel)
		end
	end)
end

-- Effet d'arrivée 3D du Méga-Zombie Boss (100 % côté client dans watchZombieModel, <= 95 st)
function VFXZombieStatus.playBossArrival3D(bossModel: Model, spawnPos: Vector3)
	if S.announcedBossArrivalVFX[bossModel] then
		return
	end
	if not VFXCore.isWithinDistance(spawnPos, VFXConfig.NETWORK_PROXIMITY_STUDS) then
		return
	end
	if not VFXCore.tryAcquireBudget(true) then
		return
	end
	S.announcedBossArrivalVFX[bossModel] = true

	local profile = VFXCore.getJuiceProfile()
	local purple = Color3.fromRGB(165, 75, 255)
	local gold = Color3.fromRGB(255, 215, 85)
	local groundPos = Vector3.new(spawnPos.X, math.max(1.12, spawnPos.Y - 0.9), spawnPos.Z)

	VFXCore.spawnShockRingMesh(groundPos, purple, 1.5, if profile.mode == "L5" then 12.0 else 9.8, 0.52)
	if profile.mode ~= "A" then
		VFXCore.spawnShockRingMesh(groundPos + Vector3.new(0, 0.05, 0), gold, 1.0, 6.8, 0.42)
		VFXCore.spawnImpactBurstMesh(spawnPos + Vector3.new(0, 0.8, 0), gold, 0.65, 2.2, 0.32)
		VFXCore.spawnCoreFlash(spawnPos + Vector3.new(0, 0.8, 0), gold, 0.75, 2.6, 0.24)
	end

	local _, att = VFXCore.createVFXAnchor("VFXBossArrival", groundPos + Vector3.new(0, 0.4, 0), 0.52)
	local dust = Instance.new("ParticleEmitter")
	dust.Name = "BossArrivalBurst"
	dust.Color = ColorSequence.new(gold, purple)
	dust.Size = NumberSequence.new(VFXCore.scaleSize(0.55), 0.06)
	dust.Transparency = NumberSequence.new(0.08, 1)
	dust.Lifetime = NumberRange.new(0.24, 0.40)
	dust.Speed = NumberRange.new(5, 11)
	dust.SpreadAngle = Vector2.new(130, 130)
	dust.Drag = 3.5
	dust.LightEmission = 0.8
	dust.Enabled = false
	VFXCore.applyFlipbookIfAvailable(dust, "CartoonImpact")
	dust.Parent = att
	dust:Emit(VFXCore.scaleCount(if profile.mode == "A" then 4 else 8))

	local shakeMult = tonumber(profile.bossShakeMult) or 0
	if profile.mode ~= "A" and shakeMult > 0 then
		if type(VFXCore.TriggerPresetShake) == "function" then
			VFXCore.TriggerPresetShake("BossArrival")
		else
			VFXCore.triggerCameraMicroShake(spawnPos, 0.22, 0.38 * shakeMult)
		end
		if ClientUIStore and type(ClientUIStore.SetLastShakePreset) == "function" then
			ClientUIStore.SetLastShakePreset("BossArrival")
		end
	end
end

function VFXZombieStatus.watchZombieModel(zombieInst: Instance, isNewSpawn: boolean?, plotOwnerUserId: number?)
	if not zombieInst:IsA("Model") or not S.moduleTrove or S.watchedZombieModels[zombieInst] then
		return
	end
	S.watchedZombieModels[zombieInst] = true
	VFXZombieStatus.syncZombieElementStateFX(zombieInst)

	-- Audio 3D d'apparition zombie (<= 62 st) ou arrivée Boss (VFX 3D + audio dédupliqué avec BossUI)
	if isNewSpawn then
		local root = zombieInst.PrimaryPart or zombieInst:FindFirstChildWhichIsA("BasePart")
		local spawnPos = if root then root.Position else zombieInst:GetPivot().Position
		local zType = tostring(zombieInst:GetAttribute("ZombieType") or zombieInst.Name or "ZombieBasique")
		local localPlayer = S.currentContext.LocalPlayer or Players.LocalPlayer
		local localUid = if localPlayer then localPlayer.UserId else 0
		if zType == "ZombieBoss" then
			VFXZombieStatus.playBossArrival3D(zombieInst, spawnPos)
			local lastBossAt = if localPlayer then tonumber(localPlayer:GetAttribute("__LastBossArrivalAt")) or 0 else 0
			local isOwnerPlot = (plotOwnerUserId ~= nil and plotOwnerUserId == localUid)
			if not isOwnerPlot and not S.announcedBossModels[zombieInst] and (os.clock() - lastBossAt) >= 2.0 then
				if VFXCore.isWithinDistance(spawnPos, 78) then
					S.announcedBossModels[zombieInst] = true
					AudioManager.PlayZombieEvent("Spawn", "ZombieBoss", spawnPos)
				end
			end
		elseif VFXCore.isWithinDistance(spawnPos, 62) then
			AudioManager.PlayZombieEvent("Spawn", zType, spawnPos)
		end
	end

	-- Toutes les connexions d'état élémentaire et restauration de flash sont rattachées à zombieTrove
	local zombieTrove = S.moduleTrove:Extend()
	zombieTrove:Connect(zombieInst:GetAttributeChangedSignal("IsBurning"), function()
		VFXZombieStatus.syncZombieElementStateFX(zombieInst)
	end)
	zombieTrove:Connect(zombieInst:GetAttributeChangedSignal("IsFrozen"), function()
		VFXZombieStatus.syncZombieElementStateFX(zombieInst)
	end)
	zombieTrove:Connect(zombieInst.Destroying, function()
		VFXZombieStatus.restoreZombieFlashColors(zombieInst)
		VFXCore.clearModelCaches(zombieInst)
		S.watchedZombieModels[zombieInst] = nil
		S.announcedBossModels[zombieInst] = nil
		S.announcedBossArrivalVFX[zombieInst] = nil
		if S.moduleTrove then
			S.moduleTrove:Pop(zombieTrove)
		end
		zombieTrove:Destroy()
	end)
end

function VFXZombieStatus.getZombieVisibleParts(zModel: Model): { BasePart }
	local cached = S.zombieVisiblePartsCache[zModel]
	if cached then
		return cached
	end
	local parts: { BasePart } = {}
	for _, desc in ipairs(zModel:GetDescendants()) do
		if desc:IsA("BasePart") then
			local n = desc.Name
			if n ~= "Root" and n ~= "RootPart" and desc.Transparency < 1 then
				table.insert(parts, desc)
			end
		end
	end
	S.zombieVisiblePartsCache[zModel] = parts
	if not S.socketCleanupConns[zModel] then
		S.socketCleanupConns[zModel] = zModel.Destroying:Connect(function()
			VFXCore.clearModelCaches(zModel)
		end)
	end
	return parts
end

-- Fondu progressif (~0.20 s) via LocalTransparencyModifier + léger enfoncement + micro burst en fin de mort (0 ScaleTo)
function VFXZombieStatus.scheduleZombieDeathShrinkPop(worldPos: Vector3)
	local profile = VFXCore.getJuiceProfile()
	if (tonumber(profile.zombieDeathPopScale) or 0) < 0.8 then
		return
	end
	local zModel = VFXZombieStatus.findNearestZombieModel(worldPos, 5.2, true)
	if not zModel or not zModel.Parent then
		return
	end
	VFXZombieStatus.restoreZombieFlashColors(zModel)
	local parts = VFXZombieStatus.getZombieVisibleParts(zModel)

	local ownerTrove = S.moduleTrove
	task.delay(0.62, function()
		if not zModel.Parent or S.moduleTrove ~= ownerTrove or not ownerTrove then
			return
		end
		local startPivot = zModel:GetPivot()
		local elapsed = 0
		local dur = 0.20
		table.insert(S.activeRenderJobs, {
			step = function(dt: number): boolean
				if not zModel.Parent or S.moduleTrove ~= ownerTrove then
					return false
				end
				elapsed += dt
				local u = math.clamp(elapsed / dur, 0, 1)
				if u >= 0.28 then
					local k = (u - 0.28) / 0.72
					for _, part in ipairs(parts) do
						if part.Parent then
							part.LocalTransparencyModifier = k
						end
					end
					pcall(function()
						zModel:PivotTo(startPivot * CFrame.new(0, -0.55 * k, 0))
					end)
				end
				if u >= 1 then
					local burstPos = startPivot.Position + Vector3.new(0, 0.5, 0)
					if VFXCore.isWithinDistance(burstPos) and VFXCore.tryAcquireBudget(false) then
						local _, popAtt = VFXCore.createVFXAnchor("VFXZombieFadePop", burstPos, 0.30)
						local burst = Instance.new("ParticleEmitter")
						burst.Name = "DeathFadeSparkles"
						burst.Color = ColorSequence.new(Color3.fromRGB(220, 255, 200), Color3.fromRGB(145, 235, 130))
						burst.Size = NumberSequence.new(VFXCore.scaleSize(0.34), 0.04)
						burst.Transparency = NumberSequence.new(0.08, 1)
						burst.Lifetime = NumberRange.new(0.16, 0.28)
						burst.Speed = NumberRange.new(2.5, 6.0)
						burst.SpreadAngle = Vector2.new(140, 140)
						burst.LightEmission = 0.75
						burst.Enabled = false
						VFXCore.applyFlipbookIfAvailable(burst, "SparkleBubble")
						burst.Parent = popAtt
						burst:Emit(VFXCore.scaleCount(4))
					end
					return false
				end
				return true
			end,
			onCleanup = nil,
		})
	end)
end

-- Mort de zombie (Boss purple-or, Trésor pluie dorée, Standard pop vert-gris sans brouillard)
function VFXZombieStatus.playZombieDeathFX(worldPos: Vector3, zombieType: string?)
	local profile = VFXCore.getJuiceProfile()
	local groundPos = Vector3.new(worldPos.X, math.max(1.12, worldPos.Y - 0.85), worldPos.Z)
	VFXZombieStatus.scheduleZombieDeathShrinkPop(worldPos)

	if zombieType == "ZombieBoss" then
		VFXCore.spawnShockRingMesh(groundPos, Color3.fromRGB(165, 75, 255), 1.4, 9.5, 0.52)
		VFXCore.spawnShockRingMesh(groundPos + Vector3.new(0, 0.04, 0), Color3.fromRGB(255, 215, 65), 1.0, 6.8, 0.42)
		VFXCore.spawnImpactBurstMesh(worldPos, Color3.fromRGB(255, 215, 65), 0.75, 2.6, 0.35)
		VFXCore.spawnCoreFlash(
			worldPos,
			Color3.fromRGB(255, 235, 130),
			VFXCore.scaleSize(0.9),
			VFXCore.scaleSize(3.4),
			0.28
		)
		local shakeMult = tonumber(profile.bossShakeMult) or 0
		if shakeMult > 0 then
			if type(VFXCore.TriggerPresetShake) == "function" then
				VFXCore.TriggerPresetShake("Explosion")
			else
				VFXCore.triggerCameraMicroShake(worldPos, 0.22, 0.34 * shakeMult)
			end
			if ClientUIStore and type(ClientUIStore.SetLastShakePreset) == "function" then
				ClientUIStore.SetLastShakePreset("Explosion")
			end
		end
		local _, att = VFXCore.createVFXAnchor("VFXBossDeath", worldPos, 0.60)
		local wave = Instance.new("ParticleEmitter")
		wave.Name = "BossDeathRing"
		wave.Color = ColorSequence.new(Color3.fromRGB(255, 215, 65), Color3.fromRGB(165, 75, 255))
		wave.Size = NumberSequence.new(VFXCore.scaleSize(1.8), VFXCore.scaleSize(5.2))
		wave.Transparency = NumberSequence.new(0.08, 1)
		wave.Lifetime = NumberRange.new(0.30, 0.44)
		wave.Speed = NumberRange.new(0, 0)
		wave.LightEmission = 0.8
		wave.Enabled = false
		VFXCore.applyFlipbookIfAvailable(wave, "ShockRing")
		wave.Parent = att
		wave:Emit(1)

		local goldSparkles = Instance.new("ParticleEmitter")
		goldSparkles.Name = "BossDeathSparkles"
		goldSparkles.Color = ColorSequence.new(Color3.fromRGB(255, 230, 90), Color3.fromRGB(210, 75, 255))
		goldSparkles.Size = NumberSequence.new(VFXCore.scaleSize(0.55), 0)
		goldSparkles.Transparency = NumberSequence.new(0.05, 1)
		goldSparkles.Lifetime = NumberRange.new(0.30, 0.52)
		goldSparkles.Speed = NumberRange.new(5, 12)
		goldSparkles.SpreadAngle = Vector2.new(180, 180)
		goldSparkles.Drag = 3.5
		goldSparkles.LightEmission = 0.85
		goldSparkles.Enabled = false
		VFXCore.applyFlipbookIfAvailable(goldSparkles, "SparkleBubble")
		goldSparkles.Parent = att
		goldSparkles:Emit(VFXCore.scaleCount(10))
	elseif zombieType == "ZombieTresor" then
		VFXCore.spawnShockRingMesh(groundPos, Color3.fromRGB(255, 224, 54), 0.8, 4.6, 0.36)
		VFXCore.spawnCoreFlash(
			worldPos,
			Color3.fromRGB(255, 245, 170),
			VFXCore.scaleSize(0.65),
			VFXCore.scaleSize(2.2),
			0.22
		)
		local _, att = VFXCore.createVFXAnchor("VFXTreasureDeath", worldPos, 0.50)
		local shower = Instance.new("ParticleEmitter")
		shower.Name = "TreasureCoinShower"
		shower.Color = ColorSequence.new(Color3.fromRGB(255, 245, 170), Color3.fromRGB(255, 210, 45))
		shower.Size = NumberSequence.new(VFXCore.scaleSize(0.48), 0.12)
		shower.Transparency = NumberSequence.new(0.04, 1)
		shower.Lifetime = NumberRange.new(0.28, 0.44)
		shower.Speed = NumberRange.new(5, 10)
		shower.SpreadAngle = Vector2.new(75, 75)
		shower.EmissionDirection = Enum.NormalId.Top
		shower.Acceleration = Vector3.new(0, -14, 0)
		shower.LightEmission = 0.85
		shower.Enabled = false
		VFXCore.applyFlipbookIfAvailable(shower, "SparkleBubble")
		shower.Parent = att
		shower:Emit(VFXCore.scaleCount(10))
		if profile.mode ~= "A" and S.currentContext.SpawnFloatingBillboard then
			S.currentContext.SpawnFloatingBillboard(
				worldPos + Vector3.new(0, 1.5, 0),
				"🪙 +$",
				Color3.fromRGB(255, 224, 54),
				19,
				2.0,
				0.72,
				true
			)
		end
	else
		VFXCore.spawnShockRingMesh(groundPos, Color3.fromRGB(145, 235, 130), 0.65, 3.2, 0.28)
		VFXCore.spawnCoreFlash(
			worldPos,
			Color3.fromRGB(210, 245, 195),
			VFXCore.scaleSize(0.45),
			VFXCore.scaleSize(1.5),
			0.16
		)
		local _, att = VFXCore.createVFXAnchor("VFXZombieDeath", worldPos, 0.42)
		local pop = Instance.new("ParticleEmitter")
		pop.Name = "DeathPop"
		pop.Color = ColorSequence.new(Color3.fromRGB(205, 240, 190), Color3.fromRGB(130, 175, 125))
		pop.Size = NumberSequence.new(VFXCore.scaleSize(0.95), VFXCore.scaleSize(1.85))
		pop.Transparency = NumberSequence.new(0.12, 1)
		pop.Lifetime = NumberRange.new(0.18, 0.30)
		pop.Speed = NumberRange.new(0.5, 2.0)
		pop.Rotation = NumberRange.new(0, 360)
		pop.LightEmission = 0.55
		pop.Enabled = false
		VFXCore.applyFlipbookIfAvailable(pop, "CartoonImpact")
		pop.Parent = att
		pop:Emit(VFXCore.scaleCount(if profile.mode == "A" then 2 else 6))

		if profile.mode ~= "A" then
			local spark = Instance.new("ParticleEmitter")
			spark.Name = "DeathSparkleBurst"
			spark.Color = ColorSequence.new(Color3.fromRGB(235, 255, 210), Color3.fromRGB(145, 235, 130))
			spark.Size = NumberSequence.new(VFXCore.scaleSize(0.40), 0.04)
			spark.Transparency = NumberSequence.new(0.06, 1)
			spark.Lifetime = NumberRange.new(0.20, 0.34)
			spark.Speed = NumberRange.new(4, 9)
			spark.SpreadAngle = Vector2.new(150, 150)
			spark.Drag = 4
			spark.LightEmission = 0.8
			spark.Enabled = false
			VFXCore.applyFlipbookIfAvailable(spark, "SparkleBubble")
			spark.Parent = att
			spark:Emit(VFXCore.scaleCount(5))

			if S.currentContext.SpawnFloatingBillboard then
				S.currentContext.SpawnFloatingBillboard(
					worldPos + Vector3.new(0, 1.4, 0),
					"💥 KO!",
					Color3.fromRGB(165, 255, 135),
					16,
					1.6,
					0.62,
					true
				)
			end
		end
	end
end

-- Morsure zombie ("B") ou Épines ("T")

function VFXZombieStatus.playBossShockwaveAndStun(bossPos: Vector3, targetPos: Vector3?, stunDuration: number)
	local profile = VFXCore.getJuiceProfile()
	local purple = Color3.fromRGB(165, 75, 255)
	local magenta = Color3.fromRGB(255, 58, 168)
	local bossGround = Vector3.new(bossPos.X, math.max(1.12, bossPos.Y - 1.1), bossPos.Z)

	VFXCore.spawnShockRingMesh(bossGround, purple, 1.4, if profile.mode == "L5" then 11.4 else 9.6, 0.55)
	VFXCore.spawnShockRingMesh(bossGround + Vector3.new(0, 0.04, 0), magenta, 1.0, 6.8, 0.42)
	VFXCore.spawnImpactBurstMesh(bossPos + Vector3.new(0, 0.5, 0), magenta, 0.5, VFXCore.scaleSize(1.9), 0.30)

	local shakeMult = tonumber(profile.bossShakeMult) or 0
	if shakeMult > 0 then
		if type(VFXCore.TriggerPresetShake) == "function" then
			VFXCore.TriggerPresetShake("BossStomp")
		else
			VFXCore.triggerCameraMicroShake(bossPos, 0.22, 0.40 * shakeMult)
		end
		if ClientUIStore and type(ClientUIStore.SetLastShakePreset) == "function" then
			ClientUIStore.SetLastShakePreset("BossStomp")
		end
	end

	local peakAlpha = tonumber(profile.bossVignettePeakAlpha) or 0
	if peakAlpha > 0 and S.currentContext.ShowBossVignette then
		S.currentContext.ShowBossVignette(VFXConfig.BOSS_VIGNETTE_COLORS.Shockwave, peakAlpha, 0.18)
	end

	local _, bossAtt = VFXCore.createVFXAnchor("VFXBossShockwave", bossGround + Vector3.new(0, 0.35, 0), 0.52)
	local ringFlip = Instance.new("ParticleEmitter")
	ringFlip.Name = "BossShockRingFlipbook"
	ringFlip.Color = ColorSequence.new(magenta, purple)
	ringFlip.Size = NumberSequence.new(VFXCore.scaleSize(2.0), VFXCore.scaleSize(6.4))
	ringFlip.Transparency = NumberSequence.new(0.08, 1)
	ringFlip.Lifetime = NumberRange.new(0.32, 0.44)
	ringFlip.Speed = NumberRange.new(0, 0)
	ringFlip.LightEmission = 0.8
	ringFlip.Enabled = false
	VFXCore.applyFlipbookIfAvailable(ringFlip, "ShockRing")
	ringFlip.Parent = bossAtt
	ringFlip:Emit(1)

	if not targetPos then
		return
	end

	local dur = math.clamp(stunDuration, 0.5, 2.5)
	if S.currentContext.OnBossStunPlant then
		S.currentContext.OnBossStunPlant(targetPos, dur)
	end
	local targetGround = Vector3.new(targetPos.X, math.max(1.12, targetPos.Y + 0.12), targetPos.Z)

	-- Faisceau + anneau voyageur du Boss vers la plante étourdie (0.24 s)
	local beamAnchor = VFXCore.createVFXAnchor("VFXBossWaveTravel", bossGround + Vector3.new(0, 0.28, 0), 0.32)
	local bAtt0 = Instance.new("Attachment")
	bAtt0.WorldPosition = bossGround + Vector3.new(0, 0.35, 0)
	bAtt0.Parent = beamAnchor
	local bAtt1 = Instance.new("Attachment")
	bAtt1.WorldPosition = targetGround + Vector3.new(0, 0.35, 0)
	bAtt1.Parent = beamAnchor
	local waveBeam = Instance.new("Beam")
	waveBeam.Name = "BossShockBeam"
	waveBeam.Attachment0 = bAtt0
	waveBeam.Attachment1 = bAtt1
	waveBeam.FaceCamera = true
	waveBeam.Color = ColorSequence.new(purple, magenta)
	waveBeam.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.15),
		NumberSequenceKeypoint.new(1, 0.35),
	})
	waveBeam.Width0 = 1.6
	waveBeam.Width1 = 1.1
	waveBeam.LightEmission = 0.85
	local energyTex = VFXAssets.Trails.EnergyRibbon
	if type(energyTex) == "string" and energyTex ~= "" then
		waveBeam.Texture = energyTex
		waveBeam.TextureSpeed = 3.5
		waveBeam.TextureLength = 4
	end
	waveBeam.Parent = beamAnchor
	task.delay(0.24, function()
		if waveBeam.Parent then
			waveBeam.Enabled = false
		end
	end)

	VFXCore.spawnShockRingMesh(targetGround, Color3.fromRGB(255, 215, 65), 0.7, 3.8, 0.36)

	-- Couronne de 3 étoiles jaunes 3D qui tournent au-dessus de la plante pendant `dur` (2.0 s)
	local stunAnchor, stunAtt =
		VFXCore.createVFXAnchor("VFXBossStunStars", targetPos + Vector3.new(0, 3.8, 0), dur + 0.12)
	local starParts: { Part } = {}
	local starCount = 3
	for i = 1, starCount do
		local star = Instance.new("Part")
		star.Name = "StunStar_" .. tostring(i)
		star.Material = Enum.Material.Neon
		star.Color = Color3.fromRGB(255, 224, 65)
		star.Size = Vector3.new(0.42, 0.42, 0.42)
		star.Anchored = true
		star.CanCollide = false
		star.CanQuery = false
		star.CanTouch = false
		star.CastShadow = false
		star.Parent = stunAnchor
		table.insert(starParts, star)
	end

	local sparkle = Instance.new("ParticleEmitter")
	sparkle.Name = "StunSparkles"
	sparkle.Color = ColorSequence.new(Color3.fromRGB(255, 245, 160), Color3.fromRGB(255, 215, 65))
	sparkle.Size = NumberSequence.new(0.45, 0.08)
	sparkle.Transparency = NumberSequence.new(0.08, 1)
	sparkle.Lifetime = NumberRange.new(0.35, 0.50)
	sparkle.Rate = if S.currentQuality == "Leger" then 3 else 6
	sparkle.Speed = NumberRange.new(0.5, 1.5)
	sparkle.SpreadAngle = Vector2.new(80, 80)
	sparkle.LightEmission = 0.85
	VFXCore.applyFlipbookIfAvailable(sparkle, "SparkleBubble")
	sparkle.Parent = stunAtt

	local centerPos = stunAnchor.Position
	local startClock = os.clock()
	local ownerTrove = S.moduleTrove
	table.insert(S.activeRenderJobs, {
		step = function(_dt: number, nowClock: number): boolean
			if not stunAnchor.Parent or S.moduleTrove ~= ownerTrove then
				return false
			end
			local elapsed = nowClock - startClock
			if elapsed >= dur then
				if stunAnchor.Parent then
					stunAnchor:Destroy()
				end
				return false
			end
			local baseAngle = elapsed * 4.8
			local fade = if elapsed > (dur - 0.25) then (dur - elapsed) / 0.25 else 1
			local radius = 1.15
			for idx, star in ipairs(starParts) do
				if star.Parent then
					local ang = baseAngle + ((idx - 1) * (math.pi * 2 / starCount))
					local pos = centerPos
						+ Vector3.new(
							math.cos(ang) * radius,
							math.sin(elapsed * 6 + idx) * 0.14,
							math.sin(ang) * radius
						)
					star.CFrame = CFrame.new(pos) * CFrame.Angles(math.rad(45), ang * 1.5, math.rad(45))
					star.Transparency = 1 - math.clamp(fade, 0, 1)
				end
			end
			return true
		end,
		onCleanup = function()
			if stunAnchor.Parent then
				stunAnchor:Destroy()
			end
		end,
	})
end

-- Effet de soin du ZombieInfirmier : anneau vert translucide, Beam Muzzle_Heal -> allié et <= 5 particules "+"

return VFXZombieStatus

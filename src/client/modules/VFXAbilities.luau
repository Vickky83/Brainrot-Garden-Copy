--!strict
--[[
	================================================================================
	VFXAbilities.luau — Capacités Plantes/Zombies (Lots 1–3), Coup de Jus & Labo 3D
	================================================================================
	Rôle dans Brainrot Garden :
	  - Centralise les VFX avancés des 21 plantes et 25 zombies :
	      * soin zombie infirmier (`playZombieHealVFX`), lob catapulte
	        (`playCatapultLobProjectileFX`), saut perchiste (`playParkourVaultFX`),
	      * capacités signatures des plantes (`playPlantAbilityVFX`) et des
	        zombies Lots 2–3 (`playLot23ZombieAbilityVFX`),
	      * aura Coup de Jus 4 s (`playJuiceBoostAuraFX`) et synergies d'organes
	        (`playSynergyVFX`),
	      * cérémonie d'hélice ADN de fusion/greffe au Labo (`playLabFusionFX`).
	================================================================================
]]

local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local SharedFolder = ReplicatedStorage:WaitForChild("Shared")
local VFXAssets = (require :: any)(SharedFolder:WaitForChild("VFXAssets"))
local VFXConfig = (require :: any)(SharedFolder:WaitForChild("VFXConfig"))
local AudioConfig = (require :: any)(SharedFolder:WaitForChild("AudioConfig"))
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

type CombatVFXEvent = VFXCore.CombatVFXEvent

local S = VFXCore.State
local VFXAbilities = {}

function VFXAbilities.playZombieHealVFX(sourcePos: Vector3, targetPos: Vector3)
	if not VFXCore.tryAcquireBudget(false) then
		return
	end

	local healGreen = Color3.fromRGB(85, 240, 125)
	local healCore = Color3.fromRGB(220, 255, 230)
	local preset = VFXCore.getPreset()

	-- 1) Anneau vert translucide sous la cible soignée
	local ringGround = Vector3.new(targetPos.X, math.max(1.12, targetPos.Y - 1.1), targetPos.Z)
	VFXCore.spawnShockRingMesh(ringGround, healGreen, 0.65, 3.2, 0.34)
	VFXCore.spawnCoreFlash(
		targetPos + Vector3.new(0, 0.2, 0),
		healCore,
		VFXCore.scaleSize(0.35),
		VFXCore.scaleSize(1.25),
		0.16
	)

	-- 2) Rayon Beam translucide entre Muzzle_Heal et l'allié soigné (mode Élevé)
	if preset.allowTrails and (targetPos - sourcePos).Magnitude > 0.35 then
		local _, srcAtt = VFXCore.createVFXAnchor("VFXHealSrc", sourcePos, 0.38)
		local _, dstAtt = VFXCore.createVFXAnchor("VFXHealDst", targetPos, 0.38)
		local beam = Instance.new("Beam")
		beam.Name = "InfirmierHealBeam"
		beam.Attachment0 = srcAtt
		beam.Attachment1 = dstAtt
		beam.FaceCamera = true
		beam.LightEmission = 0.80
		beam.Color = ColorSequence.new(healCore, healGreen)
		beam.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.28),
			NumberSequenceKeypoint.new(0.5, 0.16),
			NumberSequenceKeypoint.new(1, 0.30),
		})
		beam.Width0 = 0.28
		beam.Width1 = 0.44
		local beamTex = VFXAssets.Trails and (VFXAssets.Trails.AcidDrip or VFXAssets.Trails.EnergyRibbon)
		if type(beamTex) == "string" and beamTex ~= "" then
			beam.Texture = beamTex
			beam.TextureMode = Enum.TextureMode.Wrap
			beam.TextureLength = 3.0
			beam.TextureSpeed = 2.4
		end
		beam.Parent = srcAtt

		local fadeInfo = TweenInfo.new(0.32, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		TweenService:Create(beam, fadeInfo, { Width0 = 0.02, Width1 = 0.02 }):Play()
		Debris:AddItem(beam, 0.35)
	end

	-- 3) <= 5 éclats verts légers sur le zombie soigné (0 fumée opaque, 0 Highlight)
	local _, popAtt = VFXCore.createVFXAnchor("VFXHealPop", targetPos + Vector3.new(0, 0.4, 0), 0.45)
	local healBurst = Instance.new("ParticleEmitter")
	healBurst.Name = "HealPlusSparkles"
	healBurst.Color = ColorSequence.new(healCore, healGreen)
	healBurst.Size = NumberSequence.new(VFXCore.scaleSize(0.42), 0.05)
	healBurst.Transparency = NumberSequence.new(0.06, 1)
	healBurst.Lifetime = NumberRange.new(0.24, 0.38)
	healBurst.Speed = NumberRange.new(2.2, 4.8)
	healBurst.EmissionDirection = Enum.NormalId.Top
	healBurst.SpreadAngle = Vector2.new(65, 65)
	healBurst.LightEmission = 0.78
	healBurst.Enabled = false
	VFXCore.applyFlipbookIfAvailable(healBurst, "SparkleBubble")
	healBurst.Parent = popAtt
	healBurst:Emit(math.min(5, VFXCore.scaleCount(4)))
end

-- Helper local : masque Equip_VaultPole sur ZombieParkour après saut à la perche
function VFXAbilities.hideVaultPoleLocally(zModel: Model?)
	if not zModel or not zModel.Parent then
		return
	end
	local pole = zModel:FindFirstChild("Equip_VaultPole", true)
	if not pole then
		return
	end
	if pole:IsA("BasePart") then
		pole.LocalTransparencyModifier = 1
	end
	for _, desc in ipairs(pole:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.LocalTransparencyModifier = 1
		end
	end
end

-- Projectile pizza enflammée (#FF6B2B) lancé en cloche par ZombieCatapulte ("ZAB" ab == "Lob")
function VFXAbilities.playCatapultLobProjectileFX(sourcePos: Vector3, targetPos: Vector3, durationSec: number?)
	if not VFXCore.tryAcquireBudget(false) then
		return
	end
	local dur = math.clamp(tonumber(durationSec) or 0.45, 0.20, 0.90)
	local pizzaOrange = Color3.fromRGB(255, 107, 43) -- #FF6B2B
	local pizzaCore = Color3.fromRGB(255, 226, 155)
	local preset = VFXCore.getPreset()

	local box = Instance.new("Part")
	box.Name = "ClientCatapultPizzaBox"
	box.Size = Vector3.new(1.25, 0.26, 1.25)
	box.Material = Enum.Material.SmoothPlastic
	box.Color = pizzaOrange
	box.Anchored = true
	box.CanCollide = false
	box.CanQuery = false
	box.CanTouch = false
	box.CastShadow = false
	box.CFrame = CFrame.new(sourcePos)
	box.Parent = VFXCore.ensureVFXRoot()
	Debris:AddItem(box, dur + 0.15)

	if preset.allowTrails then
		local a0 = Instance.new("Attachment")
		a0.Position = Vector3.new(0, 0.14, 0)
		a0.Parent = box
		local a1 = Instance.new("Attachment")
		a1.Position = Vector3.new(0, -0.14, 0)
		a1.Parent = box
		local tr = Instance.new("Trail")
		tr.Attachment0 = a0
		tr.Attachment1 = a1
		tr.FaceCamera = true
		tr.Lifetime = 0.20
		tr.LightEmission = 0.78
		tr.Color = ColorSequence.new(pizzaCore, pizzaOrange)
		tr.Transparency = NumberSequence.new(0.15, 1)
		tr.WidthScale = NumberSequence.new(1, 0)
		tr.Parent = box
	end

	local startClock = os.clock()
	local ownerTrove = S.moduleTrove
	local lobTrove = if ownerTrove then ownerTrove:Extend() else nil
	if lobTrove then
		lobTrove:Add(box)
	end
	local function cleanupLob()
		if lobTrove then
			if S.moduleTrove == ownerTrove and ownerTrove then
				ownerTrove:Pop(lobTrove)
			end
			lobTrove:Destroy()
			lobTrove = nil
		end
	end
	table.insert(S.activeRenderJobs, {
		step = function(_dt: number, nowClock: number): boolean
			if not box.Parent or S.moduleTrove ~= ownerTrove then
				cleanupLob()
				return false
			end
			local u = math.clamp((nowClock - startClock) / dur, 0, 1)
			local p = sourcePos:Lerp(targetPos, u) + Vector3.new(0, math.sin(u * math.pi) * 5.2, 0)
			box.CFrame = CFrame.new(p) * CFrame.Angles(u * 4.5, u * 6.0, u * 2.5)
			if u >= 1 then
				box:Destroy()
				cleanupLob()
				if VFXCore.isWithinDistance(targetPos) and VFXCore.tryAcquireBudget(false) then
					local landGround = Vector3.new(targetPos.X, math.max(1.12, targetPos.Y - 0.8), targetPos.Z)
					VFXCore.spawnShockRingMesh(landGround, pizzaOrange, 0.60, 3.0, 0.28)
					VFXCore.spawnCoreFlash(targetPos, pizzaCore, VFXCore.scaleSize(0.38), VFXCore.scaleSize(1.30), 0.16)
					local _, popAtt = VFXCore.createVFXAnchor("VFXCatapultLand", targetPos, 0.36)
					local pop = Instance.new("ParticleEmitter")
					pop.Name = "CatapultPizzaSparks"
					pop.Color = ColorSequence.new(pizzaCore, pizzaOrange)
					pop.Size = NumberSequence.new(VFXCore.scaleSize(0.42), 0.05)
					pop.Transparency = NumberSequence.new(0.08, 1)
					pop.Lifetime = NumberRange.new(0.18, 0.30)
					pop.Speed = NumberRange.new(3.5, 7.5)
					pop.SpreadAngle = Vector2.new(90, 90)
					pop.LightEmission = 0.82
					pop.Enabled = false
					VFXCore.applyFlipbookIfAvailable(pop, "CartoonFireBlast")
					pop.Parent = popAtt
					pop:Emit(math.min(4, VFXCore.scaleCount(4)))
				end
				return false
			end
			return true
		end,
		onCleanup = cleanupLob,
	})
end

-- Traînée de saut cyan/jaune du ZombieParkour ("ZAB" ab == "Vault") + masquage Equip_VaultPole
function VFXAbilities.playParkourVaultFX(sourcePos: Vector3, targetPos: Vector3, zModel: Model?, durationSec: number?)
	local dur = math.clamp(tonumber(durationSec) or 0.42, 0.20, 0.80)
	task.delay(dur, function()
		VFXAbilities.hideVaultPoleLocally(zModel)
	end)
	if not VFXCore.tryAcquireBudget(false) then
		return
	end
	local cyan = Color3.fromRGB(80, 235, 255)
	local gold = Color3.fromRGB(255, 224, 65)
	local preset = VFXCore.getPreset()

	if preset.allowTrails and (targetPos - sourcePos).Magnitude > 0.3 then
		local apex = sourcePos:Lerp(targetPos, 0.5) + Vector3.new(0, 3.8, 0)
		local _, attStart = VFXCore.createVFXAnchor("VFXVaultStart", sourcePos + Vector3.new(0, 1.2, 0), 0.36)
		local _, attApex = VFXCore.createVFXAnchor("VFXVaultApex", apex, 0.36)
		local _, attEnd = VFXCore.createVFXAnchor("VFXVaultEnd", targetPos + Vector3.new(0, 1.2, 0), 0.36)
		for idx, pair in ipairs({ { attStart, attApex }, { attApex, attEnd } }) do
			local beam = Instance.new("Beam")
			beam.Name = "ParkourVaultArc_" .. tostring(idx)
			beam.Attachment0 = pair[1]
			beam.Attachment1 = pair[2]
			beam.FaceCamera = true
			beam.LightEmission = 0.82
			beam.Color = ColorSequence.new(cyan, gold)
			beam.Transparency = NumberSequence.new(0.18, 0.45)
			beam.Width0 = 0.24
			beam.Width1 = 0.20
			beam.Parent = pair[1]
			TweenService:Create(beam, TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Width0 = 0.02,
				Width1 = 0.02,
			}):Play()
			Debris:AddItem(beam, 0.30)
		end
	end

	local _, popAtt = VFXCore.createVFXAnchor("VFXVaultSparks", targetPos + Vector3.new(0, 0.8, 0), 0.36)
	local sparks = Instance.new("ParticleEmitter")
	sparks.Name = "ParkourVaultSparks"
	sparks.Color = ColorSequence.new(cyan, gold)
	sparks.Size = NumberSequence.new(VFXCore.scaleSize(0.36), 0.05)
	sparks.Transparency = NumberSequence.new(0.08, 1)
	sparks.Lifetime = NumberRange.new(0.18, 0.30)
	sparks.Speed = NumberRange.new(3.0, 6.5)
	sparks.SpreadAngle = Vector2.new(85, 85)
	sparks.LightEmission = 0.82
	sparks.Enabled = false
	VFXCore.applyFlipbookIfAvailable(sparks, "SparkleBubble")
	sparks.Parent = popAtt
	sparks:Emit(math.min(4, VFXCore.scaleCount(4)))
end

-- Effets capacités plantes Lot 1 ("PAB" / VisualFX "PlantAbility") conformes Charte Juice Niv. 4
function VFXAbilities.playPlantAbilityVFX(
	worldPos: Vector3,
	sp: string,
	ab: string,
	tx: number?,
	ty: number?,
	tz: number?
)
	if not VFXCore.tryAcquireBudget(false) then
		return
	end
	local preset = VFXCore.getPreset()
	local hasTarget = type(tx) == "number" and type(ty) == "number" and type(tz) == "number"
	local targetPos = if hasTarget then Vector3.new(tx :: number, ty :: number, tz :: number) else worldPos

	if sp == "AloeDocteur" or ab == "AloeHeal" or ab == "Heal" then
		local aloeGreen = Color3.fromRGB(95, 227, 161) -- #5FE3A1
		local aloeCore = Color3.fromRGB(220, 255, 236)
		local groundPos = Vector3.new(targetPos.X, math.max(1.12, targetPos.Y - 0.1), targetPos.Z)
		VFXCore.spawnShockRingMesh(groundPos, aloeGreen, 0.65, 3.6, 0.34)
		VFXCore.spawnCoreFlash(
			targetPos + Vector3.new(0, 1.1, 0),
			aloeCore,
			VFXCore.scaleSize(0.35),
			VFXCore.scaleSize(1.25),
			0.16
		)
		if hasTarget and preset.allowTrails and (targetPos - worldPos).Magnitude > 0.35 then
			local _, srcAtt = VFXCore.createVFXAnchor("VFXAloeSrc", worldPos + Vector3.new(0, 1.4, 0), 0.32)
			local _, dstAtt = VFXCore.createVFXAnchor("VFXAloeDst", targetPos + Vector3.new(0, 1.2, 0), 0.32)
			local beam = Instance.new("Beam")
			beam.Name = "AloeHealBeam"
			beam.Attachment0 = srcAtt
			beam.Attachment1 = dstAtt
			beam.FaceCamera = true
			beam.LightEmission = 0.78
			beam.Color = ColorSequence.new(aloeCore, aloeGreen)
			beam.Transparency = NumberSequence.new(0.22, 0.45)
			beam.Width0 = 0.22
			beam.Width1 = 0.32
			beam.Parent = srcAtt
			TweenService:Create(beam, TweenInfo.new(0.26, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Width0 = 0.02,
				Width1 = 0.02,
			}):Play()
			Debris:AddItem(beam, 0.28)
		end
		local _, popAtt = VFXCore.createVFXAnchor("VFXAloeHealPop", targetPos + Vector3.new(0, 1.1, 0), 0.40)
		local burst = Instance.new("ParticleEmitter")
		burst.Name = "AloeHealPlusSparkles"
		burst.Color = ColorSequence.new(aloeCore, aloeGreen)
		burst.Size = NumberSequence.new(VFXCore.scaleSize(0.40), 0.05)
		burst.Transparency = NumberSequence.new(0.08, 1)
		burst.Lifetime = NumberRange.new(0.22, 0.36)
		burst.Speed = NumberRange.new(2.2, 4.8)
		burst.EmissionDirection = Enum.NormalId.Top
		burst.SpreadAngle = Vector2.new(65, 65)
		burst.LightEmission = 0.80
		burst.Enabled = false
		VFXCore.applyFlipbookIfAvailable(burst, "SparkleBubble")
		burst.Parent = popAtt
		burst:Emit(math.min(5, VFXCore.scaleCount(4)))
	elseif sp == "PimentTurbo" or ab == "TurboAura" or ab == "SpeedAura" then
		local turboWarm = Color3.fromRGB(255, 138, 48)
		local turboCore = Color3.fromRGB(255, 240, 175)
		local ringPos = Vector3.new(targetPos.X, math.max(1.12, targetPos.Y - 0.1), targetPos.Z)
		VFXCore.spawnShockRingMesh(ringPos, turboWarm, 0.70, 4.0, 0.36)
		VFXCore.spawnCoreFlash(
			targetPos + Vector3.new(0, 1.1, 0),
			turboCore,
			VFXCore.scaleSize(0.36),
			VFXCore.scaleSize(1.30),
			0.16
		)
		local _, popAtt = VFXCore.createVFXAnchor("VFXPimentAura", targetPos + Vector3.new(0, 1.0, 0), 0.38)
		local burst = Instance.new("ParticleEmitter")
		burst.Name = "PimentTurboAuraSparks"
		burst.Color = ColorSequence.new(turboCore, turboWarm)
		burst.Size = NumberSequence.new(VFXCore.scaleSize(0.38), 0.04)
		burst.Transparency = NumberSequence.new(0.08, 1)
		burst.Lifetime = NumberRange.new(0.18, 0.32)
		burst.Speed = NumberRange.new(3.0, 6.2)
		burst.SpreadAngle = Vector2.new(85, 85)
		burst.LightEmission = 0.85
		burst.Enabled = false
		VFXCore.applyFlipbookIfAvailable(burst, "SparkleBubble")
		burst.Parent = popAtt
		burst:Emit(math.min(5, VFXCore.scaleCount(4)))
	elseif sp == "TrefleStonks" or ab == "Stonks" or ab == "GoldenOrb" then
		local gold = Color3.fromRGB(255, 214, 62) -- #FFD63E
		local goldCore = Color3.fromRGB(255, 250, 200)
		local ringPos = Vector3.new(worldPos.X, math.max(1.12, worldPos.Y - 0.1), worldPos.Z)
		VFXCore.spawnShockRingMesh(ringPos, gold, 0.60, 3.2, 0.32)
		VFXCore.spawnCoreFlash(
			worldPos + Vector3.new(0, 1.3, 0),
			goldCore,
			VFXCore.scaleSize(0.40),
			VFXCore.scaleSize(1.45),
			0.18
		)
		local _, popAtt = VFXCore.createVFXAnchor("VFXTrefleStonks", worldPos + Vector3.new(0, 1.4, 0), 0.42)
		local coins = Instance.new("ParticleEmitter")
		coins.Name = "TrefleCoinSparkles"
		coins.Color = ColorSequence.new(goldCore, gold)
		coins.Size = NumberSequence.new(VFXCore.scaleSize(0.42), 0.05)
		coins.Transparency = NumberSequence.new(0.06, 1)
		coins.Lifetime = NumberRange.new(0.24, 0.38)
		coins.Speed = NumberRange.new(3.0, 6.8)
		coins.EmissionDirection = Enum.NormalId.Top
		coins.SpreadAngle = Vector2.new(85, 85)
		coins.LightEmission = 0.86
		coins.Enabled = false
		VFXCore.applyFlipbookIfAvailable(coins, "SparkleBubble")
		coins.Parent = popAtt
		coins:Emit(math.min(5, VFXCore.scaleCount(5)))
	elseif sp == "BambouSniper" or ab == "Snipe" then
		local cyan = Color3.fromRGB(96, 228, 255)
		local cyanCore = Color3.fromRGB(230, 252, 255)
		VFXCore.spawnCoreFlash(worldPos, cyanCore, VFXCore.scaleSize(0.40), VFXCore.scaleSize(1.40), 0.14)
		if hasTarget and preset.allowTrails and (targetPos - worldPos).Magnitude > 0.3 then
			local _, srcAtt = VFXCore.createVFXAnchor("VFXSnipeSrc", worldPos, 0.24)
			local _, dstAtt = VFXCore.createVFXAnchor("VFXSnipeDst", targetPos, 0.24)
			local beam = Instance.new("Beam")
			beam.Name = "BambouSniperLine"
			beam.Attachment0 = srcAtt
			beam.Attachment1 = dstAtt
			beam.FaceCamera = true
			beam.LightEmission = 0.90
			beam.Color = ColorSequence.new(cyanCore, cyan)
			beam.Transparency = NumberSequence.new(0.12, 0.35)
			beam.Width0 = 0.18
			beam.Width1 = 0.10
			beam.Parent = srcAtt
			TweenService:Create(beam, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Width0 = 0.01,
				Width1 = 0.01,
			}):Play()
			Debris:AddItem(beam, 0.20)
		end
		local _, popAtt = VFXCore.createVFXAnchor("VFXSnipePop", targetPos, 0.32)
		local sparks = Instance.new("ParticleEmitter")
		sparks.Name = "BambouSnipeSparks"
		sparks.Color = ColorSequence.new(cyanCore, cyan)
		sparks.Size = NumberSequence.new(VFXCore.scaleSize(0.34), 0.04)
		sparks.Transparency = NumberSequence.new(0.06, 1)
		sparks.Lifetime = NumberRange.new(0.14, 0.24)
		sparks.Speed = NumberRange.new(3.5, 7.0)
		sparks.SpreadAngle = Vector2.new(75, 75)
		sparks.LightEmission = 0.85
		sparks.Enabled = false
		VFXCore.applyFlipbookIfAvailable(sparks, "IceShatter")
		sparks.Parent = popAtt
		sparks:Emit(math.min(4, VFXCore.scaleCount(4)))
	-- Lots 2 & 3 (10 plantes : Charte Juice Niv. 4, 0 fumée opaque, 0 Highlight)
	elseif sp == "OignonPleureur" or ab == "TearWave" or ab == "Knockback" then
		local tearCyan = Color3.fromRGB(127, 216, 255)
		local tearCore = Color3.fromRGB(232, 250, 255)
		local ringPos = Vector3.new(worldPos.X, math.max(1.12, worldPos.Y - 0.1), worldPos.Z)
		VFXCore.spawnShockRingMesh(ringPos, tearCyan, 0.65, 4.0, 0.32)
		VFXCore.spawnCoreFlash(
			worldPos + Vector3.new(0, 1.2, 0),
			tearCore,
			VFXCore.scaleSize(0.36),
			VFXCore.scaleSize(1.25),
			0.16
		)
		local _, popAtt = VFXCore.createVFXAnchor("VFXOignonTear", worldPos + Vector3.new(0, 1.3, 0), 0.38)
		local drops = Instance.new("ParticleEmitter")
		drops.Name = "OignonTearSparkles"
		drops.Color = ColorSequence.new(tearCore, tearCyan)
		drops.Size = NumberSequence.new(VFXCore.scaleSize(0.38), 0.05)
		drops.Transparency = NumberSequence.new(0.10, 1)
		drops.Lifetime = NumberRange.new(0.20, 0.34)
		drops.Speed = NumberRange.new(2.8, 5.8)
		drops.SpreadAngle = Vector2.new(85, 85)
		drops.LightEmission = 0.78
		drops.Enabled = false
		VFXCore.applyFlipbookIfAvailable(drops, "SparkleBubble")
		drops.Parent = popAtt
		drops:Emit(math.min(5, VFXCore.scaleCount(5)))
	elseif sp == "CitrouilleBunker" or ab == "EmberShield" then
		local ember = Color3.fromRGB(255, 150, 60)
		local emberCore = Color3.fromRGB(255, 235, 185)
		local ringPos = Vector3.new(worldPos.X, math.max(1.12, worldPos.Y - 0.1), worldPos.Z)
		VFXCore.spawnShockRingMesh(ringPos, ember, 0.80, 4.2, 0.34)
		VFXCore.spawnCoreFlash(
			worldPos + Vector3.new(0, 1.2, 0),
			emberCore,
			VFXCore.scaleSize(0.40),
			VFXCore.scaleSize(1.35),
			0.16
		)
		local _, popAtt = VFXCore.createVFXAnchor("VFXCitrouilleShield", worldPos + Vector3.new(0, 1.2, 0), 0.40)
		local embers = Instance.new("ParticleEmitter")
		embers.Name = "CitrouilleEmbers"
		embers.Color = ColorSequence.new(emberCore, ember)
		embers.Size = NumberSequence.new(VFXCore.scaleSize(0.36), 0.04)
		embers.Transparency = NumberSequence.new(0.10, 1)
		embers.Lifetime = NumberRange.new(0.22, 0.36)
		embers.Speed = NumberRange.new(2.2, 4.8)
		embers.EmissionDirection = Enum.NormalId.Top
		embers.SpreadAngle = Vector2.new(70, 70)
		embers.LightEmission = 0.82
		embers.Enabled = false
		VFXCore.applyFlipbookIfAvailable(embers, "SparkleBubble")
		embers.Parent = popAtt
		embers:Emit(math.min(5, VFXCore.scaleCount(5)))
	elseif sp == "DioneeCroqueuse" or ab == "Chomp" then
		local chompCol = Color3.fromRGB(140, 232, 79)
		local chompCore = Color3.fromRGB(255, 130, 160)
		VFXCore.spawnCoreFlash(
			targetPos + Vector3.new(0, 1.1, 0),
			chompCore,
			VFXCore.scaleSize(0.42),
			VFXCore.scaleSize(1.40),
			0.15
		)
		local _, popAtt = VFXCore.createVFXAnchor("VFXDioneeChomp", targetPos + Vector3.new(0, 1.1, 0), 0.34)
		local chompSparks = Instance.new("ParticleEmitter")
		chompSparks.Name = "DioneeChompSparks"
		chompSparks.Color = ColorSequence.new(chompCore, chompCol)
		chompSparks.Size = NumberSequence.new(VFXCore.scaleSize(0.40), 0.05)
		chompSparks.Transparency = NumberSequence.new(0.08, 1)
		chompSparks.Lifetime = NumberRange.new(0.16, 0.28)
		chompSparks.Speed = NumberRange.new(3.5, 7.2)
		chompSparks.SpreadAngle = Vector2.new(90, 90)
		chompSparks.LightEmission = 0.80
		chompSparks.Enabled = false
		VFXCore.applyFlipbookIfAvailable(chompSparks, "CartoonImpact")
		chompSparks.Parent = popAtt
		chompSparks:Emit(math.min(5, VFXCore.scaleCount(5)))
	elseif sp == "MaisPopcorn" or ab == "PopStun" then
		local butterGold = Color3.fromRGB(255, 224, 85)
		local butterCore = Color3.fromRGB(255, 252, 215)
		local ringPos = Vector3.new(targetPos.X, math.max(1.12, targetPos.Y - 0.1), targetPos.Z)
		VFXCore.spawnShockRingMesh(ringPos, butterGold, 0.55, 3.4, 0.28)
		VFXCore.spawnCoreFlash(
			targetPos + Vector3.new(0, 1.1, 0),
			butterCore,
			VFXCore.scaleSize(0.42),
			VFXCore.scaleSize(1.45),
			0.16
		)
		local _, popAtt = VFXCore.createVFXAnchor("VFXMaisPop", targetPos + Vector3.new(0, 1.1, 0), 0.36)
		local popSparks = Instance.new("ParticleEmitter")
		popSparks.Name = "PopcornStunSparks"
		popSparks.Color = ColorSequence.new(butterCore, butterGold)
		popSparks.Size = NumberSequence.new(VFXCore.scaleSize(0.40), 0.04)
		popSparks.Transparency = NumberSequence.new(0.06, 1)
		popSparks.Lifetime = NumberRange.new(0.18, 0.30)
		popSparks.Speed = NumberRange.new(3.2, 6.8)
		popSparks.SpreadAngle = Vector2.new(95, 95)
		popSparks.LightEmission = 0.85
		popSparks.Enabled = false
		VFXCore.applyFlipbookIfAvailable(popSparks, "CartoonImpact")
		popSparks.Parent = popAtt
		popSparks:Emit(math.min(5, VFXCore.scaleCount(5)))
	elseif sp == "OrchideeAimant" or ab == "Magnet" or ab == "MagnetArc" then
		local magCol = Color3.fromRGB(232, 92, 255)
		local magCore = Color3.fromRGB(255, 225, 255)
		VFXCore.spawnCoreFlash(
			targetPos + Vector3.new(0, 1.1, 0),
			magCore,
			VFXCore.scaleSize(0.35),
			VFXCore.scaleSize(1.25),
			0.16
		)
		if hasTarget and preset.allowTrails and (targetPos - worldPos).Magnitude > 0.3 then
			local _, srcAtt = VFXCore.createVFXAnchor("VFXMagnetSrc", worldPos + Vector3.new(0, 1.6, 0), 0.28)
			local _, dstAtt = VFXCore.createVFXAnchor("VFXMagnetDst", targetPos + Vector3.new(0, 1.0, 0), 0.28)
			local beam = Instance.new("Beam")
			beam.Name = "OrchideeMagnetArc"
			beam.Attachment0 = srcAtt
			beam.Attachment1 = dstAtt
			beam.FaceCamera = true
			beam.LightEmission = 0.85
			beam.Color = ColorSequence.new(magCore, magCol)
			beam.Transparency = NumberSequence.new(0.18, 0.38)
			beam.Width0 = 0.22
			beam.Width1 = 0.30
			beam.Parent = srcAtt
			TweenService:Create(beam, TweenInfo.new(0.24, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Width0 = 0.02,
				Width1 = 0.02,
			}):Play()
			Debris:AddItem(beam, 0.26)
		end
		local _, popAtt = VFXCore.createVFXAnchor("VFXMagnetPop", targetPos + Vector3.new(0, 1.0, 0), 0.34)
		local sparks = Instance.new("ParticleEmitter")
		sparks.Name = "OrchideeMagnetSparks"
		sparks.Color = ColorSequence.new(magCore, magCol)
		sparks.Size = NumberSequence.new(VFXCore.scaleSize(0.36), 0.04)
		sparks.Transparency = NumberSequence.new(0.08, 1)
		sparks.Lifetime = NumberRange.new(0.18, 0.30)
		sparks.Speed = NumberRange.new(2.8, 5.6)
		sparks.SpreadAngle = Vector2.new(85, 85)
		sparks.LightEmission = 0.84
		sparks.Enabled = false
		VFXCore.applyFlipbookIfAvailable(sparks, "SparkleBubble")
		sparks.Parent = popAtt
		sparks:Emit(math.min(4, VFXCore.scaleCount(4)))
	elseif sp == "AnanasBass" or ab == "SonicWave" or ab == "SonicRing" then
		local sonicCyan = Color3.fromRGB(78, 234, 255)
		local sonicCore = Color3.fromRGB(228, 253, 255)
		local ringPos = Vector3.new(worldPos.X, math.max(1.12, worldPos.Y - 0.1), worldPos.Z)
		VFXCore.spawnShockRingMesh(ringPos, sonicCyan, 0.90, 6.8, 0.38)
		VFXCore.spawnCoreFlash(
			worldPos + Vector3.new(0, 1.3, 0),
			sonicCore,
			VFXCore.scaleSize(0.45),
			VFXCore.scaleSize(1.55),
			0.16
		)
		local _, popAtt = VFXCore.createVFXAnchor("VFXAnanasSonic", worldPos + Vector3.new(0, 1.3, 0), 0.38)
		local pulses = Instance.new("ParticleEmitter")
		pulses.Name = "AnanasSonicPulses"
		pulses.Color = ColorSequence.new(sonicCore, sonicCyan)
		pulses.Size = NumberSequence.new(VFXCore.scaleSize(0.44), 0.05)
		pulses.Transparency = NumberSequence.new(0.12, 1)
		pulses.Lifetime = NumberRange.new(0.20, 0.34)
		pulses.Speed = NumberRange.new(4.0, 8.2)
		pulses.SpreadAngle = Vector2.new(85, 85)
		pulses.LightEmission = 0.84
		pulses.Enabled = false
		VFXCore.applyFlipbookIfAvailable(pulses, "IceShatter")
		pulses.Parent = popAtt
		pulses:Emit(math.min(5, VFXCore.scaleCount(5)))
	elseif sp == "LotusCristal" or ab == "CrystalAmp" or ab == "AmpRing" then
		local crystalCol = Color3.fromRGB(178, 150, 255)
		local crystalCore = Color3.fromRGB(242, 235, 255)
		local ringPos = Vector3.new(worldPos.X, math.max(1.12, worldPos.Y - 0.1), worldPos.Z)
		VFXCore.spawnShockRingMesh(ringPos, crystalCol, 0.75, 4.4, 0.34)
		VFXCore.spawnCoreFlash(
			worldPos + Vector3.new(0, 1.2, 0),
			crystalCore,
			VFXCore.scaleSize(0.38),
			VFXCore.scaleSize(1.35),
			0.16
		)
		local _, popAtt = VFXCore.createVFXAnchor("VFXLotusAmp", worldPos + Vector3.new(0, 1.2, 0), 0.38)
		local shards = Instance.new("ParticleEmitter")
		shards.Name = "LotusPrismSparks"
		shards.Color = ColorSequence.new(crystalCore, crystalCol)
		shards.Size = NumberSequence.new(VFXCore.scaleSize(0.38), 0.04)
		shards.Transparency = NumberSequence.new(0.10, 1)
		shards.Lifetime = NumberRange.new(0.20, 0.34)
		shards.Speed = NumberRange.new(2.5, 5.5)
		shards.SpreadAngle = Vector2.new(85, 85)
		shards.LightEmission = 0.82
		shards.Enabled = false
		VFXCore.applyFlipbookIfAvailable(shards, "IceShatter")
		shards.Parent = popAtt
		shards:Emit(math.min(5, VFXCore.scaleCount(5)))
	elseif sp == "BananeGlissade" or ab == "BananaPuddle" or ab == "Slip" then
		local bananaCol = Color3.fromRGB(255, 228, 77)
		local puddlePos = Vector3.new(targetPos.X, math.max(1.06, targetPos.Y - 0.85), targetPos.Z)
		local puddle = Instance.new("Part")
		puddle.Name = "ClientBananaPuddle"
		puddle.Shape = Enum.PartType.Cylinder
		puddle.Size = Vector3.new(0.12, 3.2, 3.2)
		puddle.Material = Enum.Material.SmoothPlastic
		puddle.Color = bananaCol
		puddle.Transparency = 0.42
		puddle.Anchored = true
		puddle.CanCollide = false
		puddle.CanQuery = false
		puddle.CanTouch = false
		puddle.CastShadow = false
		puddle.CFrame = CFrame.new(puddlePos) * CFrame.Angles(0, 0, math.rad(90))
		puddle.Parent = VFXCore.ensureVFXRoot()
		TweenService:Create(puddle, TweenInfo.new(1.5, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			Transparency = 1,
		}):Play()
		Debris:AddItem(puddle, 1.55)

		local _, popAtt = VFXCore.createVFXAnchor("VFXBananaSlip", targetPos + Vector3.new(0, 0.5, 0), 0.36)
		local slipSparks = Instance.new("ParticleEmitter")
		slipSparks.Name = "BananaSlipSparks"
		slipSparks.Color = ColorSequence.new(Color3.fromRGB(255, 250, 205), bananaCol)
		slipSparks.Size = NumberSequence.new(VFXCore.scaleSize(0.34), 0.04)
		slipSparks.Transparency = NumberSequence.new(0.12, 1)
		slipSparks.Lifetime = NumberRange.new(0.18, 0.30)
		slipSparks.Speed = NumberRange.new(2.5, 5.2)
		slipSparks.SpreadAngle = Vector2.new(85, 85)
		slipSparks.LightEmission = 0.72
		slipSparks.Enabled = false
		VFXCore.applyFlipbookIfAvailable(slipSparks, "SparkleBubble")
		slipSparks.Parent = popAtt
		slipSparks:Emit(math.min(4, VFXCore.scaleCount(4)))
	elseif sp == "RafflesiaToxique" or ab == "ToxicBreath" or ab == "Breath" then
		-- Souffle toxique court et STRICTEMENT translucide (jamais opaque)
		local toxCol = Color3.fromRGB(158, 255, 69)
		local toxCore = Color3.fromRGB(235, 255, 195)
		local ringPos = Vector3.new(worldPos.X, math.max(1.12, worldPos.Y - 0.1), worldPos.Z)
		VFXCore.spawnShockRingMesh(ringPos, toxCol, 0.70, 3.8, 0.30)
		local _, popAtt = VFXCore.createVFXAnchor("VFXRafflesiaBreath", worldPos + Vector3.new(1.1, 1.2, 0), 0.36)
		local breath = Instance.new("ParticleEmitter")
		breath.Name = "RafflesiaToxicBreath"
		breath.Color = ColorSequence.new(toxCore, toxCol)
		breath.Size = NumberSequence.new(VFXCore.scaleSize(0.46), VFXCore.scaleSize(0.85))
		breath.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.42),
			NumberSequenceKeypoint.new(0.6, 0.65),
			NumberSequenceKeypoint.new(1, 1),
		})
		breath.Lifetime = NumberRange.new(0.20, 0.32)
		breath.Speed = NumberRange.new(3.5, 6.8)
		breath.EmissionDirection = Enum.NormalId.Right
		breath.SpreadAngle = Vector2.new(35, 35)
		breath.LightEmission = 0.65
		breath.Enabled = false
		VFXCore.applyFlipbookIfAvailable(breath, "AcidSplash")
		breath.Parent = popAtt
		breath:Emit(math.min(5, VFXCore.scaleCount(5)))
	elseif sp == "DragonfruitOmega" or ab == "OmegaBurst" or ab == "Omega" then
		local omegaCol = Color3.fromRGB(255, 59, 141)
		local omegaCore = Color3.fromRGB(255, 232, 180)
		local ringPos = Vector3.new(targetPos.X, math.max(1.12, targetPos.Y - 0.1), targetPos.Z)
		VFXCore.spawnShockRingMesh(ringPos, omegaCol, 0.85, 4.8, 0.36)
		VFXCore.spawnCoreFlash(
			targetPos + Vector3.new(0, 1.1, 0),
			omegaCore,
			VFXCore.scaleSize(0.48),
			VFXCore.scaleSize(1.65),
			0.18
		)
		VFXCore.spawnImpactBurstMesh(targetPos + Vector3.new(0, 1.1, 0), omegaCol, 0.45, VFXCore.scaleSize(1.65), 0.24)
		local _, popAtt = VFXCore.createVFXAnchor("VFXDragonfruitOmega", targetPos + Vector3.new(0, 1.2, 0), 0.40)
		local burst = Instance.new("ParticleEmitter")
		burst.Name = "OmegaBurstSparks"
		burst.Color = ColorSequence.new(omegaCore, omegaCol)
		burst.Size = NumberSequence.new(VFXCore.scaleSize(0.44), 0.05)
		burst.Transparency = NumberSequence.new(0.08, 1)
		burst.Lifetime = NumberRange.new(0.20, 0.34)
		burst.Speed = NumberRange.new(4.0, 8.2)
		burst.SpreadAngle = Vector2.new(110, 110)
		burst.LightEmission = 0.85
		burst.Enabled = false
		VFXCore.applyFlipbookIfAvailable(burst, "CartoonFireBlast")
		burst.Parent = popAtt
		burst:Emit(math.min(5, VFXCore.scaleCount(5)))
	end
end

-- Effets capacités zombies Lots 2 & 3 ("ZAB") conformes Charte Juice Niv. 4 (0 fumée opaque, 0 Highlight)
function VFXAbilities.playLot23ZombieAbilityVFX(
	ab: string,
	sourcePos: Vector3,
	targetPos: Vector3,
	zModel: Model?,
	durationSec: number?
)
	local preset = VFXCore.getPreset()
	local nowClock = os.clock()
	local function playAbilityAudioDeduped(soundKey: string, zTypeFallback: string, posRef: Vector3, isBoss: boolean?)
		if (nowClock - S.lastZombieAbilityAudioClock) < 0.12 then
			return
		end
		S.lastZombieAbilityAudioClock = nowClock
		if AudioConfig.GetSound(soundKey) then
			AudioManager.Play3D(soundKey, posRef, {
				attenuationCurve = if isBoss then "Boss80" else "Plot60",
				priority = if isBoss then 4 else 3,
			})
		else
			AudioManager.PlayZombieEvent("capacite_speciale", zTypeFallback, posRef)
		end
	end

	if ab == "Ram" or ab == "RamCharge" then
		VFXCore.triggerZombieAnimSafe(zModel, "ZRamCharge")
		playAbilityAudioDeduped("Zombie_BelierCharge", "ZombieBelier", sourcePos, false)
		if not VFXCore.tryAcquireBudget(false) then
			return
		end
		local ramCol = Color3.fromRGB(255, 158, 68)
		local groundPos = Vector3.new(targetPos.X, math.max(1.12, targetPos.Y - 0.8), targetPos.Z)
		VFXCore.spawnShockRingMesh(groundPos, ramCol, 0.70, 3.6, 0.30)
		VFXCore.spawnCoreFlash(
			targetPos,
			Color3.fromRGB(255, 235, 195),
			VFXCore.scaleSize(0.36),
			VFXCore.scaleSize(1.25),
			0.16
		)
		local _, popAtt = VFXCore.createVFXAnchor("VFXBelierRam", groundPos + Vector3.new(0, 0.4, 0), 0.36)
		local dust = Instance.new("ParticleEmitter")
		dust.Name = "BelierRamDust"
		dust.Color = ColorSequence.new(Color3.fromRGB(235, 210, 175), ramCol)
		dust.Size = NumberSequence.new(VFXCore.scaleSize(0.38), 0.05)
		dust.Transparency = NumberSequence.new(0.25, 1)
		dust.Lifetime = NumberRange.new(0.18, 0.30)
		dust.Speed = NumberRange.new(2.5, 5.5)
		dust.SpreadAngle = Vector2.new(80, 80)
		dust.Enabled = false
		VFXCore.applyFlipbookIfAvailable(dust, "CartoonImpact")
		dust.Parent = popAtt
		dust:Emit(math.min(4, VFXCore.scaleCount(4)))
	elseif ab == "Clang" then
		playAbilityAudioDeduped("Zombie_ChefMetalClang", "ZombieChefMetal", sourcePos, false)
		if not VFXCore.tryAcquireBudget(false) then
			return
		end
		VFXCore.spawnCoreFlash(
			sourcePos,
			Color3.fromRGB(235, 245, 255),
			VFXCore.scaleSize(0.32),
			VFXCore.scaleSize(1.05),
			0.14
		)
		local _, popAtt = VFXCore.createVFXAnchor("VFXChefClang", sourcePos, 0.30)
		local sparks = Instance.new("ParticleEmitter")
		sparks.Name = "ChefClangSparks"
		sparks.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(165, 215, 255))
		sparks.Size = NumberSequence.new(VFXCore.scaleSize(0.28), 0.04)
		sparks.Transparency = NumberSequence.new(0.10, 1)
		sparks.Lifetime = NumberRange.new(0.14, 0.24)
		sparks.Speed = NumberRange.new(3.5, 7.0)
		sparks.SpreadAngle = Vector2.new(90, 90)
		sparks.LightEmission = 0.85
		sparks.Enabled = false
		sparks.Parent = popAtt
		sparks:Emit(math.min(4, VFXCore.scaleCount(4)))
	elseif ab == "ToxicSplash" or ab == "BarrelSplash" then
		VFXCore.triggerZombieAnimSafe(zModel, "ZSpecialCast")
		playAbilityAudioDeduped("Zombie_BarilToxSplash", "ZombieBarilTox", sourcePos, false)
		if not VFXCore.tryAcquireBudget(false) then
			return
		end
		local lime = Color3.fromRGB(166, 255, 56)
		local groundPos = Vector3.new(targetPos.X, math.max(1.12, targetPos.Y - 0.8), targetPos.Z)
		VFXCore.spawnShockRingMesh(groundPos, lime, 0.80, 4.4, 0.34)
		VFXCore.spawnCoreFlash(
			targetPos,
			Color3.fromRGB(235, 255, 195),
			VFXCore.scaleSize(0.40),
			VFXCore.scaleSize(1.35),
			0.16
		)
		local _, popAtt = VFXCore.createVFXAnchor("VFXBarilToxSplash", targetPos, 0.38)
		local splash = Instance.new("ParticleEmitter")
		splash.Name = "BarilToxDrops"
		splash.Color = ColorSequence.new(Color3.fromRGB(235, 255, 195), lime)
		splash.Size = NumberSequence.new(VFXCore.scaleSize(0.40), 0.05)
		splash.Transparency = NumberSequence.new(0.20, 1)
		splash.Lifetime = NumberRange.new(0.20, 0.34)
		splash.Speed = NumberRange.new(3.5, 7.0)
		splash.SpreadAngle = Vector2.new(90, 90)
		splash.LightEmission = 0.72
		splash.Enabled = false
		VFXCore.applyFlipbookIfAvailable(splash, "AcidSplash")
		splash.Parent = popAtt
		splash:Emit(math.min(5, VFXCore.scaleCount(5)))
	elseif ab == "CryoFreeze" or ab == "Freeze" then
		VFXCore.triggerZombieAnimSafe(zModel, "ZSpecialCast")
		playAbilityAudioDeduped("Zombie_CryoFreeze", "ZombieCryo", sourcePos, false)
		if not VFXCore.tryAcquireBudget(false) then
			return
		end
		local ice = Color3.fromRGB(106, 230, 255)
		local groundPos = Vector3.new(targetPos.X, math.max(1.12, targetPos.Y - 0.8), targetPos.Z)
		VFXCore.spawnShockRingMesh(groundPos, ice, 0.80, 4.2, 0.34)
		VFXCore.spawnCoreFlash(
			targetPos,
			Color3.fromRGB(232, 253, 255),
			VFXCore.scaleSize(0.38),
			VFXCore.scaleSize(1.35),
			0.16
		)
		local _, popAtt = VFXCore.createVFXAnchor("VFXCryoFreeze", targetPos, 0.38)
		local shards = Instance.new("ParticleEmitter")
		shards.Name = "CryoIceShards"
		shards.Color = ColorSequence.new(Color3.fromRGB(232, 253, 255), ice)
		shards.Size = NumberSequence.new(VFXCore.scaleSize(0.38), 0.05)
		shards.Transparency = NumberSequence.new(0.12, 1)
		shards.Lifetime = NumberRange.new(0.20, 0.32)
		shards.Speed = NumberRange.new(3.0, 6.2)
		shards.SpreadAngle = Vector2.new(90, 90)
		shards.LightEmission = 0.78
		shards.Enabled = false
		VFXCore.applyFlipbookIfAvailable(shards, "IceShatter")
		shards.Parent = popAtt
		shards:Emit(math.min(5, VFXCore.scaleCount(5)))
	elseif ab == "Skid" or ab == "Dash" then
		playAbilityAudioDeduped("Zombie_RollerDash", "ZombieRoller", sourcePos, false)
		if not VFXCore.tryAcquireBudget(false) then
			return
		end
		local _, popAtt = VFXCore.createVFXAnchor("VFXRollerSkid", sourcePos, 0.32)
		local skid = Instance.new("ParticleEmitter")
		skid.Name = "RollerSkidSparks"
		skid.Color = ColorSequence.new(Color3.fromRGB(255, 220, 95), Color3.fromRGB(95, 230, 255))
		skid.Size = NumberSequence.new(VFXCore.scaleSize(0.30), 0.04)
		skid.Transparency = NumberSequence.new(0.12, 1)
		skid.Lifetime = NumberRange.new(0.14, 0.24)
		skid.Speed = NumberRange.new(3.0, 6.0)
		skid.SpreadAngle = Vector2.new(75, 75)
		skid.LightEmission = 0.80
		skid.Enabled = false
		skid.Parent = popAtt
		skid:Emit(math.min(4, VFXCore.scaleCount(4)))
	elseif ab == "Vacuum" or ab == "AspiCash" then
		VFXCore.triggerZombieAnimSafe(zModel, "ZSpecialCast")
		playAbilityAudioDeduped("Zombie_AspiCashVac", "ZombieAspiCash", sourcePos, false)
		if not VFXCore.tryAcquireBudget(false) then
			return
		end
		local gold = Color3.fromRGB(255, 216, 89)
		local cyan = Color3.fromRGB(106, 230, 255)
		if preset.allowTrails and (targetPos - sourcePos).Magnitude > 0.35 then
			local _, srcAtt = VFXCore.createVFXAnchor("VFXAspiSrc", targetPos, 0.30)
			local _, dstAtt = VFXCore.createVFXAnchor("VFXAspiDst", sourcePos, 0.30)
			local beam = Instance.new("Beam")
			beam.Name = "AspiCashVacuumArc"
			beam.Attachment0 = srcAtt
			beam.Attachment1 = dstAtt
			beam.FaceCamera = true
			beam.LightEmission = 0.78
			beam.Color = ColorSequence.new(gold, cyan)
			beam.Transparency = NumberSequence.new(0.22, 0.45)
			beam.Width0 = 0.28
			beam.Width1 = 0.14
			beam.Parent = srcAtt
			TweenService:Create(beam, TweenInfo.new(0.26, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Width0 = 0.02,
				Width1 = 0.02,
			}):Play()
			Debris:AddItem(beam, 0.28)
		end
		local _, popAtt = VFXCore.createVFXAnchor("VFXAspiCoinPop", targetPos, 0.34)
		local sparks = Instance.new("ParticleEmitter")
		sparks.Name = "AspiCoinSparks"
		sparks.Color = ColorSequence.new(Color3.fromRGB(255, 250, 200), gold)
		sparks.Size = NumberSequence.new(VFXCore.scaleSize(0.36), 0.04)
		sparks.Transparency = NumberSequence.new(0.10, 1)
		sparks.Lifetime = NumberRange.new(0.18, 0.28)
		sparks.Speed = NumberRange.new(2.2, 4.8)
		sparks.SpreadAngle = Vector2.new(80, 80)
		sparks.LightEmission = 0.80
		sparks.Enabled = false
		VFXCore.applyFlipbookIfAvailable(sparks, "SparkleBubble")
		sparks.Parent = popAtt
		sparks:Emit(math.min(4, VFXCore.scaleCount(4)))
	elseif ab == "Hype" or ab == "March" then
		VFXCore.triggerZombieAnimSafe(zModel, "ZSpecialCast")
		playAbilityAudioDeduped("Zombie_TambourMarch", "ZombieTambour", sourcePos, false)
		if not VFXCore.tryAcquireBudget(false) then
			return
		end
		local hypeCol = Color3.fromRGB(255, 184, 56)
		local groundPos = Vector3.new(sourcePos.X, math.max(1.12, sourcePos.Y - 0.8), sourcePos.Z)
		VFXCore.spawnShockRingMesh(groundPos, hypeCol, 0.80, 4.8, 0.36)
		local _, popAtt = VFXCore.createVFXAnchor("VFXTambourHype", sourcePos, 0.36)
		local sparks = Instance.new("ParticleEmitter")
		sparks.Name = "TambourHypeSparks"
		sparks.Color = ColorSequence.new(Color3.fromRGB(255, 244, 180), hypeCol)
		sparks.Size = NumberSequence.new(VFXCore.scaleSize(0.38), 0.04)
		sparks.Transparency = NumberSequence.new(0.10, 1)
		sparks.Lifetime = NumberRange.new(0.18, 0.30)
		sparks.Speed = NumberRange.new(3.0, 6.0)
		sparks.SpreadAngle = Vector2.new(85, 85)
		sparks.LightEmission = 0.82
		sparks.Enabled = false
		VFXCore.applyFlipbookIfAvailable(sparks, "SparkleBubble")
		sparks.Parent = popAtt
		sparks:Emit(math.min(5, VFXCore.scaleCount(5)))
	elseif ab == "Swarm" or ab == "Buzz" then
		VFXCore.triggerZombieAnimSafe(zModel, "ZSpecialCast")
		playAbilityAudioDeduped("Zombie_RucheBuzz", "ZombieRuche", sourcePos, false)
		if not VFXCore.tryAcquireBudget(false) then
			return
		end
		local beeGold = Color3.fromRGB(255, 210, 64)
		local groundPos = Vector3.new(sourcePos.X, math.max(1.12, sourcePos.Y - 0.8), sourcePos.Z)
		VFXCore.spawnShockRingMesh(groundPos, beeGold, 0.60, 3.0, 0.28)
		local _, popAtt = VFXCore.createVFXAnchor("VFXRucheBuzz", sourcePos, 0.38)
		local drones = Instance.new("ParticleEmitter")
		drones.Name = "RucheDroneBuzz"
		drones.Color = ColorSequence.new(beeGold, Color3.fromRGB(60, 50, 25))
		drones.Size = NumberSequence.new(VFXCore.scaleSize(0.32), 0.05)
		drones.Transparency = NumberSequence.new(0.10, 1)
		drones.Lifetime = NumberRange.new(0.22, 0.36)
		drones.Speed = NumberRange.new(3.5, 7.0)
		drones.SpreadAngle = Vector2.new(105, 105)
		drones.LightEmission = 0.72
		drones.Enabled = false
		VFXCore.applyFlipbookIfAvailable(drones, "SparkleBubble")
		drones.Parent = popAtt
		drones:Emit(math.min(5, VFXCore.scaleCount(5)))
	elseif ab == "Reflect" or ab == "Mirror" then
		VFXCore.triggerZombieAnimSafe(zModel, "ZSpecialCast")
		playAbilityAudioDeduped("Zombie_MiroirSparkle", "ZombieMiroir", sourcePos, false)
		if not VFXCore.tryAcquireBudget(false) then
			return
		end
		local silverCyan = Color3.fromRGB(205, 245, 255)
		VFXCore.spawnCoreFlash(sourcePos, Color3.new(1, 1, 1), VFXCore.scaleSize(0.45), VFXCore.scaleSize(1.55), 0.16)
		local _, popAtt = VFXCore.createVFXAnchor("VFXMiroirReflect", sourcePos, 0.34)
		local glints = Instance.new("ParticleEmitter")
		glints.Name = "MiroirDiscoGlints"
		glints.Color = ColorSequence.new(Color3.new(1, 1, 1), silverCyan)
		glints.Size = NumberSequence.new(VFXCore.scaleSize(0.38), 0.04)
		glints.Transparency = NumberSequence.new(0.06, 1)
		glints.Lifetime = NumberRange.new(0.16, 0.28)
		glints.Speed = NumberRange.new(3.5, 7.2)
		glints.SpreadAngle = Vector2.new(100, 100)
		glints.LightEmission = 0.90
		glints.Enabled = false
		VFXCore.applyFlipbookIfAvailable(glints, "IceShatter")
		glints.Parent = popAtt
		glints:Emit(math.min(5, VFXCore.scaleCount(5)))
	elseif ab == "Smoke" or ab == "SmokePuff" then
		VFXCore.triggerZombieAnimSafe(zModel, "ZSpecialCast")
		playAbilityAudioDeduped("Zombie_FumeePoof", "ZombieFumee", sourcePos, false)
		if not VFXCore.tryAcquireBudget(false) then
			return
		end
		-- Pouf ninja STRICTEMENT translucide (Transparency >= 0.48, 0 brouillard opaque)
		local smokeCol = Color3.fromRGB(168, 150, 210)
		local groundPos = Vector3.new(sourcePos.X, math.max(1.12, sourcePos.Y - 0.8), sourcePos.Z)
		VFXCore.spawnShockRingMesh(groundPos, smokeCol, 0.65, 3.2, 0.28)
		local _, popAtt = VFXCore.createVFXAnchor("VFXFumeePuff", sourcePos, 0.36)
		local puff = Instance.new("ParticleEmitter")
		puff.Name = "FumeeNinjaPuff"
		puff.Color = ColorSequence.new(Color3.fromRGB(220, 212, 240), smokeCol)
		puff.Size = NumberSequence.new(VFXCore.scaleSize(0.45), VFXCore.scaleSize(0.85))
		puff.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.48),
			NumberSequenceKeypoint.new(0.65, 0.72),
			NumberSequenceKeypoint.new(1, 1),
		})
		puff.Lifetime = NumberRange.new(0.20, 0.34)
		puff.Speed = NumberRange.new(2.2, 4.8)
		puff.SpreadAngle = Vector2.new(90, 90)
		puff.LightEmission = 0.35
		puff.Enabled = false
		VFXCore.applyFlipbookIfAvailable(puff, "SparkleBubble")
		puff.Parent = popAtt
		puff:Emit(math.min(5, VFXCore.scaleCount(5)))
	elseif ab == "Split" or ab == "Pop" then
		VFXCore.triggerZombieAnimSafe(zModel, "ZSpecialCast")
		playAbilityAudioDeduped("Zombie_GigognePop", "ZombieGigogne", sourcePos, false)
		if not VFXCore.tryAcquireBudget(false) then
			return
		end
		local popPink = Color3.fromRGB(255, 156, 230)
		VFXCore.spawnCoreFlash(
			sourcePos,
			Color3.fromRGB(255, 235, 250),
			VFXCore.scaleSize(0.40),
			VFXCore.scaleSize(1.40),
			0.16
		)
		VFXCore.spawnSimpleBurstRing(sourcePos, popPink, 0.6, 3.4, 0.30)
		local _, popAtt = VFXCore.createVFXAnchor("VFXGigognePop", sourcePos, 0.36)
		local pop = Instance.new("ParticleEmitter")
		pop.Name = "GigogneSplitSparkles"
		pop.Color = ColorSequence.new(Color3.fromRGB(255, 235, 250), popPink)
		pop.Size = NumberSequence.new(VFXCore.scaleSize(0.38), 0.04)
		pop.Transparency = NumberSequence.new(0.08, 1)
		pop.Lifetime = NumberRange.new(0.18, 0.30)
		pop.Speed = NumberRange.new(3.5, 6.8)
		pop.SpreadAngle = Vector2.new(110, 110)
		pop.LightEmission = 0.80
		pop.Enabled = false
		VFXCore.applyFlipbookIfAvailable(pop, "SparkleBubble")
		pop.Parent = popAtt
		pop:Emit(math.min(5, VFXCore.scaleCount(5)))
	elseif ab == "SlamDrill" or ab == "Slam" then
		VFXCore.triggerZombieAnimSafe(zModel, "ZSlamDrill")
		playAbilityAudioDeduped("Zombie_TitanChantierSlam", "ZombieTitanChantier", sourcePos, true)
		if not VFXCore.tryAcquireBudget(true) then
			return
		end
		local titanAmber = Color3.fromRGB(255, 140, 42)
		local groundPos = Vector3.new(targetPos.X, math.max(1.12, targetPos.Y - 0.8), targetPos.Z)
		VFXCore.spawnShockRingMesh(groundPos, titanAmber, 1.2, 7.6, 0.45)
		VFXCore.spawnCoreFlash(
			groundPos + Vector3.new(0, 0.6, 0),
			Color3.fromRGB(255, 232, 175),
			VFXCore.scaleSize(0.55),
			VFXCore.scaleSize(2.0),
			0.20
		)
		local _, popAtt = VFXCore.createVFXAnchor("VFXTitanSlam", groundPos + Vector3.new(0, 0.6, 0), 0.42)
		local debris = Instance.new("ParticleEmitter")
		debris.Name = "TitanDrillSparks"
		debris.Color = ColorSequence.new(Color3.fromRGB(255, 232, 175), titanAmber)
		debris.Size = NumberSequence.new(VFXCore.scaleSize(0.46), 0.05)
		debris.Transparency = NumberSequence.new(0.12, 1)
		debris.Lifetime = NumberRange.new(0.22, 0.36)
		debris.Speed = NumberRange.new(4.5, 9.5)
		debris.EmissionDirection = Enum.NormalId.Top
		debris.SpreadAngle = Vector2.new(85, 85)
		debris.LightEmission = 0.78
		debris.Enabled = false
		VFXCore.applyFlipbookIfAvailable(debris, "CartoonImpact")
		debris.Parent = popAtt
		debris:Emit(math.min(5, VFXCore.scaleCount(5)))
		-- Vignette douce coupée strictement en Qualité Léger
		if S.currentQuality ~= "Leger" and S.currentContext.ShowBossVignette then
			local durV = math.clamp(tonumber(durationSec) or 0.22, 0.14, 0.35)
			S.currentContext.ShowBossVignette(titanAmber, 0.20, durV)
		end
	end
end

-- Aura Coup de Jus / Survoltage 4 s ("JB") conforme Charte Juice Niv. 4 :
-- anneau sol + étincelles non opaques teintées par l'élément, 0 flash plein écran, 0 Highlight
function VFXAbilities.playJuiceBoostAuraFX(worldPos: Vector3, ev: CombatVFXEvent)
	local dur = math.clamp(tonumber(ev.dur) or 4.0, 0.5, 6.0)
	local plantModel = if typeof(ev.m) == "Instance" and ev.m:IsA("Model")
		then ev.m
		elseif typeof(ev.pModel) == "Instance" and ev.pModel:IsA("Model") then ev.pModel
		else nil
	VFXCore.triggerPlantJuiceAnimSafe(worldPos, plantModel, dur)

	if AudioConfig.GetSound("Juice_Activate") then
		AudioManager.Play3D("Juice_Activate", worldPos)
	elseif AudioConfig.GetSound("Plant_Fertilize") then
		AudioManager.Play3D("Plant_Fertilize", worldPos)
	end

	if not VFXCore.tryAcquireBudget(true) then
		return
	end

	local style = VFXCore.resolveElementStyle(ev.e, ev.sp, ev.c)
	local auraColor = if ev.e and ev.e ~= "Neutre" then style.primary else Color3.fromRGB(255, 218, 72)
	local auraCore = Color3.fromRGB(255, 250, 210)
	local preset = VFXCore.getPreset()

	-- 1) Anneau d'activation au sol + micro pop central (0 flash plein écran, 0 Highlight)
	local groundPos = Vector3.new(worldPos.X, math.max(1.12, worldPos.Y - 0.1), worldPos.Z)
	VFXCore.spawnShockRingMesh(groundPos, auraColor, 0.85, 4.8, 0.38)
	VFXCore.spawnCoreFlash(
		worldPos + Vector3.new(0, 1.3, 0),
		auraCore,
		VFXCore.scaleSize(0.40),
		VFXCore.scaleSize(1.65),
		0.18
	)

	-- 2) Émetteur d'étincelles non opaques pendant 4.0 s autour de la plante survoltée
	local _, auraAtt = VFXCore.createVFXAnchor("VFXJuiceBoostAura", worldPos + Vector3.new(0, 1.35, 0), dur + 0.45)
	local aura = Instance.new("ParticleEmitter")
	aura.Name = "JuiceBoostSparkles"
	aura.Color = ColorSequence.new(auraCore, auraColor)
	aura.Size = NumberSequence.new(VFXCore.scaleSize(0.40), 0.05)
	aura.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.18),
		NumberSequenceKeypoint.new(0.7, 0.42),
		NumberSequenceKeypoint.new(1, 1),
	})
	aura.Lifetime = NumberRange.new(0.32, 0.54)
	aura.Rate = if preset.allowAmbientCategoryParticles then 9 else 4
	aura.Speed = NumberRange.new(1.8, 4.4)
	aura.EmissionDirection = Enum.NormalId.Top
	aura.SpreadAngle = Vector2.new(60, 60)
	aura.LightEmission = 0.82
	VFXCore.applyFlipbookIfAvailable(aura, "SparkleBubble")
	aura.Parent = auraAtt
	aura:Emit(math.min(6, VFXCore.scaleCount(5)))

	task.delay(math.max(0.1, dur - 0.2), function()
		if aura.Parent then
			aura.Enabled = false
		end
	end)
end

-- Effet Synergie d'organes ("SYN") : arc prisme cyan AimantCristal ou flash synergie sobre
function VFXAbilities.playSynergyVFX(worldPos: Vector3, ev: CombatVFXEvent)
	if not VFXCore.tryAcquireBudget(false) then
		return
	end
	local preset = VFXCore.getPreset()
	local style = VFXCore.resolveElementStyle(ev.e, ev.sp, ev.c)
	local prismColor = if typeof(ev.c) == "Color3"
		then ev.c :: Color3
		elseif ev.e and ev.e ~= "Neutre" then style.primary
		else Color3.fromRGB(92, 232, 255)
	local prismCore = Color3.fromRGB(232, 253, 255)

	local hasTarget = type(ev.tx) == "number" and type(ev.ty) == "number" and type(ev.tz) == "number"
	if hasTarget then
		local targetPos = Vector3.new(ev.tx :: number, ev.ty :: number, ev.tz :: number)
		VFXCore.spawnCoreFlash(worldPos, prismCore, VFXCore.scaleSize(0.30), VFXCore.scaleSize(1.05), 0.14)
		VFXCore.spawnCoreFlash(targetPos, prismCore, VFXCore.scaleSize(0.35), VFXCore.scaleSize(1.25), 0.16)

		if preset.allowTrails and (targetPos - worldPos).Magnitude > 0.25 then
			local _, srcAtt = VFXCore.createVFXAnchor("VFXSynSrc", worldPos, 0.30)
			local _, dstAtt = VFXCore.createVFXAnchor("VFXSynDst", targetPos, 0.30)
			local beam = Instance.new("Beam")
			beam.Name = "SynergyPrismBeam"
			beam.Attachment0 = srcAtt
			beam.Attachment1 = dstAtt
			beam.FaceCamera = true
			beam.LightEmission = 0.85
			beam.Color = ColorSequence.new(prismCore, prismColor)
			beam.Transparency = NumberSequence.new(0.18, 0.35)
			beam.Width0 = 0.22
			beam.Width1 = 0.32
			local beamTex = VFXAssets.Trails and (VFXAssets.Trails.EnergyRibbon or VFXAssets.Trails.CleanStreak)
			if type(beamTex) == "string" and beamTex ~= "" then
				beam.Texture = beamTex
				beam.TextureMode = Enum.TextureMode.Stretch
			end
			beam.Parent = srcAtt
			TweenService:Create(beam, TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Width0 = 0.02,
				Width1 = 0.02,
			}):Play()
			Debris:AddItem(beam, 0.24)
		end

		local _, popAtt = VFXCore.createVFXAnchor("VFXSynPop", targetPos, 0.36)
		local burst = Instance.new("ParticleEmitter")
		burst.Name = "SynergyPrismBurst"
		burst.Color = ColorSequence.new(prismCore, prismColor)
		burst.Size = NumberSequence.new(VFXCore.scaleSize(0.38), 0.04)
		burst.Transparency = NumberSequence.new(0.08, 1)
		burst.Lifetime = NumberRange.new(0.16, 0.28)
		burst.Speed = NumberRange.new(3.0, 6.5)
		burst.SpreadAngle = Vector2.new(90, 90)
		burst.LightEmission = 0.82
		burst.Enabled = false
		VFXCore.applyFlipbookIfAvailable(burst, "IceShatter")
		burst.Parent = popAtt
		burst:Emit(math.min(5, VFXCore.scaleCount(4)))
	else
		VFXCore.spawnCoreFlash(worldPos, prismCore, VFXCore.scaleSize(0.38), VFXCore.scaleSize(1.35), 0.16)
		local _, popAtt = VFXCore.createVFXAnchor("VFXSynPop", worldPos, 0.36)
		local burst = Instance.new("ParticleEmitter")
		burst.Name = "SynergyBurst"
		burst.Color = ColorSequence.new(prismCore, prismColor)
		burst.Size = NumberSequence.new(VFXCore.scaleSize(0.40), 0.04)
		burst.Transparency = NumberSequence.new(0.08, 1)
		burst.Lifetime = NumberRange.new(0.18, 0.32)
		burst.Speed = NumberRange.new(2.5, 5.5)
		burst.SpreadAngle = Vector2.new(85, 85)
		burst.LightEmission = 0.80
		burst.Enabled = false
		VFXCore.applyFlipbookIfAvailable(burst, "SparkleBubble")
		burst.Parent = popAtt
		burst:Emit(math.min(5, VFXCore.scaleCount(4)))
	end
end

-- API Publique : exécute un événement micro-batché issu de `CombatVFXBatch`

function VFXAbilities.resolveLabFusionPosition(): Vector3?
	local refPos = VFXCore.getReferencePosition()
	local bestPos: Vector3? = nil
	local bestDist = math.huge

	local function considerInstance(inst: Instance?)
		if not inst then
			return
		end
		local pos: Vector3? = if inst:IsA("Model")
			then inst:GetPivot().Position
			elseif inst:IsA("BasePart") then inst.Position
			else nil
		if not pos then
			return
		end
		if refPos then
			local d = (pos - refPos).Magnitude
			if d < bestDist then
				bestDist = d
				bestPos = pos
			end
		elseif not bestPos then
			bestPos = pos
		end
	end

	local gw = Workspace:FindFirstChild("GameWorld")
	local hub = if gw then gw:FindFirstChild("Hub") else nil
	if hub then
		considerInstance(hub:FindFirstChild("GeneticsMachine"))
	end
	local plots = if gw then gw:FindFirstChild("Plots") else nil
	if plots then
		for _, plotModel in ipairs(plots:GetChildren()) do
			local env = plotModel:FindFirstChild("Environment")
			if env then
				local porch = env:FindFirstChild("PorchMachine")
				if porch then
					local blenderShell = porch:FindFirstChild("BlenderShell")
					local meshPorch = (if blenderShell then blenderShell:FindFirstChild("Mesh_PorchMachine") else nil)
						or porch:FindFirstChild("Mesh_PorchMachine", true)
					considerInstance(meshPorch or porch)
				end
			end
		end
	end

	if bestPos and (not refPos or bestDist <= VFXConfig.CULL_DISTANCE_STUDS) then
		return bestPos
	end
	return refPos
end

-- Effet Labo ADN (`LabFusion`) : double hélice rotative + spirale cyan/magenta + explosion dorée si Recette Secrète
function VFXAbilities.playLabFusionFX(worldPos: Vector3, data: { [string]: any })
	local cyan = Color3.fromRGB(39, 215, 255)
	local magenta = Color3.fromRGB(255, 58, 168)
	local gold = Color3.fromRGB(255, 224, 54)
	local isSecret = data.isSecretRecipe == true
	local duration = if isSecret then 1.05 else 0.85
	local centerPos = worldPos + Vector3.new(0, 3.2, 0)

	VFXCore.spawnShockRingMesh(
		Vector3.new(worldPos.X, math.max(1.12, worldPos.Y + 0.12), worldPos.Z),
		cyan,
		0.9,
		5.2,
		0.45
	)
	VFXCore.spawnCoreFlash(centerPos, if isSecret then gold else magenta, 0.7, if isSecret then 3.2 else 2.2, 0.28)

	-- Hélice ADN 3D low-poly (`VFXMesh_DNAHelix`) rotative et montante
	local helixTemplate = VFXAssets.GetMeshTemplate(VFXAssets.MeshNames.DNAHelix)
	local helixPart: BasePart
	if helixTemplate then
		local cloned = helixTemplate:Clone()
		cloned.Name = "VFXLabDNAHelix"
		cloned.Color = if isSecret then gold else cyan
		cloned.Material = Enum.Material.Neon
		cloned.Transparency = 0.08
		cloned.Anchored = true
		cloned.CanCollide = false
		cloned.CanQuery = false
		cloned.CanTouch = false
		cloned.CastShadow = false
		cloned.Size = helixTemplate.Size * 0.72
		cloned.CFrame = CFrame.new(centerPos)
		helixPart = cloned
	else
		local fallback = Instance.new("Part")
		fallback.Name = "VFXLabDNAHelixFallback"
		fallback.Shape = Enum.PartType.Cylinder
		fallback.Material = Enum.Material.Neon
		fallback.Color = cyan
		fallback.Transparency = 0.1
		fallback.Anchored = true
		fallback.CanCollide = false
		fallback.CanQuery = false
		fallback.CanTouch = false
		fallback.CastShadow = false
		fallback.Size = Vector3.new(3.6, 1.4, 1.4)
		fallback.CFrame = CFrame.new(centerPos) * CFrame.Angles(0, 0, math.rad(90))
		helixPart = fallback
	end
	helixPart.Parent = VFXCore.ensureVFXRoot()
	Debris:AddItem(helixPart, duration + 0.1)

	local baseHelixSize = helixPart.Size
	local startClock = os.clock()
	local ownerTrove = S.moduleTrove
	table.insert(S.activeRenderJobs, {
		step = function(_dt: number, nowClock: number): boolean
			if not helixPart.Parent or S.moduleTrove ~= ownerTrove then
				return false
			end
			local elapsed = nowClock - startClock
			if elapsed >= duration then
				if helixPart.Parent then
					helixPart:Destroy()
				end
				return false
			end
			local u = elapsed / duration
			local rise = u * 1.4
			local sc = 0.75 + 0.45 * math.sin(u * math.pi)
			helixPart.Size = baseHelixSize * sc
			helixPart.CFrame = CFrame.new(centerPos + Vector3.new(0, rise, 0)) * CFrame.Angles(0, elapsed * 6.2, 0)
			helixPart.Transparency = if u > 0.65 then (u - 0.65) / 0.35 else 0.08
			return true
		end,
		onCleanup = function()
			if helixPart.Parent then
				helixPart:Destroy()
			end
		end,
	})

	-- Double spirale d'étincelles cyan (#27D7FF) & magenta (#FF3AA8)
	local _, att = VFXCore.createVFXAnchor("VFXLabFusionSparkles", centerPos, duration + 0.1)
	local spiralCyan = Instance.new("ParticleEmitter")
	spiralCyan.Name = "LabSpiralCyan"
	spiralCyan.Color = ColorSequence.new(Color3.new(1, 1, 1), cyan)
	spiralCyan.Size = NumberSequence.new(0.45, 0.06)
	spiralCyan.Transparency = NumberSequence.new(0.05, 1)
	spiralCyan.Lifetime = NumberRange.new(0.35, 0.58)
	spiralCyan.Speed = NumberRange.new(4, 9)
	spiralCyan.SpreadAngle = Vector2.new(130, 130)
	spiralCyan.Drag = 3.5
	spiralCyan.LightEmission = 0.85
	spiralCyan.Enabled = false
	VFXCore.applyFlipbookIfAvailable(spiralCyan, "SparkleBubble")
	spiralCyan.Parent = att
	spiralCyan:Emit(VFXCore.scaleCount(8))

	local spiralMag = Instance.new("ParticleEmitter")
	spiralMag.Name = "LabSpiralMagenta"
	spiralMag.Color = ColorSequence.new(Color3.new(1, 1, 1), magenta)
	spiralMag.Size = NumberSequence.new(0.45, 0.06)
	spiralMag.Transparency = NumberSequence.new(0.05, 1)
	spiralMag.Lifetime = NumberRange.new(0.35, 0.58)
	spiralMag.Speed = NumberRange.new(4, 9)
	spiralMag.SpreadAngle = Vector2.new(130, 130)
	spiralMag.Drag = 3.5
	spiralMag.LightEmission = 0.85
	spiralMag.Enabled = false
	VFXCore.applyFlipbookIfAvailable(spiralMag, "SparkleBubble")
	spiralMag.Parent = att
	spiralMag:Emit(VFXCore.scaleCount(8))

	if isSecret then
		-- Explosion dorée Recette Secrète (#FFE036)
		VFXCore.spawnShockRingMesh(
			Vector3.new(worldPos.X, math.max(1.14, worldPos.Y + 0.16), worldPos.Z),
			gold,
			1.2,
			7.8,
			0.55
		)
		VFXCore.spawnImpactBurstMesh(centerPos, gold, 0.65, 2.4, 0.35)
		if type(VFXCore.TriggerPresetShake) == "function" then
			VFXCore.TriggerPresetShake("Explosion")
		else
			VFXCore.triggerCameraMicroShake(centerPos, 0.20, 0.32)
		end
		if ClientUIStore and type(ClientUIStore.SetLastShakePreset) == "function" then
			ClientUIStore.SetLastShakePreset("Explosion")
		end

		local goldBurst = Instance.new("ParticleEmitter")
		goldBurst.Name = "SecretRecipeGoldBurst"
		goldBurst.Color = ColorSequence.new(Color3.fromRGB(255, 248, 180), gold)
		goldBurst.Size = NumberSequence.new(0.68, 0.08)
		goldBurst.Transparency = NumberSequence.new(0.04, 1)
		goldBurst.Lifetime = NumberRange.new(0.40, 0.72)
		goldBurst.Speed = NumberRange.new(7, 15)
		goldBurst.SpreadAngle = Vector2.new(180, 180)
		goldBurst.Drag = 3.2
		goldBurst.LightEmission = 0.9
		goldBurst.Enabled = false
		VFXCore.applyFlipbookIfAvailable(goldBurst, "SparkleBubble")
		goldBurst.Parent = att
		goldBurst:Emit(VFXCore.scaleCount(14))
	end
end

-- Helpers Paniquille : lecture/restauration exacte à 0.0000 st du pivot et des bras feuilles

return VFXAbilities

--!strict
--[[
	================================================================================
	VFXCore.luau — Noyau Partagé du Moteur VFX 3D Client (État, Caches & Primitives)
	================================================================================
	Rôle dans Brainrot Garden :
	  - Centralise l'état runtime unique du moteur VFX (`VFXCore.State`) partagé
	    entre les 6 sous-modules client (qualité, Trove, dossiers Workspace,
	    budgets par seconde, caches sockets/zombies, liste des tâches RenderStepped).
	  - Fournit les 5 garde-fous de performance mobile / 20 parcelles :
	      1. Distance Culling > 90 studs autour du joueur (`isWithinDistance`).
	      2. Préréglages qualité `"Eleve" | "Leger"` (`getPreset`, `scaleCount`, `scaleSize`).
	      3. Rate-limiter glissant 1 s avec voie prioritaire (`tryAcquireBudget`).
	      4. Caches sockets & modèles nettoyés automatiquement (`clearModelCaches`).
	      5. Primitives 3D réutilisables (`createVFXAnchor`, `spawnShockRingMesh`,
	         `spawnImpactBurstMesh`, `spawnCoreFlash`, `spawnSimpleBurstRing`,
	         `spawnAcidGroundPuddle`, `triggerCameraMicroShake`).
	================================================================================
]]

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local SharedFolder = ReplicatedStorage:WaitForChild("Shared")
local VFXAssets = (require :: any)(SharedFolder:WaitForChild("VFXAssets"))
local VFXConfig = (require :: any)(SharedFolder:WaitForChild("VFXConfig"))
local JuiceConfig = (require :: any)(SharedFolder:WaitForChild("JuiceConfig"))

-- Chargement protégé de RbxCameraShaker (secousses Perlin fluides) et PetSimMenuTheme (Effets réduits)
local PackagesFolder = SharedFolder:FindFirstChild("Packages")
local CameraShaker: any = nil
if PackagesFolder then
	local shakerMod = PackagesFolder:FindFirstChild("CameraShaker")
	if shakerMod then
		local ok, loaded = pcall(require, shakerMod)
		if ok then
			CameraShaker = loaded
		end
	end
end
local PetSimMenuThemeRef: any = nil
do
	local themeMod = script.Parent:FindFirstChild("PetSimMenuTheme")
	if themeMod and themeMod:IsA("ModuleScript") then
		local ok, loaded = pcall(require, themeMod)
		if ok then
			PetSimMenuThemeRef = loaded
		end
	end
end

export type VFXQuality = "Eleve" | "Leger"

export type CombatVFXEvent = {
	k: string?,
	t: string?,
	ab: string?,
	p: Vector3?,
	x: number?,
	y: number?,
	tx: number?,
	ty: number?,
	tz: number?,
	zModel: Model?,
	m: Model?,
	pModel: Model?,
	dur: number?,
	syn: string?,
	c: Color3?,
	e: string?,
	sp: string?,
	b: boolean?,
	r: number?,
	z: (string | number)?,
	d: number?,
}

export type VFXManagerContext = {
	LocalPlayer: Player?,
	Remotes: { [string]: any }?,
	SpawnFloatingBillboard: ((
		worldPos: Vector3,
		text: string,
		textColor: Color3,
		textSize: number,
		riseHeight: number,
		duration: number,
		bounce: boolean
	) -> ())?,
	SpawnDamageNumber: ((worldPos: Vector3, amount: number, kind: string, element: string?) -> ())?,
	ShowBossVignette: ((color: Color3, peakAlpha: number, durationSec: number) -> ())?,
	OnOrbHudCollect: ((kind: "Cash" | "Organ", amount: number, worldPos: Vector3) -> ())?,
	OnBossStunPlant: ((targetPos: Vector3, durationSec: number) -> ())?,
}

export type ZombieFlashTarget = {
	inst: SurfaceAppearance | BasePart,
	orig: Color3,
}

export type ZombieFlashState = {
	token: number,
	targets: { ZombieFlashTarget },
	timerThread: thread?,
}

export type CachedSocketTarget = Attachment | BasePart | false

export type CameraShakeState = {
	token: number,
	hum: Humanoid,
	startClock: number,
	durationSec: number,
	intensity: number,
}

export type RenderJob = {
	step: (dt: number, nowClock: number) -> boolean,
	onCleanup: (() -> ())?,
}

export type WeedClonePartEntry = {
	part: BasePart,
	baseSize: Vector3,
	baseRelPos: Vector3,
	baseRelRot: CFrame,
	fileMesh: SpecialMesh?,
	baseMeshScale: Vector3?,
}

export type ActiveWeedHoldState = {
	prompt: ProximityPrompt,
	target: Instance,
	savedPivot: CFrame,
	holdStart: number,
	holdDuration: number,
	promptAncestryConn: RBXScriptConnection?,
	targetAncestryConn: RBXScriptConnection?,
	hiddenByPull: boolean,
}

export type ReactiveWeedEntry = {
	model: Instance,
	weedType: string,
	basePivot: CFrame,
	seed: number,
	isReacting: boolean,
	partA: BasePart?,
	partB: BasePart?,
	partARel: CFrame?,
	partBRel: CFrame?,
}

local VFXCore = {}

VFXCore.VFX_ROOT_NAME = "__ClientVFX"
local VFX_ROOT_NAME = VFXCore.VFX_ROOT_NAME

local MUZZLE_ATTACHMENT_NAMES = { "Muzzle", "MuzzleAttachment", "Canon", "ShootPoint", "Mouth" }
local MUZZLE_PART_NAMES = { "Muzzle", "Canon", "Barrel", "Head" }

-- État partagé unique entre tous les sous-modules VFX client
local S = {
	moduleTrove = nil :: any,
	currentQuality = VFXConfig.DEFAULT_QUALITY :: VFXQuality,
	currentContext = {} :: VFXManagerContext,
	vfxRootFolder = nil :: Folder?,
	rateWindowTimestamps = {} :: { number },
	lastDustClock = 0,
	lastHealAudioClock = 0,
	lastZombieAbilityAudioClock = 0,
	lastWeedScreamAudioClock = 0,
	activeShakeToken = 0,
	activeShakeState = nil :: CameraShakeState?,
	activeRenderJobs = {} :: { RenderJob },
	graveyardEntries = {} :: { { plot: Instance, emitter: ParticleEmitter, pos: Vector3 } },
	harvestGlowEntries = {} :: { { plant: Model, emitter: ParticleEmitter, light: PointLight, pos: Vector3 } },
	reactiveWeedEntries = {} :: { [Instance]: ReactiveWeedEntry },
	reactiveWeedConns = {} :: { [Instance]: RBXScriptConnection },
	hookedInstances = {} :: { [Instance]: boolean },
	watchedZombieModels = {} :: { [Model]: boolean },
	announcedBossModels = {} :: { [Model]: boolean },
	announcedBossArrivalVFX = {} :: { [Model]: boolean },
	zombieFlashStates = {} :: { [Model]: ZombieFlashState },
	zombieFlashTargetsCache = {} :: { [Model]: { ZombieFlashTarget } },
	zombieVisiblePartsCache = {} :: { [Model]: { BasePart } },
	socketCache = {} :: { [Model]: { [string]: CachedSocketTarget } },
	socketCleanupConns = {} :: { [Model]: RBXScriptConnection },
	sanitizedWeedTemplates = {} :: { [string]: Instance },
	activeWeedHold = nil :: ActiveWeedHoldState?,
	graveyardRefreshAcc = 0,
}

VFXCore.State = S

function VFXCore.clearModelCaches(model: Model)
	S.socketCache[model] = nil
	local sConn = S.socketCleanupConns[model]
	if sConn then
		S.socketCleanupConns[model] = nil
		sConn:Disconnect()
	end
	S.zombieFlashTargetsCache[model] = nil
	S.zombieVisiblePartsCache[model] = nil
end

function VFXCore.ensureModelSocketCache(model: Model): { [string]: CachedSocketTarget }
	local perModel = S.socketCache[model]
	if not perModel then
		perModel = {}
		S.socketCache[model] = perModel
		if not S.socketCleanupConns[model] then
			S.socketCleanupConns[model] = model.Destroying:Connect(function()
				VFXCore.clearModelCaches(model)
			end)
		end
	end
	return perModel
end

function VFXCore.getCachedFireSocketPosition(model: Model, socketTag: string?): Vector3
	local cacheKey = if type(socketTag) == "string" and socketTag ~= "" then socketTag else "__DEFAULT_MUZZLE__"
	local perModel = VFXCore.ensureModelSocketCache(model)
	local cached = perModel[cacheKey]
	if cached ~= nil then
		if cached == false then
			return model:GetPivot():PointToWorldSpace(Vector3.new(2, 2.5, 0))
		elseif cached.Parent then
			if cached:IsA("Attachment") then
				return cached.WorldPosition
			elseif cached:IsA("BasePart") then
				return cached.Position
			end
		end
		perModel[cacheKey] = nil
	end

	local resolved: CachedSocketTarget = false
	if type(socketTag) == "string" and socketTag ~= "" then
		local exactAtt = model:FindFirstChild(socketTag, true)
		if exactAtt and exactAtt:IsA("Attachment") then
			resolved = exactAtt
		end
	end
	if not resolved then
		for _, name in ipairs(MUZZLE_ATTACHMENT_NAMES) do
			local att = model:FindFirstChild(name, true)
			if att and att:IsA("Attachment") then
				resolved = att
				break
			end
		end
	end
	if not resolved then
		for _, name in ipairs(MUZZLE_PART_NAMES) do
			local part = model:FindFirstChild(name, true)
			if part and part:IsA("BasePart") then
				resolved = part
				break
			end
		end
	end

	perModel[cacheKey] = resolved
	if resolved == false then
		return model:GetPivot():PointToWorldSpace(Vector3.new(2, 2.5, 0))
	elseif resolved:IsA("Attachment") then
		return resolved.WorldPosition
	else
		return resolved.Position
	end
end

function VFXCore.getCachedNamedSocketPosition(model: Model, socketTag: string, fallbackPos: Vector3): Vector3
	local cacheKey = "__NAMED_" .. socketTag
	local perModel = VFXCore.ensureModelSocketCache(model)
	local cached = perModel[cacheKey]
	if cached ~= nil then
		if cached == false then
			return fallbackPos
		elseif cached.Parent then
			if cached:IsA("Attachment") then
				return cached.WorldPosition
			elseif cached:IsA("BasePart") then
				return cached.Position
			end
		end
		perModel[cacheKey] = nil
	end

	local found = model:FindFirstChild(socketTag, true)
	local resolved: CachedSocketTarget = if found and (found:IsA("Attachment") or found:IsA("BasePart"))
		then found
		else false
	perModel[cacheKey] = resolved
	if resolved == false then
		return fallbackPos
	elseif resolved:IsA("Attachment") then
		return resolved.WorldPosition
	else
		return resolved.Position
	end
end

local MENTHE_MINT_FROST = Color3.fromRGB(106, 230, 255) -- #6AE6FF
local MENTHE_ICE_CORE = Color3.fromRGB(232, 253, 255)
local SPECIES_VFX_STYLES: { [string]: { primary: Color3, core: Color3, flipbook: string } } = {
	AloeDocteur = {
		primary = Color3.fromRGB(95, 227, 161), -- #5FE3A1
		core = Color3.fromRGB(220, 255, 236),
		flipbook = "SparkleBubble",
	},
	PimentTurbo = {
		primary = Color3.fromRGB(255, 108, 42), -- #FF6C2A
		core = Color3.fromRGB(255, 240, 175),
		flipbook = "CartoonFireBlast",
	},
	TrefleStonks = {
		primary = Color3.fromRGB(255, 214, 62), -- #FFD63E
		core = Color3.fromRGB(255, 250, 200),
		flipbook = "SparkleBubble",
	},
	BambouSniper = {
		primary = Color3.fromRGB(96, 228, 255), -- #60E4FF
		core = Color3.fromRGB(230, 252, 255),
		flipbook = "IceShatter",
	},
	-- Lot 2 (5 plantes)
	OignonPleureur = {
		primary = Color3.fromRGB(127, 216, 255), -- #7FD8FF
		core = Color3.fromRGB(232, 250, 255),
		flipbook = "IceShatter",
	},
	CitrouilleBunker = {
		primary = Color3.fromRGB(255, 150, 60),
		core = Color3.fromRGB(255, 235, 185),
		flipbook = "CartoonFireBlast",
	},
	DioneeCroqueuse = {
		primary = Color3.fromRGB(140, 232, 79),
		core = Color3.fromRGB(240, 255, 200),
		flipbook = "AcidSplash",
	},
	MaisPopcorn = {
		primary = Color3.fromRGB(255, 224, 85),
		core = Color3.fromRGB(255, 250, 210),
		flipbook = "CartoonImpact",
	},
	OrchideeAimant = {
		primary = Color3.fromRGB(232, 92, 255),
		core = Color3.fromRGB(255, 225, 255),
		flipbook = "SparkleBubble",
	},
	-- Lot 3 (5 plantes)
	AnanasBass = {
		primary = Color3.fromRGB(78, 234, 255),
		core = Color3.fromRGB(228, 253, 255),
		flipbook = "IceShatter",
	},
	LotusCristal = {
		primary = Color3.fromRGB(178, 150, 255),
		core = Color3.fromRGB(242, 235, 255),
		flipbook = "IceShatter",
	},
	BananeGlissade = {
		primary = Color3.fromRGB(255, 228, 77),
		core = Color3.fromRGB(255, 250, 205),
		flipbook = "SparkleBubble",
	},
	RafflesiaToxique = {
		primary = Color3.fromRGB(158, 255, 69),
		core = Color3.fromRGB(235, 255, 195),
		flipbook = "AcidSplash",
	},
	DragonfruitOmega = {
		primary = Color3.fromRGB(255, 59, 141),
		core = Color3.fromRGB(255, 225, 240),
		flipbook = "CartoonFireBlast",
	},
}

function VFXCore.resolveElementStyle(element: string?, speciesId: string?, color: Color3?): { [string]: any }
	local style = VFXConfig.ResolveImpactStyle(element, speciesId, color)
	if speciesId == "MentheChill" or element == "Gel" then
		return {
			primary = if speciesId == "MentheChill" then MENTHE_MINT_FROST else style.primary,
			core = MENTHE_ICE_CORE,
			flipbook = "IceShatter",
		}
	end
	if type(speciesId) == "string" and SPECIES_VFX_STYLES[speciesId] then
		if element == nil or element == "" or element == "Neutre" then
			return SPECIES_VFX_STYLES[speciesId]
		end
	end
	return style
end

function VFXCore.triggerZombieAnimSafe(zModel: Model?, clipName: string)
	if not zModel or not zModel.Parent then
		return
	end
	local zMod = script.Parent:FindFirstChild("ZombieAnimationController")
	if not zMod then
		return
	end
	local ok, zCtrl = pcall(require, zMod)
	if ok and type(zCtrl) == "table" and type((zCtrl :: any).TriggerAction) == "function" then
		(zCtrl :: any).TriggerAction(zModel, clipName)
	end
end

function VFXCore.triggerPlantJuiceAnimSafe(worldPos: Vector3, plantModel: Model?, durationSec: number)
	local pMod = script.Parent:FindFirstChild("PlantAnimationController")
	if not pMod then
		return
	end
	local ok, pCtrl = pcall(require, pMod)
	if ok and type(pCtrl) == "table" and type((pCtrl :: any).TriggerJuiceBoostAt) == "function" then
		(pCtrl :: any).TriggerJuiceBoostAt(worldPos, plantModel, durationSec)
	end
end

-- Marque une instance comme surveillée et purge automatiquement `S.hookedInstances` à sa destruction
function VFXCore.markHooked(inst: Instance): boolean
	if S.hookedInstances[inst] then
		return false
	end
	S.hookedInstances[inst] = true
	if S.moduleTrove then
		local conn: RBXScriptConnection
		conn = inst.Destroying:Connect(function()
			S.hookedInstances[inst] = nil
			if S.moduleTrove then
				S.moduleTrove:Pop(conn)
			end
			conn:Disconnect()
		end)
		S.moduleTrove:Add(conn)
	else
		inst.Destroying:Once(function()
			S.hookedInstances[inst] = nil
		end)
	end
	return true
end

-- Récupère ou crée le dossier dédié `Workspace.__ClientVFX` pour suivre les effets actifs
function VFXCore.ensureVFXRoot(): Folder
	if S.vfxRootFolder and S.vfxRootFolder.Parent == Workspace then
		return S.vfxRootFolder
	end
	local existing = Workspace:FindFirstChild(VFX_ROOT_NAME)
	if existing and existing:IsA("Folder") then
		S.vfxRootFolder = existing
		return existing
	end
	if existing then
		existing:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = VFX_ROOT_NAME
	folder.Parent = Workspace
	S.vfxRootFolder = folder
	return folder
end

-- Calcule la position de référence client (HumanoidRootPart, sinon Caméra)
function VFXCore.getReferencePosition(): Vector3?
	local player = S.currentContext.LocalPlayer or Players.LocalPlayer
	if player and player.Character then
		local hrp = player.Character:FindFirstChild("HumanoidRootPart")
		if hrp and hrp:IsA("BasePart") then
			return hrp.Position
		end
	end
	local cam = Workspace.CurrentCamera
	if cam then
		return cam.CFrame.Position
	end
	return nil
end

-- Garde-fou #1 : Distance Culling (> 90 studs coupé)
function VFXCore.isWithinDistance(worldPos: Vector3, maxDist: number?): boolean
	local refPos = VFXCore.getReferencePosition()
	if not refPos then
		return true
	end
	local limit = maxDist or VFXConfig.CULL_DISTANCE_STUDS
	return (worldPos - refPos).Magnitude <= limit
end

-- Garde-fou #2 : Récupère le préréglage de qualité et le profil Juice effectif ("Eleve" ou "Leger")
function VFXCore.getPreset(): any
	return VFXConfig.QUALITY_PRESETS[S.currentQuality] or VFXConfig.QUALITY_PRESETS.Eleve
end

function VFXCore.getJuiceProfile(): any
	return JuiceConfig.GetEffectiveProfile(nil, S.currentQuality)
end

function VFXCore.scaleCount(baseCount: number): number
	local profile = VFXCore.getJuiceProfile()
	local mult = tonumber(profile.particleCountMult) or 1
	return math.max(1, math.ceil(baseCount * mult))
end

function VFXCore.scaleSize(baseSize: number): number
	local profile = VFXCore.getJuiceProfile()
	local mult = tonumber(profile.particleSizeMult) or 1
	return baseSize * mult
end

-- Garde-fou #3 : Rate-limiter glissant sur 1 s + plafond d'instances simultanées
function VFXCore.tryAcquireBudget(isPriority: boolean): boolean
	local now = os.clock()
	local writeIdx = 1
	for i = 1, #S.rateWindowTimestamps do
		if (now - S.rateWindowTimestamps[i]) <= 1.0 then
			S.rateWindowTimestamps[writeIdx] = S.rateWindowTimestamps[i]
			writeIdx += 1
		end
	end
	for i = writeIdx, #S.rateWindowTimestamps do
		S.rateWindowTimestamps[i] = nil
	end

	local root = VFXCore.ensureVFXRoot()
	local activeCount = #root:GetChildren()
	local profile = VFXCore.getJuiceProfile()
	local maxConcurrent = tonumber(profile.maxConcurrentVFX) or 120
	if activeCount >= maxConcurrent then
		return false
	end

	local preset = VFXCore.getPreset()
	local maxPerSec = tonumber(preset.maxEffectsPerSec) or 90
	if #S.rateWindowTimestamps >= maxPerSec then
		if not isPriority or #S.rateWindowTimestamps >= (maxPerSec + 18) then
			return false
		end
	end

	table.insert(S.rateWindowTimestamps, now)
	return true
end

-- Crée un point d'ancrage invisible dans `__ClientVFX` nettoyé automatiquement via Debris
function VFXCore.createVFXAnchor(name: string, worldPos: Vector3, lifetimeSec: number): (Part, Attachment)
	local anchor = Instance.new("Part")
	anchor.Name = name
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.CastShadow = false
	anchor.Transparency = 1
	anchor.Size = Vector3.new(0.15, 0.15, 0.15)
	anchor.CFrame = CFrame.new(worldPos)
	anchor.Parent = VFXCore.ensureVFXRoot()

	local att = Instance.new("Attachment")
	att.Name = "VFXAttachment"
	att.Parent = anchor

	Debris:AddItem(anchor, lifetimeSec)
	return anchor, att
end

-- Applique un flipbook 4×4 uniquement si son rbxassetid:// est déjà renseigné (jamais sur "")
function VFXCore.applyFlipbookIfAvailable(emitter: ParticleEmitter, flipbookKey: string?)
	local tex = if type(flipbookKey) == "string" and flipbookKey ~= "" then VFXAssets.Flipbooks[flipbookKey] else nil
	if type(tex) == "string" and tex ~= "" then
		emitter.Texture = tex
		emitter.FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4
		emitter.FlipbookMode = Enum.ParticleFlipbookMode.OneShot
	else
		emitter.FlipbookLayout = Enum.ParticleFlipbookLayout.None
	end
end

-- Fait apparaître un anneau de choc horizontal (`VFXMesh_ShockRing` ou repli cylindre plat)
function VFXCore.spawnShockRingMesh(
	worldPos: Vector3,
	color: Color3,
	startDiameter: number,
	endDiameter: number,
	duration: number
)
	local ringTemplate = VFXAssets.GetMeshTemplate(VFXAssets.MeshNames.ShockRing)
	local ring: BasePart
	if ringTemplate then
		local cloned = ringTemplate:Clone()
		cloned.Name = "VFXShockRing"
		cloned.Color = color
		cloned.Material = Enum.Material.Neon
		cloned.Transparency = 0.15
		cloned.Anchored = true
		cloned.CanCollide = false
		cloned.CanQuery = false
		cloned.CanTouch = false
		cloned.CastShadow = false
		cloned.Size = Vector3.new(startDiameter, 0.14, startDiameter)
		cloned.CFrame = CFrame.new(worldPos)
		ring = cloned
	else
		local fallback = Instance.new("Part")
		fallback.Name = "VFXShockRingFallback"
		fallback.Shape = Enum.PartType.Cylinder
		fallback.Material = Enum.Material.Neon
		fallback.Color = color
		fallback.Transparency = 0.2
		fallback.Anchored = true
		fallback.CanCollide = false
		fallback.CanQuery = false
		fallback.CanTouch = false
		fallback.CastShadow = false
		fallback.Size = Vector3.new(0.12, startDiameter, startDiameter)
		fallback.CFrame = CFrame.new(worldPos) * CFrame.Angles(0, 0, math.rad(90))
		ring = fallback
	end

	ring.Parent = VFXCore.ensureVFXRoot()
	local targetSize = if ringTemplate
		then Vector3.new(endDiameter, 0.08, endDiameter)
		else Vector3.new(0.08, endDiameter, endDiameter)

	local tw = TweenService:Create(ring, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = targetSize,
		Transparency = 1,
	})
	tw:Play()
	Debris:AddItem(ring, duration + 0.05)
	tw.Completed:Connect(function()
		if ring.Parent then
			ring:Destroy()
		end
	end)
end

-- Instance paresseuse de `RbxCameraShaker` pilotée par `StepCameraShake` (offset appliqué sur `Humanoid.CameraOffset`)
local _activeCameraShaker: any = nil
local _lastShakeUpdateClock: number = 0
local _lastShakeHumanoid: Humanoid? = nil
local _lastShakeOffset: Vector3 = Vector3.zero

local function isCameraShakeBlocked(): boolean
	if VFXCore.getPreset().allowCameraShake ~= true then
		return true
	end
	if PetSimMenuThemeRef and type(PetSimMenuThemeRef.IsReducedMotion) == "function" then
		if PetSimMenuThemeRef.IsReducedMotion() then
			return true
		end
	end
	return false
end

local function ensureCameraShaker(): any
	if _activeCameraShaker then
		return _activeCameraShaker
	end
	if not CameraShaker or type(CameraShaker.new) ~= "function" then
		return nil
	end
	local ok, inst = pcall(function()
		return CameraShaker.new(Enum.RenderPriority.Camera.Value, function(shakeCFrame: CFrame)
			_lastShakeOffset = shakeCFrame.Position
		end)
	end)
	if ok and inst then
		_activeCameraShaker = inst
	end
	return _activeCameraShaker
end

--- Déclenche un preset fluide `RbxCameraShaker` (BossArrival, BossStomp, Explosion, SmallHit).
function VFXCore.TriggerPresetShake(presetName: "BossArrival" | "BossStomp" | "Explosion" | "SmallHit"): ()
	if isCameraShakeBlocked() then
		return
	end
	local shaker = ensureCameraShaker()
	if not shaker then
		return
	end
	local player = S.currentContext.LocalPlayer or Players.LocalPlayer
	local char = if player then player.Character else nil
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	if hum then
		_lastShakeHumanoid = hum
	end
	if presetName == "BossArrival" then
		shaker:ShakeOnce(0.42, 4.5, 0.04, 0.34, Vector3.new(0.8, 1.0, 0), Vector3.zero)
	elseif presetName == "BossStomp" then
		shaker:ShakeOnce(0.50, 5.8, 0.02, 0.36, Vector3.new(0.9, 1.1, 0), Vector3.zero)
	elseif presetName == "Explosion" then
		shaker:ShakeOnce(0.32, 6.4, 0.02, 0.24, Vector3.new(0.7, 0.7, 0), Vector3.zero)
	else
		shaker:ShakeOnce(0.14, 4.8, 0.02, 0.14, Vector3.new(0.45, 0.45, 0), Vector3.zero)
	end
end

-- Micro-secousse caméra douce via RbxCameraShaker (désactivée en qualité "Leger" / Effets réduits et > 55 st)
function VFXCore.triggerCameraMicroShake(worldPos: Vector3, durationSec: number, intensity: number)
	if intensity <= 0.001 or durationSec <= 0.001 then
		return
	end
	if isCameraShakeBlocked() then
		return
	end
	local refPos = VFXCore.getReferencePosition()
	if refPos and (worldPos - refPos).Magnitude > 55 then
		return
	end
	local player = S.currentContext.LocalPlayer or Players.LocalPlayer
	local char = if player then player.Character else nil
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	if not hum then
		return
	end

	local shaker = ensureCameraShaker()
	if shaker then
		_lastShakeHumanoid = hum
		local fadeIn = math.min(0.04, durationSec * 0.18)
		local fadeOut = math.max(0.08, durationSec - fadeIn)
		shaker:ShakeOnce(
			math.clamp(intensity, 0.05, 0.85),
			5.5,
			fadeIn,
			fadeOut,
			Vector3.new(0.9, 0.75, 0),
			Vector3.zero
		)
		return
	end

	-- Fallback legacy si CameraShaker indisponible
	S.activeShakeToken += 1
	if S.activeShakeState and S.activeShakeState.hum ~= hum and S.activeShakeState.hum.Parent then
		S.activeShakeState.hum.CameraOffset = Vector3.zero
	end
	S.activeShakeState = {
		token = S.activeShakeToken,
		hum = hum,
		startClock = os.clock(),
		durationSec = durationSec,
		intensity = intensity,
	}
end

-- Étoile d'impact 3D low-poly (`VFXMesh_ImpactBurst` pour Explosions & Crits)
function VFXCore.spawnImpactBurstMesh(
	worldPos: Vector3,
	color: Color3,
	startScale: number,
	endScale: number,
	duration: number
)
	local template = VFXAssets.GetMeshTemplate(VFXAssets.MeshNames.ImpactBurst)
	local burstMesh: BasePart
	if template then
		local cloned = template:Clone()
		cloned.Name = "VFXImpactBurstMesh"
		cloned.Color = color
		cloned.Material = Enum.Material.Neon
		cloned.Transparency = 0.12
		cloned.Anchored = true
		cloned.CanCollide = false
		cloned.CanQuery = false
		cloned.CanTouch = false
		cloned.CastShadow = false
		cloned.Size = template.Size * startScale
		cloned.CFrame = CFrame.new(worldPos)
			* CFrame.Angles(math.random() * math.pi, math.random() * math.pi, math.random() * math.pi)
		burstMesh = cloned
	else
		local fallback = Instance.new("Part")
		fallback.Name = "VFXImpactBurstFallback"
		fallback.Shape = Enum.PartType.Ball
		fallback.Material = Enum.Material.Neon
		fallback.Color = color
		fallback.Transparency = 0.18
		fallback.Anchored = true
		fallback.CanCollide = false
		fallback.CanQuery = false
		fallback.CanTouch = false
		fallback.CastShadow = false
		fallback.Size = Vector3.new(startScale * 1.4, startScale * 1.4, startScale * 1.4)
		fallback.CFrame = CFrame.new(worldPos)
		burstMesh = fallback
	end

	burstMesh.Parent = VFXCore.ensureVFXRoot()
	local targetSize = if template
		then template.Size * endScale
		else Vector3.new(endScale * 1.4, endScale * 1.4, endScale * 1.4)
	local tw =
		TweenService:Create(burstMesh, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = targetSize,
			Transparency = 1,
		})
	tw:Play()
	Debris:AddItem(burstMesh, duration + 0.05)
	tw.Completed:Connect(function()
		if burstMesh.Parent then
			burstMesh:Destroy()
		end
	end)
end

-- Petit flash sphérique central rapide (core lumineux propre, jamais opaque)
function VFXCore.spawnCoreFlash(
	worldPos: Vector3,
	coreColor: Color3,
	startSize: number,
	endSize: number,
	duration: number
)
	local core = Instance.new("Part")
	core.Name = "VFXCoreFlash"
	core.Shape = Enum.PartType.Ball
	core.Material = Enum.Material.Neon
	core.Color = coreColor
	core.Transparency = 0.08
	core.Anchored = true
	core.CanCollide = false
	core.CanQuery = false
	core.CanTouch = false
	core.CastShadow = false
	core.Size = Vector3.new(startSize, startSize, startSize)
	core.CFrame = CFrame.new(worldPos)
	core.Parent = VFXCore.ensureVFXRoot()

	local tw = TweenService:Create(core, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(endSize, endSize, endSize),
		Transparency = 1,
	})
	tw:Play()
	Debris:AddItem(core, duration + 0.05)
	tw.Completed:Connect(function()
		if core.Parent then
			core:Destroy()
		end
	end)
end

-- Anneau simple de transition pour les événements monde génériques (sans brouillard)
function VFXCore.spawnSimpleBurstRing(
	worldPos: Vector3,
	color: Color3,
	startSize: number,
	endSize: number,
	duration: number
)
	local groundPos = Vector3.new(worldPos.X, math.max(1.12, worldPos.Y - 0.35), worldPos.Z)
	VFXCore.spawnShockRingMesh(groundPos, color, startSize, endSize, duration)
	VFXCore.spawnCoreFlash(worldPos, color, startSize * 0.65, endSize * 0.45, duration * 0.75)
end

-- Flaque d'acide translucide au sol (ChampiAcide en Mode B / N5)
function VFXCore.spawnAcidGroundPuddle(groundPos: Vector3, color: Color3, duration: number)
	local puddle = Instance.new("Part")
	puddle.Name = "VFXAcidPuddle"
	puddle.Shape = Enum.PartType.Cylinder
	puddle.Material = Enum.Material.Neon
	puddle.Color = color
	puddle.Transparency = 0.52
	puddle.Anchored = true
	puddle.CanCollide = false
	puddle.CanQuery = false
	puddle.CanTouch = false
	puddle.CastShadow = false
	puddle.Size = Vector3.new(0.08, 1.3, 1.3)
	puddle.CFrame = CFrame.new(groundPos) * CFrame.Angles(0, 0, math.rad(90))
	puddle.Parent = VFXCore.ensureVFXRoot()

	local tw = TweenService:Create(puddle, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.05, 4.4, 4.4),
		Transparency = 1,
	})
	tw:Play()
	Debris:AddItem(puddle, duration + 0.05)
	tw.Completed:Connect(function()
		if puddle.Parent then
			puddle:Destroy()
		end
	end)
end

-- Effet signature Tier 1 : Impact Acide (ChampiAcide / élément Acide)
-- Noyau blanc-jaune (#F5FFAA) + éclaboussure verte (#A5FF37) + FB_AcidSplash_4x4
-- + flaque/anneau translucide au sol uniquement sur ChampiAcide (sp == "ChampiAcide") en Mode B/N5

-- Avance la secousse caméra active (RbxCameraShaker prioritaire + fallback legacy, remet toujours CameraOffset à zéro)
function VFXCore.StepCameraShake(nowClock: number)
	local dt = if _lastShakeUpdateClock > 0 then math.clamp(nowClock - _lastShakeUpdateClock, 0, 0.05) else (1 / 60)
	_lastShakeUpdateClock = nowClock

	if _activeCameraShaker then
		local player = S.currentContext.LocalPlayer or Players.LocalPlayer
		local char = if player then player.Character else nil
		local hum = if char then char:FindFirstChildOfClass("Humanoid") else _lastShakeHumanoid
		if hum and hum.Parent then
			_lastShakeHumanoid = hum
		end
		if isCameraShakeBlocked() or not hum or not hum.Parent or hum.Health <= 0 then
			_lastShakeOffset = Vector3.zero
			if _lastShakeHumanoid and _lastShakeHumanoid.Parent then
				_lastShakeHumanoid.CameraOffset = Vector3.zero
			end
			pcall(function()
				_activeCameraShaker:Update(dt)
			end)
			_lastShakeOffset = Vector3.zero
		else
			local ok = pcall(function()
				_activeCameraShaker:Update(dt)
			end)
			if ok then
				if _lastShakeOffset.Magnitude > 0.0005 then
					hum.CameraOffset = _lastShakeOffset
				elseif hum.CameraOffset.Magnitude > 0.0005 and not S.activeShakeState then
					hum.CameraOffset = Vector3.zero
				end
			else
				hum.CameraOffset = Vector3.zero
			end
		end
	end

	if not S.activeShakeState then
		return
	end
	local shake = S.activeShakeState
	if shake.token ~= S.activeShakeToken or not shake.hum.Parent or isCameraShakeBlocked() then
		if shake.hum.Parent then
			shake.hum.CameraOffset = Vector3.zero
		end
		S.activeShakeState = nil
		return
	end
	local elapsed = nowClock - shake.startClock
	if elapsed >= shake.durationSec then
		shake.hum.CameraOffset = Vector3.zero
		S.activeShakeState = nil
	else
		local decay = 1 - (elapsed / shake.durationSec)
		local amp = shake.intensity * decay
		shake.hum.CameraOffset = Vector3.new((math.random() * 2 - 1) * amp, (math.random() * 2 - 1) * amp * 0.75, 0)
	end
end

-- Avance toutes les tâches ponctuelles enregistrées dans `activeRenderJobs`
function VFXCore.StepRenderJobs(clampedDt: number, nowClock: number)
	local jobs = S.activeRenderJobs
	for idx = #jobs, 1, -1 do
		local job = jobs[idx]
		if not job.step(clampedDt, nowClock) then
			local lastIdx = #jobs
			if idx ~= lastIdx then
				jobs[idx] = jobs[lastIdx]
			end
			jobs[lastIdx] = nil
		end
	end
end

return VFXCore

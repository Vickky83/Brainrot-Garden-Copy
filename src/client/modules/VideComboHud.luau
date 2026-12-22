--!strict
--[[
	================================================================================
	VideComboHud.luau — Badge de Combo Réactif (Vide + Vide.spring + Charm)
	================================================================================
	Démonstration vivante et épurée de l'intégration `centau/vide` dans
	Brainrot Garden :
	  - S'abonne réactivement à `ClientUIStore.Combo` et `ClientUIStore.OpenPanel`.
	  - 100 % flottant transparent (zéro boîte grise, respecte la DA verrouillée).
	  - Anime l'apparition/pop via `Vide.spring` (ou snap si Effets réduits).
	  - Nettoyage intégral via `Vide.root` unmount + `Trove`.
	================================================================================
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local SharedFolder = ReplicatedStorage:WaitForChild("Shared")
local Trove: any = (require :: any)(SharedFolder:WaitForChild("Trove"))
local PackagesFolder = SharedFolder:FindFirstChild("Packages")

local Vide: any = nil
if PackagesFolder then
	local videMod = PackagesFolder:FindFirstChild("Vide")
	if videMod then
		local ok, loaded = pcall(require, videMod)
		if ok then
			Vide = loaded
		end
	end
end

export type VideComboContext = {
	ScreenGui: ScreenGui,
	ClientUIStore: any,
}

local VideComboHud = {}

--- Initialise le badge flottant réactif `VideComboBadge` (nettoyé via Trove).
function VideComboHud.Init(ctx: VideComboContext): { Destroy: () -> () }
	local trove = Trove.new()
	local unmountFn: (() -> ())? = nil

	if not Vide or type(Vide.root) ~= "function" or type(Vide.create) ~= "function" then
		return {
			Destroy = function()
				trove:Clean()
			end,
		}
	end

	local okMount, cleanup = pcall(function()
		return Vide.root(function()
			local comboSrc = Vide.source(0)
			local panelOpenSrc = Vide.source(false)
			local reducedSrc = Vide.source(false)
			local compactSrc = Vide.source(false)

			local function syncViewport()
				local cam = Workspace.CurrentCamera
				local vpY = if cam and cam.ViewportSize.Y > 0 then cam.ViewportSize.Y else ctx.ScreenGui.AbsoluteSize.Y
				compactSrc(vpY > 0 and vpY < 450)
			end
			syncViewport()

			local cam = Workspace.CurrentCamera
			if cam then
				trove:Connect(cam:GetPropertyChangedSignal("ViewportSize"), syncViewport)
			end
			trove:Connect(ctx.ScreenGui:GetPropertyChangedSignal("AbsoluteSize"), syncViewport)

			-- Abonnements réactifs aux atomes Charm via ClientUIStore
			if ctx.ClientUIStore and type(ctx.ClientUIStore.Subscribe) == "function" then
				trove:Add(ctx.ClientUIStore.Subscribe(ctx.ClientUIStore.Combo, function(val: any)
					comboSrc(math.max(0, math.floor(tonumber(val) or 0)))
				end))
				trove:Add(ctx.ClientUIStore.Subscribe(ctx.ClientUIStore.OpenPanel, function(name: any)
					panelOpenSrc(type(name) == "string" and name ~= "")
				end))
				trove:Add(ctx.ClientUIStore.Subscribe(ctx.ClientUIStore.ReducedMotion, function(flag: any)
					reducedSrc(flag == true)
				end))
				-- État initial immédiat
				comboSrc(tonumber(ctx.ClientUIStore.Combo()) or 0)
				local initPanel = ctx.ClientUIStore.OpenPanel()
				panelOpenSrc(type(initPanel) == "string" and initPanel ~= "")
				reducedSrc(ctx.ClientUIStore.ReducedMotion() == true)
			end

			local isShown = function()
				return comboSrc() >= 2 and not panelOpenSrc()
			end

			local targetScale = function()
				if not isShown() then
					return 0.85
				end
				return if compactSrc() then 0.90 else 1.0
			end

			-- Ressort natif Vide.spring pour le pop fluide du combo
			local springScale = Vide.spring(targetScale, 0.22, 0.62)

			local badge = Vide.create("Frame")({
				Name = "VideComboBadge",
				AnchorPoint = Vector2.new(0.5, 0),
				Position = function()
					return UDim2.new(0.5, 0, 0, if compactSrc() then 42 else 58)
				end,
				AutomaticSize = Enum.AutomaticSize.XY,
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				Visible = isShown,
				ZIndex = 24,
				Parent = ctx.ScreenGui,
			})

			Vide.create("UIScale")({
				Scale = function()
					if reducedSrc() then
						return targetScale()
					end
					return springScale()
				end,
				Parent = badge,
			})

			Vide.create("UIListLayout")({
				FillDirection = Enum.FillDirection.Horizontal,
				VerticalAlignment = Enum.VerticalAlignment.Center,
				HorizontalAlignment = Enum.HorizontalAlignment.Center,
				SortOrder = Enum.SortOrder.LayoutOrder,
				Padding = UDim.new(0, 6),
				Parent = badge,
			})

			local comboValue = Vide.create("TextLabel")({
				Name = "ComboValue",
				LayoutOrder = 1,
				AutomaticSize = Enum.AutomaticSize.XY,
				BackgroundTransparency = 1,
				Font = Enum.Font.GothamBlack,
				TextSize = function()
					return if compactSrc() then 19 else 24
				end,
				TextColor3 = Color3.fromRGB(255, 230, 102),
				Text = function()
					return string.format("COMBO x%d", comboSrc())
				end,
				ZIndex = 25,
				Parent = badge,
			})

			Vide.create("UIStroke")({
				Color = Color3.fromRGB(9, 14, 20),
				Thickness = 2.8,
				Transparency = 0,
				Parent = comboValue,
			})

			local comboTag = Vide.create("TextLabel")({
				Name = "ComboTag",
				LayoutOrder = 2,
				AutomaticSize = Enum.AutomaticSize.XY,
				BackgroundTransparency = 1,
				Font = Enum.Font.GothamBlack,
				TextSize = function()
					return if compactSrc() then 12 else 14
				end,
				TextColor3 = Color3.fromRGB(92, 224, 255),
				Text = function()
					local c = comboSrc()
					if c >= 10 then
						return "FRENESIE !"
					elseif c >= 5 then
						return "SERIE CHAUDE"
					else
						return "BONUS OR"
					end
				end,
				ZIndex = 25,
				Parent = badge,
			})

			Vide.create("UIStroke")({
				Color = Color3.fromRGB(9, 14, 20),
				Thickness = 2.2,
				Transparency = 0,
				Parent = comboTag,
			})

			trove:Add(badge)
		end)
	end)

	if okMount and type(cleanup) == "function" then
		unmountFn = cleanup
		trove:Add(function()
			if unmountFn then
				pcall(unmountFn)
				unmountFn = nil
			end
		end)
	end

	return {
		Destroy = function()
			trove:Clean()
		end,
	}
end

return VideComboHud

local AssetService = game:GetService("AssetService")
local RunService = game:GetService("RunService")
local Aim = require(game:GetService("ReplicatedStorage"):WaitForChild("Aim"))
local Casings = require(game:GetService("ReplicatedStorage"):WaitForChild("Casings"))

local GoreMath = require(game:GetService("ReplicatedStorage"):WaitForChild("GoreMath"))

local WeaponFx = {}

local MAX_HOLES = 64
local MAX_PUFFS = 130
local MAX_CHUNKS = 90
local RANGE = 500
local UP = Vector3.yAxis

local NONE = { "knife", "bowie", "_bk", "blade", "betty", "grenade", "sticky", "morphine", "crossbow", "m2flame", "deathbarrel" }

local CLASSES = {
	{ { "db", "trench", "sawnoff" }, { flash = 1.35, puffs = 6, life = 1.5, speed = 3.4, alpha = 0.34, pellets = 8, spread = 0.055 } },
	{ { "browning", "v_mg", "v_bar", "v_fg", "deathmachine" }, { flash = 1.05, puffs = 4, life = 1.35, speed = 2.9, alpha = 0.3, spread = 0.018 } },
	{ { "ptrs", "karscope", "panzer" }, { flash = 1.25, puffs = 6, life = 1.45, speed = 2.5, alpha = 0.34, spread = 0.002 } },
	{ { "colt", "357", "biatch", "snuff" }, { flash = 0.45, puffs = 2, life = 1.1, speed = 2.1, alpha = 0.26, spread = 0.01 } },
	{ { "mp40", "mp5k", "thomp", "ppsh", "type" }, { flash = 0.62, puffs = 3, life = 1.15, speed = 2.5, alpha = 0.27, spread = 0.016 } },
}
local RIFLE = { flash = 0.9, puffs = 4, life = 1.25, speed = 2.7, alpha = 0.3, spread = 0.006 }

local random = Random.new()
local function range(a: number, b: number): number
	return random:NextNumber(a, b)
end

local function profileFor(name: string)
	for _, word in NONE do
		if string.find(name, word, 1, true) then
			return nil
		end
	end
	for _, class in CLASSES do
		for _, word in class[1] do
			if string.find(name, word, 1, true) then
				return class[2]
			end
		end
	end
	return RIFLE
end

local function paint(size: number, shade): EditableImage
	local image = assert(AssetService:CreateEditableImage({ Size = Vector2.new(size, size) }), "out of image memory")
	local pixels = buffer.create(size * size * 4)
	for y = 0, size - 1 do
		for x = 0, size - 1 do
			local r, g, b, a = shade((x + 0.5) / size * 2 - 1, (y + 0.5) / size * 2 - 1)
			local at = (y * size + x) * 4
			buffer.writeu8(pixels, at, math.clamp(r, 0, 1) * 255)
			buffer.writeu8(pixels, at + 1, math.clamp(g, 0, 1) * 255)
			buffer.writeu8(pixels, at + 2, math.clamp(b, 0, 1) * 255)
			buffer.writeu8(pixels, at + 3, math.clamp(a, 0, 1) * 255)
		end
	end
	image:WritePixelsBuffer(Vector2.zero, Vector2.new(size, size), pixels)
	return image
end

local function fbm(x: number, y: number, seed: number): number
	return math.noise(x, y, seed) + math.noise(x * 2.1, y * 2.1, seed + 7) * 0.5 + math.noise(x * 4.3, y * 4.3, seed + 13) * 0.25
end

local function puffImage(seed: number): EditableImage
	return paint(96, function(x, y)
		-- warp the lookup so the outline billows and curls instead of being round
		local wx = x + fbm(x * 1.7, y * 1.7, seed + 3) * 0.38
		local wy = y + fbm(x * 1.7, y * 1.7, seed + 41) * 0.38
		local r = math.sqrt(wx * wx + wy * wy) + fbm(wx * 2.6, wy * 2.6, seed) * 0.3
		local body = math.clamp((0.92 - r) / 0.62, 0, 1)
		local density = math.clamp(0.66 + fbm(wx * 3.8, wy * 3.8, seed + 31) * 0.95, 0, 1)
		local edge = math.clamp((1 - math.sqrt(x * x + y * y)) / 0.2, 0, 1)
		local light = 0.86 + fbm(wx * 2.8, wy * 2.8 - 0.4, seed + 57) * 0.3 - y * 0.08
		return light, light, light, body * body * (3 - 2 * body) * density * edge
	end)
end

-- a soft, turbulent ball of burning gas: white-hot centre, orange body, dim red fringe
local function flashImage(seed: number): EditableImage
	return paint(128, function(x, y)
		local wx = x + fbm(x * 2.1, y * 2.1, seed * 1.7) * 0.34
		local wy = y + fbm(x * 2.1, y * 2.1, seed * 2.3) * 0.34
		local r = math.sqrt(wx * wx + wy * wy)
		local lobes = fbm(wx * 2.4, wy * 2.4, seed * 3.1)
		local body = math.clamp(1 - r / (0.7 + lobes * 0.36), 0, 1)
		local grain = 0.82 + fbm(wx * 6, wy * 6, seed * 5.3) * 0.45
		local edge = math.clamp((1 - math.sqrt(x * x + y * y)) / 0.25, 0, 1)
		local heat = math.clamp(body * grain * 1.7, 0, 1) * edge
		return 1, 0.3 + heat * 0.75, heat * heat * 0.85, heat * 1.3
	end)
end

local function glowImage(): EditableImage
	return paint(64, function(x, y)
		local k = math.clamp(1 - math.sqrt(x * x + y * y), 0, 1)
		return 1, 0.58, 0.22, k * k * 0.7
	end)
end

local function holeImage(seed: number, style: string): EditableImage
	local noise = Random.new(seed)
	local cracks = {}
	local count = if style == "glass" then 11 elseif style == "masonry" then 5 else 0
	for i = 1, count do
		cracks[i] = {
			angle = noise:NextNumber(-math.pi, math.pi),
			length = noise:NextNumber(0.55, 0.98),
		}
	end
	return paint(128, function(x, y)
		local r = math.sqrt(x * x + y * y)
		local angle = math.atan2(y, x)
		local jag = fbm(math.cos(angle) * 2.4, math.sin(angle) * 2.4, seed * 1.3)
		local grain = fbm(x * 9, y * 9, seed * 2.9)
		local value, alpha = 0, 0
		local core = 0.15 + jag * 0.05
		if style == "metal" then
			if r < 0.5 then
				value = if r > 0.28 then 1.25 - (r - 0.28) * 3 + y * 0.5 else 0.3
				alpha = math.clamp((0.5 - r) / 0.12, 0, 1)
			end
		elseif style == "wood" then
			local torn = math.sqrt(x * x * 3.2 + y * y * 0.8) + grain * 0.22 + jag * 0.1
			if torn < 0.6 then
				value = 0.85 + fbm(x * 14, y * 2, seed) * 0.6
				alpha = math.clamp((0.6 - torn) / 0.12, 0, 1)
			end
		elseif style == "masonry" then
			local edge = 0.54 + jag * 0.22 + grain * 0.06
			if r < edge then
				local slope = -(x * 0.35 + y * 0.9) / math.max(r, 0.05)
				value = 0.82 - slope * 0.28 + grain * 0.35 - math.max(0, 0.34 - r) * 1.3
				alpha = math.clamp((edge - r) / 0.05, 0, 1)
			elseif r < edge + 0.22 then
				value = 0.2 + grain * 0.2
				alpha = (1 - (r - edge) / 0.22) * 0.38
			end
		end
		for _, crack in cracks do
			local off = math.abs((angle - crack.angle + math.pi) % (math.pi * 2) - math.pi)
			local bend = math.noise(r * 6, crack.angle * 3, seed) * 0.12
			if r > core and r < crack.length and math.abs(off * r + bend * r) < 0.018 * (1 - r / crack.length) + 0.006 then
				value = if style == "glass" then 1.2 else 0.18
				alpha = math.max(alpha, 0.8 * (1 - r / crack.length * 0.6))
			end
		end
		if r < core + 0.04 then
			local k = math.clamp((core + 0.04 - r) / 0.06, 0, 1)
			value += (0.04 - value) * k
			alpha = math.max(alpha, k)
		end
		return value, value, value, alpha
	end)
end

local function woundImage(seed: number): EditableImage
	return paint(96, function(x, y)
		local r = math.sqrt(x * x + y * y)
		local angle = math.atan2(y, x)
		local jag = fbm(math.cos(angle) * 2.8, math.sin(angle) * 2.8, seed * 1.9)
		local grain = fbm(x * 8, y * 8, seed * 3.3)
		local edge = 0.58 + jag * 0.3
		local red, green, blue, alpha = 0.34, 0.02, 0.02, 0
		if r < edge then
			red = 0.42 + grain * 0.22
			alpha = math.clamp((edge - r) / 0.14, 0, 1)
		elseif fbm(x * 5.5, y * 5.5, seed + 71) > 0.34 and r < 0.96 then
			alpha = 0.85
		end
		local core = 0.24 + jag * 0.07
		if r < core + 0.08 then
			local k = math.clamp((core + 0.08 - r) / 0.09, 0, 1)
			red += (0.07 - red) * k
			green *= 1 - k
			blue *= 1 - k
			alpha = math.max(alpha, k)
		end
		return red, green, blue, alpha
	end)
end

local function scorchImage(seed: number): EditableImage
	return paint(192, function(x, y)
		local r = math.sqrt(x * x + y * y)
		local angle = math.atan2(y, x)
		local rays = fbm(math.cos(angle) * 5, math.sin(angle) * 5, seed)
		local grain = fbm(x * 7, y * 7, seed + 19)
		local edge = 0.66 + rays * 0.3 + grain * 0.12
		local k = math.clamp((edge - r) / 0.42, 0, 1)
		local fleck = if r < 0.96 and fbm(x * 13, y * 13, seed + 53) > 0.42 then 0.55 * (1 - r) else 0
		local shade = 0.035 + math.max(0, r - 0.3) * 0.12 + grain * 0.05
		local alpha = math.max(k * (0.9 + grain * 0.25), fleck) * math.clamp((1 - r) / 0.12, 0, 1)
		return shade * 1.2, shade, shade * 0.85, alpha
	end)
end

local art = nil
local function images()
	if art then
		return art
	end
	local made = { puffs = {}, flashes = {}, holes = {}, wounds = {} }
	local ok, problem = pcall(function()
		for i = 1, 6 do
			made.puffs[i] = Content.fromObject(puffImage(i * 11.3))
			made.flashes[i] = Content.fromObject(flashImage(i * 2.9 + 0.37))
		end
		made.glow = Content.fromObject(glowImage())
		made.scorch = Content.fromObject(scorchImage(4.3))
		for i = 1, 3 do
			made.wounds[i] = Content.fromObject(woundImage(i * 5.7 + 0.21))
		end
		for _, style in { "masonry", "metal", "wood", "glass" } do
			made.holes[style] = {}
			for i = 1, 2 do
				made.holes[style][i] = Content.fromObject(holeImage(i * 17 + #style, style))
			end
		end
	end)
	if not ok then
		warn("[WeaponFx] effect images unavailable: " .. tostring(problem))
		return nil
	end
	art = made
	return art
end

local folder = workspace:FindFirstChild("WeaponFx") or Instance.new("Folder")
folder.Name = "WeaponFx"
folder.Parent = workspace

local function ghost(name: string, size: Vector3): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Transparency = 1
	part.Anchored, part.CanCollide, part.CanQuery, part.CanTouch = true, false, false, false
	part.CastShadow = false
	return part
end

local holder = ghost("Emitters", Vector3.one * 0.05)
holder.Parent = folder

local function sprite(content, size: number, position: Vector3)
	local at = Instance.new("Attachment")
	at.Parent = holder
	at.WorldPosition = position
	local board = Instance.new("BillboardGui")
	board.Size = UDim2.fromScale(size * 1.42, size * 1.42)
	board.LightInfluence = 0.65
	board.ResetOnSpawn = false
	local label = Instance.new("ImageLabel")
	label.BackgroundTransparency = 1
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Position = UDim2.fromScale(0.5, 0.5)
	label.Size = UDim2.fromScale(1 / 1.42, 1 / 1.42)
	label.ImageContent = content
	label.Rotation = range(0, 360)
	label.Parent = board
	board.Parent = at
	return at, board, label
end

local puffs, chunks, holes, sparks = {}, {}, {}, {}
local flashes = {}

local function puff(position: Vector3, velocity: Vector3, color: Color3, size0: number, size1: number, life: number,
	alpha: number, rise: number)
	local shared = images()
	if not shared then
		return
	end
	if #puffs >= MAX_PUFFS then
		table.remove(puffs, 1).at:Destroy()
	end
	local at, board, label = sprite(shared.puffs[random:NextInteger(1, #shared.puffs)], size0, position)
	label.ImageColor3 = color
	label.ImageTransparency = 1
	table.insert(puffs, {
		at = at, board = board, label = label, position = position, velocity = velocity, age = 0, life = life,
		size0 = size0, size1 = size1, alpha = alpha, rise = rise, spin = range(-25, 25),
	})
end

local function chunk(position: Vector3, velocity: Vector3, color: Color3, material: Enum.Material, size: Vector3, life: number)
	if #chunks >= MAX_CHUNKS then
		table.remove(chunks, 1).part:Destroy()
	end
	local part = Instance.new("WedgePart")
	part.Name = "Chunk"
	part.Size = size
	part.Color = color
	part.Material = material
	part.CFrame = CFrame.new(position) * CFrame.Angles(range(-3, 3), range(-3, 3), range(-3, 3))
	part.CanTouch, part.CanQuery, part.CastShadow = false, false, false
	part.CustomPhysicalProperties = PhysicalProperties.new(2.4, 0.6, 0.25)
	part.Parent = folder
	part.AssemblyLinearVelocity = velocity
	part.AssemblyAngularVelocity = Vector3.new(range(-25, 25), range(-25, 25), range(-25, 25))
	table.insert(chunks, { part = part, age = 0, life = life })
end

local function spark(position: Vector3, velocity: Vector3)
	local part = ghost("Spark", Vector3.new(0.025, 0.025, 0.3))
	part.Transparency = 0
	part.Anchored = false
	part.Massless = true
	part.Material = Enum.Material.Neon
	part.Color = Color3.fromRGB(255, 196, 110)
	part.CFrame = CFrame.lookAt(position, position + velocity)
	local still = Instance.new("BodyForce")
	still.Force = Vector3.new(0, part:GetMass() * workspace.Gravity, 0)
	still.Parent = part
	part.Parent = folder
	part.AssemblyLinearVelocity = velocity
	table.insert(sparks, { part = part, velocity = velocity, age = 0, life = range(0.1, 0.22) })
end

local STYLES = {
	metal = { Enum.Material.Metal, Enum.Material.CorrodedMetal, Enum.Material.DiamondPlate, Enum.Material.Foil },
	wood = { Enum.Material.Wood, Enum.Material.WoodPlanks, Enum.Material.Cardboard },
	glass = { Enum.Material.Glass, Enum.Material.Ice, Enum.Material.ForceField },
	soft = { Enum.Material.Grass, Enum.Material.LeafyGrass, Enum.Material.Sand, Enum.Material.Ground, Enum.Material.Mud,
		Enum.Material.Snow, Enum.Material.Fabric },
}

local function styleOf(material: Enum.Material): string
	for style, list in STYLES do
		if table.find(list, material) then
			return style
		end
	end
	return "masonry"
end

local IMPACT = {
	masonry = { hole = 0.95, puffs = 5, chips = 9, dust = 0.72 },
	metal = { hole = 0.45, puffs = 1, chips = 0, dust = 0.35 },
	wood = { hole = 0.7, puffs = 2, chips = 8, dust = 0.45 },
	glass = { hole = 1.6, puffs = 1, chips = 8, dust = 0.25 },
	soft = { hole = 0, puffs = 5, chips = 6, dust = 0.7 },
}

local function scatter(normal: Vector3, spread: number): Vector3
	return (normal + random:NextUnitVector() * spread).Unit
end

function WeaponFx.wound(size: number): Part?
	local shared = images()
	if not shared then
		return nil
	end
	local plate = ghost("Wound", Vector3.new(size, size, 0.001))
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = Vector2.new(96, 96)
	gui.LightInfluence = 1
	local label = Instance.new("ImageLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.ImageContent = shared.wounds[random:NextInteger(1, #shared.wounds)]
	label.Parent = gui
	gui.Parent = plate
	return plate
end

function WeaponFx.blood(position: Vector3, normal: Vector3, direction: Vector3, scale: number)
	local dark, bright = Color3.fromRGB(96, 6, 6), Color3.fromRGB(150, 16, 12)
	for _ = 1, math.max(1, math.round(3 * scale)) do
		puff(position + normal * 0.08, scatter(normal, 0.6) * range(2, 6), dark:Lerp(bright, random:NextNumber()),
			range(0.12, 0.22), range(0.5, 1) * (0.6 + scale * 0.4), range(0.25, 0.5), range(0.6, 0.85), -5)
	end
	puff(position + direction * 1.1, direction * range(4, 8), dark, 0.15, range(0.6, 1) * scale + 0.2,
		range(0.25, 0.45), 0.55, -6)
	for _ = 1, math.max(1, math.round(6 * scale)) do
		local size = range(0.035, 0.08)
		chunk(position + normal * 0.12, scatter(normal, 0.85) * range(5, 14) + UP * range(1, 6),
			dark:Lerp(bright, random:NextNumber()), Enum.Material.SmoothPlastic,
			Vector3.new(size, size, size * range(1, 2)), range(0.7, 1.3))
	end
end

local function addHole(hit: RaycastResult, style: string, color: Color3, size: number)
	local shared = images()
	if not shared then
		return
	end
	local plate = ghost("BulletHole", Vector3.new(size, size, 0.001))
	plate.CFrame = CFrame.lookAt(hit.Position + hit.Normal * 0.012, hit.Position + hit.Normal * 2,
		if math.abs(hit.Normal.Y) > 0.99 then Vector3.zAxis else UP) * CFrame.Angles(0, 0, range(-math.pi, math.pi))
	if style == "wood" then
		plate.CFrame = CFrame.lookAt(plate.Position, plate.Position + hit.Normal,
			if math.abs(hit.Normal.Y) > 0.99 then Vector3.zAxis else UP)
	end
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = Vector2.new(128, 128)
	gui.LightInfluence = 1
	local label = Instance.new("ImageLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.ImageContent = shared.holes[style][random:NextInteger(1, 2)]
	label.ImageColor3 = if style == "glass" then Color3.fromRGB(225, 235, 240)
		elseif style == "metal" then color:Lerp(Color3.fromRGB(215, 215, 220), 0.55)
		else color:Lerp(Color3.fromRGB(225, 218, 205), 0.3)
	label.Parent = gui
	gui.Parent = plate
	if not hit.Instance:IsA("Terrain") and not hit.Instance.Anchored then
		plate.Anchored = false
		plate.Massless = true
		local weld = Instance.new("WeldConstraint")
		weld.Part0, weld.Part1 = plate, hit.Instance
		weld.Parent = plate
	end
	plate.Parent = folder
	table.insert(holes, plate)
	if #holes > MAX_HOLES then
		table.remove(holes, 1):Destroy()
	end
end

local function impact(hit: RaycastResult, direction: Vector3, scale: number)
	local part = hit.Instance
	local model = part:FindFirstAncestorOfClass("Model")
	if model and model:FindFirstChildOfClass("Humanoid") then
		return
	end
	local style = styleOf(hit.Material)
	local color
	if part:IsA("Terrain") then
		local ok, result = pcall(part.GetMaterialColor, part, hit.Material)
		color = if ok then result else Color3.fromRGB(130, 120, 105)
	else
		color = part.Color
	end
	local config = IMPACT[style]
	local normal = hit.Normal
	local position = hit.Position
	local dust = color:Lerp(Color3.fromRGB(188, 182, 170), 0.6)
	if config.hole > 0 then
		addHole(hit, style, color, config.hole * range(0.85, 1.15) * (0.7 + scale * 0.3))
	end
	for i = 1, math.max(1, math.round(config.puffs * scale)) do
		local jet = i <= 2
		puff(position + normal * 0.15,
			scatter(normal, if jet then 0.25 else 0.8) * (if jet then range(7, 13) else range(2, 6)),
			dust, range(0.25, 0.45), range(1.6, 2.8) * (if jet then 1 else 1.25), range(0.7, 1.5),
			config.dust * range(0.75, 1.1), if jet then -1.5 else 0.6)
	end
	if style == "masonry" then
		puff(position + normal * 0.3, normal * range(0.3, 0.9), dust, 0.5, range(2.4, 3.4), range(1.8, 2.6), 0.34, 0.45)
	end
	local out = direction - normal * 2 * direction:Dot(normal)
	for i = 1, math.round(config.chips * scale) do
		local big = i <= 2 and style == "masonry"
		local base = if big then range(0.13, 0.22) else range(0.04, 0.1)
		local size = Vector3.new(base, base * range(0.4, 0.9), base * range(0.7, 1.4))
		if style == "wood" then
			size = Vector3.new(base * 0.35, base * 0.35, base * range(2, 4))
		elseif style == "glass" then
			size = Vector3.new(0.02, base, base * range(1, 2))
		end
		local shade = color:Lerp(if random:NextNumber() < 0.5 then Color3.new(0, 0, 0) else Color3.new(1, 1, 1), range(0, 0.18))
		chunk(position + normal * (0.12 + base), scatter(normal, 0.75) * range(8, 22) + out * range(0, 3) + UP * range(2, 8),
			shade, if part:IsA("Terrain") then hit.Material else part.Material, size, range(2.5, 4.5))
	end
	if style == "metal" then
		for _ = 1, random:NextInteger(5, 9) do
			spark(position + normal * 0.1, scatter(out.Unit:Lerp(normal, 0.4).Unit, 0.6) * range(18, 40))
		end
	elseif style == "masonry" and random:NextNumber() < 0.35 then
		for _ = 1, 3 do
			spark(position + normal * 0.1, scatter(normal, 0.8) * range(10, 22))
		end
	end
end

local fireballs, scorches = {}, {}
local shake = 0
local MAX_SCORCHES = 8
local SCORCH_HOLD = 14
local SCORCH_FADE = 8

local function scorch(hit: RaycastResult)
	local shared = images()
	if not shared then
		return
	end
	local size = range(10, 12)
	local plate = ghost("Scorch", Vector3.new(size, size, 0.001))
	local at = hit.Position + hit.Normal * 0.025
	plate.CFrame = CFrame.lookAt(at, at + hit.Normal, if math.abs(hit.Normal.Y) > 0.99 then Vector3.zAxis else UP)
		* CFrame.Angles(0, 0, range(-math.pi, math.pi))
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = Vector2.new(192, 192)
	gui.LightInfluence = 1
	local label = Instance.new("ImageLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.ImageContent = shared.scorch
	label.Parent = gui
	gui.Parent = plate
	plate.Parent = folder
	table.insert(scorches, { part = plate, label = label, age = 0 })
	if #scorches > MAX_SCORCHES then
		table.remove(scorches, 1).part:Destroy()
	end
end

local function fireball(position: Vector3, velocity: Vector3, size: number, life: number)
	local shared = images()
	if not shared then
		return
	end
	local at, board, label = sprite(shared.flashes[random:NextInteger(1, #shared.flashes)], size * 0.3, position)
	board.LightInfluence = 0
	board.Brightness = range(3, 6)
	table.insert(fireballs, {
		at = at, board = board, label = label, position = position, velocity = velocity, size = size,
		age = 0, life = life, spin = range(-70, 70),
	})
end

function WeaponFx.explode(position: Vector3)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore = { folder, workspace.CurrentCamera, workspace:FindFirstChild("Zombies") }
	local player = game:GetService("Players").LocalPlayer
	if player.Character then
		table.insert(ignore, player.Character)
	end
	params.FilterDescendantsInstances = ignore
	params.RespectCanCollide = true
	local ground = workspace:Raycast(position + UP, -UP * 7, params)

	local color, material = Color3.fromRGB(105, 92, 76), Enum.Material.Slate
	if ground then
		material = ground.Material
		if ground.Instance:IsA("Terrain") then
			local ok, result = pcall(ground.Instance.GetMaterialColor, ground.Instance, material)
			if ok then
				color = result
			end
		else
			color = ground.Instance.Color
		end
		scorch(ground)
	end
	local center = position + UP * 0.8

	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 160, 70)
	light.Brightness, light.Range, light.Shadows = 14, 48, true
	local lamp = Instance.new("Attachment")
	lamp.Parent = holder
	lamp.WorldPosition = center + UP
	light.Parent = lamp
	table.insert(fireballs, { at = lamp, light = light, age = 0, life = 0.4 })

	fireball(center, Vector3.zero, 11, 0.18)
	for _ = 1, 14 do
		local out = random:NextUnitVector()
		out = Vector3.new(out.X, math.abs(out.Y), out.Z)
		fireball(center + out * range(0.3, 1.4), out * range(5, 16), range(3, 6.5), range(0.22, 0.5))
	end
	local dust = color:Lerp(Color3.fromRGB(150, 138, 120), 0.5)
	for i = 1, 26 do
		local angle = i / 26 * math.pi * 2 + range(-0.15, 0.15)
		puff(position + UP * 0.3, Vector3.new(math.cos(angle), range(0.02, 0.18), math.sin(angle)) * range(18, 36),
			dust, 1, range(3.5, 6), range(1.1, 2), range(0.45, 0.65), 0.5)
	end
	for _ = 1, 22 do
		local shade = random:NextInteger(38, 105)
		local out = random:NextUnitVector()
		puff(center + out * range(0, 1.6), Vector3.new(out.X * 7, math.abs(out.Y) * 14 + 3, out.Z * 7),
			Color3.fromRGB(shade, shade, shade), range(1.2, 2.5), range(5, 9), range(2.2, 4.5), range(0.5, 0.75), range(1.2, 3))
	end
	for _ = 1, 8 do
		puff(position + UP * 0.5, Vector3.new(range(-2, 2), range(22, 42), range(-2, 2)), dust,
			0.6, range(2, 3.5), range(0.9, 1.6), 0.7, -6)
	end
	for _ = 1, 40 do
		local out = random:NextUnitVector()
		spark(center, Vector3.new(out.X, math.abs(out.Y) + 0.1, out.Z) * range(30, 85))
	end
	for i = 1, 34 do
		local base = if i <= 7 then range(0.3, 0.6) else range(0.08, 0.24)
		local angle = range(0, math.pi * 2)
		local shade = color:Lerp(Color3.new(0, 0, 0), range(0, 0.45))
		chunk(position + Vector3.new(math.cos(angle) * range(0.2, 1.6), 0.4, math.sin(angle) * range(0.2, 1.6)),
			Vector3.new(math.cos(angle) * range(5, 26), range(24, 62), math.sin(angle) * range(5, 26)),
			shade, material, Vector3.new(base, base * range(0.45, 0.9), base * range(0.7, 1.5)), range(3, 5.5))
	end

	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if root then
		shake = math.max(shake, math.clamp(1 - (root.Position - position).Magnitude / 60, 0, 1))
	end
	if WeaponFx.onBlast then
		WeaponFx.onBlast(center)
	end
end

local kicked = CFrame.identity
RunService:BindToRenderStep("BlastShakeUndo", Enum.RenderPriority.Camera.Value - 1, function()
	workspace.CurrentCamera.CFrame *= kicked:Inverse()
	kicked = CFrame.identity
end)
RunService:BindToRenderStep("BlastShake", Enum.RenderPriority.Camera.Value + 1, function(dt: number)
	shake = math.max(shake - dt * 1.8, 0)
	if shake > 0 then
		local t, power = os.clock() * 24, shake * shake * 0.07
		kicked = CFrame.Angles(math.noise(t, 1.5) * power, math.noise(t, 7.5) * power, math.noise(t, 13.5) * power * 1.4)
		workspace.CurrentCamera.CFrame *= kicked
	end
end)

local function cast(origin: Vector3, direction: Vector3, passed: { Instance }?): RaycastResult?
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore = { folder, workspace.CurrentCamera }
	local character = game:GetService("Players").LocalPlayer.Character
	if character then
		table.insert(ignore, character)
	end
	if passed then
		table.move(passed, 1, #passed, #ignore + 1, ignore)
	end
	params.FilterDescendantsInstances = ignore
	for _ = 1, 8 do
		local hit = workspace:Raycast(origin, direction * RANGE, params)
		if not hit or hit.Instance:IsA("Terrain") or hit.Instance.Transparency < 0.98
			or hit.Instance:GetAttribute("Bone") then
			return hit
		end
		params:AddToFilter(hit.Instance)
	end
	return nil
end

local muzzles = {}
local function muzzleVertices(weapon)
	local found = muzzles[weapon.name]
	if found then
		return found
	end
	local function depth(v: number): number
		return weapon:Rest(v).Z
	end
	local used, front = {}, math.huge
	for i = 0, weapon.triangles * 3 - 1 do
		local v = buffer.readu16(weapon.indices, i * 2)
		used[v] = true
		front = math.min(front, depth(v))
	end
	found = {}
	for v in used do
		if depth(v) <= front + 0.8 then
			table.insert(found, v)
		end
	end
	muzzles[weapon.name] = found
	return found
end

local function muzzlePosition(weapon): Vector3
	local list = muzzleVertices(weapon)
	local total = Vector3.zero
	for _, v in list do
		total += weapon.current[v]
	end
	return weapon.body.part.CFrame:PointToWorldSpace(total / #list * weapon.scale)
		+ workspace.CurrentCamera.CFrame.LookVector * 0.07
end

-- each layer: distance along the barrel and size (both in flash sizes), peak opacity, brightness
local LAYERS = {
	{ 0, 1.9, 0.55, 2, glow = true },
	{ 0.08, 1, 0.95, 3.5 },
	{ 0.42, 0.72, 0.85, 3 },
	{ 0.02, 0.5, 1, 6 },
}

local function flash(weapon, profile)
	local shared = images()
	if not shared then
		return
	end
	local position = muzzlePosition(weapon)
	local look = workspace.CurrentCamera.CFrame.LookVector
	local size = profile.flash * range(0.85, 1.2) * (1 - 0.3 * Aim.amount) -- smaller down the sights
	local layers = {}
	for _, layer in LAYERS do
		local content = if layer.glow then shared.glow else shared.flashes[random:NextInteger(1, #shared.flashes)]
		local along = size * layer[1] * range(0.8, 1.2)
		local at, board, label = sprite(content, size * layer[2] * range(0.85, 1.15), position + look * along)
		board.LightInfluence = 0
		board.Brightness = layer[4]
		label.ImageTransparency = 1 - layer[3]
		table.insert(layers, { at = at, label = label, along = along, alpha = layer[3] })
	end
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 180, 100)
	light.Brightness = 3 + size * 2
	light.Range = 12 + size * 10
	light.Shadows = true
	light.Parent = layers[2].at
	table.insert(flashes, {
		layers = layers, light = light, peak = light.Brightness, weapon = weapon,
		age = 0, life = range(0.055, 0.085),
	})
end

local smoking = {} -- barrels still giving off wisps

local MAX_EMBERS = 90
local embers = {}

local function ember(position: Vector3, velocity: Vector3)
	if #embers >= MAX_EMBERS then
		table.remove(embers, 1).part:Destroy()
	end
	local part = ghost("Ember", Vector3.one * 0.05)
	part.CFrame = CFrame.new(position)
	local width = range(0.012, 0.028)
	local top, bottom = Instance.new("Attachment"), Instance.new("Attachment")
	top.Position, bottom.Position = Vector3.new(0, width / 2, 0), Vector3.new(0, -width / 2, 0)
	top.Parent, bottom.Parent = part, part
	local trail = Instance.new("Trail")
	trail.Attachment0, trail.Attachment1 = top, bottom
	trail.FaceCamera = true
	trail.LightEmission = 1
	trail.LightInfluence = 0
	trail.Brightness = 5
	trail.Lifetime = range(0.06, 0.11)
	trail.MinLength = 0.005
	trail.Color = ColorSequence.new(Color3.fromRGB(255, 240, 190), Color3.fromRGB(255, 120, 30))
	trail.Transparency = NumberSequence.new(0, 1)
	trail.WidthScale = NumberSequence.new(1, 0.2)
	trail.Parent = part
	part.Parent = folder
	local forward = velocity.Unit
	local side = forward:Cross(if math.abs(forward.Y) > 0.95 then Vector3.xAxis else UP).Unit
	local turn = CFrame.fromAxisAngle(forward, range(0, math.pi * 2))
	side = turn:VectorToWorldSpace(side)
	table.insert(embers, {
		part = part, position = position, velocity = velocity, side = side, other = forward:Cross(side),
		phase = range(0, math.pi * 2), rate = range(45, 80), sway = range(0.04, 0.11),
		age = 0, life = range(0.18, 0.4),
	})
end

local function burst(weapon, profile)
	local camera = workspace.CurrentCamera.CFrame
	local position = muzzlePosition(weapon)
	local calm = 1 - 0.5 * Aim.amount
	for _ = 1, math.floor((5 + profile.flash * 6) * calm + range(0, 3)) do
		local out = camera.RightVector * range(-0.65, 0.65) + camera.UpVector * range(-0.4, 0.7)
		ember(position, (camera.LookVector + out).Unit * range(9, 24) * (0.7 + profile.flash * 0.3))
	end
end

local function drift(dt: number)
	for i = #embers, 1, -1 do
		local e = embers[i]
		e.age += dt
		if e.age >= e.life then
			e.velocity = Vector3.zero
			if e.age >= e.life + 0.12 then
				e.part:Destroy()
				table.remove(embers, i)
			end
		else
			e.velocity *= math.exp(-dt * 3.5)
			e.velocity -= UP * (14 * dt)
			e.position += e.velocity * dt
			local angle = e.phase + e.age * e.rate
			local reach = e.sway * math.min(e.age * 14, 1)
			e.part.CFrame = CFrame.new(e.position
				+ e.side * (math.sin(angle) * reach)
				+ e.other * (math.sin(angle * 0.6 + e.phase) * reach * 0.5))
		end
	end
end

local function muzzleSmoke(weapon, profile)
	local camera = workspace.CurrentCamera
	local look, right = camera.CFrame.LookVector, camera.CFrame.RightVector
	local position = muzzlePosition(weapon) + look * 0.12
	local clear = 1 - 0.5 * Aim.amount
	local size = profile.flash
	for _ = 1, random:NextInteger(profile.puffs, profile.puffs + 2) do
		local shade = random:NextInteger(165, 215)
		local jet = random:NextNumber() -- fast thin jets mixed with slow thick billows
		local drift = right * range(-0.7, 0.7) + UP * range(-0.1, 0.8)
		puff(position + look * range(0, 0.35), look * (0.3 + jet * jet * 1.3) * profile.speed + drift,
			Color3.fromRGB(shade, shade, shade), size * range(0.22, 0.5), size * range(1.3, 2.9),
			profile.life * range(0.6, 1.7), profile.alpha * range(0.8, 1.6) * clear, range(0.4, 1.3))
	end
	local barrel = smoking[weapon] or { heat = 0, wait = 0 }
	barrel.heat = math.min(barrel.heat + 0.25 + size * 0.35, 1.6)
	smoking[weapon] = barrel
end

local function wisps(dt: number)
	for weapon, barrel in smoking do
		barrel.heat -= dt
		if barrel.heat <= 0 or not (weapon.body and weapon.body.part.Parent) then
			smoking[weapon] = nil
			continue
		end
		barrel.wait -= dt
		if barrel.wait <= 0 then
			barrel.wait = range(0.06, 0.11)
			local side = workspace.CurrentCamera.CFrame.RightVector * range(-0.12, 0.12)
			puff(muzzlePosition(weapon), side + UP * range(0.25, 0.55), Color3.fromRGB(200, 200, 200),
				range(0.05, 0.1), range(0.3, 0.6), range(0.7, 1.3),
				0.22 * math.min(barrel.heat, 1) * (1 - 0.6 * Aim.amount), 0.5)
		end
	end
end

function WeaponFx.prepare()
	Casings.prepare()
	images()
end

function WeaponFx.fire(weapon)
	local profile = profileFor(weapon.name)
	if not profile or not weapon.body or not weapon.body.part.Parent then
		return
	end
	Casings.fired(weapon)
	flash(weapon, profile)
	muzzleSmoke(weapon, profile)
	burst(weapon, profile)
	if string.find(weapon.name, "panzer", 1, true) then
		return
	end
	local camera = workspace.CurrentCamera.CFrame
	local pellets = profile.pellets or 1
	local struck = false
	for _ = 1, pellets do
		local angle, off = range(0, math.pi * 2), math.sqrt(random:NextNumber()) * profile.spread
		local direction = (camera.LookVector + camera.RightVector * math.cos(angle) * off
			+ camera.UpVector * math.sin(angle) * off).Unit
		-- heavy bullets carry on through flesh and stop at the first solid thing
		local through = if WeaponFx.pierce then WeaponFx.pierce(weapon.name, pellets) else 1
		local passed, bullet = {}, {}
		for _ = 1, through do
			local hit = cast(camera.Position, direction, passed)
			if not hit then
				break
			end
			local model = hit.Instance:FindFirstAncestorOfClass("Model")
			local humanoid = model and model:FindFirstChildOfClass("Humanoid")
			if not humanoid then
				impact(hit, direction, if pellets > 1 then 0.35 else 1)
				break
			end
			struck = true
			table.insert(passed, hit.Instance)
			if WeaponFx.onFlesh then
				WeaponFx.onFlesh(hit, direction, weapon.name, pellets, bullet)
			end
		end
	end
	return struck
end

function WeaponFx.reload(weapon, duration: number)
	Casings.reload(weapon, duration)
end

local function step(dt: number)
	wisps(dt)
	drift(dt)
	for i = #fireballs, 1, -1 do
		local f = fireballs[i]
		f.age += dt
		local t = f.age / f.life
		if t >= 1 then
			f.at:Destroy()
			table.remove(fireballs, i)
		elseif f.light then
			f.light.Brightness = 14 * (1 - t) ^ 2
		else
			f.velocity *= math.exp(-dt * 6)
			f.position += f.velocity * dt
			f.at.WorldPosition = f.position
			local size = f.size * (0.3 + 0.7 * (1 - (1 - t) ^ 3)) * 1.42
			f.board.Size = UDim2.fromScale(size, size)
			f.label.ImageTransparency = math.clamp(t ^ 1.6, 0, 1)
			f.label.ImageColor3 = Color3.new(1, 1, 1):Lerp(Color3.fromRGB(190, 70, 30), t)
			f.label.Rotation += f.spin * dt
		end
	end
	for i = #scorches, 1, -1 do
		local s = scorches[i]
		s.age += dt
		local fade = math.clamp((s.age - SCORCH_HOLD) / SCORCH_FADE, 0, 1)
		s.label.ImageTransparency = fade
		if fade >= 1 then
			s.part:Destroy()
			table.remove(scorches, i)
		end
	end
	for i = #flashes, 1, -1 do
		local f = flashes[i]
		f.age += dt
		if (f.age >= f.life and f.shown) or not f.weapon.body then
			for _, layer in f.layers do
				layer.at:Destroy()
			end
			table.remove(flashes, i)
		else
			f.shown = true
			local k = math.clamp(1 - f.age / f.life, 0.25, 1)
			local position = muzzlePosition(f.weapon)
			local look = workspace.CurrentCamera.CFrame.LookVector
			for _, layer in f.layers do
				layer.at.WorldPosition = position + look * layer.along
				layer.label.ImageTransparency = 1 - layer.alpha * k
			end
			f.light.Brightness = f.peak * k
		end
	end
	for i = #puffs, 1, -1 do
		local p = puffs[i]
		p.age += dt
		local t = p.age / p.life
		if t >= 1 then
			p.at:Destroy()
			table.remove(puffs, i)
		else
			p.velocity *= math.exp(-dt * 3)
			p.velocity += UP * (p.rise * dt)
			p.position += p.velocity * dt
			p.at.WorldPosition = p.position
			local grow = 1 - (1 - t) ^ 3
			local size = (p.size0 + (p.size1 - p.size0) * grow) * 1.42
			p.board.Size = UDim2.fromScale(size, size)
			p.label.ImageTransparency = 1 - math.clamp(p.alpha * math.min(1, t / 0.06) * (1 - t) ^ 1.5, 0, 1)
			p.label.Rotation += p.spin * dt
		end
	end
	for i = #chunks, 1, -1 do
		local c = chunks[i]
		c.age += dt
		if c.age >= c.life or not c.part.Parent then
			c.part:Destroy()
			table.remove(chunks, i)
		elseif c.age > c.life - 0.6 then
			c.part.Transparency = 1 - (c.life - c.age) / 0.6
		end
	end
	for i = #sparks, 1, -1 do
		local s = sparks[i]
		s.age += dt
		if s.age >= s.life then
			s.part:Destroy()
			table.remove(sparks, i)
		else
			s.part.Transparency = s.age / s.life
		end
	end
end

RunService:BindToRenderStep("WeaponFx", Enum.RenderPriority.Camera.Value + 3, step)

return WeaponFx

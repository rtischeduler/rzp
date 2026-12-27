local AssetService = game:GetService("AssetService")

local rgb = Color3.fromRGB
local Model = {}

local LOOKS = {
	{ tunic = rgb(82, 84, 66), trousers = rgb(62, 60, 52), skin = rgb(128, 138, 112), helmet = rgb(66, 70, 56), hair = rgb(46, 40, 32) },
	{ tunic = rgb(92, 76, 58), trousers = rgb(58, 54, 50), skin = rgb(142, 130, 118), helmet = nil, hair = rgb(30, 26, 22) },
	{ tunic = rgb(70, 78, 84), trousers = rgb(50, 52, 56), skin = rgb(116, 126, 120), helmet = rgb(72, 68, 56), hair = rgb(72, 62, 48) },
}
Model.looks = #LOOKS

local BOOT = rgb(34, 29, 25)
local LEATHER = rgb(48, 36, 26)
local BLOOD = rgb(78, 14, 10)
local DARK = rgb(20, 8, 6)

local function mottle(color: Color3, p: Vector3, seed: number, gore: number): Color3
	local a = math.noise(p.X * 3.1 + seed, p.Y * 3.1, p.Z * 3.1)
	local b = math.noise(p.X * 1.7, p.Y * 1.7 + seed * 2, p.Z * 1.7)
	local out = color:Lerp(Color3.new(0, 0, 0), math.clamp(a * 0.55, 0, 0.4)):Lerp(Color3.new(1, 1, 1), math.clamp(-a * 0.2, 0, 0.12))
	if b > gore then
		out = out:Lerp(BLOOD, math.clamp((b - gore) * 4, 0, 0.9))
	end
	return out
end

local function loft(mesh: EditableMesh, bounds, rings, sides: number, shade)
	local grid = {}
	for i, ring in rings do
		local y, rx, rz = ring[1], ring[2], ring[3]
		grid[i] = {}
		for j = 0, sides - 1 do
			local angle = j / sides * math.pi * 2
			local position = Vector3.new(math.cos(angle) * rx, y, math.sin(angle) * rz)
			local moved, color = shade(position, i)
			bounds.low, bounds.high = bounds.low:Min(moved), bounds.high:Max(moved)
			grid[i][j] = { mesh:AddVertex(moved), mesh:AddColor(color, 1) }
		end
	end
	local function triangle(a, b, c)
		local face = mesh:AddTriangle(a[1], b[1], c[1])
		mesh:SetFaceColors(face, { a[2], b[2], c[2] })
	end
	for i = 1, #rings - 1 do
		for j = 0, sides - 1 do
			local k = (j + 1) % sides
			triangle(grid[i][j], grid[i + 1][j], grid[i + 1][k])
			triangle(grid[i][j], grid[i + 1][k], grid[i][k])
		end
	end
end

local function finish(part: BasePart, material: Enum.Material)
	part.Material = material
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = true
end

local function build(index: number)
	local look = LOOKS[index]
	local pieces = {}

	local function add(name: string, bones, material: Enum.Material, lofts)
		local mesh = AssetService:CreateEditableMesh()
		local bounds = { low = Vector3.one * math.huge, high = -Vector3.one * math.huge }
		for _, shape in lofts do
			loft(mesh, bounds, shape[2], shape[1], shape[3])
		end
		local part = AssetService:CreateMeshPartAsync(Content.fromObject(mesh))
		part.Color = Color3.new(1, 1, 1)
		part.Name = name
		finish(part, material)
		for i, bone in bones do
			local copy = if i == 1 then part else part:Clone()
			copy:SetAttribute("Bone", bone)
			table.insert(pieces, { part = copy, bone = bone, offset = (bounds.low + bounds.high) / 2 })
		end
	end

	local function cloth(color: Color3, seed: number, extra)
		return function(p: Vector3)
			local fold = 1 + math.noise(p.X * 4 + seed, p.Y * 6, p.Z * 4) * 0.12
			local moved = Vector3.new(p.X * fold, p.Y, p.Z * fold)
			local tone = mottle(color, p, seed + index, 0.28)
			if extra then
				tone = extra(p, tone)
			end
			return moved, tone
		end
	end

	local function flesh(seed: number)
		return function(p: Vector3)
			local lump = 1 + math.noise(p.X * 7 + seed, p.Y * 7, p.Z * 7) * 0.1
			return Vector3.new(p.X * lump, p.Y, p.Z * lump), mottle(look.skin, p, seed + index, 0.22)
		end
	end

	add("abdomen", { "abdomen" }, Enum.Material.Fabric, { { 18, {
		{ -0.32, 0.05, 0.05 }, { -0.26, 0.5, 0.34 }, { -0.05, 0.62, 0.42 }, { 0.12, 0.6, 0.4 }, { 0.16, 0.57, 0.39 },
		{ 0.28, 0.57, 0.39 }, { 0.32, 0.54, 0.37 }, { 0.55, 0.56, 0.37 }, { 0.75, 0.6, 0.38 }, { 0.85, 0.05, 0.05 },
	}, cloth(look.tunic, 3, function(p, tone)
		if p.Y < 0.1 then
			return mottle(look.trousers, p, 9, 0.3)
		elseif p.Y < 0.31 then
			return if math.abs(p.X) < 0.13 and p.Z < 0 then rgb(120, 112, 92) else LEATHER
		end
		return tone
	end) } })

	add("chest", { "chest" }, Enum.Material.Fabric, { { 22, {
		{ -0.15, 0.05, 0.05 }, { -0.08, 0.56, 0.37 }, { 0.2, 0.66, 0.42 }, { 0.5, 0.78, 0.45 }, { 0.75, 0.86, 0.44 },
		{ 0.95, 0.8, 0.38 }, { 1.08, 0.52, 0.3 }, { 1.16, 0.25, 0.24 }, { 1.2, 0.2, 0.2 },
	}, cloth(look.tunic, 5, function(p, tone)
		if p.Z < 0 then
			local tear = math.noise(p.X * 3 + index * 5, p.Y * 3, 0.3)
			if tear > 0.3 and p.Y < 0.8 then
				return mottle(look.skin, p, 2, -0.05)
			end
			if math.abs(p.X) < 0.05 then
				return tone:Lerp(DARK, 0.6)
			end
			if p.Y > 0.98 and math.abs(p.X) < 0.22 then
				return mottle(look.skin, p, 4, 0.1)
			end
		end
		return tone
	end) } })

	local function skull(p: Vector3)
		local moved, tone = p, mottle(look.skin, p, 11 + index, 0.3)
		if p.Z < 0 then
			for _, side in { -0.17, 0.17 } do
				local d = Vector2.new(p.X - side, p.Y - 0.63).Magnitude
				if d < 0.15 then
					moved += Vector3.new(0, 0, 0.1 * (1 - d / 0.15))
					tone = tone:Lerp(DARK, math.clamp(1.3 - d / 0.13, 0, 0.92))
				end
			end
			if math.abs(p.X) < 0.09 and p.Y > 0.44 and p.Y < 0.66 then
				moved -= Vector3.new(0, 0, 0.08 * (1 - math.abs(p.X) / 0.09))
			end
			if math.abs(p.X) < 0.2 and math.abs(p.Y - 0.3) < 0.08 then
				moved += Vector3.new(0, 0, 0.09)
				tone = if math.abs(p.Y - 0.33) < 0.025 and math.noise(p.X * 40, 0.5, index) > -0.1 then rgb(176, 160, 116) else DARK
			elseif p.Y < 0.3 and p.Y > 0.12 and math.abs(p.X) < 0.16 then
				tone = tone:Lerp(BLOOD, 0.55)
			end
			if p.Y > 0.7 and p.Y < 0.78 then
				moved -= Vector3.new(0, 0, 0.035)
			end
		end
		if p.Y > 0.86 or (p.Z > 0.12 and p.Y > 0.5) then
			if math.noise(p.X * 6, p.Y * 6 + index, p.Z * 6) > -0.15 then
				tone = mottle(look.hair, p, 1, 0.45)
			end
		end
		return moved, tone
	end
	local head = {
		{ -0.08, 0.19, 0.19 }, { 0.08, 0.2, 0.21 }, { 0.14, 0.24, 0.29 }, { 0.2, 0.3, 0.36 }, { 0.25, 0.33, 0.39 },
		{ 0.3, 0.35, 0.41 }, { 0.35, 0.37, 0.42 }, { 0.42, 0.39, 0.43 }, { 0.5, 0.41, 0.44 }, { 0.57, 0.42, 0.45 },
		{ 0.63, 0.42, 0.45 }, { 0.69, 0.42, 0.45 }, { 0.75, 0.42, 0.46 }, { 0.84, 0.4, 0.45 }, { 0.93, 0.35, 0.4 },
		{ 1.0, 0.26, 0.3 }, { 1.05, 0.14, 0.16 }, { 1.07, 0.01, 0.01 },
	}
	add("skull", { "head" }, Enum.Material.SmoothPlastic, { { 30, head, skull } })

	if look.helmet then
		add("helmet", { "head" }, Enum.Material.Metal, { { 24, {
			{ 0.76, 0.43, 0.47 }, { 0.75, 0.53, 0.58 }, { 0.79, 0.5, 0.55 }, { 0.92, 0.47, 0.52 },
			{ 1.05, 0.39, 0.44 }, { 1.15, 0.24, 0.28 }, { 1.19, 0.01, 0.01 },
		}, function(p: Vector3)
			return p, mottle(look.helmet, p, 17, 0.38)
		end } })
	end

	do
		local seed = 29
		add("upperArm", { "upperArmL", "upperArmR" }, Enum.Material.Fabric, { { 14, {
			{ -0.2, 0.02, 0.02 }, { -0.12, 0.23, 0.23 }, { 0.05, 0.29, 0.29 }, { 0.35, 0.25, 0.25 },
			{ 0.7, 0.21, 0.21 }, { 1.05, 0.2, 0.2 }, { 1.16, 0.02, 0.02 },
		}, cloth(look.tunic, seed) } })
		add("foreArm", { "foreArmL", "foreArmR" }, Enum.Material.SmoothPlastic, { { 14, {
			{ -0.13, 0.02, 0.02 }, { -0.04, 0.19, 0.19 }, { 0.2, 0.22, 0.22 }, { 0.42, 0.2, 0.2 }, { 0.46, 0.16, 0.16 },
			{ 0.75, 0.13, 0.11 }, { 1.0, 0.11, 0.09 }, { 1.05, 0.02, 0.02 },
		}, function(p: Vector3)
			if p.Y < 0.44 + math.noise(p.X * 9, p.Z * 9, seed) * 0.12 then
				return p, mottle(look.tunic, p, seed, 0.25)
			end
			return flesh(seed)(p)
		end } })
		local hand = { { 12, {
			{ -0.05, 0.02, 0.02 }, { 0.0, 0.11, 0.08 }, { 0.12, 0.17, 0.08 }, { 0.23, 0.17, 0.07 }, { 0.28, 0.02, 0.02 },
		}, flesh(seed + 1) } }
		for f, x in { -0.12, -0.04, 0.04, 0.12 } do
			local long = if f == 2 or f == 3 then 0.27 else 0.22
			table.insert(hand, { 7, {
				{ 0.2, 0.01, 0.01 }, { 0.23, 0.038, 0.038 }, { 0.23 + long * 0.55, 0.033, 0.033 },
				{ 0.23 + long, 0.02, 0.02 }, { 0.26 + long, 0.002, 0.002 },
			}, function(p: Vector3)
				local bend = math.max(p.Y - 0.3, 0)
				return p + Vector3.new(x, 0, bend * bend * 1.6), if p.Y > 0.2 + long then DARK else mottle(look.skin, p, f, 0.15)
			end })
		end
		add("hand", { "handL", "handR" }, Enum.Material.SmoothPlastic, hand)
		add("thigh", { "thighL", "thighR" }, Enum.Material.Fabric, { { 16, {
			{ -0.2, 0.02, 0.02 }, { -0.1, 0.3, 0.31 }, { 0.2, 0.34, 0.35 }, { 0.7, 0.28, 0.29 },
			{ 1.15, 0.23, 0.24 }, { 1.35, 0.21, 0.22 }, { 1.44, 0.02, 0.02 },
		}, cloth(look.trousers, seed + 2) } })
		add("shin", { "shinL", "shinR" }, Enum.Material.Fabric, { { 16, {
			{ -0.14, 0.02, 0.02 }, { -0.05, 0.22, 0.23 }, { 0.3, 0.23, 0.25 }, { 0.62, 0.2, 0.21 }, { 0.68, 0.24, 0.26 },
			{ 0.74, 0.22, 0.23 }, { 1.05, 0.19, 0.2 }, { 1.32, 0.18, 0.2 }, { 1.4, 0.02, 0.02 },
		}, function(p: Vector3)
			if p.Y > 0.65 then
				return p, mottle(BOOT, p, seed, 0.35)
			end
			return cloth(look.trousers, seed + 3)(p)
		end } })
		add("boot", { "footL", "footR" }, Enum.Material.SmoothPlastic, { { 16, {
			{ -0.2, 0.02, 0.02 }, { -0.14, 0.19, 0.17 }, { 0.1, 0.22, 0.18 }, { 0.35, 0.23, 0.14 },
			{ 0.52, 0.2, 0.11 }, { 0.6, 0.02, 0.02 },
		}, function(p: Vector3)
			return p, mottle(BOOT, p, seed, 0.3)
		end } })
	end

	for _, x in { -0.17, 0.17 } do
		local eye = Instance.new("Part")
		eye.Name = "eye"
		eye.Shape = Enum.PartType.Ball
		eye.Size = Vector3.one * 0.09
		eye.Color = rgb(214, 236, 140)
		finish(eye, Enum.Material.Neon)
		eye.CastShadow = false
		eye:SetAttribute("Bone", "head")
		table.insert(pieces, { part = eye, bone = "head", offset = Vector3.new(x, 0.63, -0.335) })
	end

	return pieces
end

local templates = {}

function Model.create(index: number)
	templates[index] = templates[index] or build(index)
	local model = Instance.new("Model")
	model.Name = "Zombie"
	local pieces = {}
	for _, piece in templates[index] do
		local part = piece.part:Clone()
		part.Parent = model
		table.insert(pieces, { part = part, bone = piece.bone, offset = CFrame.new(piece.offset) })
	end
	return model, pieces
end

return Model

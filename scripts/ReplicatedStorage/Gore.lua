-- body meshes, wounds, broken-off pieces and dangling flesh, all built with EditableMesh
local AssetService = game:GetService("AssetService")
local GoreMath = require(game:GetService("ReplicatedStorage"):WaitForChild("GoreMath"))

local Gore = {}

local SKIN = Color3.fromRGB(163, 162, 165)
local DARK = Color3.fromRGB(34, 30, 30)
local MEAT = Color3.fromRGB(122, 18, 16)
local DEEP = Color3.fromRGB(56, 5, 8)
local PINK = Color3.fromRGB(168, 54, 48)
local BONE = Color3.fromRGB(214, 202, 172)
local SHINE = 0.16
local MAX_DEBRIS = 28
local MAX_DANGLES = 14

local random = Random.new()
local templates = {}
local debris = {}
local dangles = {}
local floorParams = RaycastParams.new()

local SHAPES = {
	head = { half = Vector3.new(0.62, 0.62, 0.62), n = 2.2, rows = 18, sides = 24,
		profile = { { 0, 0.5 }, { 0.12, 0.84 }, { 0.3, 0.98 }, { 0.7, 1 }, { 0.88, 0.84 }, { 1, 0.42 } } },
	torso = { half = Vector3.new(1, 1, 0.5), n = 4.5, rows = 14, sides = 28,
		profile = { { 0, 0.9 }, { 0.1, 0.96 }, { 0.4, 0.93 }, { 0.75, 1.02 }, { 0.92, 0.99 }, { 1, 0.86 } } },
	arm = { half = Vector3.new(0.5, 1, 0.5), n = 3.2, rows = 10, sides = 16,
		profile = { { 0, 0.72 }, { 0.1, 0.98 }, { 0.45, 0.88 }, { 0.6, 0.94 }, { 0.9, 0.82 }, { 1, 0.66 } } },
	leg = { half = Vector3.new(0.5, 1, 0.5), n = 3.6, rows = 10, sides = 16,
		profile = { { 0, 0.92 }, { 0.15, 1 }, { 0.5, 0.88 }, { 0.62, 0.94 }, { 0.92, 0.86 }, { 1, 0.9 } } },
}

local function point(shape, t: number, j: number): Vector3
	local list = shape.profile
	local s = list[#list][2]
	for i = 2, #list do
		if t <= list[i][1] then
			local a, b = list[i - 1], list[i]
			s = a[2] + (b[2] - a[2]) * (t - a[1]) / (b[1] - a[1])
			break
		end
	end
	local angle = (j % shape.sides) / shape.sides * math.pi * 2
	local c, n = math.cos(angle), math.sin(angle)
	local e = 2 / shape.n
	return Vector3.new(math.sign(c) * math.abs(c) ^ e * shape.half.X * s, (t * 2 - 1) * shape.half.Y,
		math.sign(n) * math.abs(n) ^ e * shape.half.Z * s)
end

local function skinColor(kind: string, p: Vector3): Color3
	if kind == "head" and p.Z < -0.3 then
		local eye = Vector2.new(math.abs(p.X) - 0.21, p.Y - 0.1).Magnitude < 0.11
		local mouth = math.abs(p.X) < 0.26 and math.abs(p.Y + 0.22 - p.X * p.X * 0.6) < 0.055
		if eye or mouth then
			return DARK
		end
	end
	return SKIN:Lerp(DARK, math.clamp(math.noise(p.X * 4, p.Y * 4, p.Z * 4) * 0.35, 0, 0.18))
end

local function meat(p: Vector3): Color3
	local n = math.noise(p.X * 7 + 3.1, p.Y * 7, p.Z * 7)
	return if n > 0.12 then PINK elseif n < -0.15 then DEEP else MEAT
end

-- a triangle soup with shared corners, turned into one MeshPart
local function builder()
	return { points = {}, faces = {} }
end

local function tri(b, p1: Vector3, p2: Vector3, p3: Vector3, c1: Color3, c2: Color3?, c3: Color3?)
	table.insert(b.faces, { p1, p2, p3, c1, c2 or c1, c3 or c1 })
end

-- the far corners keep every mesh centred on the same origin with a known size
local function finish(b, box: Vector3, shine: number): (MeshPart?, EditableMesh?, { [number]: number }?)
	if #b.faces == 0 then
		return nil
	end
	local ok, part, mesh, ids = pcall(function()
		local draft = AssetService:CreateEditableMesh()
		local vertices, colors = {}, {}
		local function vertex(p: Vector3): number
			local key = string.format("%.3f,%.3f,%.3f", p.X, p.Y, p.Z)
			vertices[key] = vertices[key] or draft:AddVertex(p)
			return vertices[key]
		end
		local function color(c: Color3): number
			local key = c:ToHex()
			colors[key] = colors[key] or draft:AddColor(c, 1)
			return colors[key]
		end
		for _, f in b.faces do
			local v1, v2, v3 = vertex(f[1]), vertex(f[2]), vertex(f[3])
			if v1 ~= v2 and v2 ~= v3 and v1 ~= v3 then
				local face = draft:AddTriangle(v1, v2, v3)
				draft:SetFaceColors(face, { color(f[4]), color(f[5]), color(f[6]) })
			end
		end
		for _, sign in { -1, 1 } do
			local corner = box * sign
			local a = draft:AddVertex(corner)
			local c = draft:AddVertex(corner - Vector3.new(0.001 * sign, 0, 0))
			local d = draft:AddVertex(corner - Vector3.new(0, 0.001 * sign, 0))
			draft:AddTriangle(a, c, d)
		end
		-- fixed-size copies only cost what they hold, which keeps the memory budget free
		local fixed = AssetService:CreateEditableMeshAsync(Content.fromObject(draft), { FixedSize = true })
		draft:Destroy()
		local map = {}
		for _, id in fixed:GetVertices() do
			local p = fixed:GetPosition(id)
			map[string.format("%.3f,%.3f,%.3f", p.X, p.Y, p.Z)] = id
		end
		local made = AssetService:CreateMeshPartAsync(Content.fromObject(fixed))
		made.Anchored, made.CanCollide, made.CanQuery, made.CanTouch = true, false, false, false
		made.Material = Enum.Material.SmoothPlastic
		made.Color = Color3.new(1, 1, 1)
		made.Reflectance = shine
		return made, fixed, map
	end)
	if not ok then
		warn("Gore mesh failed: " .. tostring(part))
		return nil
	end
	return part, mesh, ids
end

-- outer skin between two heights (each may vary per side), over a range of sides
local function loft(b, kind: string, low: (number) -> number, high: (number) -> number, from: number, to: number, shift: Vector3)
	local shape = SHAPES[kind]
	local rows = shape.rows
	local function at(i: number, j: number): Vector3
		local side = j % shape.sides
		return point(shape, low(side) + (high(side) - low(side)) * i / rows, side)
	end
	for i = 0, rows - 1 do
		for j = from, to - 1 do
			local a, c, d, e = at(i, j), at(i + 1, j), at(i + 1, j + 1), at(i, j + 1)
			tri(b, a - shift, c - shift, d - shift, skinColor(kind, a), skinColor(kind, c), skinColor(kind, d))
			tri(b, a - shift, d - shift, e - shift, skinColor(kind, a), skinColor(kind, d), skinColor(kind, e))
		end
	end
end

-- closes one end of a loft; up is 1 for the top end, -1 for the bottom
local function cap(b, kind: string, height: (number) -> number, up: number, shift: Vector3, torn: boolean)
	local shape = SHAPES[kind]
	local total = Vector3.zero
	for j = 0, shape.sides - 1 do
		total += point(shape, height(j), j)
	end
	local center = total / shape.sides
	local function rim(j: number): Vector3
		return point(shape, height(j % shape.sides), j)
	end
	local function inner(j: number): Vector3
		local p = center:Lerp(rim(j), 0.5)
		return p + Vector3.yAxis * up * math.noise(p.X * 9, p.Z * 9, up) * 0.3
	end
	local nub = center + Vector3.yAxis * up * (if torn and kind ~= "head" then 0.22 else 0)
	local function face(p: Vector3, q: Vector3, r: Vector3, cp: Color3, cq: Color3, cr: Color3)
		if up > 0 then
			tri(b, p - shift, q - shift, r - shift, cp, cq, cr)
		else
			tri(b, p - shift, r - shift, q - shift, cp, cr, cq)
		end
	end
	for j = 0, shape.sides - 1 do
		local a, c = rim(j), rim(j + 1)
		if torn then
			local d, e = inner(j), inner(j + 1)
			face(d, c, a, meat(d), MEAT, PINK)
			face(d, e, c, meat(d), meat(e), MEAT)
			face(nub, e, d, BONE, meat(e), meat(d))
		else
			face(center, c, a, SKIN, SKIN, SKIN)
		end
	end
end

local function constant(value: number)
	return function(_: number): number
		return value
	end
end

local function box(kind: string): Vector3
	return SHAPES[kind].half + Vector3.one * 0.35
end

local function intact(kind: string): MeshPart?
	if templates[kind] == nil then
		local b = builder()
		loft(b, kind, constant(0), constant(1), 0, SHAPES[kind].sides, Vector3.zero)
		cap(b, kind, constant(1), 1, Vector3.zero, false)
		cap(b, kind, constant(0), -1, Vector3.zero, false)
		templates[kind] = finish(b, box(kind), 0) or false
	end
	return templates[kind] or nil
end

function Gore.prepare()
	for kind in SHAPES do
		intact(kind)
	end
end

-- swaps the plain hitbox look for mesh visuals; stays a plain part if meshes are unavailable
function Gore.dress(piece, model: Model)
	piece.kind = GoreMath.kind(piece.bone)
	piece.base = piece.offset
	piece.visuals, piece.owned, piece.removed = {}, {}, {}
	local template = templates[piece.kind]
	if template then
		local face = piece.part:FindFirstChildOfClass("Decal")
		if face then
			face:Destroy()
		end
		local skin = template:Clone()
		skin.Parent = model
		piece.visuals.skin = skin
		piece.part.Transparency = 1
	end
end

local function replace(piece, model: Model, key: string, b, shine: number)
	local old = piece.visuals[key]
	local part, mesh = finish(b, box(piece.kind), shine)
	if piece.gone then
		if part then
			part:Destroy()
			mesh:Destroy()
		end
		return
	end
	if old then
		old:Destroy()
	end
	if piece.owned[key] then
		piece.owned[key]:Destroy()
	end
	piece.visuals[key], piece.owned[key] = part, mesh
	if part then
		part.CFrame = piece.part.CFrame * piece.offset:Inverse() * piece.base
		part.Parent = model
	end
end

local function launch(folder: Instance, frame: CFrame, builders, middle: Vector3, half: Vector3, velocity: Vector3)
	local parts, meshes = {}, {}
	for key, b in builders do
		local part, mesh = finish(b, half + Vector3.one * 0.35, if key == "gore" then SHINE else 0)
		if part then
			part.Parent = folder
			table.insert(parts, part)
			table.insert(meshes, mesh)
		end
	end
	if #parts == 0 then
		return
	end
	local at = frame * CFrame.new(middle)
	for _, part in parts do
		part.CFrame = at
	end
	table.insert(debris, {
		parts = parts, meshes = meshes, at = at, velocity = velocity, age = 0,
		spin = random:NextUnitVector() * random:NextNumber(2, 7), rest = math.min(half.X, half.Y, half.Z) * 0.8,
	})
	if #debris > MAX_DEBRIS then
		debris[1].age = math.huge
	end
end

-- strips of meat rooted at the given local points of a piece
local function dangle(piece, folder: Instance, roots)
	if #dangles >= MAX_DANGLES or not piece.visuals.skin then
		return
	end
	local frame = piece.part.CFrame * piece.offset:Inverse() * piece.base
	local strips, b = {}, builder()
	for index, root in roots do
		local start = frame:PointToWorldSpace(root.at)
		local strip = {
			at = root.at, out = root.out, side = root.side, width = random:NextNumber(0.07, 0.16),
			length = random:NextNumber(0.1, 0.24), seed = random:NextNumber(0, 10), points = {},
		}
		for i = 1, 4 do
			strip.points[i] = { start.X, start.Y - (i - 1) * strip.length, start.Z, start.X, start.Y - (i - 1) * strip.length, start.Z }
		end
		table.insert(strips, strip)
		-- placeholder positions, unique per corner, so each vertex can be found again
		local function corner(i: number, edge: number, back: number): Vector3
			return Vector3.new((index - 1) * 0.2 + edge * 0.08, -i * 0.2, back * 0.05)
		end
		strip.corner = corner
		for i = 1, 3 do
			local color, after = if i == 1 then MEAT else PINK, if i == 3 then DEEP else PINK
			for back = 0, 1 do
				local a, c = corner(i, 0, back), corner(i, 1, back)
				local d, e = corner(i + 1, 1, back), corner(i + 1, 0, back)
				if back == 0 then
					tri(b, a, c, d, color, color, after)
					tri(b, a, d, e, color, after, after)
				else
					tri(b, a, d, c, color, after, color)
					tri(b, a, e, d, color, after, after)
				end
			end
		end
	end
	local part, mesh, map = finish(b, Vector3.one * 4, SHINE)
	if not part then
		return
	end
	for _, strip in strips do
		strip.ids = {}
		for i = 1, 4 do
			for edge = 0, 1 do
				for back = 0, 1 do
					local p = strip.corner(i, edge, back)
					strip.ids[i * 4 + edge * 2 + back] = map[string.format("%.3f,%.3f,%.3f", p.X, p.Y, p.Z)]
				end
			end
		end
	end
	part.CastShadow = false
	part.CFrame = CFrame.new(frame.Position)
	part.Parent = folder
	table.insert(dangles, { part = part, mesh = mesh, strips = strips, piece = piece })
end

local function rootsAround(kind: string, t: number, count: number, up: number)
	local shape = SHAPES[kind]
	local roots = {}
	for k = 1, count do
		local j = math.floor((k + random:NextNumber() * 0.6) * shape.sides / count) % shape.sides
		local at = point(shape, t, j) * Vector3.new(0.92, 1, 0.92)
		local out = Vector3.new(at.X, 0, at.Z).Unit
		table.insert(roots, { at = at, out = (out * 0.5 + Vector3.yAxis * up * 0.6).Unit, side = out:Cross(Vector3.yAxis) })
	end
	return roots
end

local function hitbox(piece, keep: number)
	local half = SHAPES[piece.kind].half
	local frame = piece.part.CFrame * piece.offset:Inverse()
	piece.part.Size = Vector3.new(piece.part.Size.X, half.Y * 2 * keep, piece.part.Size.Z)
	piece.offset = piece.base * CFrame.new(0, -half.Y * (1 - keep), 0)
	piece.part.CFrame = frame * piece.offset
end

-- cuts a limb at the height of the hit: the far end falls away
local function sever(piece, model: Model, folder: Instance, position: Vector3, velocity: Vector3)
	local kind, shape = piece.kind, SHAPES[piece.kind]
	local frame = piece.part.CFrame * piece.offset:Inverse() * piece.base
	local keep = piece.keep or 1
	local t = math.min(GoreMath.cut(frame:PointToObjectSpace(position).Y, shape.half.Y), keep - 0.12)
	if t < 0.1 then
		return false
	end
	local seed = random:NextNumber(0, 50)
	local function jagged(j: number): number
		return t + math.noise(j * 0.83 + seed, seed) * 0.16
	end
	local stumpSkin, stumpGore = builder(), builder()
	loft(stumpSkin, kind, constant(0), jagged, 0, shape.sides, Vector3.zero)
	cap(stumpSkin, kind, constant(0), -1, Vector3.zero, false)
	cap(stumpGore, kind, jagged, 1, Vector3.zero, true)

	local middle = Vector3.new(0, ((t + keep) - 1) * shape.half.Y, 0)
	local lostSkin, lostGore = builder(), builder()
	loft(lostSkin, kind, jagged, constant(keep), 0, shape.sides, middle)
	cap(lostSkin, kind, constant(keep), 1, middle, keep < 1)
	cap(lostGore, kind, jagged, -1, middle, true)

	replace(piece, model, "skin", stumpSkin, 0)
	replace(piece, model, "gore", stumpGore, SHINE)
	piece.keep = t
	hitbox(piece, t)
	launch(folder, frame, { skin = lostSkin, gore = lostGore }, middle,
		Vector3.new(shape.half.X, shape.half.Y * (keep - t), shape.half.Z), velocity)
	dangle(piece, folder, rootsAround(kind, t, 6, 1))
	return true
end

-- the head bursts into shell pieces and leaves the jaw on the neck
local function burst(piece, model: Model, folder: Instance, velocity: Vector3)
	local shape = SHAPES.head
	local frame = piece.part.CFrame * piece.offset:Inverse() * piece.base
	local seed = random:NextNumber(0, 50)
	local function jagged(j: number): number
		return 0.3 + math.noise(j * 0.61 + seed, seed) * 0.3
	end
	local skin, gore = builder(), builder()
	loft(skin, "head", constant(0), jagged, 0, shape.sides, Vector3.zero)
	cap(skin, "head", constant(0), -1, Vector3.zero, false)
	cap(gore, "head", jagged, 1, Vector3.zero, true)
	replace(piece, model, "skin", skin, 0)
	replace(piece, model, "gore", gore, SHINE)
	piece.keep = 0.3
	hitbox(piece, 0.3)

	local pieces = 5
	for k = 0, pieces - 1 do
		local from, to = math.floor(k * shape.sides / pieces), math.floor((k + 1) * shape.sides / pieces)
		local angle = (from + to) / shape.sides * math.pi
		local out = Vector3.new(math.cos(angle), 0, math.sin(angle))
		local middle = out * 0.4 + Vector3.yAxis * 0.2
		local shell, inside, flesh = builder(), builder(), builder()
		loft(shell, "head", jagged, constant(1), from, to, middle)
		loft(inside, "head", jagged, constant(1), from, to, Vector3.zero)
		for _, f in inside.faces do
			local function pull(p: Vector3): Vector3
				return p * 0.72 - middle
			end
			tri(flesh, pull(f[1]), pull(f[3]), pull(f[2]), meat(f[1]), meat(f[3]), meat(f[2]))
		end
		launch(folder, frame, { skin = shell, gore = flesh }, middle, Vector3.new(0.35, 0.4, 0.35),
			velocity * random:NextNumber(0.5, 1.1) + frame:VectorToWorldSpace(out) * random:NextNumber(4, 10)
				+ Vector3.yAxis * random:NextNumber(3, 9))
	end
	dangle(piece, folder, rootsAround("head", 0.3, 7, 1))
	return true
end

-- knocks a ragged crater out of the torso
local function crater(piece, model: Model, folder: Instance, position: Vector3, velocity: Vector3)
	local shape = SHAPES.torso
	local rows, sides = shape.rows, shape.sides
	local frame = piece.part.CFrame * piece.offset:Inverse() * piece.base
	local at = frame:PointToObjectSpace(position)
	local radius = random:NextNumber(0.34, 0.48)
	local function vertex(i: number, j: number): Vector3
		return point(shape, i / rows, j % sides)
	end
	local fresh, total, count = {}, Vector3.zero, 0
	for i = 0, rows - 1 do
		for j = 0, sides - 1 do
			local key = i * sides + j
			local middle = (vertex(i, j) + vertex(i + 1, j + 1)) / 2
			local ragged = radius * (1 + math.noise(i * 0.9, j * 0.9, at.X) * 0.6)
			if not piece.removed[key] and (middle - at).Magnitude < ragged then
				piece.removed[key], fresh[key] = true, true
				total += middle
				count += 1
			end
		end
	end
	if count == 0 then
		return false
	end
	local function gone(i: number, j: number): boolean
		return i >= 0 and i < rows and piece.removed[i * sides + j % sides] == true
	end
	-- points on the rim stay on the skin; points inside the crater sink toward the spine
	local function sunk(i: number, j: number): Vector3
		local p = vertex(i, j)
		if gone(i, j) and gone(i - 1, j) and gone(i, j - 1) and gone(i - 1, j - 1) then
			local depth = 0.45 + math.noise(p.X * 6, p.Y * 6, p.Z * 6) * 0.35
			return p:Lerp(Vector3.new(p.X * 0.8, p.Y, 0), math.clamp(depth, 0.2, 0.8))
		end
		return p
	end
	local skin, gore, lost, lostGore = builder(), builder(), builder(), builder()
	local center = total / count
	for i = 0, rows - 1 do
		for j = 0, sides - 1 do
			local a, c, d, e = vertex(i, j), vertex(i + 1, j), vertex(i + 1, j + 1), vertex(i, j + 1)
			if not gone(i, j) then
				tri(skin, a, c, d, skinColor("torso", a), skinColor("torso", c), skinColor("torso", d))
				tri(skin, a, d, e, skinColor("torso", a), skinColor("torso", d), skinColor("torso", e))
				continue
			end
			local w, x, y, z = sunk(i, j), sunk(i + 1, j), sunk(i + 1, j + 1), sunk(i, j + 1)
			local rib = if i % 3 == 1 and math.abs(w.X) > 0.15 and w ~= a then BONE else nil
			tri(gore, w, x, y, rib or meat(w), meat(x), meat(y))
			tri(gore, w, y, z, rib or meat(w), meat(y), meat(z))
			if fresh[i * sides + j] then
				tri(lost, a - center, c - center, d - center, SKIN)
				tri(lost, a - center, d - center, e - center, SKIN)
				local back = center * 0.85
				tri(lostGore, a - center, back - center, c - center, meat(a))
				tri(lostGore, c - center, back - center, d - center, meat(c))
				tri(lostGore, d - center, back - center, e - center, meat(d))
				tri(lostGore, e - center, back - center, a - center, meat(e))
			end
		end
	end
	cap(skin, "torso", constant(1), 1, Vector3.zero, false)
	cap(skin, "torso", constant(0), -1, Vector3.zero, false)
	replace(piece, model, "skin", skin, 0)
	replace(piece, model, "gore", gore, SHINE)
	launch(folder, frame, { skin = lost, gore = lostGore }, center, Vector3.one * radius * 1.7, velocity)

	local roots = {}
	local out = Vector3.new(0, 0, if center.Z < 0 then -1 else 1)
	for _ = 1, 4 do
		local offset = Vector3.new(random:NextNumber(-0.7, 0.7), random:NextNumber(0.1, 0.7), 0) * radius
		table.insert(roots, { at = center + offset - out * 0.03, out = out, side = Vector3.xAxis })
	end
	dangle(piece, folder, roots)
	return true
end

-- true when the piece is going to break; the meshes are built off the calling thread
function Gore.blow(piece, model: Model, folder: Instance, position: Vector3, direction: Vector3): boolean
	if not piece.visuals.skin or piece.busy or piece.burst then
		return false
	end
	if (piece.kind == "arm" or piece.kind == "leg") and (piece.keep or 1) < 0.22 then
		return false
	end
	local velocity = direction * random:NextNumber(5, 10) + Vector3.yAxis * random:NextNumber(2, 6)
	piece.busy, piece.burst = true, piece.kind == "head"
	task.spawn(function()
		local build = if piece.kind == "torso" then crater elseif piece.kind == "head" then nil else sever
		if build then
			build(piece, model, folder, position, velocity)
		else
			burst(piece, model, folder, velocity)
		end
		piece.busy = false
	end)
	return true
end

function Gore.fade(piece, amount: number)
	if not piece.visuals.skin and not piece.keep then
		piece.part.Transparency = amount
	end
	for _, part in piece.visuals do
		part.Transparency = amount
	end
	piece.faded = amount
end

function Gore.destroy(piece)
	piece.gone = true
	for _, mesh in piece.owned do
		mesh:Destroy()
	end
	table.clear(piece.owned)
end

local function floorUnder(position: Vector3): number
	local hit = workspace:Raycast(position + Vector3.yAxis, -Vector3.yAxis * 30, floorParams)
	return if hit then hit.Position.Y else -1e4
end

function Gore.step(dt: number, ignore: { Instance })
	floorParams.FilterType = Enum.RaycastFilterType.Exclude
	floorParams.FilterDescendantsInstances = ignore
	floorParams.RespectCanCollide = true
	for i = #debris, 1, -1 do
		local d = debris[i]
		d.age += dt
		if d.age > 3.2 then
			for _, part in d.parts do
				part:Destroy()
			end
			for _, mesh in d.meshes do
				mesh:Destroy()
			end
			table.remove(debris, i)
			continue
		end
		if not d.still then
			d.velocity += Vector3.new(0, -45 * dt, 0)
			local position = d.at.Position + d.velocity * dt
			local wall = workspace:Raycast(d.at.Position, position - d.at.Position, floorParams)
			if wall and wall.Normal.Y < 0.7 then
				d.velocity = Vector3.new(0, math.min(d.velocity.Y, 0), 0)
				position = d.at.Position
			end
			local ground = floorUnder(d.at.Position) + d.rest
			if position.Y <= ground then
				position = Vector3.new(position.X, ground, position.Z)
				d.velocity = Vector3.new(d.velocity.X * 0.35, 0, d.velocity.Z * 0.35)
				d.spin *= 0.3
				d.still = d.velocity.Magnitude < 0.3
			end
			local turn = d.spin * dt
			d.at = CFrame.new(position) * CFrame.Angles(turn.X, turn.Y, turn.Z) * d.at.Rotation
		end
		for _, part in d.parts do
			part.CFrame = d.at
			part.Transparency = math.clamp((d.age - 1.8) / 1.4, 0, 1)
		end
	end
	for i = #dangles, 1, -1 do
		local d = dangles[i]
		local piece = d.piece
		if piece.gone or not d.part.Parent then
			d.part:Destroy()
			d.mesh:Destroy()
			table.remove(dangles, i)
			continue
		end
		local frame = piece.part.CFrame * piece.offset:Inverse() * piece.base
		local origin = frame.Position
		local floor = floorUnder(origin) + 0.03
		for _, s in d.strips do
			-- a strip left hanging past a new, shorter cut has nothing to hang from
			local live = not piece.keep or piece.kind == "torso" or (s.at.Y / SHAPES[piece.kind].half.Y + 1) / 2 <= piece.keep + 0.12
			local a, out, side = frame:PointToWorldSpace(s.at), frame:VectorToWorldSpace(s.out), frame:VectorToWorldSpace(s.side)
			local sway = math.sin(os.clock() * 4.3 + s.seed) * 3.5
			GoreMath.strand(s.points, a.X, a.Y, a.Z, out.X, out.Y, out.Z, s.length, dt, floor, sway)
			for k, p in s.points do
				local width = if live then s.width * (1 - (k - 1) * 0.24) else 0
				local at = Vector3.new(p[1], p[2], p[3]) - origin
				local normal = out * 0.012
				for edge = 0, 1 do
					local v = at + side * width * (edge - 0.5)
					d.mesh:SetPosition(s.ids[k * 4 + edge * 2], v + normal)
					d.mesh:SetPosition(s.ids[k * 4 + edge * 2 + 1], v - normal)
				end
			end
		end
		d.part.CFrame = CFrame.new(origin)
		d.part.Transparency = piece.faded or 0
	end
end

return Gore

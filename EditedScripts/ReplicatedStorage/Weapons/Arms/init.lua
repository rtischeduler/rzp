--!native
local AssetService = game:GetService("AssetService")
local EncodingService = game:GetService("EncodingService")

local UNIT = 0.75
local ELBOW = 27
local MAX_TWIST = 0.6
local REACH = 24 -- extra forearm length past the elbow, so the cut end stays off screen
local GIRTH = { 1.22, 1.1 } -- thickness of forearm and hand around their bone

local Arms = {}

local rig, shared

local function unpack64(text: string): buffer
	return EncodingService:DecompressBuffer(
		EncodingService:Base64Decode(buffer.fromstring(text)),
		Enum.CompressionAlgorithm.Zstd
	)
end

local function newImage(size: number, pixels: buffer): EditableImage
	local result = assert(AssetService:CreateEditableImage({ Size = Vector2.new(size, size) }), "out of image memory")
	result:WritePixelsBuffer(Vector2.zero, Vector2.new(size, size), pixels)
	return result
end

local function flat(value: number): EditableImage
	local pixels = buffer.create(64)
	for i = 0, 15 do
		buffer.writeu32(pixels, i * 4, 0xFF000000 + value * 0x010101)
	end
	return newImage(4, pixels)
end

local function loadRig()
	if rig then
		return rig
	end
	local data = require(script:WaitForChild("Mesh"))
	local result = {
		vertices = data.vertices,
		triangles = data.triangles,
		uvCount = data.uvCount,
		bones = data.bones,
		positions = unpack64(data.positions),
		boneIds = unpack64(data.boneIds),
		weights = unpack64(data.weights),
		indices = unpack64(data.indices),
		uvIndices = unpack64(data.uvIndices),
		uvs = unpack64(data.uvs),
	}
	rig = result
	return result
end

local function loadSkin()
	if shared then
		return shared
	end
	local data = require(script:WaitForChild("Skin"))
	local size = data.size
	local colour, height = unpack64(data.colour), unpack64(data.height)
	local pixels, normals = buffer.create(size * size * 4), buffer.create(size * size * 4)
	local random = Random.new(7)
	local bumps = buffer.create(size * size * 4)
	for i = 0, size * size - 1 do
		local grain = random:NextNumber(-1, 1)
		buffer.writef32(bumps, i * 4, buffer.readu8(height, i) + grain * 5)
		local index = buffer.readu8(colour, 768 + i)
		for c = 0, 2 do
			buffer.writeu8(pixels, i * 4 + c, math.clamp(buffer.readu8(colour, index * 3 + c) + grain * 3.5, 0, 255))
		end
		buffer.writeu8(pixels, i * 4 + 3, 255)
	end
	local function at(x: number, y: number): number
		return buffer.readf32(bumps, (math.clamp(y, 0, size - 1) * size + math.clamp(x, 0, size - 1)) * 4)
	end
	for y = 0, size - 1 do
		for x = 0, size - 1 do
			local normal = Vector3.new(-(at(x + 1, y) - at(x - 1, y)) / 48, (at(x, y + 1) - at(x, y - 1)) / 48, 1).Unit
			local i = (y * size + x) * 4
			buffer.writeu8(normals, i, math.floor((normal.X * 0.5 + 0.5) * 255 + 0.5))
			buffer.writeu8(normals, i + 1, math.floor((normal.Y * 0.5 + 0.5) * 255 + 0.5))
			buffer.writeu8(normals, i + 2, math.floor((normal.Z * 0.5 + 0.5) * 255 + 0.5))
			buffer.writeu8(normals, i + 3, 255)
		end
	end
	shared = {
		map = { w = size, h = size, pixels = pixels },
		colour = newImage(size, pixels),
		normal = newImage(size, normals),
		rough = flat(170),
		metal = flat(0),
	}
	return shared
end

local function restFrame(values: { number }, side: number): CFrame
	local x, y, z, a, b, c, d, e, f, g, h, i = table.unpack(values)
	return CFrame.new(x * side, y, z, a, b * side, c * side, d * side, e, f, g * side, h, i)
end

local function pose(data, grip, side: number): buffer
	local rest, posed = {}, {}
	for index, bone in data.bones do
		rest[index] = restFrame(bone.rest, side)
	end
	local hand: CFrame = grip.hand
	local along = (hand.Position - grip.elbow).Unit
	local back = (hand.ZVector - along * along:Dot(hand.ZVector)).Unit
	posed[1] = CFrame.fromMatrix(hand.Position - along * (ELBOW * UNIT), along:Cross(back), along, back)
	posed[2] = hand
	for index = 3, #data.bones do
		local bone = data.bones[index]
		local finger, joint = string.match(bone.name, "^(%a+)(%d)$")
		local curl = grip.curl[finger]
		local turn = CFrame.identity
		if finger == "thumb" then
			if joint == "0" then
				turn = CFrame.Angles(-curl[1], side * curl[3], side * curl[2])
			else
				turn = CFrame.Angles(-curl[if joint == "1" then 4 else 5], 0, 0)
			end
		elseif joint == "0" then
			turn = CFrame.Angles(-curl[1], 0, side * curl[4])
		else
			turn = CFrame.Angles(-curl[tonumber(joint) :: number + 1], 0, 0)
		end
		local relative = rest[bone.parent]:ToObjectSpace(rest[index])
		posed[index] = posed[bone.parent] * CFrame.new(relative.Position * UNIT) * relative.Rotation * turn
	end

	local points = buffer.create(data.vertices * 12)
	for v = 0, data.vertices - 1 do
		local p = Vector3.new(
			buffer.readi16(data.positions, v * 6) * side,
			buffer.readi16(data.positions, v * 6 + 2),
			buffer.readi16(data.positions, v * 6 + 4)
		) / 500
		local sum = Vector3.zero
		for k = 0, 3 do
			local weight = buffer.readu8(data.weights, v * 4 + k) / 255
			if weight > 0 then
				local bone = buffer.readu8(data.boneIds, v * 4 + k)
				local girth = GIRTH[bone] or 1
				local offset = rest[bone]:PointToObjectSpace(p) * Vector3.new(girth, 1, girth)
				if bone == 1 then
					offset -= Vector3.yAxis * (REACH * math.clamp(1 - offset.Y / ELBOW, 0, 1))
				end
				sum += posed[bone]:PointToWorldSpace(offset * UNIT) * weight
			end
		end
		buffer.writef32(points, v * 12, sum.X)
		buffer.writef32(points, v * 12 + 4, sum.Y)
		buffer.writef32(points, v * 12 + 8, sum.Z)
	end
	return points
end

-- Anti-clipping: fingers open and hands shift until they no longer sink into the gun.
local TOLERANCE = 0.12 -- overlap allowed, in model units
local MAX_PUSH = 1.5 -- furthest a whole arm may shift
local FITTED = { v_colt = true, v_kar = true }
--[clip
local function triangles(gun, points)
	local list, low, high = {}, Vector3.one * 1e9, -Vector3.one * 1e9
	for t = 0, gun.triangles - 1 do
		local a = points[buffer.readu16(gun.indices, t * 6)]
		local b = points[buffer.readu16(gun.indices, t * 6 + 2)]
		local c = points[buffer.readu16(gun.indices, t * 6 + 4)]
		table.insert(list, a)
		table.insert(list, b)
		table.insert(list, c)
		low, high = low:Min(a, b, c), high:Max(a, b, c)
	end
	return { list = list, low = low, high = high }
end

local function onSegment(p: Vector3, a: Vector3, b: Vector3): Vector3
	local d = b - a
	return a + d * math.clamp((p - a):Dot(d) / (d:Dot(d) + 1e-12), 0, 1)
end

local function closest(p: Vector3, a: Vector3, b: Vector3, c: Vector3): Vector3
	local ab, ac, ap = b - a, c - a, p - a
	local d00, d01, d11, d20, d21 = ab:Dot(ab), ab:Dot(ac), ac:Dot(ac), ap:Dot(ab), ap:Dot(ac)
	local den = d00 * d11 - d01 * d01 + 1e-12
	local v, w = (d11 * d20 - d01 * d21) / den, (d00 * d21 - d01 * d20) / den
	if v >= 0 and w >= 0 and v + w <= 1 then
		return a + ab * v + ac * w
	end
	local best = onSegment(p, a, b)
	for _, q in { onSegment(p, b, c), onSegment(p, c, a) } do
		if (q - p).Magnitude < (best - p).Magnitude then
			best = q
		end
	end
	return best
end

-- depth of p inside the gun (winding number, so small holes do not matter) and the way out
local function depth(p: Vector3, gun): (number, Vector3)
	local low, high, list = gun.low, gun.high, gun.list
	if p.X < low.X or p.Y < low.Y or p.Z < low.Z or p.X > high.X or p.Y > high.Y or p.Z > high.Z then
		return 0, Vector3.zero
	end
	local angle = 0
	for i = 1, #list, 3 do
		local a, b, c = list[i] - p, list[i + 1] - p, list[i + 2] - p
		local la, lb, lc = a.Magnitude, b.Magnitude, c.Magnitude
		angle += math.atan2(a:Dot(b:Cross(c)), la * lb * lc + a:Dot(b) * lc + b:Dot(c) * la + c:Dot(a) * lb)
	end
	if math.abs(angle) <= math.pi then
		return 0, Vector3.zero
	end
	local nearest, out = math.huge, Vector3.zero
	for i = 1, #list, 3 do
		local offset = closest(p, list[i], list[i + 1], list[i + 2]) - p
		if offset.Magnitude < nearest then
			nearest, out = offset.Magnitude, offset
		end
	end
	return nearest, if nearest > 1e-6 then out.Unit else Vector3.zero
end

local function deepest(samples: { Vector3 }, gun): (number, Vector3)
	local best, way = 0, Vector3.zero
	for _, p in samples do
		local d, out = depth(p, gun)
		if d > best then
			best, way = d, out
		end
	end
	return best, way
end

local function capped(push: Vector3): Vector3
	return if push.Magnitude > MAX_PUSH then push.Unit * MAX_PUSH else push
end
--]clip

local FINGERS = { "thumb", "index", "middle", "ring", "pinky" }

-- every step-th vertex whose main bone passes the test
local function pick(data, step: number, wanted: (number) -> boolean): { number }
	local found, seen = {}, 0
	for v = 0, data.vertices - 1 do
		local main, most = 0, 0
		for k = 0, 3 do
			local weight = buffer.readu8(data.weights, v * 4 + k)
			if weight > most then
				main, most = buffer.readu8(data.boneIds, v * 4 + k), weight
			end
		end
		if wanted(main) then
			if seen % step == 0 then
				table.insert(found, v)
			end
			seen += 1
		end
	end
	return found
end

-- returns a corrected copy of the grip and the shift for the whole arm
local function fit(data, grip, side: number, gun)
	local result = table.clone(grip)
	result.curl = table.clone(grip.curl)
	local push = Vector3.zero

	local function samples(ids: { number }): { Vector3 }
		local points, list = pose(data, result, side), {}
		for _, v in ids do
			local p = Vector3.new(
				buffer.readf32(points, v * 12),
				buffer.readf32(points, v * 12 + 4),
				buffer.readf32(points, v * 12 + 8)
			)
			table.insert(list, p + push)
		end
		return list
	end

	local function shift(ids: { number }, allowed: number)
		for _ = 1, 8 do
			local d, way = deepest(samples(ids), gun)
			if d <= allowed then
				break
			end
			push = capped(push + way * (d - TOLERANCE))
		end
	end

	shift(pick(data, 2, function(bone)
		return bone == 2
	end), TOLERANCE)

	for _, finger in FINGERS do
		local ids = pick(data, 2, function(bone)
			return string.match(data.bones[bone].name, "^%a+") == finger
		end)
		local original = grip.curl[finger]
		-- candidates, smallest change from the authored pose first
		local tries = {}
		if finger == "thumb" then
			for _, k in { 1, 0.7, 0.4, 0.15 } do
				for _, spread in { 0, 0.3, -0.3, 0.6, -0.6 } do
					table.insert(tries, { k = k, spread = spread, cost = 1 - k + math.abs(spread) })
				end
			end
			table.sort(tries, function(a, b)
				return a.cost < b.cost
			end)
		else
			for _, k in { 1, 0.85, 0.7, 0.55, 0.4, 0.25, 0.1, 0, -0.25 } do
				table.insert(tries, { k = k, spread = 0 })
			end
		end
		local best, chosen = math.huge, original
		for _, try in tries do
			local curl = table.clone(original)
			for i = 1, #curl do
				if finger ~= "thumb" then
					if i <= 3 then
						curl[i] *= try.k
					end
				elseif i == 1 or i >= 4 then
					curl[i] *= try.k
				elseif i == 2 then
					curl[i] += try.spread
				end
			end
			result.curl[finger] = curl
			local d = deepest(samples(ids), gun)
			if d < best - 0.05 then
				best, chosen = d, curl
			end
			if d <= TOLERANCE then
				break
			end
		end
		result.curl[finger] = chosen
		task.wait() -- spread the work over frames
	end

	shift(pick(data, 3, function(bone)
		return bone >= 2
	end), TOLERANCE * 2)
	return result, push
end

-- keeps a moving hand out of the moving gun
local function avoid(arm, gun)
	local samples = {}
	for _, v in arm.probes do
		table.insert(samples, arm.delta * arm.rest[v])
	end
	local d, way = deepest(samples, gun)
	local target = if d > TOLERANCE * 2 then capped(way * (d - TOLERANCE)) else Vector3.zero
	arm.push = arm.push:Lerp(target, 0.4)
	arm.settling = (arm.push - target).Magnitude > 0.05
	arm.delta = CFrame.new(arm.push) * arm.delta
end

local function build(data, look, grip, side: number, scale: number, gun)
	local push = Vector3.zero
	if gun then
		grip, push = fit(data, grip, side, gun)
	end
	local points = pose(data, grip, side)
	local mesh = AssetService:CreateEditableMesh()
	local vertices, rest, uvIds = {}, {}, {}
	local radius = 1
	for v = 0, data.vertices - 1 do
		local p = Vector3.new(
			buffer.readf32(points, v * 12),
			buffer.readf32(points, v * 12 + 4),
			buffer.readf32(points, v * 12 + 8)
		) + push
		rest[v] = p
		vertices[v] = mesh:AddVertex(p)
		local a = p:Abs()
		radius = math.max(radius, a.X, a.Y, a.Z)
	end
	for i = 0, data.uvCount - 1 do
		uvIds[i] = mesh:AddUV(
			Vector2.new(buffer.readu16(data.uvs, i * 4) / 65535, buffer.readu16(data.uvs, i * 4 + 2) / 65535)
		)
	end
	local indices, corners = buffer.create(data.triangles * 6), buffer.create(data.triangles * 12)
	local order = if side > 0 then { 0, 1, 2 } else { 0, 2, 1 }
	for t = 0, data.triangles - 1 do
		local face, uv = {}, {}
		for c, from in order do
			local i = t * 3 + from
			local v = buffer.readu16(data.indices, i * 2)
			local u = buffer.readu16(data.uvIndices, i * 2)
			local slot = t * 3 + c - 1
			face[c], uv[c] = vertices[v], uvIds[u]
			buffer.writeu16(indices, slot * 2, v)
			buffer.copy(corners, slot * 4, data.uvs, u * 4, 4)
		end
		mesh:SetFaceUVs(mesh:AddTriangle(face[1], face[2], face[3]), uv)
	end
	for _, sign in { 1, -1 } do
		local corner = Vector3.one * (radius * sign)
		mesh:AddTriangle(
			mesh:AddVertex(corner),
			mesh:AddVertex(corner - Vector3.xAxis * (0.001 * sign)),
			mesh:AddVertex(corner - Vector3.yAxis * (0.001 * sign))
		)
	end

	local part = AssetService:CreateMeshPartAsync(Content.fromObject(mesh))
	part.Name = if side > 0 then "RightArm" else "LeftArm"
	part.Anchored, part.CanCollide, part.CanQuery, part.CanTouch = true, false, false, false
	part.CastShadow = false
	part.Material = Enum.Material.SmoothPlastic
	part.Color = Color3.new(1, 1, 1)
	part.TextureContent = Content.fromObject(look.colour)
	part.Size = part.MeshSize * scale
	local ok, problem = pcall(function()
		local appearance = AssetService:CreateSurfaceAppearanceAsync({
			ColorMap = Content.fromObject(look.colour),
			NormalMap = Content.fromObject(look.normal),
			RoughnessMap = Content.fromObject(look.rough),
			MetalnessMap = Content.fromObject(look.metal),
		})
		appearance.Parent = part
	end)
	if not ok then
		warn("[Arms] surface appearance unavailable: " .. tostring(problem))
	end

	return {
		probes = gun and pick(data, 14, function(bone)
			return bone >= 2
		end),
		push = Vector3.zero,
		part = part,
		mesh = mesh,
		rest = rest,
		current = table.clone(rest),
		count = data.vertices,
		triangles = data.triangles,
		indices = indices,
		uvs = corners,
		skin = look.map,
		anchor = grip.anchor,
		turn = CFrame.identity,
		delta = CFrame.identity,
	}
end

local function follow(arm, base: { Vector3 }, now: { [number]: Vector3 }, lead: CFrame?)
	local from, to = Vector3.zero, Vector3.zero
	for _, v in arm.anchor do
		from += base[v]
		to += now[v]
	end
	from /= #arm.anchor
	to /= #arm.anchor
	local ax, ay, az = Vector3.zero, Vector3.zero, Vector3.zero
	for _, v in arm.anchor do
		local p, q = base[v] - from, now[v] - to
		ax += q * p.X
		ay += q * p.Y
		az += q * p.Z
	end
	local turn = arm.turn
	for _ = 1, 24 do
		local x, y, z = turn.XVector, turn.YVector, turn.ZVector
		local omega = (x:Cross(ax) + y:Cross(ay) + z:Cross(az)) / (math.abs(x:Dot(ax) + y:Dot(ay) + z:Dot(az)) + 1e-6)
		local angle = omega.Magnitude
		if angle < 1e-4 then
			break
		end
		turn = (CFrame.fromAxisAngle(omega / angle, angle) * turn):Orthonormalize()
	end
	arm.turn = turn
	if lead then
		local axis, angle = lead:ToObjectSpace(turn):ToAxisAngle()
		if angle > MAX_TWIST then
			turn = lead * CFrame.fromAxisAngle(axis, MAX_TWIST)
		end
	end
	arm.delta = CFrame.new(to) * turn * CFrame.new(-from)
end

local Set = {}
Set.__index = Set

function Set:Step(now: { [number]: Vector3 }, origin: CFrame, parent: Instance, posed: boolean)
	local gun
	for _, arm in self.arms do
		if posed or arm.settling then
			follow(arm, self.base, now, if arm ~= self.arms[1] then self.arms[1].turn else nil)
			if arm.probes then
				gun = gun or triangles(self.gun, now)
				avoid(arm, gun)
			end
		end
		arm.part.CFrame = origin * (arm.delta.Rotation + arm.delta.Position * self.scale)
		arm.part.Parent = parent
	end
end

function Set:Surfaces(): { any }
	for _, arm in self.arms do
		for v = 0, arm.count - 1 do
			arm.current[v] = arm.delta * arm.rest[v]
		end
	end
	return self.arms
end

function Set:Destroy()
	for _, arm in self.arms do
		arm.part:Destroy()
		arm.mesh:Destroy()
	end
	table.clear(self.arms)
end

function Arms.grip(name: string)
	local module = script:WaitForChild("Hands"):FindFirstChild(name)
	return module and require(module)
end

-- gun: { indices, triangles } of the weapon without its old hands
function Arms.new(name: string, base: { Vector3 }, scale: number, gun)
	local grip = Arms.grip(name)
	if not grip then
		return nil
	end
	local data, look = loadRig(), loadSkin()
	local self = setmetatable({ arms = {}, base = base, scale = scale, gun = gun }, Set)
	local solid = if gun and FITTED[name] then triangles(gun, base) else nil
	for _, entry in { { grip.right, 1 }, { grip.left, -1 } } do
		if entry[1] then
			table.insert(self.arms, build(data, look, entry[1], entry[2], scale, solid))
		end
	end
	return self
end

return Arms

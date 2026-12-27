--!native
local AssetService = game:GetService("AssetService")
local EncodingService = game:GetService("EncodingService")

local UNIT = 0.75
local ELBOW = 27
local MAX_TWIST = 0.6
local SMOOTH = 0.45 -- share of the new wrist rotation taken each step; lower is steadier
local REACH = 6 -- extra forearm length past the elbow, so the cut end stays off screen
local GIRTH = { 1.3, 1.2 } -- thickness of forearm and hand around their bone
local FINGER_GIRTH = 1.3 -- thickness of the fingers and thumb around their bones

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
				local girth = GIRTH[bone] or FINGER_GIRTH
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

local function build(data, look, grip, side: number, scale: number)
	local points = pose(data, grip, side)
	local mesh = AssetService:CreateEditableMesh()
	local vertices, rest, uvIds = {}, {}, {}
	local forearm = {} -- share of each vertex that belongs to the forearm bone
	local radius = 1
	for v = 0, data.vertices - 1 do
		local p = Vector3.new(
			buffer.readf32(points, v * 12),
			buffer.readf32(points, v * 12 + 4),
			buffer.readf32(points, v * 12 + 8)
		)
		rest[v] = p
		vertices[v] = mesh:AddVertex(p)
		for k = 0, 3 do
			local weight = buffer.readu8(data.weights, v * 4 + k)
			if weight > 0 and buffer.readu8(data.boneIds, v * 4 + k) == 1 then
				forearm[v] = (forearm[v] or 0) + weight / 255
			end
		end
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
		local corner = Vector3.one * (radius * 2 * sign) -- room for the forearm to move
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
		part = part,
		mesh = mesh,
		rest = rest,
		data = data,
		grip = grip,
		side = side,
		bind = table.clone(rest),
		vertices = vertices,
		forearm = forearm,
		wrist = grip.hand.Position,
		elbow = grip.elbow,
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
	arm.smooth = (arm.smooth or turn):Lerp(turn, SMOOTH)
	local _, lag = arm.smooth:ToObjectSpace(turn):ToAxisAngle()
	arm.settling = lag > 0.01
	arm.delta = CFrame.new(to) * arm.smooth * CFrame.new(-from)
end

-- The hand follows the gun, but the elbow mostly stays put: the forearm only aims at the wrist
-- and takes half of its roll.
local function anchorElbow(arm)
	local wrist = arm.delta * arm.wrist
	local elbow = arm.elbow + (wrist - arm.wrist) * 0.25
	local before, after = (arm.wrist - arm.elbow).Unit, (wrist - elbow).Unit
	local axis = before:Cross(after)
	local swing = if axis.Magnitude > 1e-6
		then CFrame.fromAxisAngle(axis.Unit, math.acos(math.clamp(before:Dot(after), -1, 1)))
		else CFrame.identity
	local rollAxis, angle = (swing:Inverse() * arm.delta.Rotation):ToAxisAngle()
	local roll = math.clamp(angle * rollAxis:Dot(before), -1.2, 1.2) * 0.5
	local frame = CFrame.new(wrist) * CFrame.fromAxisAngle(after, roll) * swing * CFrame.new(-arm.wrist)
	local fix = arm.delta:Inverse() * frame
	for v, share in arm.forearm do
		local p = arm.bind[v]:Lerp(fix * arm.bind[v], share)
		arm.rest[v] = p
		arm.mesh:SetPosition(arm.vertices[v], p)
	end
end

local FINGERS = { "index", "middle", "ring", "pinky" }

-- one stored frame: x, y, z, qx, qy, qz, qw, then 4 angles per finger and 5 for the thumb
local function unpackFrame(values: { number })
	local hand = CFrame.new(table.unpack(values, 1, 7))
	local curls = { table.unpack(values, 8) }
	return hand, curls
end

local function mix(a: { number }, b: { number }, t: number): { number }
	local out = table.create(#a)
	for i, value in a do
		out[i] = value + (b[i] - value) * t
	end
	return out
end

-- plays the hand animation fitted to this gun: every finger joint, every frame
local function animate(arm, frame: number, following: number, token: any, blend: number)
	local frames = arm.grip.frames
	local i = math.floor(frame)
	local a = frames[math.clamp(i + 1, 1, #frames)]
	local b = frames[math.clamp((if following >= 0 then following else i) + 1, 1, #frames)]
	local handA, curlA = unpackFrame(a)
	local handB, curlB = unpackFrame(b)
	local hand, curls = handA:Lerp(handB, frame - i), mix(curlA, curlB, frame - i)
	if token and token ~= arm.token then
		arm.token, arm.fromHand, arm.fromCurls = token, arm.lastHand, arm.lastCurls
	end
	if blend < 1 and arm.fromHand then
		hand, curls = arm.fromHand:Lerp(hand, blend), mix(arm.fromCurls, curls, blend)
	end
	arm.lastHand, arm.lastCurls = hand, curls

	local curl = {}
	for index, finger in FINGERS do
		curl[finger] = { table.unpack(curls, index * 4 - 3, index * 4) }
	end
	curl.thumb = { table.unpack(curls, 17, 21) }
	local elbow = Vector3.new(curls[22], curls[23], curls[24])
	local points = pose(arm.data, { hand = hand, elbow = elbow, curl = curl }, arm.side)
	for v = 0, arm.count - 1 do
		local p = Vector3.new(
			buffer.readf32(points, v * 12),
			buffer.readf32(points, v * 12 + 4),
			buffer.readf32(points, v * 12 + 8)
		)
		arm.rest[v] = p
		arm.mesh:SetPosition(arm.vertices[v], p)
	end
end

local Set = {}
Set.__index = Set

function Set:Step(now: { [number]: Vector3 }, origin: CFrame, parent: Instance, posed: boolean, frame: number, following: number, token: any, blend: number)
	for _, arm in self.arms do
		if arm.grip.frames then
			if posed then
				animate(arm, frame, following, token, blend)
			end
		elseif posed or arm.settling then
			follow(arm, self.base, now, if arm ~= self.arms[1] then self.arms[1].turn else nil)
			anchorElbow(arm)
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

function Arms.new(name: string, base: { Vector3 }, scale: number)
	local grip = Arms.grip(name)
	if not grip then
		return nil
	end
	local data, look = loadRig(), loadSkin()
	local self = setmetatable({ arms = {}, base = base, scale = scale }, Set)
	for _, entry in { { grip.right, 1 }, { grip.left, -1 } } do
		if entry[1] then
			table.insert(self.arms, build(data, look, entry[1], entry[2], scale))
		end
	end
	return self
end

return Arms

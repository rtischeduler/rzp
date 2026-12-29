--!native
-- NZ:P weapons as EditableMesh + EditableImage (client only).
-- Models and textures: nzp-team/assets, CC BY-SA 4.0, (C) NZ:P Team, converted for Roblox.
--   local weapon = Weapons.load("v_colt")
--   weapon:Play("RELOAD")          -- or weapon:Play(firstFrame, lastFrame), frames start at 0
--   RunService.RenderStepped:Connect(function(dt) weapon:Step(dt, camera.CFrame) end)
--   weapon:Destroy()
local AssetService = game:GetService("AssetService")
local EncodingService = game:GetService("EncodingService")

local Finish = require(game:GetService("ReplicatedStorage"):WaitForChild("WeaponFinish"))

local data = script:WaitForChild("Data")
local Arms = require(script:WaitForChild("Arms"))

local Weapons = {}
Weapons.__index = Weapons
Weapons.Scale = 1 / 32 -- studs per Quake unit; small so view models stay in front of walls and the blur plane
Weapons.active = nil -- the weapon last stepped; MotionBlur draws its streaks
Weapons.Fps = { FIRE = 11, RELOAD = 9, TAKE_OUT = 8, PUT_OUT = 8 } -- animation frames per second
Weapons.DefaultFps = 8
Weapons.Blend = 0.14 -- seconds to ease from the old pose into a new animation
Weapons.Fetches = 8
Weapons.ModelScale = { v_snuff_right = 3, v_snuff_left = 3 }

local function unpack64(text: string): buffer
	return EncodingService:DecompressBuffer(
		EncodingService:Base64Decode(buffer.fromstring(text)),
		Enum.CompressionAlgorithm.Zstd
	)
end

function Weapons.list(): { string }
	local names = {}
	for _, module in data:GetChildren() do
		table.insert(names, module.Name)
	end
	table.sort(names)
	return names
end

local function position(self, frame: number, v: number): Vector3
	if v >= self.info.vertices then
		return self.extra[frame * (self.count - self.info.vertices) + v - self.info.vertices]
	end
	local at = (frame * self.info.vertices + v) * 3
	local s, o, p = self.info.scale, self.info.origin, self.positions
	local x = buffer.readu8(p, at) * s[1] + o[1]
	local y = buffer.readu8(p, at + 1) * s[2] + o[2]
	local z = buffer.readu8(p, at + 2) * s[3] + o[3]
	return Vector3.new(-y, z, -x) -- Quake (forward, left, up) to Roblox
end

local function buildRigid(self)
	local rigid = self.info.rigid
	if not rigid then
		return
	end
	local points, owner, poses = unpack64(rigid.points), unpack64(rigid.owner), unpack64(rigid.poses)
	self.extra = table.create(self.info.frames * rigid.count)
	for frame = 0, self.info.frames - 1 do
		local matrix = {}
		for part = 0, rigid.parts - 1 do
			local m = {}
			for i = 0, 11 do
				m[i] = buffer.readf32(poses, ((part * self.info.frames + frame) * 12 + i) * 4)
			end
			matrix[part] = m
		end
		for v = 0, rigid.count - 1 do
			local x = buffer.readf32(points, v * 12)
			local y = buffer.readf32(points, v * 12 + 4)
			local z = buffer.readf32(points, v * 12 + 8)
			local m = matrix[buffer.readu8(owner, v)]
			local px = x * m[0] + y * m[3] + z * m[6] + m[9]
			local py = x * m[1] + y * m[4] + z * m[7] + m[10]
			local pz = x * m[2] + y * m[5] + z * m[8] + m[11]
			self.extra[frame * rigid.count + v] = Vector3.new(-py, pz, -px)
		end
	end
	self.count += rigid.count
end

function Weapons:Rest(v: number): Vector3
	return position(self, 0, v)
end

local function solid(shade: number): EditableImage
	local result = assert(AssetService:CreateEditableImage({ Size = Vector2.new(4, 4) }), "out of image memory")
	local pixels = buffer.create(4 * 4 * 4)
	for i = 0, 15 do
		buffer.writeu32(pixels, i * 4, 0xFF000000 + shade * 0x010101)
	end
	result:WritePixelsBuffer(Vector2.zero, Vector2.new(4, 4), pixels)
	return result
end

-- fully rough, non-metal surface: stops Roblox adding a glossy highlight
local function matte(self, part: MeshPart, index: number)
	local old = part:FindFirstChildOfClass("SurfaceAppearance")
	local ok, look = pcall(function()
		local maps = self.maps[index]
		if maps then
			return Finish.appearance(self.images[index], maps[1], maps[2])
		end
		self.rough = self.rough or solid(255)
		self.metal = self.metal or solid(0)
		return AssetService:CreateSurfaceAppearanceAsync({
			ColorMap = Content.fromObject(self.images[index]),
			RoughnessMap = Content.fromObject(self.rough),
			MetalnessMap = Content.fromObject(self.metal),
		})
	end)
	if old then
		old:Destroy()
	end
	if ok then
		look.Parent = part
	else
		warn("[Weapons] matte surface unavailable: " .. tostring(look))
	end
end

-- Roblox centres a MeshPart on its bounds. Two invisible slivers at opposite corners keep the bounds
-- centred on the eye (the model origin) for every frame, so the view model is never shifted.
local function anchorBounds(self, mesh: EditableMesh)
	if not self.radius then
		local radius = 1
		for frame = 0, self.info.frames - 1 do
			for v = 0, self.count - 1 do
				local p = position(self, frame, v):Abs()
				radius = math.max(radius, p.X, p.Y, p.Z)
			end
		end
		self.radius = radius
	end
	for _, side in { 1, -1 } do
		local corner = Vector3.one * (self.radius * side)
		mesh:AddTriangle(
			mesh:AddVertex(corner),
			mesh:AddVertex(corner - Vector3.xAxis * (0.001 * side)),
			mesh:AddVertex(corner - Vector3.yAxis * (0.001 * side))
		)
	end
end

local function hideHands(self, below: number, top: boolean?)
	local indices, uvs = self.indices, self.uvs
	local kept = 0
	for t = 0, self.triangles - 1 do
		local v = 0
		for c = 0, 2 do
			v += buffer.readu16(uvs, t * 12 + c * 4 + 2) / 65535 / 3
		end
		if if top then v >= below else v < below then
			buffer.copy(indices, kept * 6, indices, t * 6, 6)
			buffer.copy(uvs, kept * 12, uvs, t * 12, 12)
			kept += 1
		end
	end
	self.triangles = kept
end

local function addArms(self)
	local grip = Arms.grip(self.name)
	if not grip then
		return
	end
	local ok, result = pcall(Arms.new, self.name, self.scale, Weapons.Scale)
	if ok then
		self.arms = result
		hideHands(self, grip.hideBelow, grip.handsTop)
	else
		warn("[Weapons] arms unavailable: " .. tostring(result))
	end
end

local function buildMesh(self)
	local info = self.info
	local indices, uvs = self.indices, self.uvs
	local mesh = AssetService:CreateEditableMesh()
	local vertices = {}
	local rigid = info.rigid
	for t = 0, self.triangles - 1 do
		if self.covered[t] then
			continue -- drawn by a separate material part
		end
		local corner, uv = {}, {}
		for c = 0, 2 do
			local i = t * 3 + c
			local v = buffer.readu16(indices, i * 2)
			vertices[v] = vertices[v] or mesh:AddVertex(position(self, 0, v))
			corner[c + 1] = vertices[v]
			uv[c + 1] = mesh:AddUV(Vector2.new(buffer.readu16(uvs, i * 4) / 65535, buffer.readu16(uvs, i * 4 + 2) / 65535))
		end
		local face = mesh:AddTriangle(corner[1], corner[2], corner[3])
		mesh:SetFaceUVs(face, uv)
	end
	anchorBounds(self, mesh)
	local part = AssetService:CreateMeshPartAsync(Content.fromObject(mesh))
	part.Anchored, part.CanCollide, part.CanQuery, part.CanTouch = true, false, false, false
	part.CastShadow = false
	part.Material = Enum.Material.SmoothPlastic
	part.Color = Color3.new(1, 1, 1)
	part.TextureContent = Content.fromObject(self.images[1])
	part.Size = part.MeshSize * self.scale
	matte(self, part, 1)
	return { mesh = mesh, part = part, vertices = vertices }
end

local function basis(a: Vector3, b: Vector3, c: Vector3): CFrame
	local x = (b - a).Unit
	local z = x:Cross(c - a).Unit
	return CFrame.fromMatrix(a, x, z:Cross(x), z)
end

-- wood is meshed here from the model data, so it never depends on an uploaded asset or the skin texture
local function localPart(self, start: number, group, low: Vector3, high: Vector3): (MeshPart, EditableMesh)
	local mesh = AssetService:CreateEditableMesh()
	local middle, ids = (low + high) / 2, {}
	for t = start + group.first, start + group.first + group.count - 1 do
		local corner = {}
		for c = 0, 2 do
			local v = buffer.readu16(self.indices, (t * 3 + c) * 2)
			ids[v] = ids[v] or mesh:AddVertex(position(self, 0, v) - middle)
			corner[c + 1] = ids[v]
		end
		mesh:AddTriangle(corner[1], corner[2], corner[3])
	end
	Finish.unwrap(mesh)
	return AssetService:CreateMeshPartAsync(Content.fromObject(mesh)), mesh
end

local function uploadedPart(group): (MeshPart, EditableMesh)
	local mesh = AssetService:CreateEditableMeshAsync(Content.fromUri(group.mesh), { FixedSize = false })
	local ok, result = pcall(function()
		Finish.unwrap(mesh, Vector3.new(table.unpack(group.size)))
		return AssetService:CreateMeshPartAsync(Content.fromObject(mesh))
	end)
	if not ok then
		mesh:Destroy()
		error(result, 0)
	end
	return result, mesh
end

local function finished(groups)
	local made, waiting = {}, 0
	local caller = coroutine.running()
	for _, group in groups do
		if group.mesh and Finish.handles(group.material) then
			waiting += 1
			task.spawn(function()
				local ok, part, mesh = pcall(uploadedPart, group)
				if ok then
					made[group] = { part, mesh }
				else
					warn("[Weapons] textured part unavailable: " .. tostring(part))
				end
				waiting -= 1
				if waiting == 0 and coroutine.status(caller) == "suspended" then
					task.spawn(caller)
				end
			end)
		end
	end
	if waiting > 0 then
		coroutine.yield()
	end
	return made
end

local templates: { [string]: MeshPart } = {}
local pending: { [string]: { thread } } = {}

local function template(uri: string): MeshPart
	if templates[uri] then
		return templates[uri]
	end
	local waiting = pending[uri]
	if waiting then
		table.insert(waiting, coroutine.running())
		local ok, result = coroutine.yield()
		if not ok then
			error(result, 0)
		end
		return result
	end
	local queue = {}
	pending[uri] = queue
	local ok, result = pcall(function()
		return AssetService:CreateMeshPartAsync(Content.fromUri(uri))
	end)
	if ok then
		templates[uri] = result
	end
	pending[uri] = nil
	for _, thread in queue do
		task.spawn(thread, ok, result)
	end
	if not ok then
		error(result, 0)
	end
	return result
end

local function fetch(uris: { string })
	local at, active = 0, math.min(#uris, Weapons.Fetches)
	local caller: thread? = nil
	local function work()
		while at < #uris do
			at += 1
			pcall(template, uris[at])
		end
		active -= 1
		if active == 0 and caller then
			task.spawn(caller)
		end
	end
	for _ = 1, active do
		task.spawn(work)
	end
	if active > 0 then
		caller = coroutine.running()
		coroutine.yield()
	end
end

local function meshes(info, uris: { string })
	local rigid = info.rigid
	if rigid and rigid.uploaded then
		for _, group in rigid.groups do
			if group.mesh and not table.find(uris, group.mesh) then
				table.insert(uris, group.mesh)
			end
		end
	end
end

function Weapons.preload(first: string?)
	local names = Weapons.list()
	local start = table.find(names, first) or 1
	local uris = {}
	for offset = 0, #names - 1 do
		local name = names[(start - 1 + offset) % #names + 1]
		if name:sub(1, 2) == "v_" then
			meshes(require(data[name]), uris)
		end
	end
	fetch(uris)
end

local function buildParts(self)
	local rigid = self.info.rigid
	if not (rigid and rigid.uploaded) then
		return
	end
	local start = self.triangles - rigid.triangles
	local textured = finished(rigid.groups)
	for _, group in rigid.groups do
		local ids, used = {}, {}
		local low, high = Vector3.one * math.huge, -Vector3.one * math.huge
		for t = start + group.first, start + group.first + group.count - 1 do
			for c = 0, 2 do
				local v = buffer.readu16(self.indices, (t * 3 + c) * 2)
				if not ids[v] then
					ids[v] = true
					table.insert(used, v)
					local p = position(self, 0, v)
					low, high = low:Min(p), high:Max(p)
				end
			end
		end
		local function farthest(measure): number
			local best, most = used[1], -1
			for _, v in used do
				local value = measure(position(self, 0, v))
				if value > most then
					best, most = v, value
				end
			end
			return best
		end
		local a = used[1]
		local pa = position(self, 0, a)
		local b = farthest(function(p)
			return (p - pa).Magnitude
		end)
		local axis = (position(self, 0, b) - pa).Unit
		local c = farthest(function(p)
			return (p - pa):Cross(axis).Magnitude
		end)

		local built, part, mesh = pcall(function()
			if not group.mesh then
				return localPart(self, start, group, low, high)
			end
			local ready = textured[group]
			if ready then
				return ready[1], ready[2]
			end
			return template(group.mesh):Clone(), nil
		end)
		if not built then
			-- only this piece falls back to the textured mesh
			warn("[Weapons] " .. group.material .. " part unavailable: " .. tostring(part))
			continue
		end
		part.Anchored, part.CanCollide, part.CanQuery, part.CanTouch = true, false, false, false
		part.CastShadow = false
		part.Material = (Enum.Material :: any)[group.material]
		part.Color = Color3.fromRGB(table.unpack(group.colors[1]))
		local rotation = CFrame.identity
		if not group.mesh then
			part.Size = part.MeshSize * self.scale
		else
			part.Size = Vector3.new(table.unpack(group.size)) * self.scale
			rotation = CFrame.new(0, 0, 0, table.unpack(group.rot))
		end
		if mesh then
			Finish.apply(part, group.material, group.colors[1])
		end
		for t = start + group.first, start + group.first + group.count - 1 do
			self.covered[t] = true
		end
		table.insert(self.pieces, {
			part = part,
			mesh = mesh,
			colors = group.colors,
			material = group.material,
			a = a,
			b = b,
			c = c,
			inverse = basis(pa, position(self, 0, b), position(self, 0, c)):Inverse(),
			center = CFrame.new((low + high) / 2) * rotation,
		})
	end
end

local function placeParts(self, origin: CFrame, parent: Instance)
	local current = self.current
	for _, piece in self.pieces do
		local moved = basis(current[piece.a], current[piece.b], current[piece.c]) * piece.inverse * piece.center
		piece.part.CFrame = origin * (moved.Rotation + moved.Position * self.scale)
		piece.part.Parent = parent
	end
end

local function image(skin)
	local source = unpack64(skin.data)
	local pixels = buffer.create(skin.w * skin.h * 4)
	for i = 0, skin.w * skin.h - 1 do
		local index = buffer.readu8(source, 768 + i)
		buffer.copy(pixels, i * 4, source, index * 3, 3)
		buffer.writeu8(pixels, i * 4 + 3, 255)
	end
	local w, h, color, rough, metal = Finish.skin(skin.w, skin.h, pixels)
	local result = Finish.image(w, h, color)
	local mapped, maps = pcall(function()
		return { Finish.image(w, h, rough), Finish.image(w, h, metal) }
	end)
	return result, { w = w, h = h, pixels = color }, if mapped then maps else nil
end

-- yields; returns nil (with a warning) if the model cannot be built
function Weapons.load(name: string, scale: number?)
	local module = data:FindFirstChild(name)
	if not module then
		warn("[Weapons] unknown weapon " .. name)
		return nil
	end
	local info = require(module)
	if not next(info.anims) and string.find(name, "_left$") then
		local right = data:FindFirstChild((string.gsub(name, "_left$", "_right")))
		if right then
			info.anims = require(right).anims
		end
	end
	local size = (scale or Weapons.Scale) * (Weapons.ModelScale[name] or 1)
	local self = setmetatable({ info = info, name = name, scale = size }, Weapons)
	self.frame, self.first, self.last, self.fps, self.loop = 0, 0, 0, 20, false
	self.images, self.skins, self.skin, self.current = {}, {}, 1, {}
	self.pieces, self.covered, self.maps = {}, {}, {}
	local ok, problem = pcall(function()
		self.positions = unpack64(self.info.positions)
		-- frames are stored as differences from the previous frame
		local stride = self.info.vertices * 3
		for i = stride, buffer.len(self.positions) - 1 do
			buffer.writeu8(self.positions, i, (buffer.readu8(self.positions, i) + buffer.readu8(self.positions, i - stride)) % 256)
		end
		for i, skin in self.info.skins do
			self.images[i], self.skins[i], self.maps[i] = image(skin)
		end
		self.indices, self.uvs = unpack64(self.info.indices), unpack64(self.info.uvs)
		self.triangles = self.info.triangles
		self.count = self.info.vertices
		buildRigid(self)
		for v = 0, self.count - 1 do
			self.current[v] = position(self, 0, v)
		end
		addArms(self)
		local built, problem = pcall(buildParts, self)
		if not built then
			warn("[Weapons] separate parts unavailable: " .. tostring(problem))
			for _, piece in self.pieces do
				piece.part:Destroy()
			end
			table.clear(self.pieces)
			table.clear(self.covered)
		end
		self.body = buildMesh(self)
	end)
	if not ok then
		warn("[Weapons] " .. name .. ": " .. tostring(problem))
		self:Destroy()
		return nil
	end
	return self
end

function Weapons:SetSkin(index: number)
	if self.images[index] then
		self.skin = index
		self.body.part.TextureContent = Content.fromObject(self.images[index])
		matte(self, self.body.part, index)
		for _, piece in self.pieces do
			piece.part.Color = Color3.fromRGB(table.unpack(piece.colors[index] or piece.colors[1]))
			if piece.mesh then
				Finish.apply(piece.part, piece.material, piece.colors[index] or piece.colors[1])
			end
		end
	end
end

-- Play("RELOAD"), Play("FIRE"), or Play(first, last, fps, loop)
function Weapons:Play(first: string | number, last: number?, fps: number?, loop: boolean?): boolean
	local settles = first == "RELOAD"
	if type(first) == "string" then
		fps = fps or Weapons.Fps[first]
		local anims = self.info.anims
		first, last = anims[first .. "_START"], anims[first .. "_END"]
		if not first then
			return false
		end
	end
	local top = self.info.frames - 1
	self.first = math.clamp(first :: number, 0, top)
	self.last = math.clamp(last or self.first, self.first, top)
	self.frame, self.fps, self.loop = self.first, fps or Weapons.DefaultFps, loop == true
	self.from, self.blend = table.clone(self.current), 0
	self.settles = settles
	return true
end

-- origin is the eye for v_ models (camera.CFrame)
function Weapons:Step(dt: number, origin: CFrame, parent: Instance?)
	if self.settles and self.frame >= self.last then
		self:Play(0, 0)
	end
	local camera = workspace.CurrentCamera
	local nextFrame = self.frame + dt * self.fps
	if nextFrame > self.last then
		nextFrame = if self.loop then self.first + (nextFrame - self.first) % (self.last - self.first + 1) else self.last
	end
	self.frame = nextFrame
	self.relative = camera.CFrame:ToObjectSpace(origin)
	local moved = self.posed ~= self.frame or self.from ~= nil
	local following, token, progress = -1, self.from, 1
	if moved then
		local first, last = self.first, self.last
		local function key(i: number): number
			return if self.loop then first + (i - first) % (last - first + 1) else math.clamp(i, first, last)
		end
		local i = math.floor(self.frame)
		local t = self.frame - i
		local a, b, c, d = key(i - 1), key(i), key(i + 1), key(i + 2)
		following = c
		local t2, t3 = t * t, t * t * t
		-- Catmull-Rom weights: motion flows through each key frame instead of turning sharply on it
		local wa, wb = (-t3 + 2 * t2 - t) / 2, (3 * t3 - 5 * t2 + 2) / 2
		local wc, wd = (-3 * t3 + 4 * t2 + t) / 2, (t3 - t2) / 2
		local blend = 1
		if self.from then
			self.blend += dt / Weapons.Blend
			local x = math.min(self.blend, 1)
			blend = x * x * (3 - 2 * x)
		end
		for v = 0, self.count - 1 do
			local p = position(self, a, v) * wa
				+ position(self, b, v) * wb
				+ position(self, c, v) * wc
				+ position(self, d, v) * wd
			if self.from then
				p = self.from[v]:Lerp(p, blend)
			end
			self.current[v] = p
			local id = self.body.vertices[v]
			if id then
				self.body.mesh:SetPosition(id, p)
			end
		end
		progress = blend
		if blend >= 1 then
			self.from = nil
		end
		self.posed = self.frame
	end
	self.body.part.CFrame = origin
	self.body.part.Parent = parent or camera
	placeParts(self, origin, parent or camera)
	if self.arms then
		self.arms:Step(origin, parent or camera, self.frame, following, token, progress)
	end
	Weapons.active = self
end

-- Motion blur: rasterizes the posed mesh with its skin at the blur image's size, then streaks each
-- pixel along its own screen motion into `out` (RGBA). Returns true if it changed anything.
-- `always` also marks the still weapon, so blur from the world behind is not painted over it.
function Weapons:Blur(out: buffer, w: number, h: number, tanX: number, tanY: number, dt: number,
	exposure: number, maxLength: number, opacity: number, always: boolean): boolean
	local shutter = exposure / math.max(dt, 1 / 240)
	local moving = false
	self.surface = self.surface or {}
	local body = self.surface
	body.current, body.count = self.current, self.count
	body.indices, body.uvs, body.triangles = self.indices, self.uvs, self.triangles
	body.skin = self.skins[self.skin]
	local surfaces = { body }
	if self.arms then
		for _, arm in self.arms:Surfaces() do
			arm.still = true
			table.insert(surfaces, arm)
		end
	end
	for _, surface in surfaces do
		local now, before = {}, if surface.still then nil else surface.screen
		for v = 0, surface.count - 1 do
			local p = self.relative:PointToWorldSpace(surface.current[v] * self.scale)
			local z = -p.Z
			now[v] = Vector3.new((p.X / z / tanX + 1) * 0.5 * w, (1 - p.Y / z / tanY) * 0.5 * h, z)
			if before and z > 0.05 and before[v].Z > 0.05 then
				local d = (now[v] - before[v]) * shutter
				if d.X * d.X + d.Y * d.Y > 0.5 then
					moving = true
				end
			end
		end
		surface.screen, surface.before = now, before or now
	end
	if not (moving or always) then
		return false
	end

	local count = w * h
	local depth = buffer.create(count * 4) -- stores 1 / distance, so 0 is empty
	local colour = buffer.create(count * 3)
	local motion = buffer.create(count * 8)
	for _, surface in surfaces do
		local now, before, skin = surface.screen, surface.before, surface.skin
		local indices, uvs = surface.indices, surface.uvs
		for t = 0, surface.triangles - 1 do
			local i = buffer.readu16(indices, t * 6)
			local j = buffer.readu16(indices, t * 6 + 2)
			local k = buffer.readu16(indices, t * 6 + 4)
			local a, b, c = now[i], now[j], now[k]
			local area = (b.X - a.X) * (c.Y - a.Y) - (b.Y - a.Y) * (c.X - a.X)
			if area >= -1e-6 or a.Z < 0.05 or b.Z < 0.05 or c.Z < 0.05 then
				continue -- back face or behind the eye
			end
			local va, vb, vc = a - before[i], b - before[j], c - before[k]
			for y = math.max(math.floor(math.min(a.Y, b.Y, c.Y)), 0), math.min(math.floor(math.max(a.Y, b.Y, c.Y)), h - 1) do
				for x = math.max(math.floor(math.min(a.X, b.X, c.X)), 0), math.min(math.floor(math.max(a.X, b.X, c.X)), w - 1) do
					local px, py = x + 0.5, y + 0.5
					local wa = ((b.X - px) * (c.Y - py) - (b.Y - py) * (c.X - px)) / area
					local wb = ((c.X - px) * (a.Y - py) - (c.Y - py) * (a.X - px)) / area
					local wc = 1 - wa - wb
					if wa < 0 or wb < 0 or wc < 0 then
						continue
					end
					local near = wa / a.Z + wb / b.Z + wc / c.Z
					local at = y * w + x
					if near <= buffer.readf32(depth, at * 4) then
						continue
					end
					buffer.writef32(depth, at * 4, near)
					local u = wa * buffer.readu16(uvs, t * 12) + wb * buffer.readu16(uvs, t * 12 + 4) + wc * buffer.readu16(uvs, t * 12 + 8)
					local v = wa * buffer.readu16(uvs, t * 12 + 2) + wb * buffer.readu16(uvs, t * 12 + 6) + wc * buffer.readu16(uvs, t * 12 + 10)
					local tx = math.min(math.floor(u / 65535 * skin.w), skin.w - 1)
					local ty = math.min(math.floor(v / 65535 * skin.h), skin.h - 1)
					buffer.copy(colour, at * 3, skin.pixels, (ty * skin.w + tx) * 4, 3)
					buffer.writef32(motion, at * 8, (va.X * wa + vb.X * wb + vc.X * wc) * shutter)
					buffer.writef32(motion, at * 8 + 4, (va.Y * wa + vb.Y * wb + vc.Y * wc) * shutter)
				end
			end
		end
	end

	local TAPS = 6
	local maxPixels = maxLength * w
	local sum = buffer.create(count * 20) -- r, g, b, samples, strength
	local function add(at: number, offset: number, value: number)
		buffer.writef32(sum, at * 20 + offset, buffer.readf32(sum, at * 20 + offset) + value)
	end
	for at = 0, count - 1 do
		if buffer.readf32(depth, at * 4) == 0 then
			continue
		end
		local vx, vy = buffer.readf32(motion, at * 8), buffer.readf32(motion, at * 8 + 4)
		local length = math.sqrt(vx * vx + vy * vy)
		if length > maxPixels then
			vx, vy, length = vx * maxPixels / length, vy * maxPixels / length, maxPixels
		end
		local strength = math.clamp((length - 0.7) / 2, 0, 1)
		if strength == 0 then
			continue
		end
		for tap = 0, TAPS - 1 do
			local f = (tap + 0.5) / TAPS - 0.5
			local x = math.floor(at % w + 0.5 + vx * f)
			local y = math.floor(at // w + 0.5 + vy * f)
			if x >= 0 and x < w and y >= 0 and y < h then
				local to = y * w + x
				add(to, 0, buffer.readu8(colour, at * 3))
				add(to, 4, buffer.readu8(colour, at * 3 + 1))
				add(to, 8, buffer.readu8(colour, at * 3 + 2))
				add(to, 12, 1)
				add(to, 16, strength)
			end
		end
	end

	for at = 0, count - 1 do
		local samples = buffer.readf32(sum, at * 20 + 12)
		if samples > 0 then
			for c = 0, 2 do
				buffer.writeu8(out, at * 4 + c, buffer.readf32(sum, at * 20 + c * 4) / samples)
			end
			buffer.writeu8(out, at * 4 + 3, math.min(buffer.readf32(sum, at * 20 + 16) / TAPS, 1) * opacity * 255)
		elseif buffer.readf32(depth, at * 4) > 0 then
			buffer.copy(out, at * 4, colour, at * 3, 3)
			buffer.writeu8(out, at * 4 + 3, 0)
		end
	end
	return true
end

function Weapons:Destroy()
	if Weapons.active == self then
		Weapons.active = nil
	end
	if self.body then
		self.body.part:Destroy()
		self.body.mesh:Destroy()
	end
	for _, piece in self.pieces do
		piece.part:Destroy()
		if piece.mesh then
			piece.mesh:Destroy()
		end
	end
	if self.arms then
		self.arms:Destroy()
		self.arms = nil
	end
	for _, texture in self.images do
		texture:Destroy()
	end
	for _, maps in self.maps do
		for _, texture in maps do
			texture:Destroy()
		end
	end
	if self.rough then
		self.rough:Destroy()
	end
	if self.metal then
		self.metal:Destroy()
	end
	table.clear(self.images)
	self.body = nil
end

return Weapons

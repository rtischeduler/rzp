--!native
-- NZ:P weapons as EditableMesh + EditableImage (client only).
-- Models and textures: nzp-team/assets, CC BY-SA 4.0, (C) NZ:P Team, converted for Roblox.
--   local weapon = Weapons.load("v_colt")
--   weapon:Play("RELOAD")          -- or weapon:Play(firstFrame, lastFrame), frames start at 0
--   RunService.RenderStepped:Connect(function(dt) weapon:Step(dt, camera.CFrame) end)
--   weapon:Destroy()
local AssetService = game:GetService("AssetService")
local EncodingService = game:GetService("EncodingService")

local data = script:WaitForChild("Data")

local Weapons = {}
Weapons.__index = Weapons
Weapons.Scale = 1 / 32 -- studs per Quake unit; small so view models stay in front of walls and the blur plane
Weapons.MotionBlur = true
local GHOSTS = 3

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
	local at = (frame * self.info.vertices + v) * 3
	local s, o, p = self.info.scale, self.info.origin, self.positions
	local x = buffer.readu8(p, at) * s[1] + o[1]
	local y = buffer.readu8(p, at + 1) * s[2] + o[2]
	local z = buffer.readu8(p, at + 2) * s[3] + o[3]
	return Vector3.new(-y, z, -x) -- Quake (forward, left, up) to Roblox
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
			for v = 0, self.info.vertices - 1 do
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

local function buildMesh(self)
	local info = self.info
	local indices, uvs = unpack64(info.indices), unpack64(info.uvs)
	local mesh = AssetService:CreateEditableMesh()
	local vertices = {}
	for v = 0, info.vertices - 1 do
		vertices[v] = mesh:AddVertex(position(self, 0, v))
	end
	for t = 0, info.triangles - 1 do
		local corner, uv = {}, {}
		for c = 0, 2 do
			local i = t * 3 + c
			corner[c + 1] = vertices[buffer.readu16(indices, i * 2)]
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

local function image(skin): EditableImage
	local source = unpack64(skin.data)
	local pixels = buffer.create(skin.w * skin.h * 4)
	for i = 0, skin.w * skin.h - 1 do
		local index = buffer.readu8(source, 768 + i)
		buffer.copy(pixels, i * 4, source, index * 3, 3)
		buffer.writeu8(pixels, i * 4 + 3, 255)
	end
	local result = assert(AssetService:CreateEditableImage({ Size = Vector2.new(skin.w, skin.h) }), "out of image memory")
	result:WritePixelsBuffer(Vector2.zero, Vector2.new(skin.w, skin.h), pixels)
	return result
end

-- yields; returns nil (with a warning) if the model cannot be built
function Weapons.load(name: string, scale: number?)
	local module = data:FindFirstChild(name)
	if not module then
		warn("[Weapons] unknown weapon " .. name)
		return nil
	end
	local self = setmetatable({ info = require(module), name = name, scale = scale or Weapons.Scale }, Weapons)
	self.frame, self.first, self.last, self.fps, self.loop = 0, 0, 0, 20, false
	self.ghosts, self.images = {}, {}
	local ok, problem = pcall(function()
		self.positions = unpack64(self.info.positions)
		-- frames are stored as differences from the previous frame
		local stride = self.info.vertices * 3
		for i = stride, buffer.len(self.positions) - 1 do
			buffer.writeu8(self.positions, i, (buffer.readu8(self.positions, i) + buffer.readu8(self.positions, i - stride)) % 256)
		end
		for i, skin in self.info.skins do
			self.images[i] = image(skin)
		end
		self.body = buildMesh(self)
	end)
	if not ok then
		warn("[Weapons] " .. name .. ": " .. tostring(problem))
		self:Destroy()
		return nil
	end
	if Weapons.MotionBlur and self.info.frames > 1 then
		for i = 1, GHOSTS do
			local built, ghost = pcall(buildMesh, self)
			if not built then
				break -- out of mesh memory: keep the weapon, with less blur
			end
			self.ghosts[i] = ghost
		end
	end
	return self
end

function Weapons:SetSkin(index: number)
	if self.images[index] then
		local all = table.clone(self.ghosts)
		table.insert(all, self.body)
		for _, target in all do
			target.part.TextureContent = Content.fromObject(self.images[index])
			matte(self, target.part, index)
		end
	end
end

-- Play("RELOAD"), Play("FIRE"), or Play(first, last, fps, loop)
function Weapons:Play(first: string | number, last: number?, fps: number?, loop: boolean?): boolean
	if type(first) == "string" then
		local anims = self.info.anims
		first, last = anims[first .. "_START"], anims[first .. "_END"]
		if not first then
			return false
		end
	end
	local top = self.info.frames - 1
	self.first = math.clamp(first :: number, 0, top)
	self.last = math.clamp(last or self.first, self.first, top)
	self.frame, self.fps, self.loop = self.first, fps or 20, loop == true
	return true
end

local function pose(self, target, a: number, b: number, t: number)
	for v, id in target.vertices do
		target.mesh:SetPosition(id, position(self, a, v):Lerp(position(self, b, v), t))
	end
end

local function frameAt(self, value: number): (number, number, number)
	local a = math.floor(value)
	return a, math.min(a + 1, self.last), value - a
end

-- origin is the eye for v_ models (camera.CFrame); pass the camera too for world-space g_ models
function Weapons:Step(dt: number, origin: CFrame, parent: Instance?)
	local camera = workspace.CurrentCamera
	local before, beforeOrigin = self.frame, self.relative or camera.CFrame:ToObjectSpace(origin)
	local nextFrame = self.frame + dt * self.fps
	if nextFrame > self.last then
		nextFrame = if self.loop then self.first + (nextFrame - self.first) % (self.last - self.first + 1) else self.last
	end
	self.frame = nextFrame
	self.relative = camera.CFrame:ToObjectSpace(origin)

	local function place(target, frame: number, at: CFrame)
		if target.posed ~= frame then
			pose(self, target, frameAt(self, frame))
			target.posed = frame
		end
		target.part.CFrame = at
		target.part.Parent = parent or camera
	end
	place(self.body, self.frame, origin)

	-- motion blur: faint copies between last frame's pose and this one, only while something moves fast.
	-- Movement is measured against the camera, so turning the view does not smear a held weapon.
	local moved = (self.relative.Position - beforeOrigin.Position).Magnitude / self.scale
	local _, turned = beforeOrigin:ToObjectSpace(self.relative):ToAxisAngle()
	local animated = 0
	if self.frame ~= before then
		local a, b = math.floor(before), math.floor(self.frame)
		for v = 0, self.info.vertices - 1, 7 do
			animated = math.max(animated, (position(self, b, v) - position(self, a, v)).Magnitude)
		end
	end
	local fast = Weapons.MotionBlur and (moved > 0.5 or turned > 0.03 or animated > 1.5)
	for i, ghost in self.ghosts do
		if fast and self.frame >= before then
			local t = i / (#self.ghosts + 1)
			place(ghost, before + (self.frame - before) * t, camera.CFrame * beforeOrigin:Lerp(self.relative, t))
			ghost.part.Transparency = 0.85 - 0.1 * t
		else
			ghost.part.Parent = nil
		end
	end
end

function Weapons:Destroy()
	local all = table.clone(self.ghosts)
	table.insert(all, self.body)
	for _, target in all do
		target.part:Destroy()
		target.mesh:Destroy()
	end
	for _, texture in self.images do
		texture:Destroy()
	end
	if self.rough then
		self.rough:Destroy()
	end
	if self.metal then
		self.metal:Destroy()
	end
	table.clear(self.ghosts)
	table.clear(self.images)
	self.body = nil
end

return Weapons

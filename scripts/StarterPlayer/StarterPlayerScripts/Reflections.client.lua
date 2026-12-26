--!native
--!optimize 2
-- Live ray traced reflections and refraction on glass, metal and reflective parts (balls and blocks).
-- Balls are drawn on a BillboardGui and block faces on SurfaceGuis, so they stay stuck to the object.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local AssetService = game:GetService("AssetService")
local Lighting = game:GetService("Lighting")

local folder = game:GetService("ReplicatedStorage"):WaitForChild("Raytracer")
local Config = require(folder:WaitForChild("Config"))
if Config.Reflections == false then
	return
end
local Tracer = require(folder:WaitForChild("Tracer"))

local MAX_OBJECTS, RANGE, RESOLUTION, WORKERS = 10, 150, 128, 6
local FACES = {
	{ Enum.NormalId.Front, Vector3.new(0, 0, -1), Vector3.new(-1, 0, 0), Vector3.new(0, -1, 0) },
	{ Enum.NormalId.Back, Vector3.new(0, 0, 1), Vector3.new(1, 0, 0), Vector3.new(0, -1, 0) },
	{ Enum.NormalId.Right, Vector3.new(1, 0, 0), Vector3.new(0, 0, -1), Vector3.new(0, -1, 0) },
	{ Enum.NormalId.Left, Vector3.new(-1, 0, 0), Vector3.new(0, 0, 1), Vector3.new(0, -1, 0) },
	{ Enum.NormalId.Top, Vector3.new(0, 1, 0), Vector3.new(0, 0, -1), Vector3.new(1, 0, 0) },
	{ Enum.NormalId.Bottom, Vector3.new(0, -1, 0), Vector3.new(0, 0, -1), Vector3.new(-1, 0, 0) },
}

local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

local function isGlass(part): boolean
	return part.Material == Enum.Material.Glass or part.Material == Enum.Material.Ice or part.Transparency > 0.05
end
local function isMetal(part): boolean
	local m = part.Material
	local rough = part:GetAttribute("Roughness")
	return m == Enum.Material.Metal or m == Enum.Material.Foil or m == Enum.Material.DiamondPlate
		or (rough ~= nil and rough < 0.2)
end
local function reflective(part): boolean
	if not part:IsA("Part") or part.Transparency >= 0.999 then
		return false
	end
	if part.Shape ~= Enum.PartType.Ball and part.Shape ~= Enum.PartType.Block then
		return false
	end
	local model = part:FindFirstAncestorOfClass("Model")
	if model and model:FindFirstChildOfClass("Humanoid") then
		return false
	end
	return isGlass(part) or isMetal(part) or part.Reflectance > 0.05
end

local parts = {}
for _, d in workspace:GetDescendants() do
	if d:IsA("Part") then
		parts[d] = true
	end
end
workspace.DescendantAdded:Connect(function(d)
	if d:IsA("Part") then
		parts[d] = true
	end
end)
workspace.DescendantRemoving:Connect(function(d)
	parts[d] = nil
end)

local ids, nextId = setmetatable({}, { __mode = "k" }), 0
local function id(part): string
	if not ids[part] then
		nextId += 1
		ids[part] = tostring(nextId)
	end
	return ids[part]
end

local surfaces = {} -- key -> surface
local order = {}

local function remove(key)
	local s = surfaces[key]
	s.gui:Destroy()
	s.image:Destroy()
	surfaces[key] = nil
end

local TILES, TEXELS = 6, 12 -- tiles along each cube face, image pixels along each tile
local BALL_FACES = { -- outward, right, up
	{ Vector3.zAxis, Vector3.xAxis, Vector3.yAxis },
	{ -Vector3.zAxis, -Vector3.xAxis, Vector3.yAxis },
	{ Vector3.xAxis, -Vector3.zAxis, Vector3.yAxis },
	{ -Vector3.xAxis, Vector3.zAxis, Vector3.yAxis },
	{ Vector3.yAxis, Vector3.xAxis, -Vector3.zAxis },
	{ -Vector3.yAxis, Vector3.xAxis, Vector3.zAxis },
}

local function ballRadius(part): number
	return math.min(part.Size.X, part.Size.Y, part.Size.Z) / 2
end

local function imageLabel(image, gui)
	local label = Instance.new("ImageLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.ImageContent = Content.fromObject(image)
	label.Parent = gui
	return label
end

local function surfaceGui(face, w: number, h: number)
	local gui = Instance.new("SurfaceGui")
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = Vector2.new(w, h)
	gui.LightInfluence = 0
	gui.ResetOnSpawn = false
	gui.Name = "Reflection"
	gui.Enabled = false
	return gui
end

-- move the tiles onto the ball; they keep world axes, so the camera never affects their shape
local function place(s)
	local center, radius = s.part.Position, ballRadius(s.part)
	for _, tile in s.tiles do
		local f, i, j = BALL_FACES[tile.face], tile.i, tile.j
		local function dir(a: number, b: number): Vector3
			return (f[1] + f[2] * (a / TILES * 2 - 1) - f[3] * (b / TILES * 2 - 1)).Unit
		end
		local n = dir(i + 0.5, j + 0.5)
		local right = f[3]:Cross(n).Unit
		local up = n:Cross(right)
		local out = radius * 1.012 -- just outside the ball, so its own material never pokes through
		local function flat(a: number, b: number): Vector3
			local d = dir(a, b)
			return d * (out / d:Dot(n))
		end
		local width = math.abs((flat(i + 1, j + 0.5) - flat(i, j + 0.5)):Dot(right))
		local height = math.abs((flat(i + 0.5, j + 1) - flat(i + 0.5, j)):Dot(up))
		tile.part.Size = Vector3.new(width * 1.04, height * 1.04, 0.001)
		tile.part.CFrame = CFrame.fromMatrix(center + n * out, right, up, n)
	end
	s.placed = s.part.CFrame
end

local function add(part, face, w: number, h: number)
	local ok, image = pcall(function()
		return AssetService:CreateEditableImage({ Size = Vector2.new(w, h) })
	end)
	if not ok or not image then
		return nil
	end
	local s = { part = part, face = face, image = image, w = w, h = h, time = 0, guis = {} }
	if face then
		local gui = surfaceGui(face[1], w, h)
		gui.ZOffset = 2
		gui.Adornee = part
		imageLabel(image, gui)
		gui.Parent = playerGui
		s.gui, s.guis[1] = gui, gui
		return s
	end
	s.gui = Instance.new("Folder")
	s.gui.Name = "ReflectionShell"
	s.tiles = {}
	for f = 1, 6 do
		for i = 0, TILES - 1 do
			for j = 0, TILES - 1 do
				local tile = Instance.new("Part")
				tile.Anchored, tile.CanCollide, tile.CanQuery, tile.CanTouch = true, false, false, false
				tile.CastShadow = false
				tile.Transparency = 1
				local gui = surfaceGui(Enum.NormalId.Back, TEXELS, TEXELS)
				local label = imageLabel(image, gui)
				label.ImageRectOffset = Vector2.new(((f - 1) * TILES + i) * TEXELS, j * TEXELS)
				label.ImageRectSize = Vector2.new(TEXELS, TEXELS)
				gui.Parent = tile
				tile.Parent = s.gui
				table.insert(s.tiles, { part = tile, face = f, i = i, j = j })
				table.insert(s.guis, gui)
			end
		end
	end
	place(s)
	s.gui.Parent = workspace.CurrentCamera
	return s
end

-- pick the objects that look biggest on screen
local function refresh()
	local camera = workspace.CurrentCamera
	local eye = camera.CFrame.Position
	local found = {}
	for part in parts do
		if reflective(part) then
			local offset = part.Position - eye
			local reach = part.Size.Magnitude / 2
			if offset.Magnitude < RANGE and (offset:Dot(camera.CFrame.LookVector) > -reach or offset.Magnitude < reach + 25) then -- keep nearby ones ready
				table.insert(found, { part = part, score = reach / math.max(offset.Magnitude, 1) })
			end
		end
	end
	table.sort(found, function(a, b)
		return a.score > b.score
	end)
	local wanted = {}
	for i = 1, math.min(#found, MAX_OBJECTS) do
		local part = found[i].part
		if part.Shape == Enum.PartType.Ball then
			local key = id(part)
			wanted[key] = true
			surfaces[key] = surfaces[key] or add(part, nil, TILES * TEXELS * 6, TILES * TEXELS)
		else
			for n, face in FACES do
				local normal = part.CFrame:VectorToWorldSpace(face[2])
				local center = part.CFrame:PointToWorldSpace(face[2] * part.Size / 2)
				if (eye - center):Dot(normal) > 0 then
					local a, b = math.abs(face[3]:Dot(part.Size)), math.abs(face[4]:Dot(part.Size))
					local scale = RESOLUTION / math.max(a, b)
					local key = id(part) .. "_" .. n
					wanted[key] = true
					surfaces[key] = surfaces[key]
						or add(part, face, math.max(math.floor(a * scale), 8), math.max(math.floor(b * scale), 8))
				end
			end
		end
	end
	for key in surfaces do
		if not wanted[key] then
			remove(key)
		end
	end
	table.clear(order)
	for key in surfaces do
		table.insert(order, key)
	end
end

local pool = Instance.new("Folder")
pool.Name = "ReflectionActors"
local results = Instance.new("BindableEvent")
results.Name = "Results"
results.Parent = pool
pool.Parent = script.Parent
local template = script.Parent:WaitForChild("ReflectionWorker")
local actors = {}
for i = 1, WORKERS do
	local actor = Instance.new("Actor")
	local worker = template:Clone()
	worker.Disabled = false
	worker.Parent = actor
	actor.Parent = pool
	actors[i] = actor
end

local terrain = {}
for _, material in Enum.Material:GetEnumItems() do
	local found, color = pcall(workspace.Terrain.GetMaterialColor, workspace.Terrain, material)
	if found then
		terrain[material.Name] = Tracer.toLinear(color)
	end
end
terrain.Water = Tracer.toLinear(workspace.Terrain.WaterColor)

local function environment()
	local sunDir = Lighting:GetSunDirection()
	local day = math.clamp(sunDir.Y * 4, 0, 1)
	return {
		sunDir = sunDir,
		sunColor = Vector3.new(1, 0.95, 0.88) * (Config.SunStrength * day),
		zenith = Vector3.new(0.12, 0.27, 0.65) * (0.03 + 0.97 * day),
		horizon = Vector3.new(0.55, 0.68, 0.85) * (0.05 + 0.95 * day),
		ground = Vector3.new(0.1, 0.09, 0.07) * (0.05 + 0.95 * day),
		terrain = terrain,
	}
end

local request, waiting, sent = 0, 0, 0
local current, currentKey = nil, nil
local image = nil -- buffer being filled

-- gentle 3x3 smoothing to hide the low resolution. Alpha is left alone so edges stay covering
local function soften(source: buffer, w: number, h: number): buffer
	local out = buffer.create(w * h * 4)
	buffer.copy(out, 0, source)
	for y = 0, h - 1 do
		for x = 0, w - 1 do
			local at = (y * w + x) * 4
			if buffer.readu8(source, at + 3) > 0 then
				local r, g, b, total = 0, 0, 0, 0
				for j = math.max(y - 1, 0), math.min(y + 1, h - 1) do
					for i = math.max(x - 1, 0), math.min(x + 1, w - 1) do
						local from = (j * w + i) * 4
						local weight = (if i == x then 2 else 1) * (if j == y then 2 else 1) * buffer.readu8(source, from + 3)
						r += buffer.readu8(source, from) * weight
						g += buffer.readu8(source, from + 1) * weight
						b += buffer.readu8(source, from + 2) * weight
						total += weight
					end
				end
				buffer.writeu8(out, at, r / total + 0.5)
				buffer.writeu8(out, at + 1, g / total + 0.5)
				buffer.writeu8(out, at + 2, b / total + 0.5)
			end
		end
	end
	return out
end

results.Event:Connect(function(job, firstRow, step, rows)
	if job ~= request or waiting == 0 then
		return
	end
	local w = current.w
	for row = 0, buffer.len(rows) // (w * 4) - 1 do
		buffer.copy(image, (firstRow + row * step) * w * 4, rows, row * w * 4, w * 4)
	end
	waiting -= 1
	if waiting == 0 and surfaces[currentKey] == current then
		current.image:WritePixelsBuffer(Vector2.zero, Vector2.new(w, current.h), soften(image, w, current.h))
		if not current.ready then
			current.ready = true
			for _, gui in current.guis do
				gui.Enabled = true
			end
		end
	end
end)

for _, actor in actors do
	while not actor:GetAttribute("Ready") do
		task.wait()
	end
end

local function jobFor(s, camera)
	local part = s.part
	local eye = camera.CFrame.Position
	local glass = isGlass(part)
	local job = {
		w = s.w, h = s.h, eye = eye, glass = glass, metal = not glass and isMetal(part),
		albedo = Tracer.toLinear(part.Color), reflectance = part.Reflectance,
		rough = part:GetAttribute("Roughness") or (if part.Material == Enum.Material.Foil then 0.15 else 0.3),
		ior = part:GetAttribute("IOR") or 1.5,
	}
	if s.face then
		local face, cf = s.face, part.CFrame
		job.plane = cf:PointToWorldSpace(face[2] * part.Size / 2)
		job.normal = cf:VectorToWorldSpace(face[2])
		job.right = cf:VectorToWorldSpace(face[3]) * math.abs(face[3]:Dot(part.Size))
		job.up = cf:VectorToWorldSpace(face[4]) * math.abs(face[4]:Dot(part.Size)) -- points down the canvas
	else
		job.center, job.radius, job.faces = part.Position, ballRadius(part) * 1.012, BALL_FACES
	end
	return job
end

local nextRefresh, index = 0, 0
RunService.Heartbeat:Connect(function()
	for _, ball in surfaces do
		if ball.tiles and ball.placed ~= ball.part.CFrame then
			place(ball)
		end
	end
	local now = os.clock()
	if now >= nextRefresh then
		nextRefresh = now + 0.5
		refresh()
	end
	if waiting > 0 and now - sent < 0.5 then
		return
	end
	-- rest while motion blur is showing: less work, and only one image can update per frame anyway
	local blurring = Lighting:FindFirstChild("MotionBlurSoft")
	if blurring and blurring.Enabled then
		return
	end
	local camera = workspace.CurrentCamera
	for _ = 1, #order do
		index = index % #order + 1
		local key = order[index]
		local s = surfaces[key]
		-- retrace after the view or object moves, otherwise only now and then
		if s and (s.seen ~= camera.CFrame.Position or s.at ~= s.part.CFrame or now - s.time > 1.5) then
			local job = jobFor(s, camera)
			if job then
				s.seen, s.at, s.time = camera.CFrame.Position, s.part.CFrame, now
				request += 1
				current, currentKey, waiting, sent = s, key, #actors, now
				image = buffer.create(s.w * s.h * 4)
				local env = environment()
				for i, actor in actors do
					actor:SendMessage("Shade", request, env, job, i - 1, #actors)
				end
				return
			end
		end
	end
end)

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

local function add(part, face, w: number, h: number)
	local ok, image = pcall(function()
		return AssetService:CreateEditableImage({ Size = Vector2.new(w, h) })
	end)
	if not ok or not image then
		return nil
	end
	local gui
	if face then
		gui = Instance.new("SurfaceGui")
		gui.Face = face[1]
		gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
		gui.CanvasSize = Vector2.new(w, h)
		gui.ZOffset = 2
	else
		gui = Instance.new("BillboardGui")
		gui.AlwaysOnTop = false
	end
	gui.Name = "Reflection"
	gui.LightInfluence = 0
	gui.ResetOnSpawn = false
	gui.Adornee = part
	gui.Enabled = false
	local label = Instance.new("ImageLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.ImageContent = Content.fromObject(image)
	label.Parent = gui
	gui.Parent = playerGui
	return { part = part, face = face, gui = gui, image = image, w = w, h = h, time = 0 }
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
			if offset.Magnitude < RANGE and offset:Dot(camera.CFrame.LookVector) > -reach then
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
			surfaces[key] = surfaces[key] or add(part, nil, RESOLUTION, RESOLUTION)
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
		current.ready = true
		if current.face then
			current.gui.Enabled = true
		end
	end
end)

for _, actor in actors do
	while not actor:GetAttribute("Ready") do
		task.wait()
	end
end

-- a billboard plane faces the camera's look direction, so it has to sit far enough forward
-- that no part of the ball pokes through it, even near the edge of the screen
local function fit(part, camera)
	local radius = math.min(part.Size.X, part.Size.Y, part.Size.Z) / 2 * 1.02
	local offset = part.Position - camera.CFrame.Position
	local distance = offset.Magnitude
	local dir = offset.Unit
	local forward = radius * 1.05 / math.max(dir:Dot(camera.CFrame.LookVector), 0.5)
	if distance - forward < 0.5 then
		return nil
	end
	local size = (distance - forward) * radius / math.sqrt(distance * distance - radius * radius) * 2.14
	-- a ball away from the screen centre is drawn as an oval: stretch the card the same way
	local view = camera.CFrame:VectorToObjectSpace(dir)
	local depth = math.max(-view.Z, 0.1)
	local stretchX = math.min(math.sqrt(1 + (view.X / depth) ^ 2), 2)
	local stretchY = math.min(math.sqrt(1 + (view.Y / depth) ^ 2), 2)
	return radius, -dir * forward, size, stretchX, stretchY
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
		local radius, offset, size = fit(part, camera)
		if not radius then
			return nil
		end
		job.center, job.radius, job.size = part.Position, radius, size
		job.plane = part.Position + offset
		-- aim the traced picture at the ball, not along the camera, so turning cannot distort it
		local dir = (part.Position - eye).Unit
		local right = dir:Cross(Vector3.yAxis)
		right = if right.Magnitude > 1e-3 then right.Unit else camera.CFrame.RightVector
		job.right, job.up = right, right:Cross(dir)
	end
	return job
end

local nextRefresh, index = 0, 0
RunService.Heartbeat:Connect(function()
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

-- balls: follow the camera every frame, otherwise the old material shows while moving
RunService:BindToRenderStep("ReflectionFit", Enum.RenderPriority.Camera.Value + 2, function()
	local camera = workspace.CurrentCamera
	for _, ball in surfaces do
		if not ball.face and ball.ready then
			local radius, offset, size, stretchX, stretchY = fit(ball.part, camera)
			if radius then
				ball.gui.StudsOffsetWorldSpace = offset
				ball.gui.Size = UDim2.fromScale(size * stretchX, size * stretchY)
			end
			ball.gui.Enabled = radius ~= nil
		end
	end
end)

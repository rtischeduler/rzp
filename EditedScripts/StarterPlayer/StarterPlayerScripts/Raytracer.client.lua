local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local AssetService = game:GetService("AssetService")
local Lighting = game:GetService("Lighting")

local folder = game:GetService("ReplicatedStorage"):WaitForChild("Raytracer")
local Config = require(folder:WaitForChild("Config"))
local Tracer = require(folder:WaitForChild("Tracer"))

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local camera = workspace.CurrentCamera
local nativeShadows = Lighting.GlobalShadows

local gui = Instance.new("ScreenGui")
gui.Name = "Raytracer"
gui.ResetOnSpawn = false
gui.Parent = playerGui
local toggle = Instance.new("TextButton")
toggle.AnchorPoint = Vector2.new(0.5, 1)
toggle.Position = UDim2.new(0.5, 0, 1, -90)
toggle.Size = UDim2.fromOffset(200, 34)
toggle.BackgroundColor3 = Color3.fromRGB(20, 20, 24)
toggle.TextColor3 = Color3.fromRGB(235, 235, 240)
toggle.Font = Enum.Font.GothamMedium
toggle.TextSize = 14
toggle.Parent = gui
Instance.new("UICorner").Parent = toggle

local pool = Instance.new("Folder")
pool.Name = "RaytraceActors"
local results = Instance.new("BindableEvent")
results.Name = "Results"
results.Parent = pool
pool.Parent = script.Parent
local actors = {}
local template = script.Parent:WaitForChild("RaytraceWorker")
for i = 1, Config.Workers do
	local actor = Instance.new("Actor")
	local worker = template:Clone()
	worker.Disabled = false
	worker.Parent = actor
	actor.Parent = pool
	actors[i] = actor
end

local image: EditableImage?
local enabled, generation = false, 0
local tiles, guis = {}, {}
local signature, lastSun, lastEye = "", Vector3.zero, Vector3.zero

-- outward normal, then the texture's right and down directions in part space
local function faceAxes()
	local top = if Config.FlipTop then -1 else 1
	return {
		{ Enum.NormalId.Front, Vector3.new(0, 0, -1), Vector3.new(-1, 0, 0), Vector3.new(0, -1, 0) },
		{ Enum.NormalId.Back, Vector3.new(0, 0, 1), Vector3.new(1, 0, 0), Vector3.new(0, -1, 0) },
		{ Enum.NormalId.Right, Vector3.new(1, 0, 0), Vector3.new(0, 0, -1), Vector3.new(0, -1, 0) },
		{ Enum.NormalId.Left, Vector3.new(-1, 0, 0), Vector3.new(0, 0, 1), Vector3.new(0, -1, 0) },
		{ Enum.NormalId.Top, Vector3.new(0, 1, 0), Vector3.new(top, 0, 0), Vector3.new(0, 0, top) },
	}
end

local SHINY = {
	[Enum.Material.SmoothPlastic] = { 0.04, 0.25 },
	[Enum.Material.Glass] = { 0.04, 0.02 },
	[Enum.Material.Marble] = { 0.05, 0.15 },
	[Enum.Material.Ice] = { 0.04, 0.08 },
	[Enum.Material.Metal] = { 0.6, 0.3 },
	[Enum.Material.Foil] = { 0.7, 0.15 },
}

local function mapParts()
	local list = {}
	for _, part in workspace:GetDescendants() do
		if part:IsA("Part") and part.Anchored and part.Shape == Enum.PartType.Block
			and part.Transparency < 0.5 and part.Material ~= Enum.Material.Neon then
			table.insert(list, part)
		end
	end
	return list
end

local function describe(parts): string
	local total, size = Vector3.zero, Vector3.zero
	for _, part in parts do
		total += part.Position + part.CFrame.LookVector
		size += part.Size
	end
	return `{#parts} {total} {size}`
end

local function clear()
	generation += 1
	for _, actor in actors do
		actor:SendMessage("Scene", generation, nil, {})
	end
	for _, surface in guis do
		surface:Destroy()
	end
	table.clear(guis)
	table.clear(tiles)
end

local function environment()
	local sunDir = Lighting:GetSunDirection()
	local day = math.clamp(sunDir.Y * 4, 0, 1)
	local ignore = {}
	for _, other in Players:GetPlayers() do
		if other.Character then
			table.insert(ignore, other.Character)
		end
	end
	local terrain = {}
	for _, material in Enum.Material:GetEnumItems() do
		local ok, color = pcall(workspace.Terrain.GetMaterialColor, workspace.Terrain, material)
		if ok then
			terrain[material.Name] = Tracer.toLinear(color)
		end
	end
	terrain.Water = Tracer.toLinear(workspace.Terrain.WaterColor)
	return {
		sunDir = sunDir,
		sunColor = Vector3.new(1, 0.95, 0.88) * (Config.SunStrength * day),
		zenith = Vector3.new(0.12, 0.27, 0.65) * (0.03 + 0.97 * day),
		horizon = Vector3.new(0.55, 0.68, 0.85) * (0.05 + 0.95 * day),
		ground = Vector3.new(0.1, 0.09, 0.07) * (0.05 + 0.95 * day),
		ignore = ignore,
		terrain = terrain,
	}
end

local function build()
	clear()
	local parts = mapParts()
	signature = describe(parts)
	local eye = camera.CFrame.Position

	local faces = {}
	for _, part in parts do
		for _, axes in faceAxes() do
			local id, n, u, v = table.unpack(axes)
			local width, height = math.abs(u:Dot(part.Size)), math.abs(v:Dot(part.Size))
			if width >= 1 and height >= 1 then
				local cf = part.CFrame
				local center = cf:PointToWorldSpace(n * part.Size / 2)
				local right, down = cf:VectorToWorldSpace(u) * width, cf:VectorToWorldSpace(v) * height
				local shiny = SHINY[part.Material]
				local f0, rough = 0, 1
				if shiny then
					f0, rough = shiny[1], shiny[2]
				end
				if part.Reflectance > 0 then
					f0, rough = math.max(f0, part.Reflectance), rough * (1 - part.Reflectance)
				end
				table.insert(faces, {
					part = part, face = id, n = cf:VectorToWorldSpace(n),
					corner = center - right / 2 - down / 2, u = right, v = down,
					w = math.clamp(math.ceil(width * Config.TexelsPerStud), 4, Config.MaxTile),
					h = math.clamp(math.ceil(height * Config.TexelsPerStud), 4, Config.MaxTile),
					f0 = f0, rough = rough,
					-- nearest faces first, floors before walls of huge parts
					distance = (center - eye).Magnitude,
				})
			end
		end
	end
	table.sort(faces, function(a, b)
		return a.distance < b.distance
	end)

	-- shelf packing into one shared atlas (Roblox refreshes only one EditableImage per frame)
	local x, y, shelf, size = 0, 0, 0, Config.AtlasSize
	local lists = {}
	for i = 1, #actors do
		lists[i] = {}
	end
	local count = 0
	for _, face in faces do
		if count >= Config.MaxFaces then
			break
		end
		local tw, th = face.w + 2, face.h + 2
		if x + tw > size then
			x, y, shelf = 0, y + shelf, 0
		end
		if y + th > size then
			continue
		end
		count += 1
		face.id = count
		tiles[count] = { x = x, y = y, w = tw, h = th }

		local surface = Instance.new("SurfaceGui")
		surface.Name = "RaytraceSurface"
		surface.Adornee = face.part
		surface.Face = face.face
		surface.LightInfluence = 0
		surface.CanvasSize = Vector2.new(face.w, face.h)
		surface.ResetOnSpawn = false
		local label = Instance.new("ImageLabel")
		label.BackgroundTransparency = 1
		label.Size = UDim2.fromScale(1, 1)
		label.ImageContent = Content.fromObject(image :: EditableImage)
		label.ImageRectOffset = Vector2.new(x + 1, y + 1)
		label.ImageRectSize = Vector2.new(face.w, face.h)
		label.Parent = surface
		surface.Parent = playerGui
		guis[count] = surface

		x += tw
		shelf = math.max(shelf, th)
		face.part, face.face, face.distance = nil, nil, nil
		table.insert(lists[(count - 1) % #actors + 1], face)
	end

	-- wipe the old pixels
	(image :: EditableImage):WritePixelsBuffer(Vector2.zero, Vector2.new(size, size), buffer.create(size * size * 4))

	local env = environment()
	lastSun, lastEye = env.sunDir, eye
	for i, actor in actors do
		actor:SendMessage("Scene", generation, env, lists[i])
		actor:SendMessage("Eye", eye)
	end
end

results.Event:Connect(function(gen, id, data)
	local tile = tiles[id]
	if gen == generation and tile and image then
		image:WritePixelsBuffer(Vector2.new(tile.x, tile.y), Vector2.new(tile.w, tile.h), data)
	end
end)

local function setEnabled(on: boolean)
	if on then
		for _, actor in actors do
			while not actor:GetAttribute("Ready") do
				task.wait()
			end
		end
		if not image then
			local ok, result = pcall(function()
				return AssetService:CreateEditableImage({ Size = Vector2.one * Config.AtlasSize })
			end)
			if not ok or not result then
				warn("[Raytracer] EditableImage unavailable:", result)
				toggle.Text = "Image API unavailable"
				return
			end
			image = result
		end
		enabled = true
		Lighting.GlobalShadows = false -- replaced by the painted shadows
		build()
		toggle.Text = "Raytracing: ON (R)"
	else
		enabled = false
		Lighting.GlobalShadows = nativeShadows
		clear()
		toggle.Text = "Raytracing: OFF (R)"
	end
end

toggle.Text = "Raytracing: OFF (R)"
toggle.Activated:Connect(function()
	setEnabled(not enabled)
end)
UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	if input.KeyCode == Enum.KeyCode.R then
		setEnabled(not enabled)
	elseif input.KeyCode == Enum.KeyCode.T and enabled then
		Config.FlipTop = not Config.FlipTop
		build()
	end
end)

local clock, sceneClock = 0, 0
RunService.Heartbeat:Connect(function(dt)
	if not enabled then
		return
	end
	clock += dt
	sceneClock += dt
	if clock > 0.25 then -- reflections follow the camera
		clock = 0
		local eye = camera.CFrame.Position
		if (eye - lastEye).Magnitude > 1 then
			lastEye = eye
			for _, actor in actors do
				actor:SendMessage("Eye", eye)
			end
		end
	end
	if sceneClock > 2 then -- rebake when the map or the sun changes
		sceneClock = 0
		if describe(mapParts()) ~= signature or Lighting:GetSunDirection():Dot(lastSun) < 0.999 then
			build()
		end
	end
end)

task.delay(3, setEnabled, true)

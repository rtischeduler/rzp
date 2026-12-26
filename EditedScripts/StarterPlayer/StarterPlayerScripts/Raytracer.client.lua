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
local signature, lastSun = "", Vector3.zero

-- outward normal, then the texture's right and down directions in part space
-- (top and bottom textures run along Z, not X)
local FACES = {
	{ Enum.NormalId.Front, Vector3.new(0, 0, -1), Vector3.new(-1, 0, 0), Vector3.new(0, -1, 0) },
	{ Enum.NormalId.Back, Vector3.new(0, 0, 1), Vector3.new(1, 0, 0), Vector3.new(0, -1, 0) },
	{ Enum.NormalId.Right, Vector3.new(1, 0, 0), Vector3.new(0, 0, -1), Vector3.new(0, -1, 0) },
	{ Enum.NormalId.Left, Vector3.new(-1, 0, 0), Vector3.new(0, 0, 1), Vector3.new(0, -1, 0) },
	{ Enum.NormalId.Top, Vector3.new(0, 1, 0), Vector3.new(0, 0, -1), Vector3.new(1, 0, 0) },
	{ Enum.NormalId.Bottom, Vector3.new(0, -1, 0), Vector3.new(0, 0, -1), Vector3.new(-1, 0, 0) },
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
	local total, size, color = Vector3.zero, Vector3.zero, Vector3.zero
	for _, part in parts do
		total += part.Position + part.CFrame.LookVector
		size += part.Size
		color += Vector3.new(part.Color.R, part.Color.G, part.Color.B)
	end
	return `{#parts} {total} {size} {color}`
end

-- everything static that can block or emit light
local function staticParts()
	local list = {}
	for _, part in workspace:GetDescendants() do
		if part:IsA("BasePart") and not part:IsA("Terrain") and part.Anchored and part.Transparency < 0.999 then
			table.insert(list, part)
		end
	end
	return list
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
	local occluders = staticParts()
	local emitters = {}
	for _, part in occluders do
		if part.Material == Enum.Material.Neon then
			table.insert(emitters, {
				part = part, cframe = part.CFrame, size = part.Size,
				radiance = Tracer.toLinear(part.Color) * (part:GetAttribute("Emission") or Config.EmissionStrength),
			})
		end
	end
	table.insert(occluders, workspace.Terrain)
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
		occluders = occluders,
		emitters = emitters,
		terrain = terrain,
	}
end

local function build()
	clear()
	local parts = mapParts()
	signature = describe(staticParts())
	local eye = camera.CFrame.Position
	local env = environment()

	local near = OverlapParams.new()
	near.FilterType = Enum.RaycastFilterType.Include
	near.FilterDescendantsInstances = env.occluders
	near.MaxParts = 2

	-- is there anything close enough to shade or light this patch?
	local function affected(part, center, n, right, down, width, height): boolean
		local range = Config.Range
		local box = CFrame.fromMatrix(center + n * (range / 2), right, down)
		for _, other in workspace:GetPartBoundsInBox(box, Vector3.new(width + range * 2, height + range * 2, range), near) do
			if other ~= part then
				return true
			end
		end
		return false
	end

	local faces = {}
	for _, part in parts do
		for _, axes in FACES do
			local id, n, u, v = table.unpack(axes)
			local width, height = math.abs(u:Dot(part.Size)), math.abs(v:Dot(part.Size))
			if width < 1 or height < 1 then
				continue
			end
			local cf = part.CFrame
			local faceCenter = cf:PointToWorldSpace(n * part.Size / 2)
			local right, down, normal = cf:VectorToWorldSpace(u), cf:VectorToWorldSpace(v), cf:VectorToWorldSpace(n)
			local nx, ny = math.ceil(width / Config.PatchStuds), math.ceil(height / Config.PatchStuds)
			local pw, ph = width / nx, height / ny
			local key = {} -- shared by the patches of this face
			for iy = 0, ny - 1 do
				for ix = 0, nx - 1 do
					local center = faceCenter + right * ((ix + 0.5) * pw - width / 2) + down * ((iy + 0.5) * ph - height / 2)
					if not affected(part, center, normal, right, down, pw, ph) then
						continue
					end
					table.insert(faces, {
						key = key, part = part, face = id, nx = nx, ny = ny, ix = ix, iy = iy,
						albedo = Tracer.toLinear(part.Color), n = normal,
						corner = center - right * (pw / 2) - down * (ph / 2), u = right * pw, v = down * ph,
						w = math.max(4, math.ceil(pw * Config.TexelsPerStud)),
						h = math.max(4, math.ceil(ph * Config.TexelsPerStud)),
						edgeLeft = ix == 0, edgeRight = ix == nx - 1, edgeTop = iy == 0, edgeBottom = iy == ny - 1,
						distance = (center - eye).Magnitude,
					})
				end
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
		if count >= Config.MaxPatches then
			warn("[Raytracer] patch limit reached, far surfaces keep Roblox lighting")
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

		local surface = guis[face.key]
		if not surface then
			surface = Instance.new("SurfaceGui")
			surface.Name = "RaytraceSurface"
			surface.Adornee = face.part
			surface.Face = face.face
			surface.LightInfluence = 0
			surface.CanvasSize = Vector2.new(face.nx * 64, face.ny * 64)
			surface.ResetOnSpawn = false
			surface.Parent = playerGui
			guis[face.key] = surface
		end
		local label = Instance.new("ImageLabel")
		label.BackgroundTransparency = 1
		label.BorderSizePixel = 0
		label.Position = UDim2.fromScale(face.ix / face.nx, face.iy / face.ny)
		label.Size = UDim2.fromScale(1 / face.nx, 1 / face.ny)
		label.ImageContent = Content.fromObject(image :: EditableImage)
		label.ImageRectOffset = Vector2.new(x + 1, y + 1)
		label.ImageRectSize = Vector2.new(face.w, face.h)
		label.Parent = surface

		x += tw
		shelf = math.max(shelf, th)
		face.key, face.part, face.face, face.distance = nil, nil, nil, nil
		table.insert(lists[(count - 1) % #actors + 1], face)
	end

	-- wipe the old pixels
	;(image :: EditableImage):WritePixelsBuffer(Vector2.zero, Vector2.new(size, size), buffer.create(size * size * 4))

	lastSun = env.sunDir
	for i, actor in actors do
		actor:SendMessage("Scene", generation, env, lists[i])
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
		build()
		toggle.Text = "Raytracing: ON (R)"
	else
		enabled = false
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
	end
end)

local sceneClock = 0
RunService.Heartbeat:Connect(function(dt)
	if not enabled then
		return
	end
	sceneClock += dt
	if sceneClock > 2 then -- rebake when the map or the sun changes
		sceneClock = 0
		if describe(staticParts()) ~= signature or Lighting:GetSunDirection():Dot(lastSun) < 0.999 then
			build()
		end
	end
end)

task.delay(3, setEnabled, true)

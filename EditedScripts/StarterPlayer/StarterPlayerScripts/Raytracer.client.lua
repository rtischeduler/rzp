local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local AssetService = game:GetService("AssetService")
local TweenService = game:GetService("TweenService")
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
local tiles, guis = {}, {} -- tiles: patch id -> place inside its face image
local faceImages, pending, ready, total = {}, {}, 0, 0
local revealed = false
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
	for _, surface in pending do
		surface:Destroy()
	end
	table.clear(guis)
	table.clear(pending)
	table.clear(tiles)
	table.clear(faceImages)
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
	-- the previous lighting stays on screen until the new one is complete
	generation += 1
	for _, surface in pending do
		surface:Destroy()
	end
	table.clear(pending)
	table.clear(tiles)
	table.clear(faceImages)
	ready, total, revealed = 0, 0, false

	local parts = mapParts()
	signature = describe(staticParts())
	local eye = camera.CFrame.Position
	local env = environment()

	local near = OverlapParams.new()
	near.FilterType = Enum.RaycastFilterType.Include
	near.FilterDescendantsInstances = env.occluders
	near.MaxParts = 2
	local solid = RaycastParams.new()
	solid.FilterType = Enum.RaycastFilterType.Include
	solid.FilterDescendantsInstances = env.occluders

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

	-- one image per face, covering the rectangle of patches that need lighting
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
			-- undersides resting on something can never be seen
			if normal.Y < -0.9 and workspace:Raycast(faceCenter - normal * 0.05, normal * 0.6, solid) then
				continue
			end
			local nx, ny = math.ceil(width / Config.PatchStuds), math.ceil(height / Config.PatchStuds)
			local pw, ph = width / nx, height / ny
			local x0, x1, y0, y1 = nx, -1, ny, -1
			for iy = 0, ny - 1 do
				for ix = 0, nx - 1 do
					local center = faceCenter + right * ((ix + 0.5) * pw - width / 2) + down * ((iy + 0.5) * ph - height / 2)
					if affected(part, center, normal, right, down, pw, ph) then
						x0, x1, y0, y1 = math.min(x0, ix), math.max(x1, ix), math.min(y0, iy), math.max(y1, iy)
					end
				end
			end
			if x1 < 0 then
				continue
			end
			local cols, rows = x1 - x0 + 1, y1 - y0 + 1
			local longest = Config.MaxFaceTexels
			table.insert(faces, {
				part = part, face = id, nx = nx, ny = ny, x0 = x0, y0 = y0, cols = cols, rows = rows,
				pw = pw, ph = ph, right = right, down = down, normal = normal,
				origin = faceCenter - right * (width / 2) - down * (height / 2),
				-- texels per patch
				tw = math.max(4, math.min(math.ceil(pw * Config.TexelsPerStud), longest // cols)),
				th = math.max(4, math.min(math.ceil(ph * Config.TexelsPerStud), longest // rows)),
				distance = (faceCenter - eye).Magnitude,
			})
		end
	end
	table.sort(faces, function(a, b)
		return a.distance < b.distance
	end)

	-- a face is lit completely or not at all, so none can end up half covered
	local x, y, shelf, size = 0, 0, 0, Config.AtlasSize
	local lists = {}
	for i = 1, #actors do
		lists[i] = {}
	end
	for _, face in faces do
		local width, height = face.cols * face.tw + 2, face.rows * face.th + 2
		if total + face.cols * face.rows > Config.MaxPatches or width > size then
			continue
		end
		local fx, fy, newShelf = x, y, shelf
		if fx + width > size then
			fx, fy, newShelf = 0, fy + newShelf, 0
		end
		if fy + height > size then
			continue
		end
		x, y, shelf = fx + width, fy, math.max(newShelf, height)

		local image_ = {
			x = fx, y = fy, w = width, h = height, data = buffer.create(width * height * 4),
			waiting = { [Config.RevealPasses] = face.cols * face.rows, [Config.BakePasses] = face.cols * face.rows },
		}
		table.insert(faceImages, image_)

		for row = 0, face.rows - 1 do
			for col = 0, face.cols - 1 do
				local ix, iy = face.x0 + col, face.y0 + row
				total += 1
				tiles[total] = {
					image = image_, x = col * face.tw, y = row * face.th, w = face.tw, h = face.th,
					left = col == 0, right = col == face.cols - 1, top = row == 0, bottom = row == face.rows - 1,
				}
				table.insert(lists[(total - 1) % #actors + 1], {
					id = total, albedo = Tracer.toLinear(face.part.Color), n = face.normal,
					corner = face.origin + face.right * (ix * face.pw) + face.down * (iy * face.ph),
					u = face.right * face.pw, v = face.down * face.ph, w = face.tw, h = face.th,
					edgeLeft = ix == 0, edgeRight = ix == face.nx - 1, edgeTop = iy == 0, edgeBottom = iy == face.ny - 1,
				})
			end
		end

		local surface = Instance.new("SurfaceGui")
		surface.Name = "RaytraceSurface"
		surface.Adornee = face.part
		surface.Face = face.face
		surface.LightInfluence = 0
		-- whole canvas pixels per patch, kept small even on enormous faces
		local kx, ky = math.max(1, math.min(64, 1024 // face.nx)), math.max(1, math.min(64, 1024 // face.ny))
		surface.CanvasSize = Vector2.new(face.nx * kx, face.ny * ky)
		surface.ResetOnSpawn = false
		local label = Instance.new("ImageLabel")
		label.BackgroundTransparency = 1
		label.BorderSizePixel = 0
		label.ImageTransparency = 1
		label.Position = UDim2.fromScale(face.x0 / face.nx, face.y0 / face.ny)
		label.Size = UDim2.fromScale(face.cols / face.nx, face.rows / face.ny)
		label.ImageContent = Content.fromObject(image :: EditableImage)
		label.ImageRectOffset = Vector2.new(fx + 1, fy + 1)
		label.ImageRectSize = Vector2.new(width - 2, height - 2)
		label.Parent = surface
		table.insert(pending, surface)
	end

	if total == 0 then -- nothing needs extra lighting
		for _, surface in guis do
			surface:Destroy()
		end
		table.clear(guis)
		toggle.Text = "Raytracing: ON (R)"
	end

	lastSun = env.sunDir
	for i, actor in actors do
		actor:SendMessage("Scene", generation, env, lists[i])
	end
end

local function write(face)
	(image :: EditableImage):WritePixelsBuffer(Vector2.new(face.x, face.y), Vector2.new(face.w, face.h), face.data)
end

-- show every face in the same frame
local function reveal()
	revealed = true
	for _, surface in guis do
		surface:Destroy()
	end
	table.clear(guis)
	local size = Config.AtlasSize
	;(image :: EditableImage):WritePixelsBuffer(Vector2.zero, Vector2.new(size, size), buffer.create(size * size * 4))
	for _, face in faceImages do
		write(face)
	end
	for _, surface in pending do
		surface.Parent = playerGui
		table.insert(guis, surface)
		local label = surface:FindFirstChildOfClass("ImageLabel")
		TweenService:Create(label, TweenInfo.new(Config.FadeSeconds), { ImageTransparency = 0 }):Play()
	end
	table.clear(pending)
	toggle.Text = "Raytracing: ON (R)"
end

-- copy a patch (with its 1px gutter) into its face image
local function compose(tile, data: buffer)
	local face = tile.image
	local from = tile.w + 2
	local x0, x1 = if tile.left then 0 else 1, if tile.right then tile.w + 1 else tile.w
	local y0, y1 = if tile.top then 0 else 1, if tile.bottom then tile.h + 1 else tile.h
	for row = y0, y1 do
		buffer.copy(face.data, ((tile.y + row) * face.w + tile.x + x0) * 4, data, (row * from + x0) * 4, (x1 - x0 + 1) * 4)
	end
end

results.Event:Connect(function(gen, id, data, passes)
	local tile = tiles[id]
	if gen ~= generation or not tile or not image then
		return
	end
	compose(tile, data)
	local face = tile.image
	face.waiting[passes] -= 1
	if passes == Config.RevealPasses then
		ready += 1
		if ready == total then
			reveal()
		else
			toggle.Text = `Lighting: {ready * 100 // total}% (R)`
		end
	end
	-- the refined image replaces a face only once all of its patches are refined
	if passes == Config.BakePasses and revealed and face.waiting[passes] == 0 then
		write(face)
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
		toggle.Text = "Lighting: 0% (R)"
		build()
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

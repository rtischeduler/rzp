local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local AssetService = game:GetService("AssetService")
local Lighting = game:GetService("Lighting")

local folder = game:GetService("ReplicatedStorage"):WaitForChild("Raytracer")
local Config = require(folder:WaitForChild("Config"))
local Tracer = require(folder:WaitForChild("Tracer"))

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local gui = Instance.new("ScreenGui")
gui.Name = "Raytracer"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = -1
gui.Parent = player:WaitForChild("PlayerGui")

local view = Instance.new("ImageLabel")
view.Size = UDim2.fromScale(1, 1)
view.BackgroundColor3 = Color3.new(0, 0, 0)
view.BorderSizePixel = 0
view.Visible = false
view.Parent = gui

local bar = Instance.new("Frame")
bar.BackgroundTransparency = 1
bar.AnchorPoint = Vector2.new(0.5, 1)
bar.Position = UDim2.new(0.5, 0, 1, -12)
bar.Size = UDim2.fromOffset(360, 36)
bar.Parent = gui
local layout = Instance.new("UIListLayout")
layout.FillDirection = Enum.FillDirection.Horizontal
layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
layout.Padding = UDim.new(0, 8)
layout.Parent = bar

local function button(text: string): TextButton
	local b = Instance.new("TextButton")
	b.Size = UDim2.fromOffset(170, 36)
	b.BackgroundColor3 = Color3.fromRGB(20, 20, 24)
	b.TextColor3 = Color3.fromRGB(235, 235, 240)
	b.Font = Enum.Font.GothamMedium
	b.TextSize = 14
	b.Text = text
	b.Parent = bar
	Instance.new("UICorner").Parent = b
	return b
end
local toggle = button("Raytracing: OFF (R)")
local quality = button("")

local actors = {}
local results = Instance.new("BindableEvent")
results.Name = "Results"
local pool = Instance.new("Folder")
pool.Name = "RaytraceActors"
results.Parent = pool
pool.Parent = script.Parent

local template = script.Parent:WaitForChild("RaytraceWorker")
for i = 1, Config.Workers do
	local actor = Instance.new("Actor")
	local worker = template:Clone()
	worker.Disabled = false
	worker.Parent = actor
	actor.Parent = pool
	actors[i] = actor
end

local preset = Config.DefaultPreset
local enabled, generation = false, 0
local image: EditableImage?, frame: buffer?
local dirty = false
local received, rowsReady = {}, 0 -- rows of the current frame that have arrived
local tracing = false
local stillSince = 0
local lastCamera, lastFov, lastSun

local function linear(c: Color3): Vector3
	return Tracer.toLinear(c)
end

local terrainColors
local function readTerrain()
	local terrain = {}
	for _, material in Enum.Material:GetEnumItems() do
		local ok, color = pcall(workspace.Terrain.GetMaterialColor, workspace.Terrain, material)
		if ok then
			terrain[material.Name] = linear(color)
		end
	end
	terrain.Water = linear(workspace.Terrain.WaterColor)
	return terrain
end

local function environment()
	local sunDir = Lighting:GetSunDirection()
	local day = math.clamp(sunDir.Y * 4, 0, 1)
	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
	local ignore = {}
	for _, other in Players:GetPlayers() do
		-- own character is hidden in first person so it does not block the camera
		if other == player and other.Character and (camera.Focus.Position - camera.CFrame.Position).Magnitude < 1.5 then
			table.insert(ignore, other.Character)
		end
	end
	local warm = Vector3.new(1, 0.55, 0.3):Lerp(Vector3.new(1, 0.95, 0.88), math.clamp(sunDir.Y * 2, 0, 1))
	return {
		sunDir = sunDir,
		sunColor = warm * (Config.SunStrength * day),
		zenith = Vector3.new(0.12, 0.27, 0.65) * (0.03 + 0.97 * day),
		horizon = (if atmosphere then linear(atmosphere.Color) else Vector3.new(0.55, 0.68, 0.85)) * (0.05 + 0.95 * day),
		ground = linear(Color3.fromRGB(90, 84, 76)) * (0.05 + 0.95 * day),
		ignore = ignore,
		terrain = terrainColors,
	}
end

local function stopWorkers()
	generation += 1
	tracing = false
	view.Visible = false
	for i, actor in actors do
		actor:SendMessage("Job", { generation = generation, h = 0 }, i - 1, #actors)
	end
end

local function remember()
	lastCamera, lastFov, lastSun = camera.CFrame, camera.FieldOfView, Lighting:GetSunDirection()
end

local function reset()
	generation += 1
	tracing, dirty = true, false
	table.clear(received)
	rowsReady = 0
	terrainColors = terrainColors or readTerrain()
	local p = Config.Presets[preset]
	local viewport = camera.ViewportSize
	local job = {
		generation = generation,
		w = p.w,
		h = p.h,
		bounces = p.bounces,
		cframe = camera.CFrame,
		fov = camera.FieldOfView,
		aspect = viewport.X / math.max(viewport.Y, 1),
		env = environment(),
	}
	for i, actor in actors do
		actor:SendMessage("Job", job, i - 1, #actors)
	end
	remember()
end

local function createImage(): boolean
	local p = Config.Presets[preset]
	quality.Text = `Quality: {p.name} (Q)`
	if image then
		image:Destroy()
		image = nil
	end
	local ok, result = pcall(function()
		return AssetService:CreateEditableImage({ Size = Vector2.new(p.w, p.h) })
	end)
	if not ok or not result then
		warn("[Raytracer] EditableImage unavailable. Turn on 'Allow Mesh / Image APIs' in the experience settings.", result)
		toggle.Text = "Image API disabled"
		return false
	end
	image = result
	frame = buffer.create(p.w * p.h * 4)
	view.ImageContent = Content.fromObject(result)
	return true
end

results.Event:Connect(function(gen, y, data)
	if gen ~= generation or not frame or not image then
		return
	end
	local w = image.Size.X
	buffer.copy(frame, y * w * 4, data)
	if not received[y] then
		received[y] = true
		rowsReady += 1
	end
	dirty = true
end)

local function setEnabled(on: boolean)
	if on then
		for _, actor in actors do
			while not actor:GetAttribute("Ready") do
				task.wait()
			end
		end
		if not createImage() then
			return
		end
		enabled = true
		toggle.Text = "Raytracing: ON (R)"
		reset()
	else
		enabled = false
		stopWorkers()
		toggle.Text = "Raytracing: OFF (R)"
	end
end

local function nextQuality()
	preset = preset % #Config.Presets + 1
	if enabled then
		if createImage() then
			reset()
		end
	else
		quality.Text = `Quality: {Config.Presets[preset].name} (Q)`
	end
end

quality.Text = `Quality: {Config.Presets[preset].name} (Q)`
toggle.Activated:Connect(function()
	setEnabled(not enabled)
end)
quality.Activated:Connect(nextQuality)
UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	if input.KeyCode == Enum.KeyCode.R then
		setEnabled(not enabled)
	elseif input.KeyCode == Enum.KeyCode.Q then
		nextQuality()
	end
end)

RunService.RenderStepped:Connect(function()
	if not enabled or not image or not frame then
		return
	end
	local cf = camera.CFrame
	local moved = (cf.Position - lastCamera.Position).Magnitude > 0.02
		or cf.LookVector:Dot(lastCamera.LookVector) < 0.999999
		or camera.FieldOfView ~= lastFov
		or Lighting:GetSunDirection():Dot(lastSun) < 0.99999
	if moved then
		-- show the normal Roblox view while the camera moves
		remember()
		stillSince = os.clock()
		if tracing then
			stopWorkers()
		end
		return
	end
	if not tracing then
		if os.clock() - stillSince >= Config.SettleSeconds then
			reset()
		end
		return
	end
	-- only show complete frames, never a mix of old and new rows
	if dirty and rowsReady >= image.Size.Y then
		dirty = false
		image:WritePixelsBuffer(Vector2.zero, image.Size, frame)
		view.Visible = true
		toggle.Text = "Raytracing: ON (R)"
	elseif not view.Visible then
		toggle.Text = `Rendering {math.floor(rowsReady / image.Size.Y * 100)}%`
	end
end)

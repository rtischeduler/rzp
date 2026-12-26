--!native
--!optimize 2
-- Camera motion blur drawn with an EditableImage. Roblox does not let scripts read the screen,
-- so a small copy of the view is ray traced and smeared along each point's screen motion.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local AssetService = game:GetService("AssetService")
local Lighting = game:GetService("Lighting")

local folder = game:GetService("ReplicatedStorage"):WaitForChild("Raytracer")
local Config = require(folder:WaitForChild("Config"))
if not Config.MotionBlur then
	return
end
local Blur = require(folder:WaitForChild("Blur"))
local Tracer = require(folder:WaitForChild("Tracer"))

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local w, h = Config.BlurWidth, Config.BlurHeight

local ok, image = pcall(function()
	return AssetService:CreateEditableImage({ Size = Vector2.new(w, h) })
end)
if not ok or not image then
	warn("[MotionBlur] EditableImage unavailable:", image)
	return
end

local gui = Instance.new("ScreenGui")
gui.Name = "MotionBlur"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.ScreenInsets = Enum.ScreenInsets.None
gui.DisplayOrder = -10 -- below the rest of the interface
local label = Instance.new("ImageLabel")
label.BackgroundTransparency = 1
label.Size = UDim2.fromScale(1, 1)
label.ImageContent = Content.fromObject(image)
label.Visible = false
label.Parent = gui
gui.Parent = playerGui

local pool = Instance.new("Folder")
pool.Name = "BlurActors"
local results = Instance.new("BindableEvent")
results.Name = "Results"
results.Parent = pool
pool.Parent = script.Parent
local template = script.Parent:WaitForChild("BlurWorker")
local actors = {}
for i = 1, Config.BlurWorkers do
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

local function environment(firstPerson: boolean)
	local sunDir = Lighting:GetSunDirection()
	local day = math.clamp(sunDir.Y * 4, 0, 1)
	return {
		sunDir = sunDir,
		sunColor = Vector3.new(1, 0.95, 0.88) * (Config.SunStrength * day),
		zenith = Vector3.new(0.12, 0.27, 0.65) * (0.03 + 0.97 * day),
		horizon = Vector3.new(0.55, 0.68, 0.85) * (0.05 + 0.95 * day),
		ground = Vector3.new(0.1, 0.09, 0.07) * (0.05 + 0.95 * day),
		terrain = terrain,
		firstPerson = firstPerson,
	}
end

local source = buffer.create(w * h * 8)
local sourceCF: CFrame? = nil
local sourceTime = 0
local incoming = buffer.create(w * h * 8)
local request, waiting, requestCF, requestTime = 0, 0, CFrame.identity, 0
local out = buffer.create(w * h * 4)

results.Event:Connect(function(id, firstRow, step, rows)
	if id ~= request or waiting == 0 then
		return
	end
	for row = 0, buffer.len(rows) // (w * 8) - 1 do
		buffer.copy(incoming, (firstRow + row * step) * w * 8, rows, row * w * 8, w * 8)
	end
	waiting -= 1
	if waiting == 0 then
		source, incoming = incoming, source
		sourceCF, sourceTime = requestCF, requestTime
	end
end)

for _, actor in actors do
	while not actor:GetAttribute("Ready") do
		task.wait()
	end
end

local previous: CFrame? = nil

RunService:BindToRenderStep("MotionBlur", Enum.RenderPriority.Camera.Value + 1, function(dt)
	local camera = workspace.CurrentCamera
	local cf = camera.CFrame
	local last = previous
	previous = cf
	if not last or dt <= 0 then
		return
	end

	local turn = math.acos(math.clamp(cf.LookVector:Dot(last.LookVector), -1, 1))
	local travel = (cf.Position - last.Position).Magnitude
	-- a cut or teleport is not motion, and a still camera needs no blur
	if turn > 1 or travel > 30 or (turn / dt < Config.BlurMinTurn and travel / dt < Config.BlurMinSpeed) then
		label.Visible = false
		return
	end

	local tanY = math.tan(math.rad(camera.FieldOfView) / 2)
	local now = os.clock()
	if now - requestTime >= 1 / Config.BlurSourceRate and (waiting == 0 or now - requestTime > 0.5) then
		request += 1
		waiting, requestCF, requestTime = #actors, cf, now
		local character = player.Character
		local head = character and character:FindFirstChild("Head")
		local env = environment(head ~= nil and (head.Position - cf.Position).Magnitude < 1.5)
		for i, actor in actors do
			actor:SendMessage("Trace", request, env, cf, tanY, character, i - 1, #actors)
		end
	end

	if not sourceCF or now - sourceTime > 0.25 then
		label.Visible = false
		return
	end
	-- where the camera was one shutter time ago, at the current speed
	local before = cf:Lerp(last, math.min(Config.BlurExposure / dt, 3))
	local visible = Blur.compose(source, out, w, h, tanY, sourceCF, cf, before,
		Config.BlurTaps, Config.BlurMaxLength, Config.BlurOpacity)
	image:WritePixelsBuffer(Vector2.zero, Vector2.new(w, h), out)
	label.Visible = visible
end)

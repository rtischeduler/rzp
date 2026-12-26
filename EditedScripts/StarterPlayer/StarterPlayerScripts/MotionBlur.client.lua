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
local spin = Vector3.zero -- smoothed turn rate (camera space, radians per second)
local velocity = Vector3.zero -- smoothed travel (studs per second)
local fade = 0
local SOFT_SIZE = 5 -- Roblox blur layered under the traced streaks
local soft = Instance.new("BlurEffect")
soft.Name = "MotionBlurSoft"
soft.Enabled = false
soft.Parent = Lighting

local function ramp(value: number, from: number): number
	return math.clamp((value - from) / from, 0, 1) -- full at twice the threshold
end

RunService:BindToRenderStep("MotionBlur", Enum.RenderPriority.Camera.Value + 1, function(dt)
	local camera = workspace.CurrentCamera
	local cf = camera.CFrame
	local last = previous
	previous = cf
	if not last or dt <= 0 then
		return
	end

	local axis, turn = last:ToObjectSpace(cf):ToAxisAngle()
	local moved = cf.Position - last.Position
	-- a cut or teleport is not motion
	if turn > 1 or moved.Magnitude > 30 then
		spin, velocity, fade, sourceCF = Vector3.zero, Vector3.zero, 0, nil
		waiting = 0
		label.Visible = false
		soft.Enabled = false
		return
	end
	-- mouse and touch input arrive unevenly, so smooth the motion to stop the streaks shaking
	local smooth = 1 - math.exp(-18 * dt)
	spin = spin:Lerp(axis * (turn / dt), smooth)
	velocity = velocity:Lerp(moved / dt, smooth)
	-- ease in and out instead of popping at a threshold
	local target = math.max(ramp(spin.Magnitude, Config.BlurMinTurn), ramp(velocity.Magnitude, Config.BlurMinSpeed))
	fade += (target - fade) * (1 - math.exp(-10 * dt))
	soft.Size = SOFT_SIZE * fade
	soft.Enabled = fade >= 0.03
	if target == 0 and fade < 0.03 then
		label.Visible = false
		return
	end

	local tanY = math.tan(math.rad(camera.FieldOfView) / 2)
	local tanX = tanY * camera.ViewportSize.X / camera.ViewportSize.Y -- match any screen shape
	local now = os.clock()
	if now - requestTime >= 1 / Config.BlurSourceRate and (waiting == 0 or now - requestTime > 0.5) then
		request += 1
		waiting, requestCF, requestTime = #actors, cf, now
		local character = player.Character
		local head = character and character:FindFirstChild("Head")
		local env = environment(head ~= nil and (head.Position - cf.Position).Magnitude < 1.5)
		for i, actor in actors do
			actor:SendMessage("Trace", request, env, cf, tanY * Config.BlurOverscan, character, i - 1, #actors, tanX * Config.BlurOverscan)
		end
	end

	if not sourceCF or now - sourceTime > 0.4 then
		label.Visible = false
		return
	end
	-- where the camera was one shutter time ago, at the smoothed speed
	local before = cf - velocity * Config.BlurExposure
	if spin.Magnitude > 1e-3 then
		before *= CFrame.fromAxisAngle(spin.Unit, -spin.Magnitude * Config.BlurExposure)
	end
	local visible = Blur.compose(source, out, w, h, tanX, tanY, sourceCF, cf, before,
		Config.BlurTaps, Config.BlurMaxLength, Config.BlurOpacity, Config.BlurOverscan)
	image:WritePixelsBuffer(Vector2.zero, Vector2.new(w, h), out)
	label.ImageTransparency = 1 - fade
	label.Visible = visible
end)

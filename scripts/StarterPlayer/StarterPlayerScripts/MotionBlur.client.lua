--!native
--!optimize 2
-- Camera motion blur. Roblox does not let scripts read the screen, so a copy of the view is ray
-- traced and smeared along each point's screen motion (both in parallel). The result is drawn on
-- invisible floating parts at several depths, so nearer walls cover the blur behind them.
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

local Weapons = require(game:GetService("ReplicatedStorage"):WaitForChild("Weapons"))

local player = Players.LocalPlayer
local w, h = Config.BlurWidth, Config.BlurHeight
local SOFT_SIZE = 2 -- Roblox blur layered under the traced streaks

local planes = {}
for k, distance in Blur.Planes do
	local ok, image = pcall(function()
		return AssetService:CreateEditableImage({ Size = Vector2.new(w, h) })
	end)
	if not ok or not image then
		warn("[MotionBlur] EditableImage unavailable:", image)
		return
	end
	local part = Instance.new("Part")
	part.Name = "MotionBlurPlane" .. k
	part.Anchored, part.CanCollide, part.CanQuery, part.CanTouch = true, false, false, false
	part.CastShadow = false
	part.Transparency = 1
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Back -- the face turned towards the camera
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = Vector2.new(w, h)
	gui.LightInfluence = 0
	gui.MaxDistance = 1000
	gui.AlwaysOnTop = true -- in front of the held weapon, so its streaks show
	gui.Enabled = false
	local label = Instance.new("ImageLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.ImageContent = Content.fromObject(image)
	label.Parent = gui
	gui.Parent = part
	planes[k] = { part = part, gui = gui, label = label, image = image, distance = distance,
		pixels = buffer.create(w * h * 4) }
end

local soft = Instance.new("BlurEffect")
soft.Name = "MotionBlurSoft"
soft.Enabled = false
soft.Parent = Lighting

local pool = Instance.new("Folder")
pool.Name = "BlurActors"
local results = Instance.new("BindableEvent")
results.Name = "Results"
results.Parent = pool
local composed = Instance.new("BindableEvent")
composed.Name = "Composed"
composed.Parent = pool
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

local haveSource = false
local sourceCF, sourceTime = CFrame.identity, 0
local incoming = buffer.create(w * h * 8)
local request, waiting, requestCF, requestTime = 0, 0, CFrame.identity, 0
local frame, composing, composeSent = 0, 0, 0
local pixels = buffer.create(w * h * 4)
local layers = buffer.create(w * h)
local previous: CFrame? = nil
local world, worldReady = buffer.create(w * h * 4), false -- latest composed blur of the world
local spin, velocity, fade = Vector3.zero, Vector3.zero, 0

local function hide()
	frame += 1 -- drop composes still in flight
	composing = 0
	soft.Enabled = false
	worldReady = false
end

results.Event:Connect(function(id, firstRow, step, rows)
	if id ~= request or waiting == 0 then
		return
	end
	for row = 0, buffer.len(rows) // (w * 8) - 1 do
		buffer.copy(incoming, (firstRow + row * step) * w * 8, rows, row * w * 8, w * 8)
	end
	waiting -= 1
	if waiting == 0 then
		haveSource, sourceCF, sourceTime = true, requestCF, requestTime
		for _, actor in actors do
			actor:SendMessage("Source", incoming)
		end
	end
end)

composed.Event:Connect(function(id, firstRow, rows, rowLayers)
	if id ~= frame or composing == 0 then
		return
	end
	buffer.copy(pixels, firstRow * w * 4, rows)
	buffer.copy(layers, firstRow * w, rowLayers)
	composing -= 1
	if composing > 0 then
		return
	end
	buffer.copy(world, 0, pixels)
	worldReady = true
end)

-- one image write per frame: the world's blur with the weapon's blur drawn over it
local function present(dt: number)
	local camera = workspace.CurrentCamera
	local tanY = math.tan(math.rad(camera.FieldOfView) / 2)
	local tanX = tanY * camera.ViewportSize.X / camera.ViewportSize.Y
	local out = buffer.create(w * h * 4)
	if worldReady then
		buffer.copy(out, 0, world)
		for at = 3, w * h * 4 - 1, 4 do
			buffer.writeu8(out, at, buffer.readu8(out, at) * math.clamp(fade, 0, 1))
		end
	end
	local weapon = Weapons.active
	local drawn = false
	for _, held in if weapon then { weapon.partner, weapon } else {} do
		if held.body and held:Blur(out, w, h, tanX, tanY, dt, Config.BlurExposure,
			Config.BlurMaxLength * 2, math.min(Config.BlurOpacity * 1.6, 1), worldReady) then
			drawn = true
		end
	end
	local plane = planes[1]
	if worldReady or drawn then
		plane.image:WritePixelsBuffer(Vector2.zero, Vector2.new(w, h), out)
	end
	plane.gui.Enabled = worldReady or drawn
end

for _, actor in actors do
	while not actor:GetAttribute("Ready") do
		task.wait()
	end
end

local function ramp(value: number, from: number): number
	return math.clamp((value - from) / from, 0, 1) -- full at twice the threshold
end

local function updateWorld(dt: number)
	local camera = workspace.CurrentCamera
	local cf = camera.CFrame
	local tanY = math.tan(math.rad(camera.FieldOfView) / 2)
	local tanX = tanY * camera.ViewportSize.X / camera.ViewportSize.Y
	-- keep the planes filling the screen
	for _, plane in planes do
		local d = plane.distance
		plane.part.Size = Vector3.new(2 * d * tanX, 2 * d * tanY, 0.001)
		plane.part.CFrame = cf * CFrame.new(0, 0, -d)
		if plane.part.Parent ~= camera then
			plane.part.Parent = camera
		end
	end

	local last = previous
	previous = cf
	if not last or dt <= 0 then
		return
	end
	local axis, turn = last:ToObjectSpace(cf):ToAxisAngle()
	local moved = cf.Position - last.Position
	-- a cut or teleport is not motion
	if turn > 1 or moved.Magnitude > 30 then
		spin, velocity, fade, haveSource, waiting = Vector3.zero, Vector3.zero, 0, false, 0
		hide()
		return
	end
	local smooth = 1 - math.exp(-18 * dt)
	spin = spin:Lerp(axis * (turn / dt), smooth)
	velocity = velocity:Lerp(moved / dt, smooth)
	local target = math.max(ramp(spin.Magnitude, Config.BlurMinTurn), ramp(velocity.Magnitude, Config.BlurMinSpeed))
	fade += (target - fade) * (1 - math.exp(-12 * dt))
	if target == 0 and fade < 0.03 then
		hide()
		return
	end
	soft.Size = SOFT_SIZE * fade
	soft.Enabled = true

	local now = os.clock()
	if now - requestTime >= 1 / Config.BlurSourceRate and (waiting == 0 or now - requestTime > 0.5) then
		request += 1
		waiting, requestCF, requestTime = #actors, cf, now
		local character = player.Character
		local head = character and character:FindFirstChild("Head")
		local env = environment(head ~= nil and (head.Position - cf.Position).Magnitude < 1.5)
		for i, actor in actors do
			actor:SendMessage("Trace", request, env, cf, tanY * Config.BlurOverscan, character, i - 1, #actors,
				tanX * Config.BlurOverscan)
		end
	end

	if not haveSource or now - sourceTime > 0.4 then
		worldReady = false
		return
	end
	if composing > 0 and now - composeSent < 0.2 then
		return
	end
	local before = cf - velocity * Config.BlurExposure
	if spin.Magnitude > 1e-3 then
		before *= CFrame.fromAxisAngle(spin.Unit, -spin.Magnitude * Config.BlurExposure)
	end
	frame += 1
	composing, composeSent = #actors, now
	local band = math.ceil(h / #actors)
	for i, actor in actors do
		actor:SendMessage("Compose", frame, (i - 1) * band, math.min(i * band, h) - 1, tanX, tanY,
			sourceCF, cf, before)
	end
end

-- after the weapon has been posed this frame
RunService:BindToRenderStep("MotionBlur", Enum.RenderPriority.Camera.Value + 3, function(dt)
	updateWorld(dt)
	present(dt)
end)

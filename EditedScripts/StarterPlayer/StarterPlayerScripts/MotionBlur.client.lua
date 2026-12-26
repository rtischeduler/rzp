-- Camera motion blur using the built-in BlurEffect: GPU drawn, no raycasts or EditableImage.
-- Strength follows how fast the camera turns (and very fast travel), eased so it never pops.
local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")

local folder = game:GetService("ReplicatedStorage"):WaitForChild("Raytracer")
local Config = require(folder:WaitForChild("Config"))
if not Config.MotionBlur then
	return
end

local MAX_SIZE = 10 -- strongest blur
local TURN_START, TURN_FULL = 1.5, 9 -- radians per second; gentle looking stays sharp
local MOVE_START, MOVE_FULL = 60, 200 -- studs per second; above normal running

local blur = Instance.new("BlurEffect")
blur.Name = "MotionBlur"
blur.Size = 0
blur.Enabled = false
blur.Parent = Lighting

local previous = nil
local size = 0

local function ramp(value: number, from: number, to: number): number
	return math.clamp((value - from) / (to - from), 0, 1)
end

RunService:BindToRenderStep("MotionBlur", Enum.RenderPriority.Camera.Value + 1, function(dt)
	local cf = workspace.CurrentCamera.CFrame
	local last = previous
	previous = cf
	if not last or dt <= 0 then
		return
	end

	local turn = math.acos(math.clamp(cf.LookVector:Dot(last.LookVector), -1, 1))
	local travel = (cf.Position - last.Position).Magnitude
	local target = 0
	if turn < 1 and travel < 30 then -- a cut or teleport is not motion
		target = MAX_SIZE * math.max(ramp(turn / dt, TURN_START, TURN_FULL), ramp(travel / dt, MOVE_START, MOVE_FULL))
	end

	-- frame rate independent easing: quick to appear, slightly slower to fade
	local rate = if target > size then 14 else 10
	size += (target - size) * (1 - math.exp(-rate * dt))
	blur.Enabled = size > 0.5
	blur.Size = size
end)

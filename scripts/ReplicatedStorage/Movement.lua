-- Sprinting, the mobile joystick, the sprint gun pose and camera bob (client only)
-- Sprint: hold Left Shift, click the left stick on a gamepad, or drag the joystick far up
--   Movement.apply(dt)         -- each frame, after WallLean.apply
--   cf = Movement.gun(cf)
--   Movement.suspend(seconds)  -- lower sprint while firing or reloading
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local MoveMath = require(game:GetService("ReplicatedStorage"):WaitForChild("MoveMath"))
local Aim = require(game:GetService("ReplicatedStorage"):WaitForChild("Aim"))

local WALK, SPRINT, AIMED = 12, 22, 8
local RADIUS = 60
local PIVOT = CFrame.new(0.12, -0.18, -0.35)
local LIFT = 0.055 -- studs the view model is raised at all times

local player = Players.LocalPlayer

local Movement = { phase = 0, walk = 0, run = 0 }

local stickX, stickY, stickSprint = 0, 0, false
local padSprint, jumping = false, false
local blocked = 0
local pose, poseSpeed = 0, 0
local turn, turnSpeed = 0, 0
local clock = 0
local tilt = 0
local delta = CFrame.identity

local function humanoidAndRoot()
	local character = player.Character
	if character then
		return character:FindFirstChildOfClass("Humanoid"), character:FindFirstChild("HumanoidRootPart")
	end
	return nil, nil
end

function Movement.suspend(seconds: number)
	blocked = math.max(blocked, os.clock() + seconds)
end

local function step(dt: number)
	local humanoid, root = humanoidAndRoot()
	if not (humanoid and root) then
		return
	end
	local camera = workspace.CurrentCamera
	local look = Vector3.new(camera.CFrame.LookVector.X, 0, camera.CFrame.LookVector.Z)
	local forward = look.Magnitude > 0.01 and humanoid.MoveDirection:Dot(look.Unit) > 0.5
	local wants = stickSprint or padSprint or UserInputService:IsKeyDown(Enum.KeyCode.LeftShift)
	local velocity = root.AssemblyLinearVelocity
	local speed = Vector2.new(velocity.X, velocity.Z).Magnitude
	local sprinting = wants and forward and os.clock() >= blocked and not Aim.wanted()
	humanoid.WalkSpeed = if sprinting then SPRINT elseif Aim.wanted() then AIMED else WALK
	if jumping then
		humanoid.Jump = true
	end

	local grounded = humanoid.FloorMaterial ~= Enum.Material.Air
	local moving = if grounded and speed > 1 then math.min(speed / WALK, 1) else 0
	local running = sprinting and speed > WALK
	local ease = 1 - math.exp(-8 * dt)
	Movement.walk += (moving - Movement.walk) * ease
	Movement.run += ((if running then 1 else 0) - Movement.run) * ease
	if moving > 0 then
		local stride = 5.2 + 2 * Movement.run -- studs per footstep
		Movement.phase = (Movement.phase + speed * dt / stride * math.pi) % (2 * math.pi)
	end
	local right = Vector3.new(camera.CFrame.RightVector.X, 0, camera.CFrame.RightVector.Z)
	local sideways = if grounded and right.Magnitude > 0.01 then velocity:Dot(right.Unit) else 0
	tilt += (MoveMath.strafe(sideways, WALK) - tilt) * (1 - math.exp(-7 * dt))
	-- slightly loose springs: the gun overshoots a touch, and its rotation trails its position
	local goal = if running then 1 else 0
	poseSpeed += ((goal - pose) * 95 - poseSpeed * 15) * dt
	pose += poseSpeed * dt
	turnSpeed += ((goal - turn) * 60 - turnSpeed * 11) * dt
	turn += turnSpeed * dt
	clock += dt
end

function Movement.apply(dt: number)
	step(math.clamp(dt, 0, 1 / 20))
	local camera = workspace.CurrentCamera
	local x, y, pitch, roll = MoveMath.bob(Movement.phase, Movement.run)
	local k = Movement.walk * (1 - 0.7 * Aim.amount)
	local before = camera.CFrame
	local after = before * CFrame.new(x * k, y * k, 0) * CFrame.Angles(pitch * k, 0, roll * k + tilt * (1 - 0.6 * Aim.amount))
	delta = before:ToObjectSpace(after)
	camera.CFrame = after
end

-- muzzle dips and swings in to the left; while running the arms trail each footstep
function Movement.gun(cf: CFrame): CFrame
	local phase, k = Movement.phase, Movement.walk
	-- each part lags by a different amount, so they never all turn around at once
	local side = math.sin(phase - 0.5) * k
	local up = -math.cos(2 * phase - 1) * k
	local nod = -math.cos(2 * phase - 1.7) * k
	local twist = math.sin(phase - 1.2) * k
	local drift = math.noise(clock * 1.7, 0.5) * k -- no two strides quite alike
	local amount = 1 + drift * 0.5
	return cf
		* CFrame.new(
			(-0.08 * pose) + side * 0.055 * pose * amount,
			LIFT * (1 - Aim.amount) - 0.025 * pose + up * 0.03 * pose * amount,
			0.05 * pose + twist * 0.02 * pose
		)
		* PIVOT
		* CFrame.fromOrientation(
			math.rad(-13) * turn + (nod * math.rad(3.5) + drift * math.rad(2)) * pose,
			math.rad(29) * turn + side * math.rad(6) * pose * amount,
			math.rad(13) * turn + twist * math.rad(6) * pose
		)
		* PIVOT:Inverse()
end

RunService:BindToRenderStep("MovementRestore", Enum.RenderPriority.Camera.Value - 3, function()
	local camera = workspace.CurrentCamera
	camera.CFrame *= delta:Inverse()
	delta = CFrame.identity
end)

UserInputService.InputBegan:Connect(function(input)
	if input.KeyCode == Enum.KeyCode.ButtonL3 then
		padSprint = not padSprint
	end
end)

local function circle(size: number, transparency: number, parent: Instance): Frame
	local frame = Instance.new("Frame")
	frame.Size = UDim2.fromOffset(size, size)
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.BackgroundColor3 = Color3.new(1, 1, 1)
	frame.BackgroundTransparency = transparency
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = frame
	frame.Parent = parent
	return frame
end

local function buildTouch()
	-- hides the default thumbstick and jump button; LocalScripts may not set DevTouchMovementMode.
	-- The new controls are built even if this fails.
	local ok, problem = pcall(function()
		game:GetService("GuiService").TouchControlsEnabled = false
	end)
	if not ok then
		warn("[Movement] default touch controls stay visible: " .. tostring(problem))
	end
	local gui = Instance.new("ScreenGui")
	gui.Name = "TouchMovement"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 20 -- above the default controls, so touches land here first

	local area = Instance.new("TextButton")
	area.Text = ""
	area.BackgroundTransparency = 1
	area.Size = UDim2.fromScale(0.4, 0.65)
	area.Position = UDim2.fromScale(0, 0.35)
	area.Parent = gui

	local base = circle(RADIUS * 2, 0.8, gui)
	local knob = circle(RADIUS, 0.45, gui)
	local marker = Instance.new("TextLabel")
	marker.Text = "SPRINT"
	marker.Font = Enum.Font.GothamBold
	marker.TextSize = 14
	marker.TextColor3 = Color3.new(1, 1, 1)
	marker.BackgroundTransparency = 1
	marker.Size = UDim2.fromOffset(100, 20)
	marker.AnchorPoint = Vector2.new(0.5, 0.5)
	marker.Parent = gui

	local active: InputObject? = nil
	local centre = Vector2.zero
	local function place(frame: GuiObject, at: Vector2)
		local point = at - gui.AbsolutePosition
		frame.Position = UDim2.fromOffset(point.X, point.Y)
	end
	local function rest()
		active = nil
		stickX, stickY, stickSprint = 0, 0, false
		base.Position = UDim2.new(0, 120, 1, -110)
		knob.Position = base.Position
		marker.Visible = false
	end
	rest()

	area.InputBegan:Connect(function(input)
		if active or input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		active = input
		centre = Vector2.new(input.Position.X, input.Position.Y)
		place(base, centre)
		place(knob, centre)
		place(marker, centre - Vector2.new(0, RADIUS * MoveMath.SprintDrag))
		marker.Visible = true
		marker.TextTransparency = 0.5
	end)
	UserInputService.InputChanged:Connect(function(input)
		if input ~= active then
			return
		end
		local offset = Vector2.new(input.Position.X, input.Position.Y) - centre
		stickX, stickY, stickSprint = MoveMath.stick(offset.X, offset.Y, RADIUS)
		local reach = if stickSprint then RADIUS * MoveMath.SprintDrag else RADIUS
		place(knob, centre + (if offset.Magnitude > reach then offset.Unit * reach else offset))
		marker.TextTransparency = if stickSprint then 0 else 0.5
	end)
	local stopped = false
	UserInputService.InputEnded:Connect(function(input)
		if input == active then
			rest()
		end
	end)

	local jump = Instance.new("TextButton")
	jump.Text = "Jump"
	jump.Font = Enum.Font.GothamBold
	jump.TextSize = 18
	jump.TextColor3 = Color3.new(1, 1, 1)
	jump.BackgroundColor3 = Color3.new(0, 0, 0)
	jump.BackgroundTransparency = 0.5
	jump.Size = UDim2.fromOffset(80, 80)
	jump.AnchorPoint = Vector2.new(1, 1)
	jump.Position = UDim2.new(1, -28, 1, -28)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = jump
	jump.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.Touch then
			jumping = true
			input.Changed:Connect(function()
				if input.UserInputState == Enum.UserInputState.End then
					jumping = false
				end
			end)
		end
	end)
	jump.Parent = gui
	gui.Parent = player:WaitForChild("PlayerGui")

	RunService:BindToRenderStep("TouchMove", Enum.RenderPriority.Input.Value + 1, function()
		if active then
			player:Move(Vector3.new(stickX, 0, stickY), true)
			stopped = false
		elseif not stopped then
			player:Move(Vector3.zero, true)
			stopped = true
		end
	end)
end

if UserInputService.TouchEnabled then
	task.spawn(buildTouch)
end

return Movement

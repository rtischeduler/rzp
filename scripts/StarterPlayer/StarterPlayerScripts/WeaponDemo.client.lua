-- Test viewer, shown on join in locked first person. Touch buttons, or Q/E change, hold to fire (mouse, F, R2), R reload, V hide
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local player = game:GetService("Players").LocalPlayer
player.CameraMode = Enum.CameraMode.LockFirstPerson

local Hud = require(game:GetService("ReplicatedStorage"):WaitForChild("Hud"))
local Weapons = require(game:GetService("ReplicatedStorage"):WaitForChild("Weapons"))
local WeaponFx = require(game:GetService("ReplicatedStorage"):WaitForChild("WeaponFx"))
local WeaponFeel = require(game:GetService("ReplicatedStorage"):WaitForChild("WeaponFeel"))
local WallLean = require(game:GetService("ReplicatedStorage"):WaitForChild("WallLean"))
local Movement = require(game:GetService("ReplicatedStorage"):WaitForChild("Movement"))
local Aim = require(game:GetService("ReplicatedStorage"):WaitForChild("Aim"))
local FireControl = require(game:GetService("ReplicatedStorage"):WaitForChild("FireControl"))

local names = {}
for _, name in Weapons.list() do
	if name:sub(1, 2) == "v_" then
		table.insert(names, name)
	end
end

local index = table.find(names, "v_colt") or 1
local weapon, shown, loading = nil, true, false
local trigger = FireControl.new()
local held = {} -- every mouse button, key or finger currently on the trigger
local reloadUntil = 0

local function refresh()
	if loading then
		return
	end
	loading = true
	repeat
		local wanted = if shown then names[index] else nil
		if weapon and weapon.name ~= wanted then
			weapon:Destroy()
			weapon = nil
			WeaponFeel.reset()
			FireControl.cancel(trigger, 0)
			reloadUntil = 0
		end
		if wanted and not weapon then
			weapon = Weapons.load(wanted)
			if not weapon then
				break
			end
		end
	until (if shown then names[index] else nil) == (weapon and weapon.name)
	loading = false
end

local function act(action: string)
	if action == "toggle" then
		shown = not shown
		refresh()
	elseif shown and (action == "previous" or action == "next") then
		index = (index - 1 + (if action == "next" then 1 else -1)) % #names + 1
		refresh()
	elseif weapon and weapon.body and action == "reload" then
		if weapon:Play("RELOAD") then
			local duration = (weapon.last - weapon.first) / weapon.fps
			Movement.suspend(duration)
			Aim.suspend(duration)
			WeaponFeel.reload(duration)
			WeaponFx.reload(weapon, duration)
			FireControl.cancel(trigger)
			reloadUntil = os.clock() + duration
		end
	end
end

local function shoot(dt: number)
	local now = os.clock()
	local ready = weapon ~= nil and weapon.body ~= nil and shown and now >= reloadUntil
	if not ready then
		return
	end
	if not FireControl.step(trigger, weapon.name, next(held) ~= nil, now, dt) then
		return
	end
	local delay = FireControl.delay(weapon.name)
	local anims = weapon.info.anims
	local frames = (anims.FIRE_END or 0) - (anims.FIRE_START or 0)
	if weapon:Play("FIRE", nil, math.max(Weapons.Fps.FIRE, frames / delay)) and delay < Weapons.Blend then
		weapon.from = nil -- no easing on fast guns, or the next shot interrupts it
	end
	Movement.suspend(0.4)
	local struck = WeaponFx.fire(weapon)
	if struck ~= nil then
		Hud.shot(struck)
	end
	WeaponFeel.fire(weapon)
end

local function source(input: InputObject): any
	if input.UserInputType == Enum.UserInputType.Touch then
		return input -- each finger is separate
	end
	return if input.KeyCode ~= Enum.KeyCode.Unknown then input.KeyCode else input.UserInputType
end

local function press(input: InputObject)
	held[source(input)] = true
	shoot(0) -- at once, so a tap shorter than a frame still fires
end

local KEYS = {
	[Enum.KeyCode.V] = "toggle", [Enum.KeyCode.Q] = "previous", [Enum.KeyCode.E] = "next",
	[Enum.KeyCode.F] = "fire", [Enum.KeyCode.ButtonR2] = "fire", [Enum.KeyCode.R] = "reload",
}
UserInputService.InputBegan:Connect(function(input, processed)
	local action = if input.UserInputType == Enum.UserInputType.MouseButton1 then "fire" else KEYS[input.KeyCode]
	if action and not processed then
		if action == "fire" then
			press(input)
		else
			act(action)
		end
	end
end)
UserInputService.InputEnded:Connect(function(input)
	held[source(input)] = nil -- also releases a finger that slid off the Fire button
	if next(held) == nil then
		trigger.latched = false
	end
end)
UserInputService.WindowFocusReleased:Connect(function()
	table.clear(held)
end)

-- on-screen buttons, above the mobile jump button
local gui = Instance.new("ScreenGui")
gui.Name = "WeaponButtons"
gui.ResetOnSpawn = false
for i, button in { { "<", "previous" }, { ">", "next" }, { "Reload", "reload" }, { "Fire", "fire" } } do
	local b = Instance.new("TextButton")
	b.Name = button[2]
	b.Text = button[1]
	b.TextScaled = true
	b.Font = Enum.Font.GothamBold
	b.TextColor3 = Color3.new(1, 1, 1)
	b.BackgroundColor3 = Color3.new(0, 0, 0)
	b.BackgroundTransparency = 0.5
	b.Size = UDim2.fromOffset(64, 44)
	b.AnchorPoint = Vector2.new(1, 0.5)
	b.Position = UDim2.new(1, if i % 2 == 1 then -88 else -16, 0.3, if i <= 2 then 0 else 52)
	Instance.new("UICorner").Parent = b
	if button[2] == "fire" then
		b.InputBegan:Connect(function(input)
			local kind = input.UserInputType
			if kind == Enum.UserInputType.Touch or kind == Enum.UserInputType.MouseButton1 then
				press(input)
			end
		end)
	else
		b.Activated:Connect(function()
			act(button[2])
		end)
	end
	b.Parent = gui
end
gui.Parent = player:WaitForChild("PlayerGui")

Hud.start()
task.spawn(WeaponFx.prepare)
task.spawn(Weapons.preload, names[index])
task.spawn(refresh)

-- sway: the gun lags behind the view on damped springs, bobs with footsteps and breathes when still
local function spring()
	return { value = Vector3.zero, speed = Vector3.zero }
end
local function settle(s, target: Vector3, stiffness: number, damping: number, dt: number)
	s.speed += ((target - s.value) * stiffness - s.speed * damping) * dt
	s.value += s.speed * dt
end

local turn, shift = spring(), spring()
local lastLook: CFrame? = nil
local clock = 0

local function sway(dt: number, cf: CFrame): CFrame
	dt = math.clamp(dt, 1 / 240, 1 / 30)
	clock += dt
	local pitch, yaw = 0, 0
	if lastLook then
		local x, y = lastLook:ToObjectSpace(cf):ToOrientation()
		pitch, yaw = x / dt, y / dt
	end
	lastLook = cf.Rotation
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local velocity = if root then cf:VectorToObjectSpace(root.AssemblyLinearVelocity) else Vector3.zero
	local rising = if root then root.AssemblyLinearVelocity.Y else 0

	settle(turn, Vector3.new(
		math.clamp(-pitch * 0.025, -0.09, 0.09),
		math.clamp(-yaw * 0.025, -0.12, 0.12),
		math.clamp(-yaw * 0.018 - velocity.X * 0.003, -0.09, 0.09)
	), 110, 15, dt)
	settle(shift, Vector3.new(
		math.clamp(-velocity.X * 0.0008, -0.015, 0.015),
		math.clamp(-rising * 0.0012, -0.04, 0.04), -- dips on jumps, lifts on falls
		math.clamp(velocity.Z * 0.0006, -0.012, 0.012)
	), 140, 17, dt)

	local stride, walk = Movement.phase, Movement.walk
	local bob = Vector3.new(math.sin(stride) * 0.012, -math.cos(2 * stride) * 0.006, 0) * walk
	local breath = Vector3.new(math.sin(clock * 0.9) * 0.0012, math.sin(clock * 1.8) * 0.0022, 0)
	local pivot = CFrame.new(0, 0, -0.6) -- rotate about the gun, not the eye
	return cf * CFrame.new(shift.value + bob + breath) * pivot
		* CFrame.fromOrientation(turn.value.X, turn.value.Y, turn.value.Z + math.sin(stride) * 0.012 * walk)
		* pivot:Inverse()
end

RunService:BindToRenderStep("WeaponDemo", Enum.RenderPriority.Camera.Value + 2, function(dt)
	WallLean.apply(dt)
	Aim.update(dt, if weapon and weapon.body then weapon else nil)
	Movement.apply(dt)
	Hud.update(shown and weapon ~= nil and weapon.body ~= nil, Aim.amount)
	if weapon and weapon.body then
		local eye = workspace.CurrentCamera.CFrame
		local swayed = sway(dt, eye):Lerp(eye, 0.8 * Aim.amount) -- steadier while aiming
		local cf = Aim.gun(Movement.gun(WeaponFeel.gun(swayed)))
		weapon:Step(dt, WallLean.gun(cf))
		shoot(dt)
	end
end)

-- Test viewer, shown on join in locked first person. Touch buttons, or Q/E change, hold to fire (mouse, F, R2), R reload, G grenade (or R1), X ability (or L1+R1), V hide
-- Dual wields: left click or L2 fires the left gun, right click or R2 the right one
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
local Grenade = require(game:GetService("ReplicatedStorage"):WaitForChild("Grenade"))
local Ammo = require(game:GetService("ReplicatedStorage"):WaitForChild("Ammo"))
local HudPanels = require(game:GetService("ReplicatedStorage"):WaitForChild("HudPanels"))

local names = {}
for _, name in Weapons.list() do
	if name:sub(1, 2) == "v_" and not name:find("_left$") and name ~= "v_grenade" then
		table.insert(names, name)
	end
end

local index = table.find(names, "v_colt") or 1
local weapon, shown, loading = nil, true, false
local triggers = { right = FireControl.new(), left = FireControl.new() }
local held = {}
local reloadUntil = 0
local pending = nil
local lastShot = 0
local bumper = false
local fireButton: TextButton, leftButton: TextButton

local function other(name: string): string?
	local left, found = string.gsub(name, "_right$", "_left")
	return if found > 0 then left else nil
end

local function dual(): boolean
	return weapon ~= nil and weapon.partner ~= nil
end

local function label()
	Aim.disabled = dual()
	fireButton.Text = if dual() then "Fire R" else "Fire"
	leftButton.Visible = dual()
end

local function ammo()
	return if weapon then Ammo.get(weapon.name, weapon.partner ~= nil) else nil
end

local function settleReload()
	if pending and os.clock() >= reloadUntil then
		Ammo.reload(pending)
		pending = nil
	end
end

local function refresh()
	if loading then
		return
	end
	loading = true
	repeat
		local wanted = if shown then names[index] else nil
		if weapon and weapon.name ~= wanted then
			if weapon.partner then
				weapon.partner:Destroy()
			end
			weapon:Destroy()
			weapon = nil
			label()
			WeaponFeel.reset()
			FireControl.cancel(triggers.right, 0)
			FireControl.cancel(triggers.left, 0)
			reloadUntil = 0
			pending = nil
		end
		if wanted and not weapon then
			local loaded = Weapons.load(wanted)
			if not loaded then
				break
			end
			local second = other(wanted)
			if second then
				loaded.partner = Weapons.load(second)
			end
			weapon = loaded
			label()
		end
	until (if shown then names[index] else nil) == (weapon and weapon.name)
	loading = false
end

local function throw()
	if loading or os.clock() < reloadUntil or Ammo.grenades <= 0 or not Grenade.begin() then
		return
	end
	Ammo.throw()
	Movement.suspend(1.4)
	Aim.suspend(1.4)
	FireControl.cancel(triggers.right)
	FireControl.cancel(triggers.left)
end

local function ability()
	if not Grenade.busy() and Ammo.ability() then
		pending = nil
	end
end

local function act(action: string)
	if action == "ability" then
		ability()
	elseif Grenade.busy() then
		return
	elseif action == "grenade" then
		throw()
	elseif action == "toggle" then
		shown = not shown
		refresh()
	elseif shown and (action == "previous" or action == "next") then
		index = (index - 1 + (if action == "next" then 1 else -1)) % #names + 1
		refresh()
	elseif weapon and weapon.body and action == "reload" then
		local state = ammo()
		if os.clock() < reloadUntil or (state and not Ammo.canReload(state)) then
			return
		end
		local played = weapon:Play("RELOAD")
		if played or state then
			local duration = if played then (weapon.last - weapon.first) / weapon.fps else 1.5
			Movement.suspend(duration)
			Aim.suspend(duration)
			WeaponFeel.reload(duration)
			WeaponFx.reload(weapon, duration)
			if weapon.partner then
				weapon.partner:Play("RELOAD")
				WeaponFx.reload(weapon.partner, duration)
			end
			FireControl.cancel(triggers.right)
			FireControl.cancel(triggers.left)
			reloadUntil = os.clock() + duration
			pending = state
		end
	end
end

local function holding(side: string): boolean
	for _, value in held do
		if value == side then
			return true
		end
	end
	return false
end

local function shootHand(gun, side: string, dt: number)
	settleReload()
	local now = os.clock()
	if not (gun and gun.body and shown and now >= reloadUntil) or Grenade.busy() then
		return
	end
	local state = ammo()
	if state and (state[side] or 0) <= 0 then
		if holding(side) then
			FireControl.cancel(triggers[side])
			act("reload")
		end
		return
	end
	local name = string.gsub(gun.name, "_left$", "_right")
	if not FireControl.step(triggers[side], name, holding(side), now, dt) then
		return
	end
	if state then
		Ammo.take(state, side)
	end
	lastShot = now
	local delay = FireControl.delay(name)
	local anims = gun.info.anims
	local frames = (anims.FIRE_END or 0) - (anims.FIRE_START or 0)
	if gun:Play("FIRE", nil, math.max(Weapons.Fps.FIRE, frames / delay)) and delay < Weapons.Blend then
		gun.from = nil -- no easing on fast guns, or the next shot interrupts it
	end
	Movement.suspend(0.4)
	local struck = WeaponFx.fire(gun)
	if struck ~= nil then
		Hud.shot(struck)
	end
	WeaponFeel.fire(gun)
end

local function shoot(dt: number)
	if weapon then
		shootHand(weapon, "right", dt)
		if weapon.partner then
			shootHand(weapon.partner, "left", dt)
		end
	end
end

local function source(input: InputObject): any
	if input.UserInputType == Enum.UserInputType.Touch then
		return input -- each finger is separate
	end
	return if input.KeyCode ~= Enum.KeyCode.Unknown then input.KeyCode else input.UserInputType
end

local function press(input: InputObject, side: string)
	held[source(input)] = side
	shoot(0) -- at once, so a tap shorter than a frame still fires
end

local function sideFor(input: InputObject): string?
	if input.KeyCode == Enum.KeyCode.F or input.KeyCode == Enum.KeyCode.ButtonR2 then
		return "right"
	elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
		return if dual() then "left" else "right"
	elseif dual() and input.UserInputType == Enum.UserInputType.MouseButton2 then
		return "right"
	elseif dual() and input.KeyCode == Enum.KeyCode.ButtonL2 then
		return "left"
	end
	return nil
end

local KEYS = {
	[Enum.KeyCode.V] = "toggle", [Enum.KeyCode.Q] = "previous", [Enum.KeyCode.E] = "next",
	[Enum.KeyCode.R] = "reload", [Enum.KeyCode.G] = "grenade", [Enum.KeyCode.X] = "ability",
}
UserInputService.InputBegan:Connect(function(input, processed)
	if input.KeyCode == Enum.KeyCode.ButtonL1 or input.KeyCode == Enum.KeyCode.ButtonR1 then
		local other = if input.KeyCode == Enum.KeyCode.ButtonL1 then Enum.KeyCode.ButtonR1 else Enum.KeyCode.ButtonL1
		if UserInputService:IsGamepadButtonDown(input.UserInputType, other) then
			bumper = false
			act("ability")
		elseif input.KeyCode == Enum.KeyCode.ButtonR1 then
			bumper = true
		end
		return
	end
	local side = sideFor(input)
	if side and (not processed or input.KeyCode == Enum.KeyCode.ButtonL2) then
		press(input, side)
	elseif KEYS[input.KeyCode] and not processed then
		act(KEYS[input.KeyCode])
	end
end)
UserInputService.InputEnded:Connect(function(input)
	held[source(input)] = nil -- also releases a finger that slid off the Fire button
	if input.KeyCode == Enum.KeyCode.ButtonR1 and bumper then
		bumper = false
		act("grenade")
	end
	for side, trigger in triggers do
		if not holding(side) then
			trigger.latched = false
		end
	end
end)
UserInputService.WindowFocusReleased:Connect(function()
	table.clear(held)
end)

-- on-screen buttons, above the mobile jump button
local gui = Instance.new("ScreenGui")
gui.Name = "WeaponButtons"
gui.ResetOnSpawn = false
for i, button in { { "<", "previous" }, { ">", "next" }, { "Reload", "reload" }, { "Fire", "fire" }, { "Fire L", "fireleft" }, { "Grenade", "grenade" } } do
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
	b.Position = UDim2.new(1, if i % 2 == 1 then -88 else -16, 0.3, (i - 1) // 2 * 52)
	Instance.new("UICorner").Parent = b
	if button[2] == "fire" or button[2] == "fireleft" then
		local side = if button[2] == "fire" then "right" else "left"
		if side == "right" then
			fireButton = b
		else
			leftButton = b
			b.Visible = false
		end
		b.InputBegan:Connect(function(input)
			local kind = input.UserInputType
			if kind == Enum.UserInputType.Touch or kind == Enum.UserInputType.MouseButton1 then
				press(input, side)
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
HudPanels.start(ability)
player.CharacterAdded:Connect(function()
	Ammo.reset()
	pending = nil
	reloadUntil = 0
end)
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
	Aim.update(dt, if weapon and weapon.body and not dual() then weapon else nil)
	Movement.apply(dt)
	Hud.update(shown and weapon ~= nil and weapon.body ~= nil, Aim.amount)
	local eye = workspace.CurrentCamera.CFrame
	if weapon and weapon.body then
		local swayed = sway(dt, eye):Lerp(eye, 0.8 * Aim.amount) -- steadier while aiming
		local cf = Aim.gun(Movement.gun(WeaponFeel.gun(swayed)))
		local placed = WallLean.gun(cf) * CFrame.new(0, -3 * Grenade.lowered(), 0)
		if weapon.partner then
			weapon.partner:Step(dt, placed)
		end
		weapon:Step(dt, placed)
		shoot(dt)
	end
	Grenade.step(dt, eye)

	settleReload()
	Ammo.step(dt)
	local state = ammo()
	if state and shown and Ammo.empty(state) and state.reserve > 0 and os.clock() - lastShot > 0.35 then
		act("reload")
	end
	HudPanels.update(shown and weapon ~= nil and weapon.body ~= nil, if weapon then Ammo.title(weapon.name) else "",
		state, Ammo.grenades, Ammo.charge)
end)

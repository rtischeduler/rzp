-- Aiming down sights (client only): hold right mouse or left trigger; tap "Aim" on touch screens
local TouchStyle = require(game:GetService("ReplicatedStorage"):WaitForChild("TouchStyle"))

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local AimData = require(game:GetService("ReplicatedStorage"):WaitForChild("AimData"))

local SPEED = 18 -- how quickly the gun comes up

local Aim = { amount = 0 }

local held, toggled = false, false
local blocked = 0
local progress, velocity = 0, 0
local offset = Vector3.zero
local normal: number? = nil
local sensitivity = UserInputService.MouseDeltaSensitivity
local button: TextButton? = nil
local current: string? = nil

local function isAim(input: InputObject): boolean
	return input.UserInputType == Enum.UserInputType.MouseButton2 or input.KeyCode == Enum.KeyCode.ButtonL2
end

UserInputService.InputBegan:Connect(function(input, processed)
	if isAim(input) and (not processed or input.KeyCode == Enum.KeyCode.ButtonL2) then
		held = true
	end
end)
UserInputService.InputEnded:Connect(function(input)
	if isAim(input) then
		held = false
	end
end)

function Aim.suspend(seconds: number)
	blocked = math.max(blocked, os.clock() + seconds)
end

function Aim.wanted(): boolean
	return not Aim.disabled and (held or toggled) and os.clock() >= blocked
end

function Aim.update(dt: number, weapon)
	dt = math.clamp(dt, 0, 1 / 20)
	local name = if weapon then weapon.name else nil
	if name ~= current then
		current, toggled = name, false
	end
	local x, y, z = nil, nil, nil
	if weapon then
		x, y, z = AimData.offset(weapon.name, weapon.scale)
	end
	if x then
		offset = Vector3.new(x, y, z)
	end
	local goal = if x and Aim.wanted() then 1 else 0
	velocity += ((goal - progress) * SPEED * SPEED - velocity * 2 * SPEED) * dt
	progress += velocity * dt
	Aim.amount = math.clamp(progress, 0, 1)

	local camera = workspace.CurrentCamera
	normal = normal or camera.FieldOfView
	local fov = normal + ((if name then AimData.fov(name) else normal) - normal) * Aim.amount
	camera.FieldOfView = fov
	UserInputService.MouseDeltaSensitivity = sensitivity * fov / normal
	if button then
		local line = button:FindFirstChildOfClass("UIStroke")
		if line then
			line.Color = if toggled then TouchStyle.Gold else TouchStyle.Cream
			line.Transparency = if toggled then 0 else 0.35
		end
	end
end

-- moves the view model so its sights sit on the middle of the screen
function Aim.gun(cf: CFrame): CFrame
	return cf * CFrame.new(offset * Aim.amount)
end

if UserInputService.TouchEnabled then
	task.spawn(function()
		local gui = Instance.new("ScreenGui")
		gui.Name = "AimButton"
		gui.ResetOnSpawn = false
		gui.DisplayOrder = 20
		local b = TouchStyle.button(gui, "aim")
		TouchStyle.place(b, 52, 228, 58)
		b.Activated:Connect(function()
			toggled = not toggled
		end)
		button = b
		gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	end)
end

return Aim

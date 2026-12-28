-- Aiming down sights (client only): hold right mouse or left trigger; tap "Aim" on touch screens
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
		button.BackgroundTransparency = if toggled then 0.2 else 0.5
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
		local b = Instance.new("TextButton")
		b.Text = "Aim"
		b.Font = Enum.Font.GothamBold
		b.TextSize = 18
		b.TextColor3 = Color3.new(1, 1, 1)
		b.BackgroundColor3 = Color3.new(0, 0, 0)
		b.BackgroundTransparency = 0.5
		b.Size = UDim2.fromOffset(72, 72)
		b.AnchorPoint = Vector2.new(1, 1)
		b.Position = UDim2.new(1, -120, 1, -36) -- left of the Jump button
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(1, 0)
		corner.Parent = b
		b.Activated:Connect(function()
			toggled = not toggled
		end)
		b.Parent = gui
		button = b
		gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	end)
end

return Aim

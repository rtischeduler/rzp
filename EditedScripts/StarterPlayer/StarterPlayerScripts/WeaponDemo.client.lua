-- Test viewer, shown on join in locked first person. Touch buttons, or Q/E change, F fire, R reload, V hide
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local player = game:GetService("Players").LocalPlayer
player.CameraMode = Enum.CameraMode.LockFirstPerson

local Weapons = require(game:GetService("ReplicatedStorage"):WaitForChild("Weapons"))

local names = {}
for _, name in Weapons.list() do
	if name:sub(1, 2) == "v_" then
		table.insert(names, name)
	end
end

local index = table.find(names, "v_colt") or 1
local weapon, shown, loading = nil, true, false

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
	elseif weapon and weapon.body and action == "fire" then
		weapon:Play("FIRE")
	elseif weapon and weapon.body and action == "reload" then
		weapon:Play("RELOAD")
	end
end

local KEYS = {
	[Enum.KeyCode.V] = "toggle", [Enum.KeyCode.Q] = "previous", [Enum.KeyCode.E] = "next",
	[Enum.KeyCode.F] = "fire", [Enum.KeyCode.R] = "reload",
}
UserInputService.InputBegan:Connect(function(input, processed)
	local action = KEYS[input.KeyCode]
	if action and not processed then
		act(action)
	end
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
	b.Activated:Connect(function()
		act(button[2])
	end)
	b.Parent = gui
end
gui.Parent = player:WaitForChild("PlayerGui")

task.spawn(refresh)

RunService:BindToRenderStep("WeaponDemo", Enum.RenderPriority.Camera.Value + 2, function(dt)
	if weapon and weapon.body then
		weapon:Step(dt, workspace.CurrentCamera.CFrame)
	end
end)

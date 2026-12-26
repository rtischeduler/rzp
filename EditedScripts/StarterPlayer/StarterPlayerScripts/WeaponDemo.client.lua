-- Test viewer: V shows/hides, Q/E change weapon, F fire, R reload
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Weapons = require(game:GetService("ReplicatedStorage"):WaitForChild("Weapons"))

local names = {}
for _, name in Weapons.list() do
	if name:sub(1, 2) == "v_" then
		table.insert(names, name)
	end
end

local index = table.find(names, "v_colt") or 1
local weapon, shown, loading = nil, false, false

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

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	local key = input.KeyCode
	if key == Enum.KeyCode.V then
		shown = not shown
		refresh()
	elseif shown and (key == Enum.KeyCode.Q or key == Enum.KeyCode.E) then
		index = (index - 1 + (if key == Enum.KeyCode.E then 1 else -1)) % #names + 1
		refresh()
	elseif weapon and weapon.body and key == Enum.KeyCode.F then
		weapon:Play("FIRE")
	elseif weapon and weapon.body and key == Enum.KeyCode.R then
		weapon:Play("RELOAD")
	end
end)

RunService:BindToRenderStep("WeaponDemo", Enum.RenderPriority.Camera.Value + 2, function(dt)
	if weapon and weapon.body then
		weapon:Step(dt, workspace.CurrentCamera.CFrame)
	end
end)

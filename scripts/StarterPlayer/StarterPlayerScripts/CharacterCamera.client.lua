local player = game:GetService("Players").LocalPlayer

local function follow(character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10)
	if humanoid and player.Character == character then
		workspace.CurrentCamera.CameraSubject = humanoid :: Humanoid
	end
end

player.CharacterAdded:Connect(follow)
if player.Character then
	follow(player.Character)
end

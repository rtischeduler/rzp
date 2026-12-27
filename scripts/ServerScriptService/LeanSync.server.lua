-- Shares each player's lean so others can see it
local remote = Instance.new("RemoteEvent")
remote.Name = "LeanEvent"
remote.Parent = game:GetService("ReplicatedStorage")

remote.OnServerEvent:Connect(function(player, amount)
	if type(amount) ~= "number" or amount ~= amount or not player.Character then
		return
	end
	player.Character:SetAttribute("Lean", math.clamp(amount, -1, 1))
end)

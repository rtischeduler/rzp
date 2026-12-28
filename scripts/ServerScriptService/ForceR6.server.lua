local Players = game:GetService("Players")
local StarterPlayer = game:GetService("StarterPlayer")

Players.CharacterAutoLoads = false

local busy = {}

local function spawnCFrame(): CFrame
	local spawnPoint = workspace:FindFirstChildWhichIsA("SpawnLocation", true)
	if spawnPoint then
		return spawnPoint.CFrame + Vector3.new(0, spawnPoint.Size.Y / 2 + 3.5, 0)
	end
	local hit = workspace:Raycast(Vector3.new(0, 500, 0), Vector3.new(0, -1000, 0))
	return CFrame.new(0, if hit then hit.Position.Y + 3.5 else 10, 0)
end

local function createModel(player: Player): Model?
	local found, description = pcall(function()
		return Players:GetHumanoidDescriptionFromUserIdAsync(player.UserId)
	end)
	if not found then
		description = Instance.new("HumanoidDescription")
	end
	local made, model = pcall(function()
		return Players:CreateHumanoidModelFromDescriptionAsync(description, Enum.HumanoidRigType.R6)
	end)
	if not made then
		warn("[ForceR6] " .. tostring(model))
		return nil
	end
	return model
end

local function load(player: Player)
	if busy[player] then
		return
	end
	busy[player] = true
	local model = createModel(player)
	while not model and player.Parent do
		task.wait(3)
		model = createModel(player)
	end
	busy[player] = nil
	if not (model and player.Parent) then
		return
	end
	model.Name = player.Name
	local scripts = StarterPlayer:FindFirstChild("StarterCharacterScripts")
	if scripts then
		for _, child in scripts:GetChildren() do
			local old = model:FindFirstChild(child.Name)
			if old then
				old:Destroy()
			end
			child:Clone().Parent = model
		end
	end
	local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	humanoid.DisplayName = player.DisplayName
	humanoid.Died:Once(function()
		task.wait(Players.RespawnTime)
		if player.Parent and player.Character == model then
			load(player)
		end
	end)
	model:PivotTo(spawnCFrame())
	local previous = player.Character
	player.Character = model
	model.Parent = workspace
	if previous and previous ~= model then
		previous:Destroy()
	end
end

local function added(player: Player)
	task.spawn(load, player)
end

Players.PlayerAdded:Connect(added)
for _, player in Players:GetPlayers() do
	added(player)
end
Players.PlayerRemoving:Connect(function(player)
	busy[player] = nil
	if player.Character then
		player.Character:Destroy()
	end
end)

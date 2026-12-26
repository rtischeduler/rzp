--!native
--!optimize 2
local actor = script:GetActor()
if not actor then
	return
end

local RunService = game:GetService("RunService")
local folder = game:GetService("ReplicatedStorage"):WaitForChild("Raytracer")
local Config = require(folder:WaitForChild("Config"))
local Lightmap = require(folder:WaitForChild("Lightmap"))
local results = actor.Parent:WaitForChild("Results") :: BindableEvent

local generation, env, faces = 0, nil, {}
local task_, cursor = nil, 0
local turn = 0

actor:BindToMessage("Scene", function(gen, sceneEnv, list)
	generation, env, faces, task_ = gen, sceneEnv, list, nil
	if env then
		-- only the static map: characters and other moving things must not be baked in
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Include
		params.FilterDescendantsInstances = env.occluders
		env.params = params
		local overlap = OverlapParams.new()
		overlap.FilterType = Enum.RaycastFilterType.Include
		overlap.FilterDescendantsInstances = env.occluders
		env.overlap = overlap
		for _, face in faces do
			Lightmap.new(face)
		end
	end
end)

local function find(test)
	for offset = 1, #faces do
		local index = (turn + offset - 1) % #faces + 1
		if test(faces[index]) then
			turn = index
			return faces[index]
		end
	end
	return nil
end

local function nextFace()
	-- every patch gets a first pass, then all of them refine in turn
	return find(function(f)
		return f.passes == 0
	end) or find(function(f)
		return f.passes < Config.BakePasses
	end)
end

RunService.Heartbeat:ConnectParallel(function()
	if not env then
		return
	end
	local deadline = os.clock() + Config.BudgetSeconds
	if not task_ then
		task_, cursor = nextFace(), 0
	end
	local face = task_
	if not face then
		return
	end
	local count = Lightmap.size(face)
	while cursor < count do
		Lightmap.sample(env, face, cursor)
		cursor += 1
		if os.clock() > deadline then
			break
		end
	end
	if cursor < count then
		return
	end
	face.passes += 1
	local gen, data = generation, Lightmap.encode(env, face)
	task_ = nil
	task.synchronize()
	results:Fire(gen, face.id, data)
end)

actor:SetAttribute("Ready", true)

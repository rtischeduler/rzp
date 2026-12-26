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
local eye, stamp = Vector3.zero, 1
local task_, cursor = nil, 0
local turn, preferReflect = 0, false

actor:BindToMessage("Scene", function(gen, sceneEnv, list)
	generation, env, faces, task_ = gen, sceneEnv, list, nil
	if env then
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = env.ignore
		env.params = params
		for _, face in faces do
			Lightmap.new(face)
			face.stamp = 0
		end
	end
end)

actor:BindToMessage("Eye", function(position)
	eye = position
	stamp += 1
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

local function nextTask()
	-- every face gets a first pass, then reflections and refinement take turns
	local face = find(function(f)
		return f.passes == 0
	end)
	if face then
		return { face = face, kind = "bake" }
	end
	preferReflect = not preferReflect
	local mirror = find(function(f)
		return f.f0 > 0 and f.stamp ~= stamp
	end)
	local rough = find(function(f)
		return f.passes < Config.BakePasses
	end)
	if mirror and (preferReflect or not rough) then
		return { face = mirror, kind = "reflect", stamp = stamp }
	end
	return if rough then { face = rough, kind = "bake" } else nil
end

RunService.Heartbeat:ConnectParallel(function()
	if not env then
		return
	end
	local deadline = os.clock() + Config.BudgetSeconds
	task_ = task_ or nextTask()
	if not task_ then
		return
	end
	if not task_.started then
		task_.started, cursor = true, 0
	end
	local face, kind = task_.face, task_.kind
	local count = face.w * face.h
	while cursor < count do
		if kind == "bake" then
			Lightmap.sample(env, face, cursor)
		else
			Lightmap.reflect(env, face, cursor, eye)
		end
		cursor += 1
		if os.clock() > deadline then
			break
		end
	end
	if cursor < count then
		return
	end
	if kind == "bake" then
		face.passes += 1
	else
		face.stamp = task_.stamp
	end
	local gen, data = generation, Lightmap.encode(env, face)
	task_ = nil
	task.synchronize()
	results:Fire(gen, face.id, data)
end)

actor:SetAttribute("Ready", true)

--!native
--!optimize 2
local actor = script:GetActor()
if not actor then
	return -- the unparented-from-Actor template does nothing
end

local RunService = game:GetService("RunService")
local folder = game:GetService("ReplicatedStorage"):WaitForChild("Raytracer")
local Core = require(folder:WaitForChild("Core"))
local Config = require(folder:WaitForChild("Config"))
local Tracer = require(folder:WaitForChild("Tracer"))

local results = actor.Parent:WaitForChild("Results") :: BindableEvent
local rng = Random.new()

local job, index, count
local accum, samples = {}, {}
local row, x = 0, 0

local function restart()
	table.clear(accum)
	table.clear(samples)
	row, x = index, 0
end

actor:BindToMessage("Job", function(newJob, i, n)
	job, index, count = newJob, i, n
	if job.env then
		-- RaycastParams is built per actor
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = job.env.ignore
		job.env.params = params
	end
	rng = Random.new(i * 7919 + newJob.generation)
	restart()
end)

local function renderRow(y: number, deadline: number): boolean
	local w, h = job.w, job.h
	local sum = accum[y]
	if not sum then
		sum = table.create(w, Vector3.zero)
		accum[y], samples[y] = sum, 0
	end
	local cf: CFrame = job.cframe
	local tanY = math.tan(math.rad(job.fov) / 2)
	local tanX = tanY * job.aspect
	while x < w do
		local u = ((x + rng:NextNumber()) / w * 2 - 1) * tanX
		local v = (1 - (y + rng:NextNumber()) / h * 2) * tanY
		local dir = (cf.LookVector + cf.RightVector * u + cf.UpVector * v).Unit
		local origin = cf.Position
		if Config.Aperture > 0 then
			local focus = origin + dir * (Config.FocusDistance / dir:Dot(cf.LookVector))
			local r, a = math.sqrt(rng:NextNumber()) * Config.Aperture / 2, rng:NextNumber() * math.pi * 2
			origin += cf.RightVector * (r * math.cos(a)) + cf.UpVector * (r * math.sin(a))
			dir = (focus - origin).Unit
		end
		job.env.params.IgnoreWater = false
		sum[x + 1] += Tracer.radiance(job.env, origin, dir, job.bounces, rng)
		x += 1
		if os.clock() > deadline then
			return x >= w
		end
	end
	return true
end

local function encode(y: number): buffer
	local w = job.w
	local out = buffer.create(w * 4)
	local sum, n = accum[y], samples[y]
	local scale = Config.Exposure / n
	for i = 0, w - 1 do
		local c = sum[i + 1] * scale
		local dither = rng:NextNumber() - 0.5
		local function byte(value: number): number
			return math.clamp(Core.linearToSrgb(Core.aces(value)) * 255 + dither + 0.5, 0, 255)
		end
		buffer.writeu8(out, i * 4, byte(c.X))
		buffer.writeu8(out, i * 4 + 1, byte(c.Y))
		buffer.writeu8(out, i * 4 + 2, byte(c.Z))
		buffer.writeu8(out, i * 4 + 3, 255)
	end
	return out
end

RunService.Heartbeat:ConnectParallel(function()
	if not job or index >= job.h then
		return
	end
	local deadline = os.clock() + Config.BudgetSeconds
	local finished = {}
	local generation = job.generation
	while os.clock() < deadline do
		if (samples[row] or 0) >= Config.MaxSamples then
			break
		end
		if not renderRow(row, deadline) then
			break
		end
		if x < job.w then
			break
		end
		samples[row] += 1
		finished[row] = encode(row)
		x = 0
		row += count
		if row >= job.h then
			row = index
		end
	end
	if next(finished) then
		task.synchronize()
		for y, data in finished do
			results:Fire(generation, y, data, samples[y])
		end
	end
end)

actor:SetAttribute("Ready", true)

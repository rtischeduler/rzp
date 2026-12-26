--!native
--!optimize 2
-- Traces some rows of the view for the motion blur
local actor = script:GetActor()
if not actor then
	return
end

local folder = game:GetService("ReplicatedStorage"):WaitForChild("Raytracer")
local Config = require(folder:WaitForChild("Config"))
local Tracer = require(folder:WaitForChild("Tracer"))
local Core = require(folder:WaitForChild("Core"))
local results = actor.Parent:WaitForChild("Results") :: BindableEvent

local function byte(c: number): number
	return math.floor(Core.linearToSrgb(Core.aces(c)) * 255 + 0.5)
end

actor:BindToMessage("Trace", function(id, env, cf: CFrame, tanY: number, character: Instance?, firstRow: number, step: number, tanX: number)
	local w, h = Config.BlurWidth, Config.BlurHeight
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = if env.firstPerson and character then { character } else {}
	env.params = params
	task.desynchronize() -- the filter above must be set in serial

	local rows = math.ceil((h - firstRow) / step)
	local out = buffer.create(rows * w * 8)
	local origin = cf.Position
	for row = 0, rows - 1 do
		local j = firstRow + row * step
		local ny = (1 - (j + 0.5) / h * 2) * tanY
		for i = 0, w - 1 do
			local ray = cf:VectorToWorldSpace(Vector3.new(((i + 0.5) / w * 2 - 1) * tanX, ny, -1))
			local dir = ray.Unit
			local at = (row * w + i) * 8
			local from, hit = origin, nil
			for _ = 1, 4 do
				hit = workspace:Raycast(from, dir * Config.MaxDistance, env.params)
				if not hit or hit.Instance:IsA("Terrain") or hit.Instance.Transparency < 0.999 then
					break
				end
				from = hit.Position + dir * 0.01
				hit = nil
			end
			if not hit then
				continue -- sky: stays zero, the real sky shows through
			end
			-- glass and mirror balls stay sharp, so their traced look does not flash during turns
				local shiny = hit.Instance:IsA("Part") and hit.Instance.Shape == Enum.PartType.Ball
					and (hit.Instance.Transparency > 0.5 or hit.Material == Enum.Material.Metal)
				if shiny or (character and hit.Instance:IsDescendantOf(character)) then
				buffer.writeu8(out, at + 3, 2)
				continue
			end
			local color = Tracer.preview(env, from, dir) * Config.Exposure
			buffer.writeu8(out, at, byte(color.X))
			buffer.writeu8(out, at + 1, byte(color.Y))
			buffer.writeu8(out, at + 2, byte(color.Z))
			buffer.writeu8(out, at + 3, 1)
			buffer.writef32(out, at + 4, (hit.Position - origin).Magnitude / ray.Magnitude)
		end
	end
	task.synchronize()
	results:Fire(id, firstRow, step, out)
end)

actor:SetAttribute("Ready", true)

--!native
--!optimize 2
-- Shades some rows of one reflective surface (a ball, or one face of a block)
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
	return math.floor(math.clamp(Core.linearToSrgb(Core.aces(c * Config.Exposure)), 0, 1) * 255 + 0.5)
end

local function reflect(d: Vector3, n: Vector3): Vector3
	return d - n * (2 * d:Dot(n))
end

local function refract(d: Vector3, n: Vector3, eta: number): Vector3?
	local c = -d:Dot(n)
	local k = 1 - eta * eta * (1 - c * c)
	if k < 0 then
		return nil
	end
	return (d * eta + n * (eta * c - math.sqrt(k))).Unit
end

-- linear colour and opacity of the surface at point p with normal n, seen along d
local function shade(env, job, p: Vector3, n: Vector3, d: Vector3): (Vector3, number)
	local cos = math.clamp(-d:Dot(n), 0, 1)
	local seen = Tracer.preview(env, p + n * 0.02, reflect(d, n).Unit)
	if job.glass then
		local f = Core.schlick(Core.f0FromIor(job.ior), cos)
		if not job.center then
			-- flat pane: Roblox already shows what is behind, add the reflection on top
			return seen, math.clamp(f ^ 0.6, 0, 1)
		end
		-- solid ball: bend the ray in, across, and out again
		local inside = refract(d, n, 1 / job.ior) or d
		local exit = p - inside * (2 * (p - job.center):Dot(inside))
		local out = (exit - job.center).Unit
		local leaving = refract(inside, -out, job.ior)
		if not leaving then
			-- total internal reflection
			inside = reflect(inside, out)
			exit = exit - inside * (2 * (exit - job.center):Dot(inside))
			out = (exit - job.center).Unit
			leaving = refract(inside, -out, job.ior) or inside
		end
		local behind = Tracer.preview(env, exit + out * 0.02, leaving)
		behind *= Vector3.one:Lerp(job.albedo, 0.35)
		return behind:Lerp(seen, f), 1
	end
	if job.metal then
		local tint = job.albedo:Lerp(Vector3.one, (1 - cos) ^ 5)
		local flat = job.albedo * env.horizon
		local color = (seen * tint):Lerp(flat, job.rough * 0.6)
		return color, if job.center then 1 else math.clamp(1 - job.rough * 1.5, 0, 1)
	end
	-- coated surface with Reflectance
	return seen, math.clamp(job.reflectance + (1 - job.reflectance) * (1 - cos) ^ 5, 0, 1)
end

actor:BindToMessageParallel("Shade", function(id, env, job, firstRow: number, step: number)
	env.params = RaycastParams.new()
	local w, h = job.w, job.h
	local rows = math.ceil((h - firstRow) / step)
	local out = buffer.create(rows * w * 4)
	for row = 0, rows - 1 do
		local y = firstRow + row * step
		for x = 0, w - 1 do
			local u, v = (x + 0.5) / w - 0.5, (y + 0.5) / h - 0.5
			local p, n, d, cover = nil, nil, nil, 1
			if job.center then
				d = (job.plane + job.right * (u * job.size) - job.up * (v * job.size) - job.eye).Unit
				local along = (job.center - job.eye):Dot(d)
				local off = job.eye + d * along - job.center
				local miss = off.Magnitude
				local pixel = job.size / w
				cover = math.clamp((job.radius - miss) / pixel + 0.5, 0, 1) -- smooth rim
				if miss < job.radius then
					p = job.eye + d * (along - math.sqrt(job.radius ^ 2 - miss * miss))
				elseif miss < job.radius + pixel * 2 then
					p = job.center + off.Unit * job.radius -- clear, but keeps the rim colour
				end
				if p then
					n = (p - job.center).Unit
				end
			else
				p = job.plane + job.right * u + job.up * v
				n = job.normal
				d = (p - job.eye).Unit
			end
			if p then
				local color, alpha = shade(env, job, p, n, d)
				local at = (row * w + x) * 4
				buffer.writeu8(out, at, byte(color.X))
				buffer.writeu8(out, at + 1, byte(color.Y))
				buffer.writeu8(out, at + 2, byte(color.Z))
				buffer.writeu8(out, at + 3, math.floor(alpha * cover * 255 + 0.5))
			end
		end
	end
	task.synchronize()
	results:Fire(id, firstRow, step, out)
end)

actor:SetAttribute("Ready", true)

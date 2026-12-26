--!native
--!optimize 2
-- Lighting for one block face, stored as a texture overlay (shadow, occlusion, bounce, reflection)
local Core = require(script.Parent.Core)
local Config = require(script.Parent.Config)
local Tracer = require(script.Parent.Tracer)

local Lightmap = {}
local clamp, sqrt, max, cos, sin = math.clamp, math.sqrt, math.max, math.cos, math.sin
local TAU = math.pi * 2

local function visibility(env, origin: Vector3, dir: Vector3): number
	local light = 1
	for _ = 1, 4 do
		local hit = workspace:Raycast(origin, dir * Config.MaxDistance, env.params)
		if not hit then
			return light
		end
		local t = if hit.Instance:IsA("Terrain") then 0 else hit.Instance.Transparency
		if t <= 0.01 then
			return 0
		end
		light *= t
		origin = hit.Position + dir * 0.01
	end
	return 0
end

local function basis(n: Vector3)
	local up = if math.abs(n.Y) < 0.99 then Vector3.yAxis else Vector3.xAxis
	local t = up:Cross(n).Unit
	return t, n:Cross(t)
end

local function position(face, x: number, y: number): Vector3
	return face.corner + face.u * ((x + 0.5) / face.w) + face.v * ((y + 0.5) / face.h) + face.n * 0.05
end

function Lightmap.new(face)
	local count = face.w * face.h
	face.passes = 0
	face.sun = table.create(count, 0) -- sun visibility
	face.gi = table.create(count, Vector3.zero) -- light arriving from sky, bounces and neon
	face.mirror = table.create(count, false)
end

local function skyColor(env, dir: Vector3): Vector3
	if dir.Y >= 0 then
		return env.horizon:Lerp(env.zenith, sqrt(dir.Y)) * Config.SkyStrength
	end
	return env.ground
end

function Lightmap.sample(env, face, i: number)
	local p = position(face, i % face.w, i // face.w)
	local n, k = face.n, face.passes
	-- rotate the sample pattern per texel: breaks up banding, the blur removes the grain
	local turn = (i * 0.61803398875) % 1
	if n:Dot(env.sunDir) > 0 then
		local t, b = basis(env.sunDir)
		local r, a = sqrt((k + 0.5) / Config.BakePasses) * Config.ShadowSoftness, (k * 0.381966 + turn) * TAU
		local dir = (env.sunDir + t * (r * cos(a)) + b * (r * sin(a))).Unit
		face.sun[i + 1] += visibility(env, p, dir)
	end
	local t, b = basis(n)
	local total = Vector3.zero
	for j = 1, Config.RaysPerPass do
		local s = k * Config.RaysPerPass + j
		local u1, u2 = (0.5 + s * 0.754877666) % 1, (turn + s * 0.569840296) % 1
		local r, a = sqrt(u1), u2 * TAU
		local dir = t * (r * cos(a)) + b * (r * sin(a)) + n * sqrt(1 - u1)
		local hit = workspace:Raycast(p, dir * Config.MaxDistance, env.params)
		if not hit then
			total += skyColor(env, dir)
			continue
		end
		local part = hit.Instance
		if part:IsA("Terrain") then
			continue
		end
		local albedo = Tracer.toLinear(part.Color)
		if hit.Material == Enum.Material.Neon then
			total += albedo * Config.EmissionStrength
		else
			local incoming = skyColor(env, hit.Normal) * 0.35
			local ns = hit.Normal:Dot(env.sunDir)
			if ns > 0 then
				incoming += env.sunColor * (ns / math.pi * visibility(env, hit.Position + hit.Normal * 0.05, env.sunDir))
			end
			total += albedo * incoming * Config.BounceStrength
		end
	end
	face.gi[i + 1] += total
end

-- view dependent reflection for texel i
function Lightmap.reflect(env, face, i: number, eye: Vector3)
	local p = position(face, i % face.w, i // face.w)
	local v = (eye - p).Unit
	local cosV = face.n:Dot(v)
	if cosV <= 0 then
		face.mirror[i + 1] = false
		return
	end
	local strength = Core.schlick(face.f0, cosV) * (1 - face.rough) * Config.ReflectStrength
	local color = Tracer.preview(env, p, (face.n * (2 * cosV) - v).Unit) * Config.Exposure
	face.mirror[i + 1] = { color, clamp(strength, 0, 0.85) }
end

local function srgb(c: Vector3): (number, number, number)
	return Core.linearToSrgb(Core.aces(c.X)), Core.linearToSrgb(Core.aces(c.Y)), Core.linearToSrgb(Core.aces(c.Z))
end

-- final surface colour as RGBA, plus a 1px gutter so atlas neighbours never bleed in
function Lightmap.encode(env, face): buffer
	local w, h = face.w, face.h
	local out = buffer.create((w + 2) * (h + 2) * 4)
	local passes = max(face.passes, 1)
	local rays = passes * Config.RaysPerPass
	local ndl = max(face.n:Dot(env.sunDir), 0)
	local alpha = Config.Opacity * 255
	local radius = if face.passes < 4 then 2 else 1
	for y = -1, h do
		for x = -1, w do
			local cx, cy = clamp(x, 0, w - 1), clamp(y, 0, h - 1)
			local sun, gi, weight = 0, Vector3.zero, 0
			for oy = -radius, radius do
				for ox = -radius, radius do
					local i = clamp(cy + oy, 0, h - 1) * w + clamp(cx + ox, 0, w - 1) + 1
					local k = (radius + 1 - math.abs(ox)) * (radius + 1 - math.abs(oy))
					sun += face.sun[i] * k
					gi += face.gi[i] * k
					weight += k
				end
			end
			local direct = env.sunColor * (ndl / math.pi * sun / weight / passes)
			local color = face.albedo * (direct + gi / (weight * rays)) * Config.Exposure
			local mirror = face.mirror[cy * w + cx + 1]
			if mirror then
				color = color:Lerp(mirror[1], mirror[2])
			end
			local r, g, b = srgb(color)
			local at = ((y + 1) * (w + 2) + x + 1) * 4
			buffer.writeu8(out, at, clamp(r * 255 + 0.5, 0, 255))
			buffer.writeu8(out, at + 1, clamp(g * 255 + 0.5, 0, 255))
			buffer.writeu8(out, at + 2, clamp(b * 255 + 0.5, 0, 255))
			buffer.writeu8(out, at + 3, alpha)
		end
	end
	return out
end

return Lightmap

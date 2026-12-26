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
	face.sun = table.create(count, 0)
	face.ao = table.create(count, 0)
	face.gi = table.create(count, Vector3.zero)
	face.mirror = table.create(count, false) -- {color, alpha} per texel
end

-- one more round of samples for texel i (0 based). Sample directions are a fixed
-- low-discrepancy sequence, so the result is smooth instead of speckled.
function Lightmap.sample(env, face, i: number)
	local p = position(face, i % face.w, i // face.w)
	local n, k = face.n, face.passes
	if n:Dot(env.sunDir) > 0 then
		local t, b = basis(env.sunDir)
		local r, a = sqrt((k + 0.5) / Config.BakePasses) * Config.ShadowSoftness, k * 2.39996
		local dir = (env.sunDir + t * (r * cos(a)) + b * (r * sin(a))).Unit
		face.sun[i + 1] += visibility(env, p, dir)
	end
	local t, b = basis(n)
	for j = 1, Config.RaysPerPass do
		local s = k * Config.RaysPerPass + j
		local u1, u2 = (0.5 + s * 0.754877666) % 1, (0.5 + s * 0.569840296) % 1
		local r, a = sqrt(u1), u2 * TAU
		local dir = t * (r * cos(a)) + b * (r * sin(a)) + n * sqrt(1 - u1)
		local hit = workspace:Raycast(p, dir * Config.MaxDistance, env.params)
		if not hit then
			continue
		end
		local distance = (hit.Position - p).Magnitude
		face.ao[i + 1] += max(0, 1 - distance / Config.AORadius)
		local part = hit.Instance
		if part:IsA("Terrain") then
			continue
		end
		local albedo = Tracer.toLinear(part.Color)
		if hit.Material == Enum.Material.Neon then
			face.gi[i + 1] += albedo * (Config.EmissionStrength / (1 + distance * distance / 200))
		else
			local ns = hit.Normal:Dot(env.sunDir)
			if ns > 0 then
				local lit = visibility(env, hit.Position + hit.Normal * 0.05, env.sunDir)
				face.gi[i + 1] += albedo * env.sunColor * (ns / math.pi * lit)
			end
		end
	end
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

-- RGBA pixels for the face plus a 1px gutter so neighbours in the atlas never bleed in
function Lightmap.encode(env, face): buffer
	local w, h = face.w, face.h
	local out = buffer.create((w + 2) * (h + 2) * 4)
	local passes = max(face.passes, 1)
	local rays = passes * Config.RaysPerPass
	local ndl = face.n:Dot(env.sunDir)
	for y = -1, h do
		for x = -1, w do
			local cx, cy = clamp(x, 0, w - 1), clamp(y, 0, h - 1)
			local sun, ao, gi, weight = 0, 0, Vector3.zero, 0
			for oy = -1, 1 do -- small blur to hide banding
				for ox = -1, 1 do
					local i = clamp(cy + oy, 0, h - 1) * w + clamp(cx + ox, 0, w - 1) + 1
					local k = (2 - math.abs(ox)) * (2 - math.abs(oy))
					sun += face.sun[i] * k
					ao += face.ao[i] * k
					gi += face.gi[i] * k
					weight += k
				end
			end
			local shadow = if ndl > 0 then (1 - sun / weight / passes) * Config.ShadowStrength * clamp(ndl * 3, 0, 1) else 0
			local occlusion = ao / weight / rays * Config.AOStrength
			local alpha = 1 - (1 - shadow) * (1 - occlusion)
			local r, g, b = 0, 0, 0 -- premultiplied

			local function over(cr: number, cg: number, cb: number, a: number)
				r = cr * a + r * (1 - a)
				g = cg * a + g * (1 - a)
				b = cb * a + b * (1 - a)
				alpha = a + alpha * (1 - a)
			end

			local bounce = gi / (weight * rays)
			local peak = max(bounce.X, bounce.Y, bounce.Z)
			if peak > 0.001 then
				local hue = bounce / peak
				over(hue.X, hue.Y, hue.Z, clamp(peak * Config.BounceStrength, 0, 0.45))
			end
			local mirror = face.mirror[cy * w + cx + 1]
			if mirror then
				local cr, cg, cb = srgb(mirror[1])
				over(cr, cg, cb, mirror[2])
			end

			local at = ((y + 1) * (w + 2) + x + 1) * 4
			local d = if alpha > 0 then 255 / alpha else 0
			buffer.writeu8(out, at, clamp(r * d, 0, 255))
			buffer.writeu8(out, at + 1, clamp(g * d, 0, 255))
			buffer.writeu8(out, at + 2, clamp(b * d, 0, 255))
			buffer.writeu8(out, at + 3, clamp(alpha * 255, 0, 255))
		end
	end
	return out
end

return Lightmap

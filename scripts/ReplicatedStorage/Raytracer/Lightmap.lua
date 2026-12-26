--!native
--!optimize 2
-- Indirect lighting for one patch of a block face, stored as a mostly transparent overlay.
-- Each texel compares "open sky" lighting (what Roblox already draws) with the traced lighting
-- (occlusion, multi bounce, neon area lights) and stores only the difference.
local Core = require(script.Parent.Core)
local Config = require(script.Parent.Config)
local Tracer = require(script.Parent.Tracer)

local Lightmap = {}
local clamp, sqrt, max, min, cos, sin, abs = math.clamp, math.sqrt, math.max, math.min, math.cos, math.sin, math.abs
local TAU, PI = math.pi * 2, math.pi
local MARGIN = 2 -- extra texels sampled around a patch so neighbouring patches blur seamlessly
local ZERO = Vector3.zero
local rng = Random.new()

local function visibility(env, origin: Vector3, dir: Vector3, distance: number, target: Instance?): number
	local light, travelled = 1, 0
	for _ = 1, 4 do
		local hit = workspace:Raycast(origin, dir * (distance - travelled), env.params)
		if not hit or hit.Instance == target then
			return light
		end
		local t = if hit.Instance:IsA("Terrain") then 0 else hit.Instance.Transparency
		if t <= 0.01 then
			return 0
		end
		light *= t
		travelled += (hit.Position - origin).Magnitude + 0.01
		origin = hit.Position + dir * 0.01
		if travelled >= distance then
			return light
		end
	end
	return 0
end

local function basis(n: Vector3)
	local up = if abs(n.Y) < 0.99 then Vector3.yAxis else Vector3.xAxis
	local t = up:Cross(n).Unit
	return t, n:Cross(t)
end

local function hemisphere(n: Vector3, u1: number, u2: number): Vector3
	local t, b = basis(n)
	local r, a = sqrt(u1), u2 * TAU
	return t * (r * cos(a)) + b * (r * sin(a)) + n * sqrt(max(0, 1 - u1))
end

-- 1 nearby, fading smoothly to 0 at Range
local function window(distance: number): number
	local x = distance / Config.Range
	local w = max(0, 1 - x * x * x * x)
	return w * w
end

local function skyColor(env, dir: Vector3): Vector3
	if dir.Y >= 0 then
		return env.horizon:Lerp(env.zenith, sqrt(dir.Y)) * Config.SkyStrength
	end
	return env.ground
end

local function sunAt(env, p: Vector3, n: Vector3): Vector3
	local ns = n:Dot(env.sunDir)
	if ns <= 0 then
		return ZERO
	end
	return env.sunColor * (ns / PI * visibility(env, p, env.sunDir, Config.MaxDistance))
end

local FACE_AXES = { Vector3.xAxis, -Vector3.xAxis, Vector3.yAxis, -Vector3.yAxis, Vector3.zAxis, -Vector3.zAxis }

-- light from neon parts, sampled directly (noise free compared with waiting for a ray to hit them)
local function neonLight(env, p: Vector3, n: Vector3): Vector3
	local total = ZERO
	for _, lamp in env.emitters do
		local offset = p - lamp.cframe.Position
		if offset.Magnitude > Config.Range + lamp.size.Magnitude / 2 then
			continue
		end
		local rel, half = lamp.cframe:PointToObjectSpace(p), lamp.size / 2
		local areas, sum = {}, 0
		for i, axis in FACE_AXES do
			local facing = rel:Dot(axis) > abs(half:Dot(axis))
			local area = if not facing then 0
				elseif axis.X ~= 0 then lamp.size.Y * lamp.size.Z
				elseif axis.Y ~= 0 then lamp.size.X * lamp.size.Z
				else lamp.size.X * lamp.size.Y
			areas[i] = area
			sum += area
		end
		if sum <= 0 then
			continue
		end
		local pick, index = rng:NextNumber() * sum, 1
		while index < 6 and (areas[index] == 0 or pick > areas[index]) do
			pick -= areas[index]
			index += 1
		end
		local axis = FACE_AXES[index]
		local jitter = Vector3.new(rng:NextNumber() * 2 - 1, rng:NextNumber() * 2 - 1, rng:NextNumber() * 2 - 1)
		local point = lamp.cframe:PointToWorldSpace(half * (axis + jitter * (Vector3.one - axis:Abs())))
		local delta = point - p
		local distance = delta.Magnitude
		local dir = delta / distance
		local cosHere, cosLamp = n:Dot(dir), -lamp.cframe:VectorToWorldSpace(axis):Dot(dir)
		if cosHere <= 0 or cosLamp <= 0 then
			continue
		end
		local falloff = cosHere * cosLamp * sum / (PI * distance * distance + sum) * window(distance)
		if falloff > 1e-4 then
			total += lamp.radiance * (falloff * visibility(env, p, dir, distance, lamp.part))
		end
	end
	return total
end

-- light arriving along one hemisphere ray
local function gather(env, origin: Vector3, dir: Vector3): Vector3
	local total, through = ZERO, Vector3.one
	local open = skyColor(env, dir)
	local weight = 1
	for bounce = 1, Config.Bounces do
		local hit = workspace:Raycast(origin, dir * (if bounce == 1 then Config.Range else Config.MaxDistance), env.params)
		if not hit then
			total += through * skyColor(env, dir)
			break
		end
		local part = hit.Instance
		if not part:IsA("Terrain") and part.Transparency >= 0.5 then
			origin = hit.Position + dir * 0.05 -- glass lets the light through
			continue
		end
		if bounce == 1 then
			weight = window(hit.Distance)
		end
		if part:IsA("Terrain") or hit.Material == Enum.Material.Neon then
			break -- neon is counted by neonLight
		end
		through *= Tracer.toLinear(part.Color) * Config.BounceStrength
		local n = hit.Normal
		origin = hit.Position + n * 0.05
		total += through * (sunAt(env, origin, n) + neonLight(env, origin, n))
		if bounce == Config.Bounces then
			total += through * skyColor(env, n) * 0.5 -- stands in for the bounces not traced
			break
		end
		dir = hemisphere(n, rng:NextNumber(), rng:NextNumber())
	end
	return open:Lerp(total, weight)
end

function Lightmap.size(face): number
	return (face.w + MARGIN * 2) * (face.h + MARGIN * 2)
end

local function position(face, i: number): (Vector3, number, number)
	local gw = face.w + MARGIN * 2
	local x, y = i % gw - MARGIN, i // gw - MARGIN
	return face.corner + face.u * ((x + 0.5) / face.w) + face.v * ((y + 0.5) / face.h) + face.n * 0.05, x, y
end

function Lightmap.new(face)
	local count = Lightmap.size(face)
	face.passes = 0
	face.valid = table.create(count, false)
	face.sun = table.create(count, 0) -- sun visibility
	face.open = table.create(count, ZERO) -- light if nothing were in the way
	face.lit = table.create(count, ZERO) -- traced sky and bounce light
	face.neon = table.create(count, ZERO)
end

function Lightmap.sample(env, face, i: number)
	local p, x, y = position(face, i)
	local at = i + 1
	if face.passes == 0 then
		-- texels past the face edge or buried inside another part must not bleed into the blur
		local outside = (face.edgeLeft and x < 0) or (face.edgeRight and x >= face.w)
			or (face.edgeTop and y < 0) or (face.edgeBottom and y >= face.h)
		face.valid[at] = not outside and #workspace:GetPartBoundsInRadius(p, 0.02, env.overlap) == 0
	end
	if not face.valid[at] then
		return
	end
	local n, k = face.n, face.passes
	-- interleaved gradient noise: neighbouring texels get well spread offsets, so the blur
	-- removes the grain without leaving diagonal hatching
	local turn1 = (52.9829189 * ((0.06711056 * x + 0.00583715 * y) % 1)) % 1
	local turn2 = (52.9829189 * ((0.06711056 * (y + 47) + 0.00583715 * (x + 17)) % 1)) % 1
	if n:Dot(env.sunDir) > 0 then
		local t, b = basis(env.sunDir)
		local r, a = sqrt((k + 0.5) / Config.BakePasses) * Config.ShadowSoftness, (k * 0.381966 + turn1) * TAU
		local dir = (env.sunDir + t * (r * cos(a)) + b * (r * sin(a))).Unit
		face.sun[at] += visibility(env, p, dir, Config.MaxDistance)
	end
	local open, lit = ZERO, ZERO
	for j = 1, Config.RaysPerPass do
		local s = k * Config.RaysPerPass + j
		local dir = hemisphere(n, (turn1 + s * 0.754877666) % 1, (turn2 + s * 0.569840296) % 1)
		open += skyColor(env, dir)
		lit += gather(env, p, dir)
	end
	face.open[at] += open
	face.lit[at] += lit
	face.neon[at] += neonLight(env, p, n)
end

local function tone(c: Vector3): (number, number, number)
	return Core.linearToSrgb(Core.aces(c.X)), Core.linearToSrgb(Core.aces(c.Y)), Core.linearToSrgb(Core.aces(c.Z))
end

-- overlay RGBA for the patch plus a 1px gutter taken from the real neighbouring texels
function Lightmap.encode(env, face): buffer
	local w, h = face.w, face.h
	local gw, gh = w + MARGIN * 2, h + MARGIN * 2
	local out = buffer.create((w + 2) * (h + 2) * 4)
	local passes = max(face.passes, 1)
	local rays = passes * Config.RaysPerPass
	local ndl = max(face.n:Dot(env.sunDir), 0)
	local radius = if face.passes < Config.BakePasses then 2 else 1
	for y = -1, h do
		for x = -1, w do
			local cx, cy = x + MARGIN, y + MARGIN
			local sun, open, lit, neon, weight = 0, ZERO, ZERO, ZERO, 0
			for oy = -radius, radius do
				for ox = -radius, radius do
					local sx, sy = clamp(cx + ox, 0, gw - 1), clamp(cy + oy, 0, gh - 1)
					local i = sy * gw + sx + 1
					if face.valid[i] then
						local k = (radius + 1 - abs(ox)) * (radius + 1 - abs(oy))
						sun += face.sun[i] * k
						open += face.open[i] * k
						lit += face.lit[i] * k
						neon += face.neon[i] * k
						weight += k
					end
				end
			end
			local at = ((y + 1) * (w + 2) + x + 1) * 4
			if weight == 0 then
				continue -- stays fully transparent
			end
			local direct = env.sunColor * (ndl / PI * sun / weight / passes)
			local r1, r2, r3 = tone(face.albedo * (direct + open / (weight * rays)) * Config.Exposure)
			local t1, t2, t3 = tone(face.albedo * (direct + lit / (weight * rays) + neon / (weight * passes)) * Config.Exposure)
			local s = Config.Strength
			local r, g, b, a = Core.overlay(r1, r2, r3,
				clamp(r1 + (t1 - r1) * s, 0, 1), clamp(r2 + (t2 - r2) * s, 0, 1), clamp(r3 + (t3 - r3) * s, 0, 1))
			local dither = ((x * 0.7548776 + y * 0.5698403) % 1) -- hides 8 bit banding in soft gradients
			buffer.writeu8(out, at, clamp(r * 255 + 0.5, 0, 255))
			buffer.writeu8(out, at + 1, clamp(g * 255 + 0.5, 0, 255))
			buffer.writeu8(out, at + 2, clamp(b * 255 + 0.5, 0, 255))
			buffer.writeu8(out, at + 3, min(255, a * 255 + dither))
		end
	end
	return out
end

return Lightmap

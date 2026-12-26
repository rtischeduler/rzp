--!native
--!optimize 2
-- Path tracer over real workspace geometry. Safe to call from parallel Luau.
local Core = require(script.Parent.Core)
local Config = require(script.Parent.Config)

local Tracer = {}

local schlick, clamp, sqrt, cos, sin, max = Core.schlick, math.clamp, math.sqrt, math.cos, math.sin, math.max
local TAU = math.pi * 2
local ZERO, ONE = Vector3.zero, Vector3.one

export type Env = {
	sunDir: Vector3, sunColor: Vector3,
	zenith: Vector3, horizon: Vector3, ground: Vector3,
	params: RaycastParams,
	terrain: { [string]: Vector3 },
}

local function toLinear(c: Color3): Vector3
	return Vector3.new(Core.srgbToLinear(c.R), Core.srgbToLinear(c.G), Core.srgbToLinear(c.B))
end
Tracer.toLinear = toLinear

-- defaults per material: roughness, metallic
local MATERIALS = {
	[Enum.Material.Metal] = { 0.3, 1 },
	[Enum.Material.DiamondPlate] = { 0.4, 1 },
	[Enum.Material.CorrodedMetal] = { 0.7, 0.7 },
	[Enum.Material.Foil] = { 0.15, 1 },
	[Enum.Material.SmoothPlastic] = { 0.25, 0 },
	[Enum.Material.Plastic] = { 0.45, 0 },
	[Enum.Material.Glass] = { 0.02, 0 },
	[Enum.Material.Ice] = { 0.08, 0 },
	[Enum.Material.Marble] = { 0.15, 0 },
	[Enum.Material.Wood] = { 0.6, 0 },
	[Enum.Material.WoodPlanks] = { 0.55, 0 },
}
local DEFAULT = { 0.85, 0 }

local function surface(env, part: BasePart, material: Enum.Material)
	local albedo, rough, metal, transparency = ZERO, 1, 0, 0
	if part:IsA("Terrain") then
		albedo = env.terrain[material.Name] or Vector3.one * 0.3
		if material == Enum.Material.Water then
			rough, transparency = 0.02, 0.85
		else
			rough = 0.9
		end
	else
		local m = MATERIALS[material] or DEFAULT
		albedo = toLinear(part.Color)
		rough = part:GetAttribute("Roughness") or m[1]
		metal = part:GetAttribute("Metallic") or m[2]
		transparency = part.Transparency
		local r = part.Reflectance
		if r > 0 then
			metal = max(metal, r)
			rough *= 1 - r
		end
	end
	local emission = if material == Enum.Material.Neon then Config.EmissionStrength else 0
	emission = part:GetAttribute("Emission") or emission
	return albedo, clamp(rough, 0.02, 1), clamp(metal, 0, 1), transparency, emission, part:GetAttribute("IOR") or 1.5
end

local function basis(n: Vector3): (Vector3, Vector3)
	local up = if math.abs(n.Y) < 0.99 then Vector3.yAxis else Vector3.xAxis
	local t = up:Cross(n).Unit
	return t, n:Cross(t)
end

local function aroundAxis(n: Vector3, cosT: number, phi: number): Vector3
	local t, b = basis(n)
	local s = sqrt(max(0, 1 - cosT * cosT))
	return t * (cos(phi) * s) + b * (sin(phi) * s) + n * cosT
end

local function sky(env: Env, dir: Vector3, includeSun: boolean): Vector3
	local y = dir.Y
	local c
	if y >= 0 then
		c = env.horizon:Lerp(env.zenith, sqrt(y))
	else
		c = env.horizon:Lerp(env.ground, clamp(-y * 4, 0, 1))
	end
	c *= Config.SkyStrength
	if includeSun and dir:Dot(env.sunDir) > cos(Config.SunRadius * 2) then
		c += env.sunColor * 8
	end
	return c
end

-- fraction of sunlight reaching a point (transparent parts let some through)
local function sunVisibility(env: Env, origin: Vector3, rng: Random): number
	local dir = aroundAxis(env.sunDir, 1 - rng:NextNumber() * (1 - cos(Config.SunRadius)), rng:NextNumber() * TAU)
	local visibility = 1
	for _ = 1, 4 do
		local hit = workspace:Raycast(origin, dir * Config.MaxDistance, env.params)
		if not hit then
			return visibility
		end
		local part = hit.Instance :: BasePart
		local t = if part:IsA("Terrain") then 0 else part.Transparency
		if t <= 0.01 then
			return 0
		end
		visibility *= t
		origin = hit.Position + dir * 0.01
	end
	return 0
end

local function refract(d: Vector3, n: Vector3, eta: number): Vector3?
	local c = -d:Dot(n)
	local k = 1 - eta * eta * (1 - c * c)
	if k < 0 then
		return nil
	end
	return (d * eta + n * (eta * c - sqrt(k))).Unit
end

-- walk a refracted ray through a solid part and return where it leaves
local function exitPart(part: BasePart, origin: Vector3, dir: Vector3, ior: number): (Vector3, Vector3)
	local reach = part.Size.Magnitude + 1
	for _ = 1, 4 do
		-- cast back towards the entry, stepping past other parts (no filter: unsafe to set in parallel)
		local from, finish = origin + dir * reach, origin
		local back: RaycastResult? = nil
		for _ = 1, 8 do
			local hit = workspace:Raycast(from, finish - from)
			if not hit or hit.Instance == part then
				back = hit
				break
			end
			from = hit.Position - dir * 0.001
			if (from - finish):Dot(dir) <= 0 then
				break
			end
		end
		if not back then
			break
		end
		local n = back.Normal -- points out of the part
		local out = refract(dir, -n, ior)
		if out then
			return back.Position + out * 0.01, out
		end
		-- total internal reflection
		origin = back.Position - n * 0.01
		dir = (dir - n * (2 * dir:Dot(n))).Unit
	end
	return origin + dir * reach, dir
end

function Tracer.radiance(env: Env, origin: Vector3, dir: Vector3, bounces: number, rng: Random): Vector3
	local light, through = ZERO, ONE
	local specular = true -- sun disk is only seen by camera and mirror rays, avoiding double counting

	for bounce = 1, bounces do
		local hit = workspace:Raycast(origin, dir * Config.MaxDistance, env.params)
		if not hit then
			light += through * sky(env, dir, specular)
			break
		end
		local part = hit.Instance :: BasePart
		local albedo, rough, metal, transparency, emission, ior = surface(env, part, hit.Material)
		local n, p = hit.Normal, hit.Position
		if transparency >= 0.999 then
			origin = p + dir * 0.01 -- fully invisible parts do not bend light
			continue
		end
		if emission > 0 then
			light += through * albedo * emission
		end

		local v = -dir
		local nv = max(n:Dot(v), 1e-4)

		if transparency > 0.01 and rng:NextNumber() < transparency then
			if rng:NextNumber() < schlick(Core.f0FromIor(ior), nv) then
				dir = (dir + n * (2 * nv)).Unit
				origin = p + n * 0.01
			else
				local inside = refract(dir, n, 1 / ior) or dir
				through *= ONE:Lerp(albedo, 0.6)
				if part:IsA("Terrain") then
					origin, dir = p + inside * 0.05, inside
					env.params.IgnoreWater = true
				else
					origin, dir = exitPart(part, p + inside * 0.01, inside, ior)
				end
			end
			specular = true
		else
			local f0 = Vector3.one * 0.04
			f0 = f0:Lerp(albedo, metal)
			local fm = (f0.X + f0.Y + f0.Z) / 3
			local pSpec = if metal >= 0.99 then 1 else clamp(schlick(fm, nv), 0.2, 0.9)
			origin = p + n * 0.01

			if rng:NextNumber() < pSpec then
				local alpha = rough * rough
				local h = aroundAxis(n, Core.ggxCosTheta(rng:NextNumber(), alpha), rng:NextNumber() * TAU)
				local vh = v:Dot(h)
				local l = h * (2 * vh) - v
				local nl, nh = n:Dot(l), n:Dot(h)
				specular = rough < 0.2
				local ns = n:Dot(env.sunDir)
				-- rough lobes would almost never hit the tiny sun, so light them directly
				if not specular and ns > 0 then
					local hs = (v + env.sunDir).Unit
					local nhs, a2 = max(n:Dot(hs), 0), alpha * alpha
					local den = nhs * nhs * (a2 - 1) + 1
					local d = a2 / (math.pi * den * den)
					local fs = f0 + (ONE - f0) * (schlick(0, v:Dot(hs)))
					local scale = d * Core.smithG1(nv, alpha) * Core.smithG1(ns, alpha) / (4 * nv * pSpec)
					light += through * fs * env.sunColor * (scale * sunVisibility(env, origin, rng))
				end
				if nl <= 0 or vh <= 0 then
					break
				end
				local m = 1 - vh
				local f = f0 + (ONE - f0) * (m * m * m * m * m)
				local g = Core.smithG1(nv, alpha) * Core.smithG1(nl, alpha)
				through *= f * (g * vh / (nv * max(nh, 1e-4)) / pSpec)
				dir = l.Unit
			else
				local diffuse = albedo * ((1 - metal) * (1 - schlick(0.04, nv)) / (1 - pSpec))
				local ns = n:Dot(env.sunDir)
				if ns > 0 then
					light += through * diffuse * env.sunColor * (ns / math.pi * sunVisibility(env, origin, rng))
				end
				through *= diffuse
				dir = aroundAxis(n, sqrt(rng:NextNumber()), rng:NextNumber() * TAU)
				specular = false
			end
		end

		-- Russian roulette
		if bounce > 2 then
			local q = clamp(max(through.X, through.Y, through.Z), 0.05, 1)
			if rng:NextNumber() > q then
				break
			end
			through /= q
		end
	end

	local peak = max(light.X, light.Y, light.Z)
	if peak > Config.FireflyClamp then
		light *= Config.FireflyClamp / peak
	end
	return light
end

-- Noise-free approximation (no random bounces), shown until path tracing has enough samples
local center = { NextNumber = function() return 0 end }

function Tracer.preview(env: Env, origin: Vector3, dir: Vector3): Vector3
	local through = ONE
	for _ = 1, 5 do
		local hit = workspace:Raycast(origin, dir * Config.MaxDistance, env.params)
		if not hit then
			return through * sky(env, dir, true)
		end
		local part = hit.Instance :: BasePart
		local albedo, rough, metal, transparency, emission, ior = surface(env, part, hit.Material)
		local n, p = hit.Normal, hit.Position
		if transparency >= 0.999 then
			origin = p + dir * 0.01
		elseif transparency > 0.5 then
			local inside = refract(dir, n, 1 / ior) or dir
			through *= ONE:Lerp(albedo, 0.6)
			if part:IsA("Terrain") then
				origin, dir = p + inside * 0.05, inside
				env.params.IgnoreWater = true
			else
				origin, dir = exitPart(part, p + inside * 0.01, inside, ior)
			end
		elseif metal > 0.5 and rough < 0.45 then
			through *= albedo
			origin, dir = p + n * 0.01, (dir - n * (2 * dir:Dot(n))).Unit
		else
			local ambient = env.ground:Lerp(env.horizon:Lerp(env.zenith, 0.5), n.Y * 0.5 + 0.5) * Config.SkyStrength
			local ns = n:Dot(env.sunDir)
			local direct = if ns > 0 then env.sunColor * (ns / math.pi * sunVisibility(env, p + n * 0.01, center)) else ZERO
			return through * albedo * (ambient + direct + ONE * emission)
		end
	end
	return through * sky(env, dir, false)
end

return Tracer

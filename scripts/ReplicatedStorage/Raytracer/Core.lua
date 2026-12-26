--!strict
-- Pure math, no engine types, so it can be unit tested outside Roblox.
local Core = {}

function Core.srgbToLinear(c: number): number
	return if c <= 0.04045 then c / 12.92 else ((c + 0.055) / 1.055) ^ 2.4
end

function Core.linearToSrgb(c: number): number
	return if c <= 0.0031308 then c * 12.92 else 1.055 * c ^ (1 / 2.4) - 0.055
end

-- Narkowicz ACES filmic fit
function Core.aces(x: number): number
	local v = (x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14)
	return math.clamp(v, 0, 1)
end

function Core.schlick(f0: number, cosTheta: number): number
	local m = math.clamp(1 - cosTheta, 0, 1)
	return f0 + (1 - f0) * m * m * m * m * m
end

function Core.f0FromIor(ior: number): number
	local r = (ior - 1) / (ior + 1)
	return r * r
end

-- Smith masking term for one direction (GGX)
function Core.smithG1(nDotX: number, alpha: number): number
	local a2 = alpha * alpha
	return 2 * nDotX / (nDotX + math.sqrt(a2 + (1 - a2) * nDotX * nDotX))
end

-- cos(theta) of a half vector sampled from the GGX distribution
function Core.ggxCosTheta(u: number, alpha: number): number
	return math.sqrt((1 - u) / (1 + (alpha * alpha - 1) * u))
end

-- Alpha and colour that make an overlay turn the pixel `r` into `t` (display space, 0..1).
-- Alpha is as low as possible so the material underneath stays visible.
function Core.overlay(r1: number, r2: number, r3: number, t1: number, t2: number, t3: number): (number, number, number, number)
	local function need(r: number, t: number): number
		if t < r then
			return (r - t) / r
		elseif t > r then
			return (t - r) / (1 - r)
		end
		return 0
	end
	local a = math.max(need(r1, t1), need(r2, t2), need(r3, t3))
	if a < 1 / 512 then
		return t1, t2, t3, 0
	end
	local keep = 1 - a
	return math.clamp((t1 - r1 * keep) / a, 0, 1),
		math.clamp((t2 - r2 * keep) / a, 0, 1),
		math.clamp((t3 - r3 * keep) / a, 0, 1),
		a
end

return Core

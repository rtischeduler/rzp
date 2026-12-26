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

return Core

-- pure numbers only, so it can be unit tested outside Roblox
local GoreMath = {}

local LIMIT = { head = 90, torso = 60, arm = 85, leg = 100 }

function GoreMath.hard(damage: number, pellets: number): boolean
	return pellets > 1 or damage >= 70
end

-- how many bodies or limbs one bullet can pass through
function GoreMath.pierce(damage: number, pellets: number): number
	if pellets > 1 then
		return 1
	end
	return if damage >= 200 then 5 elseif damage >= 90 then 3 elseif damage >= 70 then 2 else 1
end

function GoreMath.kind(bone: string): string
	if bone == "head" then
		return "head"
	elseif bone == "chest" then
		return "torso"
	end
	return if string.find(bone, "Arm") then "arm" else "leg"
end

-- adds hard damage to a bone; true when that bone should break
function GoreMath.wound(hurt: { [string]: number }, bone: string, damage: number): boolean
	hurt[bone] = (hurt[bone] or 0) + damage
	if hurt[bone] >= LIMIT[GoreMath.kind(bone)] then
		hurt[bone] = 0
		return true
	end
	return false
end

-- fraction of the limb that stays on the body (0 = attached end)
function GoreMath.cut(y: number, half: number): number
	return math.clamp((y + half) / (half * 2), 0.2, 0.8)
end

-- away: 1 when shot from the front (falls backwards), -1 from behind
function GoreMath.death(rand: () -> number, away: number)
	local function range(a: number, b: number): number
		return a + (b - a) * rand()
	end
	local pitch = away * range(1.45, 1.62)
	if rand() < 0.18 then
		pitch = -pitch * 0.9 -- crumples into the shot
	end
	return {
		pitch = -pitch,
		roll = range(-0.45, 0.45),
		spin = range(-0.7, 0.7),
		time = range(0.32, 0.48),
		buckle = range(0.55, 1),
		knock = range(3.5, 6),
		drift = range(-0.3, 0.3),
		arms = { range(0.3, 1.1), range(-0.9, 0.5), range(-0.5, 0.5), range(0.3, 1.1), range(-0.9, 0.5), range(-0.5, 0.5) },
	}
end

-- point j of `sides` around a box cross-section, with a vertex exactly on every corner
function GoreMath.box(j: number, sides: number, hx: number, hz: number): (number, number)
	local alongZ = math.max(1, math.floor(sides / 2 * hz / (hx + hz) + 0.5))
	local alongX = sides // 2 - alongZ
	j %= sides
	local flip = if j >= sides // 2 then -1 else 1
	j %= sides // 2
	if j <= alongZ then
		return hx * flip, (-hz + 2 * hz * j / alongZ) * flip
	end
	return (hx - 2 * hx * (j - alongZ) / alongX) * flip, hz * flip
end

-- one Verlet step of a hanging strip of flesh; points are { x, y, z, px, py, pz }
function GoreMath.strand(points, ax: number, ay: number, az: number, ox: number, oy: number, oz: number,
	length: number, dt: number, floor: number, sway: number)
	local first = points[1]
	first[1], first[2], first[3] = ax, ay, az
	for i = 2, #points do
		local p = points[i]
		local x, y, z = p[1], p[2], p[3]
		p[1] = x + (x - p[4]) * 0.94 + sway * dt * dt
		p[2] = y + (y - p[5]) * 0.94 - 26 * dt * dt
		p[3] = z + (z - p[6]) * 0.94 + sway * 0.6 * dt * dt
		p[4], p[5], p[6] = x, y, z
	end
	-- the root is meaty, so it sticks out a little before it droops
	local second = points[2]
	local k = math.min(dt * 9, 0.5)
	second[1] += (ax + ox * length - second[1]) * k
	second[2] += (ay + oy * length - second[2]) * k
	second[3] += (az + oz * length - second[3]) * k
	for i = 2, #points do
		local a, b = points[i - 1], points[i]
		local dx, dy, dz = b[1] - a[1], b[2] - a[2], b[3] - a[3]
		local d = math.sqrt(dx * dx + dy * dy + dz * dz)
		if d > 1e-6 then
			local s = length / d
			b[1], b[2], b[3] = a[1] + dx * s, a[2] + dy * s, a[3] + dz * s
		end
		b[2] = math.max(b[2], floor)
	end
end

return GoreMath

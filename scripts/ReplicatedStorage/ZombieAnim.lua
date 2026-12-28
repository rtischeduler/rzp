local Anim = {}

local ATTACKS = {
	swipe = {
		{ 0, 0.3, -0.1, -0.9, 0.2, -0.3, -0.9, 0, 0, 0, 0, 0, 0 },
		{ 0.34, 0.6, 0.85, 0.35, 0.3, -0.2, -0.9, -0.18, -0.55, 0.14, 0, -0.15, 0 },
		{ 0.5, 0.25, 0.6, -0.75, 0.35, -0.45, -0.7, 0.2, 0.1, 0, 0.08, 0.1, 5 },
		{ 0.64, -0.55, -0.45, -0.7, 0.55, -0.55, -0.2, 0.46, 0.6, -0.14, 0.2, 0.25, 2 },
		{ 1.05, -0.35, -0.8, -0.4, 0.25, -0.65, -0.55, 0.15, 0.2, -0.05, 0.06, 0.05, 0 },
	},
	hook = {
		{ 0, 0.4, -0.1, -0.9, 0.2, -0.3, -0.9, 0, 0, 0, 0, 0, 0 },
		{ 0.3, 0.95, 0.15, 0.5, -0.1, -0.1, -1, -0.05, -0.75, 0.08, 0.1, -0.05, 0 },
		{ 0.46, 0.85, 0.15, -0.6, 0.3, -0.35, -0.6, 0.15, -0.1, 0, 0.14, 0.05, 4 },
		{ 0.62, -0.8, 0.05, -0.65, 0.7, -0.35, 0.25, 0.28, 0.8, -0.12, 0.1, 0.1, 1.5 },
		{ 1, -0.4, -0.55, -0.6, 0.3, -0.6, -0.4, 0.1, 0.25, -0.04, 0.04, 0, 0 },
	},
	backhand = {
		{ 0, 0.1, -0.2, -0.9, 0.2, -0.3, -0.9, 0, 0, 0, 0, 0, 0 },
		{ 0.3, -0.85, 0.3, -0.45, 0.25, -0.5, -0.7, 0.1, 0.65, -0.1, 0.08, 0.1, 0 },
		{ 0.48, 0.1, 0.35, -0.95, 0.4, -0.55, -0.4, 0.18, 0.05, 0, 0.1, 0, 4.5 },
		{ 0.64, 1, 0.3, 0.05, -0.1, -0.6, -0.7, 0.12, -0.6, 0.14, 0.05, -0.1, 1 },
		{ 0.98, 0.55, -0.5, -0.4, 0.1, -0.55, -0.8, 0.08, -0.15, 0.04, 0, 0, 0 },
	},
	slam = {
		{ 0, 0.2, 0, -1, 0.2, -0.1, -1, 0, 0, 0, 0, 0, 0 },
		{ 0.46, 0.25, 0.95, 0.3, 0.4, 0.85, 0.45, -0.32, -0.1, 0.05, -0.08, -0.25, 0 },
		{ 0.62, 0.05, 0.45, -0.95, 0.15, 0.6, -0.8, 0.22, 0.05, 0, 0.1, 0.1, 5.5 },
		{ 0.76, -0.05, -0.75, -0.65, 0, -0.65, -0.75, 0.65, 0.08, -0.04, 0.36, 0.4, 2 },
		{ 1.3, 0.15, -0.8, -0.5, 0.2, -0.85, -0.4, 0.3, 0, 0, 0.14, 0.1, 0 },
	},
	grab = {
		{ 0, 0.3, -0.1, -0.9, 0.3, -0.2, -0.9, 0, 0, 0, 0, 0, 0 },
		{ 0.32, 0.85, 0.25, -0.4, 0.75, 0.05, -0.5, -0.14, -0.12, 0.08, 0.18, -0.2, 0 },
		{ 0.54, 0.1, 0.15, -1, 0.15, -0.05, -1, 0.4, 0.08, -0.04, 0.12, 0.25, 7 },
		{ 0.74, -0.35, -0.1, -0.9, -0.25, -0.3, -0.9, 0.45, -0.2, 0.1, 0.16, 0.55, 2 },
		{ 0.94, -0.15, -0.45, -0.75, -0.3, -0.2, -0.9, 0.2, 0.22, -0.1, 0.1, 0.3, -1.5 },
		{ 1.25, 0.2, -0.55, -0.75, 0.2, -0.6, -0.7, 0.08, 0, 0, 0, 0, 0 },
	},
	bite = {
		{ 0, 0.2, -0.2, -0.9, 0.2, -0.2, -0.9, 0, 0, 0, 0, 0, 0 },
		{ 0.3, 0.5, 0.05, -0.8, 0.45, -0.1, -0.85, -0.24, -0.25, 0.18, 0.05, -0.55, 0 },
		{ 0.47, 0, -0.2, -1, 0.05, -0.3, -1, 0.55, 0.18, -0.2, 0.2, 0.65, 6.5 },
		{ 0.62, 0.45, -0.55, -0.55, 0.1, -0.45, -0.85, 0.34, -0.15, 0.22, 0.18, 0.2, 0 },
		{ 0.76, 0.2, -0.45, -0.8, 0.4, -0.6, -0.55, 0.5, 0.2, -0.16, 0.18, 0.55, 1 },
		{ 1.15, 0.1, -0.7, -0.6, 0.1, -0.7, -0.6, 0.12, 0, 0, 0.02, 0, 0 },
	},
	flurry = {
		{ 0, 0.3, 0, -0.9, 0.3, -0.1, -0.9, 0, 0, 0, 0, 0, 0 },
		{ 0.24, 0.55, 0.75, -0.15, 0.3, -0.2, -0.9, -0.08, -0.45, 0.1, 0.02, -0.1, 0 },
		{ 0.44, -0.45, -0.4, -0.75, 0.6, 0.75, -0.1, 0.3, 0.5, -0.12, 0.12, 0.15, 4 },
		{ 0.66, -0.2, -0.65, -0.55, -0.45, -0.4, -0.75, 0.38, -0.5, 0.12, 0.18, 0.2, 3.5 },
		{ 0.86, 0.6, 0.6, -0.25, 0, -0.75, -0.55, 0.12, -0.25, 0.04, 0.08, 0, 0 },
		{ 1.04, -0.35, -0.35, -0.85, 0.3, -0.5, -0.65, 0.36, 0.45, -0.1, 0.14, 0.2, 3 },
		{ 1.4, 0.1, -0.7, -0.6, 0.2, -0.7, -0.6, 0.1, 0, 0, 0.02, 0, 0 },
	},
}

local NAMES = { "swipe", "hook", "backhand", "slam", "grab", "bite", "flurry" }
local STYLES = { "reach", "hang", "lopsided", "claw", "wide" }

Anim.names = NAMES
Anim.styles = STYLES

local function between(rand: () -> number, a: number, b: number): number
	return a + (b - a) * rand()
end

function Anim.style(rand: () -> number): string
	return STYLES[math.min(math.floor(rand() * #STYLES) + 1, #STYLES)]
end

function Anim.pick(rand: () -> number, last: string?)
	local choices = {}
	for _, name in NAMES do
		if name ~= last then
			table.insert(choices, name)
		end
	end
	local name = choices[math.min(math.floor(rand() * #choices) + 1, #choices)]
	local speed = between(rand, 0.82, 1.22)
	local jitter = {}
	for i = 1, 6 do
		jitter[i] = between(rand, -0.18, 0.18)
	end
	local keys = ATTACKS[name]
	return {
		name = name,
		side = if rand() < 0.5 then -1 else 1,
		speed = speed,
		power = between(rand, 0.75, 1.2),
		jitter = jitter,
		time = 0,
		duration = keys[#keys][1] / speed,
	}
end

local function smooth(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

local function slope(keys, i: number, column: number): number
	if i <= 1 or i >= #keys then
		return 0
	end
	return (keys[i + 1][column] - keys[i - 1][column]) / (keys[i + 1][1] - keys[i - 1][1])
end

local function curve(keys, at: number, column: number): number
	local i = 1
	while i < #keys - 1 and at > keys[i + 1][1] do
		i += 1
	end
	local a, b = keys[i], keys[i + 1]
	local span = b[1] - a[1]
	local u = math.clamp((at - a[1]) / span, 0, 1)
	local u2, u3 = u * u, u * u * u
	return (2 * u3 - 3 * u2 + 1) * a[column] + (u3 - 2 * u2 + u) * span * slope(keys, i, column)
		+ (-2 * u3 + 3 * u2) * b[column] + (u3 - u2) * span * slope(keys, i + 1, column)
end

function Anim.sample(attack, time: number)
	local keys = ATTACKS[attack.name]
	local at = time * attack.speed
	local late = math.max(at - 0.05, 0)
	local j, power = attack.jitter, attack.power
	return {
		a = { curve(keys, at, 2) + j[1], curve(keys, at, 3) + j[2], curve(keys, at, 4) + j[3] },
		b = { curve(keys, late, 5) + j[4], curve(keys, late, 6) + j[5], curve(keys, late, 7) + j[6] },
		lean = curve(keys, at, 8) * power,
		twist = curve(keys, at, 9) * power,
		roll = curve(keys, at, 10) * power,
		crouch = curve(keys, at, 11) * power,
		nod = curve(keys, at, 12) * power,
		lunge = curve(keys, at, 13) * power,
		weight = smooth(time / 0.2) * smooth((attack.duration - time) / 0.3),
	}
end

function Anim.carry(style: string, side: number, lead: number, cycle: number, clock: number, seed: number, running: boolean)
	local offset = seed + side * 3.7
	local nx = math.noise(clock * 0.9, offset, 0.3)
	local ny = math.noise(clock * 1.1, offset, 7.9)
	local nz = math.noise(clock * 0.7, offset, 13.1)
	local step = math.sin(cycle + side * 1.3 + seed)
	local x, y, z = side * 0.06, -0.12, -1
	if running then
		local pump = math.sin(cycle + (if side > 0 then 0 else math.pi) + nz)
		if style == "reach" or (style == "lopsided" and side == lead) then
			x, y, z = side * 0.1, -0.05 + pump * 0.3, -1
		elseif style == "claw" then
			x, y, z = side * 0.45, 0.15 + pump * 0.35, -0.75 + pump * 0.3
		elseif style == "wide" then
			x, y, z = side * 0.75, -0.35 + pump * 0.25, pump * 0.55 - 0.1
		else
			x, y, z = side * 0.14, -0.65, pump * 0.95 - 0.15
		end
	elseif style == "hang" then
		x, y, z = side * 0.12, -1, step * 0.3 - 0.1
	elseif style == "lopsided" then
		if side == lead then
			y, z = 0.05 + step * 0.14, -1
		else
			x, y, z = side * 0.2, -1, step * 0.22 + 0.05
		end
	elseif style == "claw" then
		x, y, z = side * 0.42, -0.2 + step * 0.22, -0.8
	elseif style == "wide" then
		x, y, z = side * 0.7, -0.6 + step * 0.16, -0.4 + step * 0.2
	else
		y, z = (if side == lead then -0.02 else -0.28) + step * 0.12, -1
	end
	return x + nx * 0.3, y + ny * 0.35, z + nz * 0.25
end

return Anim

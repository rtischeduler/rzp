local RunService = game:GetService("RunService")

local WeaponFeel = {}

local NONE = { "knife", "bowie", "_bk", "blade", "betty", "grenade", "sticky", "morphine", "crossbow", "m2flame", "deathbarrel" }

local CLASSES = {
	{ { "db", "trench", "sawnoff" }, { push = 0.13, lean = 0.26, climb = 0.03, shake = 0.34 } },
	{ { "ptrs", "karscope", "panzer" }, { push = 0.14, lean = 0.22, climb = 0.034, shake = 0.4 } },
	{ { "kar", "spring", "357" }, { push = 0.1, lean = 0.2, climb = 0.024, shake = 0.28 } },
	{ { "browning", "v_mg", "v_bar", "v_fg", "deathmachine" }, { push = 0.07, lean = 0.075, climb = 0.012, shake = 0.2 } },
	{ { "colt", "biatch", "snuff" }, { push = 0.065, lean = 0.18, climb = 0.012, shake = 0.14 } },
	{ { "mp40", "mp5k", "thomp", "ppsh", "type" }, { push = 0.05, lean = 0.065, climb = 0.009, shake = 0.12 } },
}
local RIFLE = { push = 0.075, lean = 0.11, climb = 0.014, shake = 0.2 }

local TILT = {
	reloadGun = -0.055,
	reloadHold = -0.04,
	reloadLeftMin = 0.03,
	reloadLeftRange = 0.045,
	reloadDip = -0.03,
	reloadLift = 0.014,
	reloadSway = 0.012,
	shake = 0.05,
	pitchShake = 0.03,
	yawShake = 0.018,
	tremorRoll = 0.003,
	tremorPitch = 0.0035,
	tremorYaw = 0.0035,
	fireKick = 0.011,
}

local random = Random.new()

local function profileFor(name: string)
	for _, word in NONE do
		if string.find(name, word, 1, true) then
			return nil
		end
	end
	for _, class in CLASSES do
		for _, word in class[1] do
			if string.find(name, word, 1, true) then
				return class[2]
			end
		end
	end
	return RIFLE
end

local function spring(frequency: number, damping: number)
	return { x = 0, v = 0, frequency = frequency, k = frequency * frequency, c = 2 * damping * frequency }
end

local function bump(s, amount: number)
	s.v += amount * s.frequency * 1.4
end

local function advance(s, dt: number)
	local n = math.max(1, math.ceil(dt * 240))
	local h = dt / n
	for _ = 1, n do
		s.v += (-s.k * s.x - s.c * s.v) * h
		s.x += s.v * h
	end
end

local back, lean, rise, twist, side = spring(24, 0.55), spring(17, 0.55), spring(19, 0.6), spring(21, 0.4), spring(18, 0.5)
local rollSpring, pitchSpring, yawSpring = spring(20, 0.4), spring(22, 0.4), spring(18, 0.45)
local all = { back, lean, rise, twist, side, rollSpring, pitchSpring, yawSpring }

local time, trauma, kick, climb = 0, 0, 0, 0
local seed = random:NextNumber(0, 100)
local tracks, events = {}, {}
local hand = nil
local applied = CFrame.identity

local function smooth(t: number): number
	return t * t * (3 - 2 * t)
end

local function sample(keys, t: number): number
	if t <= keys[1][1] then
		return keys[1][2]
	end
	for i = 2, #keys do
		local t1, v1 = keys[i][1], keys[i][2]
		if t <= t1 then
			local t0, v0 = keys[i - 1][1], keys[i - 1][2]
			return v0 + (v1 - v0) * smooth((t - t0) / math.max(t1 - t0, 1e-4))
		end
	end
	return keys[#keys][2]
end

local function track(axis: string, duration: number, keys)
	for _, key in keys do
		key[1] *= duration
	end
	table.insert(tracks, { axis = axis, duration = duration, age = 0, keys = keys })
end

local function schedule(delay: number, event)
	event.at = time + delay
	table.insert(events, event)
end

local function cancelReload()
	table.clear(tracks)
	table.clear(events)
	hand = nil
end

function WeaponFeel.reset()
	cancelReload()
	trauma, kick, climb = 0, 0, 0
	for _, s in all do
		s.x, s.v = 0, 0
	end
end

function WeaponFeel.fire(weapon)
	cancelReload()
	local profile = profileFor(weapon.name)
	if not profile then
		return
	end
	local strength = random:NextNumber(0.85, 1.15)
	local lateral = if random:NextNumber() < 0.5 then -1 else 1
	bump(back, profile.push * strength * 1.3)
	bump(lean, profile.lean * strength * 1.3)
	bump(rise, profile.push * 0.22 * strength)
	bump(twist, profile.lean * 0.4 * lateral)
	bump(side, profile.push * 0.12 * lateral)
	bump(pitchSpring, profile.climb * 0.7)
	bump(yawSpring, profile.climb * 0.25 * lateral)
	climb += profile.climb * strength
	kick += (random:NextNumber() - 0.5) * TILT.fireKick
	trauma = math.max(trauma, profile.shake)
end

function WeaponFeel.reload(duration: number, empty: boolean?)
	cancelReload()
	local total = math.max(0.5, duration)
	local left = TILT.reloadLeftMin + random:NextNumber() * TILT.reloadLeftRange
	local late = 0.6 + random:NextNumber() * 0.08
	local way = if random:NextNumber() < 0.5 then -1 else 1
	local scale = 0.85 + random:NextNumber() * 0.3
	local dip, lift, sway = TILT.reloadDip, TILT.reloadLift, TILT.reloadSway
	hand = { age = 0, duration = total }
	track("roll", total, { { 0, 0 }, { 0.2, TILT.reloadGun }, { 0.45, TILT.reloadHold }, { late, left }, { 0.86, left * 0.35 }, { 1, 0 } })
	track("pitch", total, {
		{ 0, 0 }, { 0.14, dip * 0.7 * scale }, { 0.32, dip * scale }, { 0.5, lift * scale },
		{ 0.64, dip * 0.4 * scale }, { 0.78, lift * 0.5 * scale }, { 1, 0 },
	})
	track("yaw", total, {
		{ 0, 0 }, { 0.2, way * sway }, { 0.46, -way * sway * 0.7 }, { 0.66, way * sway * 0.5 }, { 0.86, 0 }, { 1, 0 },
	})
	schedule(total * 0.3, { trauma = 0.2, pitch = -0.012 * scale, roll = way * 0.004 })
	schedule(total * 0.62, { trauma = 0.4, pitch = -0.02 * scale, yaw = way * 0.008, roll = -way * 0.005 })
	if empty then
		schedule(total * 0.88, { trauma = 0.35, pitch = -0.014 * scale, roll = way * 0.004 })
	else
		schedule(total * 0.88, { trauma = 0.22, pitch = -0.008 * scale })
	end
end

function WeaponFeel.gun(cf: CFrame): CFrame
	local pivot = CFrame.new(0.12, -0.18, -0.35)
	return cf
		* CFrame.new(side.x, rise.x, math.clamp(back.x, -0.04, 0.17))
		* pivot
		* CFrame.fromOrientation(math.clamp(lean.x, -0.08, 0.42), twist.x * 0.3, twist.x)
		* pivot:Inverse()
end

local function noise(t: number): number
	return math.sin(t * 41 + seed) * 0.5 + math.sin(t * 27.3 + seed * 1.7) * 0.32 + math.sin(t * 63 + seed * 0.6) * 0.18
end

local function tremor(phase: number): number
	local t = time + seed
	return math.sin(t * 7.3 + phase) * 0.5 + math.sin(t * 12.1 + phase * 1.9) * 0.3 + math.sin(t * 17.7 + phase * 0.7) * 0.2
end

local function offset(dt: number): CFrame
	time += dt
	local sum = { roll = 0, pitch = 0, yaw = 0 }
	for i = #tracks, 1, -1 do
		local t = tracks[i]
		t.age += dt
		sum[t.axis] += sample(t.keys, math.min(t.age, t.duration))
		if t.age >= t.duration then
			table.remove(tracks, i)
		end
	end
	for i = #events, 1, -1 do
		local event = events[i]
		if time >= event.at then
			trauma = math.max(trauma, event.trauma or 0)
			bump(rollSpring, event.roll or 0)
			bump(pitchSpring, event.pitch or 0)
			bump(yawSpring, event.yaw or 0)
			table.remove(events, i)
		end
	end
	local shiver = 0
	if hand then
		hand.age += dt
		shiver = math.sin(math.pi * math.clamp(hand.age / hand.duration, 0, 1))
		if hand.age >= hand.duration then
			hand = nil
		end
	end
	for _, s in all do
		advance(s, dt)
	end
	kick *= math.exp(-dt * 14)
	trauma = math.max(0, trauma - dt * 1.9)
	local shake = trauma * trauma
	return CFrame.fromOrientation(
		sum.pitch + pitchSpring.x + noise(time + 11.3) * TILT.pitchShake * shake + tremor(2.1) * TILT.tremorPitch * shiver,
		sum.yaw + yawSpring.x + noise(time + 23.7) * TILT.yawShake * shake + tremor(4.2) * TILT.tremorYaw * shiver,
		sum.roll + kick + rollSpring.x + noise(time) * TILT.shake * shake + tremor(0) * TILT.tremorRoll * shiver
	)
end

RunService:BindToRenderStep("WeaponFeelRestore", Enum.RenderPriority.Camera.Value - 1, function(dt)
	local camera = workspace.CurrentCamera
	local amount = climb * (1 - math.exp(-math.min(dt, 0.1) * 22))
	climb -= amount
	local pitch = camera.CFrame:ToOrientation()
	amount = math.min(amount, math.max(0, math.rad(78) - pitch))
	camera.CFrame = camera.CFrame * applied:Inverse() * CFrame.Angles(amount, 0, 0)
	applied = CFrame.identity
end)

RunService:BindToRenderStep("WeaponFeelApply", Enum.RenderPriority.Camera.Value + 1, function(dt)
	local camera = workspace.CurrentCamera
	applied = offset(math.clamp(dt, 0, 0.1))
	camera.CFrame = camera.CFrame * applied
end)

return WeaponFeel

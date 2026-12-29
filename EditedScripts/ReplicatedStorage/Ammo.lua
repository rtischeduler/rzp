local Ammo = {}

Ammo.MaxGrenades = 4
Ammo.StartGrenades = 2
Ammo.Kills = 10
Ammo.Duration = 20

local SIZES = {
	v_colt = { 8, 32 }, v_357 = { 6, 80 }, v_bar = { 20, 140 }, v_browning = { 125, 375 }, v_fg = { 32, 192 },
	v_mp40 = { 32, 192 }, v_mp5k = { 30, 120 }, v_mg = { 75, 525 }, v_ppsh = { 71, 355 }, v_ptrs = { 5, 60 },
	v_stg = { 30, 180 }, v_type = { 30, 180 }, v_thomp = { 20, 200 }, v_deathmachine = { 999, 0 },
	v_m2flame = { 100, 100 }, v_biatch_right = { 6, 40 }, v_kar = { 5, 50 }, v_karscope = { 5, 50 },
	v_spring = { 5, 50 }, v_m1 = { 8, 128 }, v_m1a1 = { 15, 120 }, v_gewehr = { 10, 120 }, v_db = { 2, 60 },
	v_sawnoff = { 2, 60 }, v_snuff_right = { 2, 60 }, v_trench = { 6, 60 }, v_panzer = { 1, 20 },
	v_crossbow = { 1, 30 }, v_m16 = { 30, 180 },
}

local NAMES = {
	v_357 = ".357 MAGNUM", v_bar = "BAR", v_betty = "BOUNCING BETTY", v_biatch_right = "BIATCH",
	v_bk = "BALLISTIC KNIFE", v_bowie = "BOWIE KNIFE", v_blade_bowie = "BOWIE KNIFE", v_blade_knife = "KNIFE",
	v_browning = "BROWNING M1919", v_colt = "COLT M1911", v_crossbow = "CROSSBOW", v_db = "DOUBLE BARREL",
	v_deathbarrel = "DEATH MACHINE", v_deathmachine = "DEATH MACHINE", v_fg = "FG 42", v_gewehr = "GEWEHR 43",
	v_kar = "KAR98K", v_karscope = "SCOPED KAR98K", v_knife = "KNIFE", v_m1 = "M1 GARAND",
	v_m16 = "M16A1", v_m16_b = "M16A1", v_m16_gl = "M203", v_m1a1 = "M1A1 CARBINE",
	v_m2flame = "M2 FLAMETHROWER", v_mg = "MG42", v_morphine = "MORPHINE", v_mp40 = "MP40", v_mp5k = "MP5K",
	v_panzer = "PANZERSCHRECK", v_ppsh = "PPSH-41", v_ptrs = "PTRS-41", v_sawnoff = "SAWED-OFF",
	v_snuff_right = "SNUFF BOX", v_spring = "SPRINGFIELD", v_sticky = "STICKY GRENADE", v_stg = "STG-44",
	v_thomp = "THOMPSON", v_trench = "TRENCH GUN", v_type = "TYPE 100",
}

local states = {}

Ammo.grenades = Ammo.StartGrenades
Ammo.charge = 0
Ammo.active = false

function Ammo.title(name: string): string
	return NAMES[name] or string.upper((string.gsub(string.gsub(name, "^v_", ""), "_", " ")))
end

function Ammo.get(name: string, dual: boolean?)
	local size = SIZES[name]
	if not size then
		return nil
	end
	local state = states[name]
	if not state then
		state = {
			size = size[1], max = size[2] * (if dual then 2 else 1), reserve = size[2] * (if dual then 2 else 1),
			right = size[1], left = if dual then size[1] else nil,
		}
		states[name] = state
	end
	return state
end

function Ammo.take(state, side: string): boolean
	if Ammo.active then
		return true
	end
	if state[side] <= 0 then
		return false
	end
	if state.size < 999 then
		state[side] -= 1
	end
	return true
end

function Ammo.empty(state): boolean
	return not Ammo.active and state.right <= 0 and (state.left == nil or state.left <= 0)
end

function Ammo.canReload(state): boolean
	return state.reserve > 0 and (state.right < state.size or (state.left ~= nil and state.left < state.size))
end

function Ammo.reload(state)
	for _, side in { "right", "left" } do
		if state[side] then
			local moved = math.min(state.size - state[side], state.reserve)
			state[side] += moved
			state.reserve -= moved
		end
	end
end

function Ammo.fill(state)
	state.right = state.size
	if state.left then
		state.left = state.size
	end
end

function Ammo.throw(): boolean
	if Ammo.active then
		return true
	end
	if Ammo.grenades <= 0 then
		return false
	end
	Ammo.grenades -= 1
	return true
end

function Ammo.kill()
	if not Ammo.active then
		Ammo.charge = math.min(Ammo.charge + 1 / Ammo.Kills, 1)
	end
end

function Ammo.step(dt: number)
	if Ammo.active then
		Ammo.charge = math.max(Ammo.charge - dt / Ammo.Duration, 0)
		Ammo.active = Ammo.charge > 0
	end
end

function Ammo.ability(): boolean
	if Ammo.active or Ammo.charge < 0.999 then
		return false
	end
	Ammo.charge = 1
	Ammo.active = true
	for _, state in states do
		Ammo.fill(state)
	end
	return true
end

function Ammo.reset()
	table.clear(states)
	Ammo.grenades = Ammo.StartGrenades
	Ammo.charge = 0
	Ammo.active = false
end

return Ammo

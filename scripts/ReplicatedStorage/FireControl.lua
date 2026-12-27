-- Trigger behaviour from NZ:P (nzp-team/quakec): fire types, delays and burst counts.
-- Pure logic, no Roblox APIs. step() returns true on each frame a shot leaves the gun.
local FireControl = {}

-- seconds between shots while the trigger is held
local AUTO = {
	v_thomp = 0.085, v_bar = 0.17, v_browning = 0.104, v_fg = 0.075, v_mp40 = 0.12, v_mp5k = 0.085,
	v_mg = 0.065, v_ppsh = 0.05, v_ptrs = 0.8, v_stg = 0.11, v_type = 0.09, v_deathmachine = 0.05,
	v_m2flame = 0.1, -- NZ:P ticks damage every 0.02; slower here so the effects do not pile up
}
-- one shot (or one burst) per pull
local SEMI = {
	v_colt = 0.1, v_biatch_right = 0.225, v_357 = 0.4, v_kar = 0.3, v_karscope = 0.3, v_spring = 0.33,
	v_m1 = 0.275, v_m1a1 = 0.22, v_gewehr = 0.2, v_db = 0.5, v_sawnoff = 0.283, v_snuff_right = 0.283,
	v_trench = 0.283, v_panzer = 0.331, v_crossbow = 0.33, v_m16 = 0.09,
}
local BURST = { v_m16 = 3 }
local OTHER = 0.4 -- knives, grenades and anything else

function FireControl.new()
	return { nextShot = 0, burst = 0, latched = false }
end

function FireControl.delay(name: string): number
	return AUTO[name] or SEMI[name] or OTHER
end

-- drop any burst in progress (weapon change, reload)
function FireControl.cancel(state, readyAt: number?)
	state.burst = 0
	if readyAt then
		state.nextShot = readyAt
	end
end

function FireControl.step(state, name: string, held: boolean, now: number, dt: number): boolean
	if not held then
		state.latched = false
	end
	local wants = state.burst > 0 or (held and (AUTO[name] ~= nil or not state.latched))
	if not wants or now < state.nextShot then
		return false
	end
	if state.burst > 0 then
		state.burst -= 1
	else
		state.burst = (BURST[name] or 1) - 1
	end
	state.latched = held
	-- schedule from the due time, not the frame time, so the fire rate does not depend on frame rate
	local due = if now - state.nextShot <= dt then state.nextShot else now
	state.nextShot = due + FireControl.delay(name)
	return true
end

return FireControl

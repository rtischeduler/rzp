-- Aim-down-sights offsets from nzp-team/quakec (GetWeaponADSOfs, source/shared/weapon_stats.qc)
local AimData = {}

local OFFSETS = {
	v_colt = { -3479.2, 1050, -4000 }, v_kar = { -5495.9, 3006.9, -6000 }, v_spring = { -5295.9, 3206.9, -5000 },
	v_karscope = { -5286, 706.1, -1500 }, v_thomp = { -6200.3, 3407.6, -800 }, v_trench = { -5527.1, 2580.3, -250 },
	v_m2flame = { -9006.5, 2779.2, 9900 }, v_357 = { -8306.5, 1079.2, -6750 }, v_mg = { -6843.7, 3509.2, -6000 },
	v_db = { -5801.7, 2612.1, 1250 }, v_sawnoff = { -5801.7, 2612.1, 1250 }, v_m1a1 = { -5387.8, 3250.9, -4500 },
	v_bar = { -3903.3, 2564.5, 0 }, v_fg = { -11798, 1800, -12000 }, v_gewehr = { -5150, 5200, -2990 },
	v_ppsh = { -7500, 3000, -500 }, v_mp40 = { -11400, 6500, -1000 }, v_mp5k = { -10400, 5500, -8000 },
	v_type = { -400, -200, 0 }, v_m16 = { -6100, 200, -1700 }, v_stg = { -9834, 2920, -17000 },
	v_m1 = { -7700, 2200, -4500 }, v_browning = { -8000, 3020, -6500 }, v_ptrs = { -7200, 906.9, -6500 },
	v_panzer = { -7679.2, 2900, -20000 },
}

-- offset in studs, camera space; nil when the weapon has no sights (knife, grenade, akimbo)
function AimData.offset(name: string, scale: number): (number?, number?, number?)
	local o = OFFSETS[name]
	if not o then
		return nil, nil, nil
	end
	return o[1] / 1000 * scale, o[2] / 1000 * scale, -o[3] / 1000 * scale
end

function AimData.fov(name: string): number
	return if name == "v_karscope" or name == "v_ptrs" then 30 else 52
end

return AimData

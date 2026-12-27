-- Pure logic for the joystick and camera bob (unit tested)
local MoveMath = {}

MoveMath.DeadZone = 0.12
MoveMath.SprintDrag = 1.6 -- joystick radii the finger must be dragged up to sprint

-- dx, dy: finger offset from the stick centre in pixels (y grows downward)
function MoveMath.stick(dx: number, dy: number, radius: number): (number, number, boolean)
	local length = math.sqrt(dx * dx + dy * dy)
	if length < radius * MoveMath.DeadZone then
		return 0, 0, false
	end
	local scale = math.min(length / radius, 1) / length
	local sprint = -dy >= radius * MoveMath.SprintDrag and math.abs(dx) < -dy * 0.7
	return dx * scale, dy * scale, sprint
end

-- phase advances pi per footstep; run is 0 (walking) to 1 (sprinting)
-- returns side and up offsets in studs, then pitch and roll in radians
function MoveMath.bob(phase: number, run: number): (number, number, number, number)
	-- smooth curves only: the small second harmonic gives each footfall some weight without a sharp corner
	local step = -math.cos(2 * phase) - 0.2 * math.cos(4 * phase)
	local sway = math.sin(phase)
	return sway * (0.065 + 0.075 * run),
		step * (0.065 + 0.065 * run),
		step * math.rad(0.45 + 0.65 * run),
		-sway * math.rad(0.55 + 0.75 * run)
end

MoveMath.StrafeRoll = math.rad(2.5)

-- camera roll for sideways speed (positive is rightward); negative roll tips the view to the right
function MoveMath.strafe(sideSpeed: number, fullSpeed: number): number
	return -math.max(-1, math.min(1, sideSpeed / fullSpeed)) * MoveMath.StrafeRoll
end

return MoveMath

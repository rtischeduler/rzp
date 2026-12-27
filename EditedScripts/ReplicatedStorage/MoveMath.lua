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
	local step = math.abs(math.sin(phase))
	local sway = math.sin(phase)
	return sway * (0.04 + 0.05 * run),
		(step - 0.64) * (0.11 + 0.11 * run),
		(step - 0.64) * math.rad(0.35 + 0.65 * run),
		-sway * math.rad(0.3 + 0.6 * run)
end

return MoveMath

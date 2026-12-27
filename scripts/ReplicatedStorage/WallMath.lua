-- Pure logic for wall leaning and gun retraction (unit tested)
local WallMath = {}

WallMath.Offsets = { 0.75, 1, 1.25, 1.5, 1.75, 2, 2.25 }

-- reach(side, offset): can the head get there; open(side, offset): is the view clear from there
function WallMath.choose(current: number, reach, open): (number, number)
	local function find(side: number): number?
		for _, offset in WallMath.Offsets do
			if not reach(side, offset) then
				return nil
			end
			if open(side, offset) then
				return offset
			end
		end
		return nil
	end
	if current ~= 0 then
		local kept = find(current) -- stay on the same side while it still works
		if kept then
			return current, kept
		end
	end
	local right, left = find(1), find(-1)
	if right and (not left or right <= left) then
		return 1, right
	elseif left then
		return -1, left
	end
	return 0, 0
end

-- smallest amount in 0..1 that fits, or 1 when nothing does
function WallMath.retract(fits): number
	for i = 0, 32 do
		if fits(i / 32) then
			return i / 32
		end
	end
	return 1
end

return WallMath

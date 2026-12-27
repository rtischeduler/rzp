-- Pure logic for wall leaning (unit tested)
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

-- facing: flat look dotted with the direction into the wall; stillOpen: the leaned spot sees past it
function WallMath.keep(facing: number, stillOpen: boolean): boolean
	return stillOpen and facing > -0.2 -- turning your back on the wall lets go
end

return WallMath

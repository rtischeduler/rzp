local G = require("../scripts/ReplicatedStorage/GoreMath")

assert(not G.hard(34, 1) and G.hard(100, 1) and G.hard(22, 8))
assert(G.pierce(34, 1) == 1 and G.pierce(100, 1) == 3 and G.pierce(250, 1) == 5 and G.pierce(22, 8) == 1)
local hurt = {}
assert(G.wound(hurt, "upperArmL", 100), "one rifle round takes an arm")
assert(not G.wound(hurt, "thighR", 70) and G.wound(hurt, "thighR", 70))
assert(G.cut(-1, 1) == 0.2 and G.cut(1, 1) == 0.8 and G.cut(0, 1) == 0.5)
for _, roll in { 0, 0.5, 0.999 } do
	local d = G.death(function() return roll end, 1)
	assert(d.time > 0.3 and d.time < 0.5 and d.knock >= 3.5 and d.knock <= 6 and math.abs(d.pitch) > 1.2)
end
local points = {}
for i = 1, 4 do
	points[i] = { 0, 5, 0, 0, 5, 0 }
end
for _ = 1, 180 do
	G.strand(points, 0, 5, 0, 1, 0, 0, 0.2, 1 / 60, 0, 0)
end
for i = 2, 4 do
	local a, b = points[i - 1], points[i]
	local d = math.sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2)
	assert(math.abs(d - 0.2) < 1e-6 and b[2] == b[2])
end
assert(points[4][2] < 4.8, "flesh hangs below its root")
for _, size in { { 1, 0.5, 28 }, { 0.5, 0.5, 16 } } do
	local corners = 0
	for j = 0, size[3] - 1 do
		local x, z = G.box(j, size[3], size[1], size[2])
		local onX, onZ = math.abs(math.abs(x) - size[1]) < 1e-9, math.abs(math.abs(z) - size[2]) < 1e-9
		assert((onX or onZ) and math.abs(x) <= size[1] + 1e-9 and math.abs(z) <= size[2] + 1e-9)
		if onX and onZ then
			corners += 1
		end
	end
	assert(corners == 4, "sharp R6 corners")
end
print("gore ok")

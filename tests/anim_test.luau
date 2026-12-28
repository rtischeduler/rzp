local A = require("../scripts/ReplicatedStorage/ZombieAnim")

local seed = 1
local function rand(): number
	seed = (seed * 16807) % 2147483647
	return seed / 2147483647
end
local last, seen = nil, {}
for _ = 1, 200 do
	local attack = A.pick(rand, last)
	assert(attack.name ~= last and attack.duration > 0.6 and attack.duration < 2)
	last, seen[attack.name] = attack.name, true
	for t = 0, attack.duration, attack.duration / 20 do
		local s = A.sample(attack, t)
		assert(s.weight >= 0 and s.weight <= 1 and math.abs(s.lean) < 1.2 and math.abs(s.twist) < 1.3)
		for i = 1, 3 do
			assert(math.abs(s.a[i]) < 1.6 and math.abs(s.b[i]) < 1.6)
		end
	end
	assert(A.sample(attack, 0).weight == 0 and A.sample(attack, attack.duration).weight == 0)
end
for _, name in A.names do
	assert(seen[name], name)
end
for _, style in A.styles do
	for _, running in { false, true } do
		local x, y, z = A.carry(style, 1, -1, 2, 3, 4, running)
		assert(x == x and y == y and z == z)
	end
end
print("anim ok")

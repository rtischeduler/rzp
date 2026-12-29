local Ammo = require("../scripts/ReplicatedStorage/Ammo")

local colt = Ammo.get("v_colt")
assert(colt.right == 8 and colt.reserve == 32)
assert(Ammo.take(colt, "right") and colt.right == 7)
Ammo.reload(colt)
assert(colt.right == 8 and colt.reserve == 31)
assert(Ammo.throw() and Ammo.throw() and not Ammo.throw())
assert(Ammo.charge == 0 and not Ammo.ability())
for _ = 1, Ammo.Kills - 1 do
	Ammo.kill()
end
assert(not Ammo.ability())
Ammo.kill()
colt.right = 0
assert(Ammo.ability() and colt.right == 8 and not Ammo.ability())
for _ = 1, 100 do
	assert(Ammo.take(colt, "right"))
end
assert(colt.right == 8 and colt.reserve == 31 and Ammo.throw())
Ammo.step(Ammo.Duration / 2)
Ammo.kill()
assert(Ammo.active and math.abs(Ammo.charge - 0.5) < 1e-6)
Ammo.step(Ammo.Duration)
assert(not Ammo.active and Ammo.charge == 0 and not Ammo.throw())
assert(Ammo.take(colt, "right") and colt.right == 7)
local dual = Ammo.get("v_snuff_right", true)
assert(dual.left == 2 and dual.reserve == 120)
assert(Ammo.get("v_knife") == nil)
assert(Ammo.title("v_colt") == "COLT M1911")
print("ammo ok")

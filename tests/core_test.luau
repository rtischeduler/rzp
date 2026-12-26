local Core = require("../EditedScripts/ReplicatedStorage/Raytracer/Core")
local function near(a, b) assert(math.abs(a - b) < 1e-3, `{a} ~= {b}`) end
near(Core.linearToSrgb(Core.srgbToLinear(0.5)), 0.5)
near(Core.schlick(0.04, 1), 0.04)
near(Core.schlick(0.04, 0), 1)
near(Core.f0FromIor(1.5), 0.04)
near(Core.smithG1(1, 0.5), 1)
near(Core.ggxCosTheta(0, 0.5), 1)
assert(Core.aces(0) == 0 and Core.aces(100) == 1)
print("core ok")
-- overlay blended over the reference pixel must give the target pixel
for _, case in { { 0.5, 0.6, 0.7, 0.2, 0.3, 0.3 }, { 0.3, 0.3, 0.3, 0.8, 0.5, 0.3 }, { 0.9, 0.1, 0.5, 0.4, 0.6, 0.5 } } do
	local r, g, b, a = Core.overlay(table.unpack(case))
	near(case[1] * (1 - a) + r * a, case[4])
	near(case[2] * (1 - a) + g * a, case[5])
	near(case[3] * (1 - a) + b * a, case[6])
end
local _, _, _, a = Core.overlay(0.4, 0.4, 0.4, 0.4, 0.4, 0.4)
assert(a == 0, "unchanged pixels must stay transparent")
print("overlay ok")

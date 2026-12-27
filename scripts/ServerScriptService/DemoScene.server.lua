-- Showcase objects for the raytracer. Delete this script if you use your own map.
if workspace:FindFirstChild("RaytraceDemo") then
	return
end

local model = Instance.new("Model")
model.Name = "RaytraceDemo"

local function part(name, size, position, color, material, extra)
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.Position = position
	p.Color = color
	p.Material = material
	for key, value in extra or {} do
		p[key] = value
	end
	p.Parent = model
	return p
end

local ball = { Shape = Enum.PartType.Ball }
local S = Enum.Material.SmoothPlastic

part("Floor", Vector3.new(48, 1, 40), Vector3.new(0, 0.6, -36), Color3.fromRGB(255, 255, 255), Enum.Material.WoodPlanks)
part("RedWall", Vector3.new(1, 14, 28), Vector3.new(-20, 8, -38), Color3.fromRGB(255, 225, 215), Enum.Material.Brick)
part("GreenWall", Vector3.new(1, 14, 28), Vector3.new(20, 8, -38), Color3.fromRGB(45, 160, 60), Enum.Material.Concrete)
part("BackWall", Vector3.new(41, 14, 1), Vector3.new(0, 8, -52.5), Color3.fromRGB(235, 232, 226), Enum.Material.Plaster)
part("Mirror", Vector3.new(7, 7, 7), Vector3.new(-9, 4.6, -40), Color3.fromRGB(240, 240, 240), Enum.Material.Metal, ball)
	:SetAttribute("Roughness", 0.02)
part("Glass", Vector3.new(6, 6, 6), Vector3.new(0, 4.3, -32), Color3.fromRGB(235, 248, 255), Enum.Material.Glass, ball)
	.Transparency = 0.95
part("Gold", Vector3.new(6, 6, 6), Vector3.new(9, 4.1, -40), Color3.fromRGB(255, 200, 90), Enum.Material.Metal, ball)
part("Plastic", Vector3.new(4, 4, 4), Vector3.new(-4, 3.1, -44), Color3.fromRGB(40, 90, 220), S)
part("Lamp", Vector3.new(8, 0.5, 2), Vector3.new(6, 9, -50), Color3.fromRGB(255, 214, 160), Enum.Material.Neon)

model.Parent = workspace

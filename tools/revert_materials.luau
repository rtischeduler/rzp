-- One-off: removes the rzp_ materials from the place and restores what was changed with them.
-- Usage: lune run tools/revert_materials <current> <original> <out>
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")

local game = roblox.deserializePlace(fs.readFile(process.args[1]))
local original = roblox.deserializePlace(fs.readFile(process.args[2]))
local service = game:GetService("MaterialService")

for _, base in { "Concrete", "Plaster", "Brick", "WoodPlanks", "Wood", "Metal", "CorrodedMetal", "Cobblestone", "Asphalt", "Ground" } do
	local variant = service:FindFirstChild("rzp_" .. base)
	if variant then
		variant:Destroy()
	end
	if service[base .. "Name"] == "rzp_" .. base then
		service[base .. "Name"] = base
	end
end

local plate = game:GetService("Workspace"):FindFirstChild("Baseplate")
local old = original:GetService("Workspace"):FindFirstChild("Baseplate")
if plate and old and plate.Material == roblox.Enum.Material.Ground then
	plate.Material = old.Material
	plate.Color = old.Color
	for _, child in old:GetChildren() do
		if child:IsA("Texture") then
			child:Clone().Parent = plate
		end
	end
end

local demo = game:GetService("ServerScriptService"):FindFirstChild("DemoScene")
local oldDemo = original:GetService("ServerScriptService"):FindFirstChild("DemoScene")
if demo and oldDemo and string.find(demo.Source, "Enum.Material.Plaster", 1, true) then
	demo.Source = oldDemo.Source
end

fs.writeFile(process.args[3], roblox.serializePlace(game))
print(`variants left: {#service:GetChildren()}, baseplate: {plate and plate.Material.Name}`)

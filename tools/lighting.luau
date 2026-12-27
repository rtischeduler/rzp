-- Writes realistic lighting and an Atmosphere into the place.
-- Usage: lune run tools/lighting <in> <out>
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")

local game = roblox.deserializePlace(fs.readFile(process.args[1]))
local lighting = game:GetService("Lighting")
local rgb = roblox.Color3.fromRGB

lighting.LightingStyle = roblox.Enum.LightingStyle.Realistic
lighting.PrioritizeLightingQuality = true
lighting.GlobalShadows = true
lighting.TimeOfDay = "15:45:00" -- lower afternoon sun, longer shadows
lighting.GeographicLatitude = 35
lighting.Brightness = 3
lighting.ExposureCompensation = 0
lighting.ShadowSoftness = 0.15
lighting.EnvironmentDiffuseScale = 1
lighting.EnvironmentSpecularScale = 1
lighting.Ambient = rgb(25, 25, 28)
lighting.OutdoorAmbient = rgb(100, 108, 122) -- cool sky fill in the shade

local atmosphere = lighting:FindFirstChildOfClass("Atmosphere")
if not atmosphere then
	atmosphere = roblox.Instance.new("Atmosphere")
	atmosphere.Parent = lighting
end
atmosphere.Density = 0.3
atmosphere.Offset = 0.25
atmosphere.Color = rgb(199, 201, 204)
atmosphere.Decay = rgb(106, 112, 125)
atmosphere.Glare = 0.2
atmosphere.Haze = 1.5

fs.writeFile(process.args[2], roblox.serializePlace(game))
print("lighting written")

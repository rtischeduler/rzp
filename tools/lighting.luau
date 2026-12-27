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
lighting.TimeOfDay = "13:00:00"
lighting.GeographicLatitude = 35
lighting.Brightness = 2
lighting.ExposureCompensation = -0.1
lighting.ShadowSoftness = 0.15
lighting.EnvironmentDiffuseScale = 0.6
lighting.EnvironmentSpecularScale = 0.5
lighting.Ambient = rgb(78, 80, 84)
lighting.OutdoorAmbient = rgb(92, 95, 102)
lighting.ColorShift_Top = rgb(48, 36, 10)

local function effect(class)
	local found = lighting:FindFirstChildOfClass(class)
	if not found then
		found = roblox.Instance.new(class)
		found.Parent = lighting
	end
	return found
end

local atmosphere = effect("Atmosphere")
atmosphere.Density = 0.36
atmosphere.Offset = 0
atmosphere.Color = rgb(92, 100, 110)
atmosphere.Decay = rgb(40, 45, 52)
atmosphere.Glare = 0
atmosphere.Haze = 2

local grade = effect("ColorCorrectionEffect")
grade.Saturation = -0.28
grade.Contrast = 0.05
grade.Brightness = 0
grade.TintColor = rgb(246, 250, 255)

local bloom = effect("BloomEffect")
bloom.Intensity = 0.35
bloom.Size = 24
bloom.Threshold = 1.2

local rays = lighting:FindFirstChildOfClass("SunRaysEffect")
if rays then
	rays.Enabled = false
end

fs.writeFile(process.args[2], roblox.serializePlace(game))
print("lighting written")

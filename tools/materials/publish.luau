-- Uploads the PBR textures (once each; ids cached in assets.json) and writes them into the place
-- as MaterialService overrides. Usage: lune run tools/materials/publish <in.rbxl> <out.rbxl>
local fs = require("@lune/fs")
local net = require("@lune/net")
local process = require("@lune/process")
local serde = require("@lune/serde")
local task = require("@lune/task")
local roblox = require("@lune/roblox")

local DIR = "tools/materials"
local API = process.env.ROBLOX_API_BASE or "https://apis.roblox.com"
local key = assert(process.env.ROBLOX_API_KEY, "ROBLOX_API_KEY missing")
local placePath, outPath = process.args[1], process.args[2]
local DEMO_BEFORE = "74589e5fe4fe008d19502d1396a04e6f9b37ef102023e95ce96ffaedf5ed8118"

-- file name, base material, studs per tile, pattern
local MATERIALS = {
	{ "concrete", "Concrete", 10, "Organic" },
	{ "plaster", "Plaster", 10, "Organic" },
	{ "brick", "Brick", 4.5, "Regular" },
	{ "woodplanks", "WoodPlanks", 8, "Regular" },
	{ "wood", "Wood", 4, "Regular" },
	{ "metal", "Metal", 6, "Regular" },
	{ "corrodedmetal", "CorrodedMetal", 10, "Organic" },
	{ "cobblestone", "Cobblestone", 8, "Organic" },
	{ "asphalt", "Asphalt", 8, "Organic" },
	{ "ground", "Ground", 12, "Organic" },
}
local MAPS = { { "color", "ColorMap" }, { "normal", "NormalMap" }, { "roughness", "RoughnessMap" }, { "metalness", "MetalnessMap" } }

local function call(path, options)
	for attempt = 1, 6 do
		local request = table.clone(options or {})
		request.url = API .. path
		request.headers = table.clone(request.headers or {})
		request.headers["x-api-key"] = key
		local response = net.request(request)
		if response.ok then
			return serde.decode("json", response.body)
		end
		-- only retry rate limits (and server errors on reads), so an upload is never sent twice
		local retry = response.statusCode == 429 or (request.method ~= "POST" and response.statusCode >= 500)
		assert(retry and attempt < 6, `{request.method or "GET"} {path} -> {response.statusCode} {response.body}`)
		task.wait(attempt * 10)
	end
	error("unreachable")
end

local cachePath = DIR .. "/assets.json"
local cache = if fs.isFile(cachePath) then serde.decode("json", fs.readFile(cachePath)) else {}
local creator

local function upload(file)
	local data = fs.readFile(`{DIR}/textures/{file}`)
	local hash = serde.hash("sha256", data)
	local entry = cache[file]
	if entry and entry.hash == hash and entry.id then
		return entry.id
	end
	local operation
	if entry and entry.hash == hash and entry.operation then
		operation = { path = entry.operation }
	else
		if not creator then
			local info = call(`/cloud/v2/universes/{process.env.UNIVERSE_ID}`)
			creator = if info.user then { userId = string.match(info.user, "%d+") } else { groupId = string.match(info.group, "%d+") }
		end
		local boundary = "rzpmaterial7f3a"
		local metadata = serde.encode("json", {
			assetType = "Image",
			displayName = "rzp " .. string.gsub(file, "%.png$", ""),
			description = "Procedural PBR texture for rzp",
			creationContext = { creator = creator },
		})
		local body = table.concat({
			"--" .. boundary,
			'Content-Disposition: form-data; name="request"',
			"",
			metadata,
			"--" .. boundary,
			`Content-Disposition: form-data; name="fileContent"; filename="{file}"`,
			"Content-Type: image/png",
			"",
			data,
			"--" .. boundary .. "--",
			"",
		}, "\r\n")
		operation = call("/assets/v1/assets", {
			method = "POST",
			headers = { ["content-type"] = "multipart/form-data; boundary=" .. boundary },
			body = body,
		})
		cache[file] = { hash = hash, operation = operation.path }
		fs.writeFile(cachePath, serde.encode("json", cache, true))
	end
	for _ = 1, 60 do
		if operation.done then
			break
		end
		task.wait(3)
		operation = call("/assets/v1/" .. operation.path)
	end
	assert(operation.done and operation.response and operation.response.assetId, `{file}: ` .. serde.encode("json", operation))
	cache[file] = { hash = hash, id = tostring(operation.response.assetId) }
	fs.writeFile(cachePath, serde.encode("json", cache, true))
	print(`uploaded {file} -> {cache[file].id}`)
	return cache[file].id
end

local game = roblox.deserializePlace(fs.readFile(placePath))
local service = game:GetService("MaterialService")

for _, material in MATERIALS do
	local file, base, studs, pattern = table.unpack(material)
	local name = "rzp_" .. base
	local variant = service:FindFirstChild(name)
	if not variant then
		variant = roblox.Instance.new("MaterialVariant")
		variant.Name = name
		variant.Parent = service
	end
	variant.BaseMaterial = roblox.Enum.Material[base]
	variant.StudsPerTile = studs
	variant.MaterialPattern = roblox.Enum.MaterialPattern[pattern]
	for _, map in MAPS do
		local png = `{file}_{map[1]}.png`
		if fs.isFile(`{DIR}/textures/{png}`) then
			variant[map[2]] = "rbxassetid://" .. upload(png)
		end
	end
	service[base .. "Name"] = name
end
service.Use2022MaterialsXml = true

-- realistic lighting style (scripts cannot set it at run time)
game:GetService("Lighting").LightingStyle = roblox.Enum.LightingStyle.Realistic

-- the template baseplate becomes bare ground, without its stud grid texture
local baseplate = game:GetService("Workspace"):FindFirstChild("Baseplate")
if baseplate and baseplate.Material == roblox.Enum.Material.Plastic then
	baseplate.Material = roblox.Enum.Material.Ground
	baseplate.Color = roblox.Color3.fromRGB(215, 210, 200)
	for _, child in baseplate:GetChildren() do
		if child:IsA("Texture") then
			child:Destroy()
		end
	end
end

-- update the demo scene, unless it was edited in Studio since the last sync
local demo = game:GetService("ServerScriptService"):FindFirstChild("DemoScene")
if demo and serde.hash("sha256", demo.Source) == DEMO_BEFORE then
	demo.Source = fs.readFile("scripts/ServerScriptService/DemoScene.server.lua")
	print("updated DemoScene")
else
	print("DemoScene left as it is")
end

fs.writeFile(outPath, roblox.serializePlace(game))
print(`wrote {outPath}`)

local fs = require("@lune/fs")
local net = require("@lune/net")
local process = require("@lune/process")
local serde = require("@lune/serde")
local task = require("@lune/task")
local roblox = require("@lune/roblox")

local key = process.env.ROBLOX_API_KEY
local universe = process.env.UNIVERSE_ID
local name = process.env.MESH_NAME

local function call(url, options)
	options = options or {}
	options.url = url
	options.headers = options.headers or {}
	options.headers["x-api-key"] = key
	local response = net.request(options)
	assert(response.ok, `{options.method or "GET"} {url} -> {response.statusCode} {response.body}`)
	return serde.decode("json", response.body)
end

local info = call(`https://apis.roblox.com/cloud/v2/universes/{universe}`)
local creator = if info.user then { userId = string.match(info.user, "%d+") } else { groupId = string.match(info.group, "%d+") }

local boundary = "rzpupload7f3a"
local metadata = serde.encode("json", {
	assetType = "Model",
	displayName = `rzp {name}`,
	description = if name == "zombies" then "Original zombie character parts." else "View model parts. Based on NZ:P assets, CC BY-SA 4.0.",
	creationContext = { creator = creator },
})
local body = table.concat({
	"--" .. boundary,
	'Content-Disposition: form-data; name="request"',
	"",
	metadata,
	"--" .. boundary,
	`Content-Disposition: form-data; name="fileContent"; filename="{name}.glb"`,
	"Content-Type: model/gltf-binary",
	"",
	fs.readFile(`tools/upload/{name}.glb`),
	"--" .. boundary .. "--",
	"",
}, "\r\n")

local operation = call("https://apis.roblox.com/assets/v1/assets", {
	method = "POST",
	headers = { ["content-type"] = "multipart/form-data; boundary=" .. boundary },
	body = body,
})
for _ = 1, 60 do
	if operation.done then
		break
	end
	task.wait(5)
	operation = call("https://apis.roblox.com/assets/v1/" .. operation.path)
end
assert(operation.done and operation.response, "upload did not finish: " .. serde.encode("json", operation))
local assetId = operation.response.assetId

local location
for _ = 1, 12 do
	local ok, delivery = pcall(call, `https://apis.roblox.com/asset-delivery-api/v1/assetId/{assetId}`)
	if ok and delivery.location then
		location = delivery.location
		break
	end
	task.wait(10)
end
assert(location, `could not download asset {assetId}`)
local response = net.request({ url = location })
local data = response.body
if string.sub(data, 1, 2) == "\31\139" then
	data = serde.decompress("gzip", data)
end

local meshes = {}
for _, root in roblox.deserializeModel(data) do
	local all = root:GetDescendants()
	table.insert(all, root)
	for _, item in all do
		if item:IsA("MeshPart") then
			local ok, id = pcall(function()
				return item.MeshId
			end)
			if not ok or id == "" then
				id = item.MeshContent.Uri
			end
			local texture = ""
			pcall(function()
				texture = item.TextureID
			end)
			local surface = item:FindFirstChildOfClass("SurfaceAppearance")
			if texture == "" and surface then
				pcall(function()
					texture = surface.ColorMap
				end)
				if texture == "" then
					pcall(function()
						texture = surface.ColorMapContent.Uri
					end)
				end
			end
			table.insert(meshes, {
				texture = texture,
				name = item.Name,
				id = id,
				size = { item.Size.X, item.Size.Y, item.Size.Z },
				cframe = { item.CFrame:GetComponents() },
			})
		end
	end
end
fs.writeFile(`tools/upload/result_{name}.json`, serde.encode("json", meshes))
print(`uploaded asset {assetId} with {#meshes} meshes`)

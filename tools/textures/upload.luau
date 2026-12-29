local fs = require("@lune/fs")
local net = require("@lune/net")
local process = require("@lune/process")
local serde = require("@lune/serde")
local task = require("@lune/task")
local roblox = require("@lune/roblox")

local key = process.env.ROBLOX_API_KEY
local universe = process.env.UNIVERSE_ID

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

local path = "tools/textures/result.json"
local result = if fs.isFile(path) then serde.decode("json", fs.readFile(path)) else {}

local function upload(name: string): string
	local boundary = "rzptexture91c2"
	local metadata = serde.encode("json", {
		assetType = "Decal",
		displayName = `rzp {name}`,
		description = "Weapon surface texture.",
		creationContext = { creator = creator },
	})
	local body = table.concat({
		"--" .. boundary,
		'Content-Disposition: form-data; name="request"',
		"",
		metadata,
		"--" .. boundary,
		`Content-Disposition: form-data; name="fileContent"; filename="{name}.png"`,
		"Content-Type: image/png",
		"",
		fs.readFile(`tools/textures/{name}.png`),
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
		task.wait(3)
		operation = call("https://apis.roblox.com/assets/v1/" .. operation.path)
	end
	assert(operation.done and operation.response, "upload did not finish: " .. serde.encode("json", operation))
	local decal = operation.response.assetId
	for _ = 1, 18 do
		local ok, delivery = pcall(call, `https://apis.roblox.com/asset-delivery-api/v1/assetId/{decal}`)
		if ok and delivery.location then
			local data = net.request({ url = delivery.location }).body
			if string.sub(data, 1, 2) == "\31\139" then
				data = serde.decompress("gzip", data)
			end
			for _, root in roblox.deserializeModel(data) do
				local all = root:GetDescendants()
				table.insert(all, root)
				for _, item in all do
					if item:IsA("Decal") then
						local read, texture = pcall(function()
							return item.Texture
						end)
						if not read or texture == "" then
							texture = item.TextureContent.Uri
						end
						return "rbxassetid://" .. assert(string.match(texture, "%d+$"), texture)
					end
				end
			end
		end
		task.wait(10)
	end
	error(`no image id for decal {decal}`)
end

for _, name in { "steel_color", "steel_rough", "steel_metal", "wood_color", "wood_rough", "wood_metal" } do
	if not result[name] then
		result[name] = upload(name)
		fs.writeFile(path, serde.encode("json", result, true))
		print(name, result[name])
	end
end

local AssetService = game:GetService("AssetService")

local Meshes = require(game:GetService("ReplicatedStorage"):WaitForChild("ZombieMeshes"))

local BONES = {
	abdomen = { "abdomen" }, chest = { "chest" }, skull = { "head" }, helmet = { "head" },
	upperArm = { "upperArmL", "upperArmR" }, foreArm = { "foreArmL", "foreArmR" }, hand = { "handL", "handR" },
	thigh = { "thighL", "thighR" }, shin = { "shinL", "shinR" }, boot = { "footL", "footR" },
}

local Model = {}
Model.looks = 3

local templates = {}

local function finish(part: BasePart, bone: string)
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = true
	part:SetAttribute("Bone", bone)
end

local function build(index: number)
	local pieces = {}
	for name, bones in BONES do
		local info = Meshes[`z{index}_{name}`]
		if not info then
			continue
		end
		local source = AssetService:CreateMeshPartAsync(Content.fromUri(info.mesh))
		source.Name = name
		source.Size = Vector3.new(table.unpack(info.size))
		source.TextureContent = Content.fromUri(info.texture)
		source.Color = Color3.new(1, 1, 1)
		source.Material = Enum.Material.SmoothPlastic
		local offset = CFrame.new(table.unpack(info.center)) * CFrame.new(0, 0, 0, table.unpack(info.rot))
		for _, bone in bones do
			local part = source:Clone()
			finish(part, bone)
			table.insert(pieces, { part = part, bone = bone, offset = offset })
		end
	end
	for _, x in { -0.17, 0.17 } do
		local eye = Instance.new("Part")
		eye.Name = "eye"
		eye.Shape = Enum.PartType.Ball
		eye.Size = Vector3.one * 0.09
		eye.Color = Color3.fromRGB(214, 236, 140)
		eye.Material = Enum.Material.Neon
		eye.CastShadow = false
		finish(eye, "head")
		table.insert(pieces, { part = eye, bone = "head", offset = CFrame.new(x, 0.63, -0.335) })
	end
	return pieces
end

function Model.load()
	for index = 1, Model.looks do
		for attempt = 1, 5 do
			local ok, result = pcall(build, index)
			if ok then
				templates[index] = result
				break
			end
			warn("[Zombies] meshes unavailable: " .. tostring(result))
			task.wait(attempt * 2)
		end
	end
	return next(templates) ~= nil
end

function Model.create()
	local ready = {}
	for index in templates do
		table.insert(ready, index)
	end
	local model = Instance.new("Model")
	model.Name = "Zombie"
	local pieces = {}
	for _, piece in templates[ready[math.random(#ready)]] do
		local part = piece.part:Clone()
		part.Parent = model
		table.insert(pieces, { part = part, bone = piece.bone, offset = piece.offset })
	end
	return model, pieces
end

return Model

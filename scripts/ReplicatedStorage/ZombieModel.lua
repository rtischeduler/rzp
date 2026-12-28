local COLOR = Color3.fromRGB(163, 162, 165)

local PIECES = {
	{ name = "head", bone = "head", size = Vector3.new(1.2, 1.2, 1.2), offset = CFrame.new(0, 0.6, 0) },
	{ name = "torso", bone = "chest", size = Vector3.new(2, 2, 1), offset = CFrame.new(0, 1, 0) },
	{ name = "upperArmL", bone = "upperArmL", size = Vector3.new(1, 2, 1), offset = CFrame.new(0, 0.5, 0) },
	{ name = "upperArmR", bone = "upperArmR", size = Vector3.new(1, 2, 1), offset = CFrame.new(0, 0.5, 0) },
	{ name = "thighL", bone = "thighL", size = Vector3.new(1, 2, 1), offset = CFrame.new(0, 1, 0) },
	{ name = "thighR", bone = "thighR", size = Vector3.new(1, 2, 1), offset = CFrame.new(0, 1, 0) },
}

local Model = {}

function Model.create()
	local model = Instance.new("Model")
	model.Name = "Zombie"
	local pieces = {}
	for _, info in PIECES do
		local part = Instance.new("Part")
		part.Name = info.name
		part.Size = info.size
		part.Color = COLOR
		part.Material = Enum.Material.Plastic
		part.TopSurface, part.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
		part.Anchored, part.CanCollide, part.CanTouch, part.CanQuery = true, false, false, true
		part:SetAttribute("Bone", info.bone)
		if info.bone == "head" then
			local mesh = Instance.new("SpecialMesh")
			mesh.MeshType = Enum.MeshType.Head
			mesh.Scale = Vector3.one * 1.05
			mesh.Parent = part
			local face = Instance.new("Decal")
			face.Name = "face"
			face.Texture = "rbxasset://textures/face.png"
			face.Parent = part
		end
		part.Parent = model
		table.insert(pieces, { part = part, bone = info.bone, offset = info.offset })
	end
	return model, pieces
end

return Model

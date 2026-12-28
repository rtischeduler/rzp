--!native
local Players = game:GetService("Players")
local AssetService = game:GetService("AssetService")

local LENGTH = 48
local WIDTH = 11
local TIP = 8
local CHECK = 0.5
local SUPPORT_OFFSET = Vector3.new(1.5, -3.5, 0)

local SIDES = { { "right", "Right Arm", 1 }, { "left", "Left Arm", -1 } }
local KEEP = { "DataModelMesh", "SurfaceAppearance", "Decal" }
local FACES = {
	{ 1, 3, 7 }, { 1, 7, 5 }, { 0, 4, 6 }, { 0, 6, 2 },
	{ 2, 6, 7 }, { 2, 7, 3 }, { 0, 1, 5 }, { 0, 5, 4 },
	{ 4, 5, 7 }, { 4, 7, 6 }, { 0, 2, 3 }, { 0, 3, 1 },
}

local Arms = {}

local function surface(): { any }
	local indices = buffer.create(#FACES * 6)
	for t, face in FACES do
		for c, v in face do
			buffer.writeu16(indices, (t - 1) * 6 + (c - 1) * 2, v)
		end
	end
	return {
		current = table.create(8, Vector3.zero),
		count = 8,
		triangles = #FACES,
		indices = indices,
		uvs = buffer.create(#FACES * 12),
		skin = { w = 1, h = 1, pixels = buffer.create(4) },
	}
end

local function paint(arm, color: Color3)
	local pixels = arm.surface.skin.pixels
	buffer.writeu8(pixels, 0, math.floor(color.R * 255 + 0.5))
	buffer.writeu8(pixels, 1, math.floor(color.G * 255 + 0.5))
	buffer.writeu8(pixels, 2, math.floor(color.B * 255 + 0.5))
	buffer.writeu8(pixels, 3, 255)
end

local function look(character: Model): { any }
	local shirt = character:FindFirstChildOfClass("Shirt")
	local values = { character, shirt or false, shirt and shirt.ShirtTemplate or false, shirt and shirt.Color3 or false }
	for _, side in SIDES do
		local limb = character:FindFirstChild(side[2])
		table.insert(values, limb or false)
		table.insert(values, limb and limb.Color or false)
		table.insert(values, limb and #limb:GetChildren() or false)
	end
	return values
end

local function same(a: { any }?, b: { any }): boolean
	if not a or #a ~= #b then
		return false
	end
	for i, value in b do
		if a[i] ~= value then
			return false
		end
	end
	return true
end

local function copyLimb(limb: BasePart, size: Vector3): BasePart?
	local archivable = limb.Archivable
	limb.Archivable = true
	local part = limb:Clone()
	limb.Archivable = archivable
	if not part then
		return nil
	end
	for _, child in part:GetChildren() do
		local keep = false
		for _, class in KEEP do
			keep = keep or child:IsA(class)
		end
		if not keep then
			child:Destroy()
		end
	end
	local mesh = part:FindFirstChildOfClass("SpecialMesh")
	if mesh and mesh.MeshType == Enum.MeshType.FileMesh then
		mesh.Scale *= size / part.Size
	end
	part.Size = size
	part.Anchored, part.CanCollide, part.CanQuery, part.CanTouch, part.Massless = true, false, false, false, true
	part.CastShadow = false
	part.Transparency = 0
	part.LocalTransparencyModifier = 0
	return part
end

local Set = {}
Set.__index = Set

local function clear(self)
	if self.model then
		self.model:Destroy()
		self.model = nil
	end
	for _, arm in self.arms do
		arm.part = nil
	end
end

local function build(self, character: Model)
	clear(self)
	local model = Instance.new("Model")
	model.Name = "ViewArms"
	local humanoid = Instance.new("Humanoid")
	humanoid.RigType = Enum.HumanoidRigType.R6
	humanoid.RequiresNeck = false
	humanoid.BreakJointsOnDeath = false
	humanoid.EvaluateStateMachine = false
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.Parent = model
	local size = Vector3.new(WIDTH, LENGTH, WIDTH) * self.girth
	for _, arm in self.arms do
		local limb = character:FindFirstChild(arm.limb)
		if limb and limb:IsA("BasePart") then
			local part = copyLimb(limb, size)
			if part then
				part.Parent = model
				arm.part = part
				paint(arm, limb.Color)
			end
		end
	end
	local shirt = character:FindFirstChildOfClass("Shirt")
	if shirt then
		shirt:Clone().Parent = model
	end
	self.model = model
end

local function refresh(self)
	local now = os.clock()
	if now < self.nextCheck then
		return
	end
	self.nextCheck = now + CHECK
	local character = Players.LocalPlayer.Character
	if not character then
		return
	end
	local seen = look(character)
	if same(self.seen, seen) and self.model and self.model.Parent then
		return
	end
	self.seen = seen
	build(self, character)
end

local function place(arm, frame: number, following: number, token: any, blend: number, ratio: number)
	local frames = arm.frames
	local i = math.floor(frame)
	local a = frames[math.clamp(i + 1, 1, #frames)]
	local b = frames[math.clamp((if following >= 0 then following else i) + 1, 1, #frames)]
	local t = frame - i
	local hand = CFrame.new(table.unpack(a, 1, 7)):Lerp(CFrame.new(table.unpack(b, 1, 7)), t)
	local elbow = Vector3.new(table.unpack(a, 29, 31)):Lerp(Vector3.new(table.unpack(b, 29, 31)), t)
	if token and token ~= arm.token then
		arm.token, arm.fromHand, arm.fromElbow = token, arm.lastHand, arm.lastElbow
	end
	if blend < 1 and arm.fromHand then
		hand, elbow = arm.fromHand:Lerp(hand, blend), arm.fromElbow:Lerp(elbow, blend)
	end
	arm.lastHand, arm.lastElbow = hand, elbow
	local along = (hand.Position - elbow).Unit
	local back = (hand.ZVector - along * along:Dot(hand.ZVector)).Unit
	local middle = hand.Position + along * ((TIP - LENGTH / 2) * ratio)
	arm.cframe = CFrame.fromMatrix(middle + arm.offset * ratio, back * arm.sign, -along)
end

function Set:Step(origin: CFrame, parent: Instance, frame: number, following: number, token: any, blend: number)
	refresh(self)
	for _, arm in self.arms do
		place(arm, frame, following, token, blend, self.girth / self.scale)
		if arm.part then
			arm.part.CFrame = origin * (arm.cframe.Rotation + arm.cframe.Position * self.scale)
		end
	end
	if self.model then
		self.model.Parent = parent
	end
end

function Set:Surfaces(): { any }
	local list = {}
	local half = Vector3.new(WIDTH, LENGTH, WIDTH) / 2 * (self.girth / self.scale)
	for _, arm in self.arms do
		if arm.part and arm.cframe then
			for v = 0, 7 do
				arm.surface.current[v] = arm.cframe * Vector3.new(
					if bit32.band(v, 1) == 0 then -half.X else half.X,
					if bit32.band(v, 2) == 0 then -half.Y else half.Y,
					if bit32.band(v, 4) == 0 then -half.Z else half.Z
				)
			end
			table.insert(list, arm.surface)
		end
	end
	return list
end

function Set:Destroy()
	clear(self)
	table.clear(self.arms)
end

function Arms.grip(name: string)
	local module = script:WaitForChild("Hands"):FindFirstChild(name)
	return module and require(module)
end

function Arms.new(name: string, scale: number, girth: number?)
	local grip = Arms.grip(name)
	if not grip then
		return nil
	end
	local self = setmetatable({ arms = {}, scale = scale, girth = girth or scale, nextCheck = 0 }, Set)
	for _, side in SIDES do
		local entry = grip[side[1]]
		if entry then
			table.insert(self.arms, {
				frames = entry.frames,
				limb = side[2],
				sign = side[3],
				offset = if side[1] == "left" and grip.right then SUPPORT_OFFSET else Vector3.zero,
				surface = surface(),
			})
		end
	end
	return self
end

return Arms

local Gore = require(game:GetService("ReplicatedStorage"):WaitForChild("Gore"))

local Ragdoll = {}

local FREEZE = 4.5
local JOINTS = {
	head = { cone = 45, twist = 40, friction = 35 },
	upperArmL = { cone = 170, twist = 50, friction = 12 },
	upperArmR = { cone = 170, twist = 50, friction = 12 },
	thighL = { cone = 75, twist = 20, friction = 30 },
	thighR = { cone = 75, twist = 20, friction = 30 },
}

local random = Random.new()

local function baseFrame(piece): CFrame
	return piece.part.CFrame * piece.offset:Inverse() * piece.base
end

local function axisFrame(at: Vector3, axis: Vector3): CFrame
	local hint = if math.abs(axis.Y) < 0.9 then Vector3.yAxis else Vector3.zAxis
	return CFrame.fromMatrix(at, axis, hint:Cross(axis).Unit)
end

local function swing(from: Vector3, to: Vector3): CFrame
	local hinge = from:Cross(to)
	local angle = math.acos(math.clamp(from:Dot(to), -1, 1))
	if hinge.Magnitude < 1e-4 then
		if angle < 1 then
			return CFrame.identity
		end
		hinge = axisFrame(Vector3.zero, from).UpVector
	end
	return CFrame.fromAxisAngle(hinge.Unit, angle)
end

local function forbid(a: BasePart, b: BasePart, holder: Instance)
	local none = Instance.new("NoCollisionConstraint")
	none.Part0, none.Part1 = a, b
	none.Parent = holder
end

local function joint(torso, piece, frames, model: Model)
	local info = JOINTS[piece.bone]
	local chest = frames.chest
	local frame = frames[piece.bone]
	local at, rest = frame.Position, -chest.UpVector
	if piece.bone == "head" then
		rest = chest.UpVector
	elseif string.find(piece.bone, "thigh") then
		local side = if piece.bone == "thighL" then -1 else 1
		at = chest.Position + chest.RightVector * side * 0.5
	end
	local upper = axisFrame(at, rest)
	local lower = swing(rest, frame.UpVector) * upper.Rotation + at

	local first = Instance.new("Attachment")
	first.CFrame = torso.part.CFrame:ToObjectSpace(upper)
	first.Parent = torso.part
	local second = Instance.new("Attachment")
	second.CFrame = piece.part.CFrame:ToObjectSpace(lower)
	second.Parent = piece.part

	local socket = Instance.new("BallSocketConstraint")
	socket.Attachment0, socket.Attachment1 = first, second
	socket.LimitsEnabled, socket.TwistLimitsEnabled = true, true
	socket.UpperAngle = info.cone
	socket.TwistLowerAngle, socket.TwistUpperAngle = -info.twist, info.twist
	socket.MaxFrictionTorque = info.friction
	socket.Restitution = 0
	socket.Parent = model

	return {
		{ attachment = first, piece = torso, at = baseFrame(torso):ToObjectSpace(upper) },
		{ attachment = second, piece = piece, at = baseFrame(piece):ToObjectSpace(lower) },
	}
end

function Ragdoll.start(pieces, model: Model, shot, velocity: Vector3, character: Model?)
	local frames, torso = {}, nil
	for _, piece in pieces do
		frames[piece.bone] = piece.part.CFrame * piece.offset:Inverse()
		if piece.bone == "chest" then
			torso = piece
		end
	end

	local doll = { pieces = pieces, anchors = {}, frozen = false }
	for i, piece in pieces do
		local part = piece.part
		part.CustomPhysicalProperties = PhysicalProperties.new(1, 0.7, 0, 1, 1)
		if piece ~= torso then
			for _, anchor in joint(torso, piece, frames, model) do
				table.insert(doll.anchors, anchor)
			end
		end
		for k = i + 1, #pieces do
			forbid(part, pieces[k].part, model)
		end
		if character then
			for _, other in character:GetDescendants() do
				if other:IsA("BasePart") then
					forbid(part, other, model)
				end
			end
		end
	end

	local direction = shot.direction * Vector3.new(1, 0, 1)
	direction = if direction.Magnitude > 1e-3 then direction.Unit else -frames.chest.LookVector
	local carry = velocity * 0.8 + direction * random:NextNumber(3, 7) * shot.force
	local topple = Vector3.yAxis:Cross(direction) * random:NextNumber(2.5, 5)
		+ Vector3.yAxis * random:NextNumber(-4, 4)

	for _, piece in pieces do
		local part = piece.part
		part.Anchored, part.CanCollide = false, true
		local own = carry + Vector3.yAxis * (shot.lift or 0)
		local spin = random:NextUnitVector() * random:NextNumber(0.5, 3)
		if piece == torso then
			own += Vector3.yAxis * random:NextNumber(-8, -2)
			spin = topple
		elseif piece.bone == "head" then
			own += direction * random:NextNumber(1, 4)
		elseif string.find(piece.bone, "thigh") then
			own = velocity * 0.5 - direction * random:NextNumber(0, 4) + random:NextUnitVector() * 2
			if shot.lift then
				own = carry + Vector3.yAxis * shot.lift + random:NextUnitVector() * 6
			end
		else
			own += random:NextUnitVector() * random:NextNumber(2, 7)
		end
		if piece.bone == shot.bone then
			own += shot.direction * random:NextNumber(7, 13)
			spin += Vector3.yAxis:Cross(direction) * random:NextNumber(3, 7)
		end
		part.AssemblyLinearVelocity = own
		part.AssemblyAngularVelocity = spin
	end
	return doll
end

local parts, cframes = {}, {}

function Ragdoll.step(doll, age: number)
	if doll.frozen then
		return
	end
	table.clear(parts)
	table.clear(cframes)
	for _, anchor in doll.anchors do
		local piece = anchor.piece
		anchor.attachment.CFrame = piece.offset:Inverse() * piece.base * anchor.at
	end
	for _, piece in doll.pieces do
		local frame = baseFrame(piece)
		for _, part in piece.visuals do
			table.insert(parts, part)
			table.insert(cframes, frame)
		end
		Gore.wounds(piece, frame, parts, cframes)
	end
	workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	if age > FREEZE then
		doll.frozen = true
		for _, piece in doll.pieces do
			piece.part.Anchored, piece.part.CanCollide = true, false
		end
	end
end

return Ragdoll

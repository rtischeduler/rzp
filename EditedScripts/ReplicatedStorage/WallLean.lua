-- Peeks around wall edges and keeps the view model out of walls (client only)
--   WallLean.apply(dt)           -- each frame, after the camera and WeaponFeel
--   cf = WallLean.guard(weapon, cf, dt)
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local WallMath = require(ReplicatedStorage:WaitForChild("WallMath"))

local ENGAGE = 3 -- studs: how close a wall must be to start leaning
local BEYOND = 4 -- studs of clear view past that wall that count as "open"
local ROLL = math.rad(9)
local BODY_ROLL = math.rad(20)
local HEAD = 0.35 -- room kept between the camera and a side wall
local GAP = 0.05 -- room kept between the gun and a wall
local PIVOT = CFrame.new(0.12, -0.18, -0.35)
local DIRECTIONS = {
	Vector3.new(0, 0, -1), Vector3.new(-1, 0, -1), Vector3.new(1, 0, -1),
	Vector3.new(0, 1, -1), Vector3.new(0, -1, -1),
}

local player = Players.LocalPlayer
local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Exclude
params.RespectCanCollide = true

local WallLean = {}

local side, shift, roll, speed = 0, 0, 0, 0
local delta = CFrame.identity
local retracted = 0

local function cast(origin: Vector3, direction: Vector3): RaycastResult?
	params.FilterDescendantsInstances = { workspace.CurrentCamera, player.Character }
	return workspace:Raycast(origin, direction, params)
end

local function target(eye: CFrame): (number, number)
	local look = eye.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 0.3 then
		return 0, 0
	end
	flat = flat.Unit
	local right = flat:Cross(Vector3.yAxis)
	local hit = cast(eye.Position, flat * ENGAGE)
	if not hit or -flat:Dot(hit.Normal) < 0.45 then
		return 0, 0
	end
	return WallMath.choose(side, function(way, offset)
		return cast(eye.Position, right * way * (offset + HEAD)) == nil
	end, function(way, offset)
		return cast(eye.Position + right * way * offset, flat * (hit.Distance + BEYOND)) == nil
	end)
end

function WallLean.apply(dt: number)
	dt = math.clamp(dt, 0, 1 / 20)
	local camera = workspace.CurrentCamera
	local eye = camera.CFrame
	local way, offset = target(eye)
	side = way
	local goal = 0
	if way ~= 0 then
		goal = way * (offset + 0.3)
	end
	-- critically damped spring: eases out and back without bouncing
	speed += ((goal - shift) * 81 - speed * 18) * dt
	shift += speed * dt

	local right = Vector3.new(eye.RightVector.X, 0, eye.RightVector.Z).Unit
	if shift ~= 0 then -- never push the head through a side wall
		local direction = right * math.sign(shift)
		local hit = cast(eye.Position, direction * (math.abs(shift) + HEAD))
		if hit then
			local most = math.max(0, hit.Distance - HEAD)
			if math.abs(shift) > most then
				shift, speed = math.sign(shift) * most, 0
			end
		end
	end
	local amount = math.clamp(shift / 2, -1, 1)
	roll = -amount * ROLL
	local leaned = (eye + right * shift - Vector3.yAxis * (math.abs(amount) * 0.18)) * CFrame.Angles(0, 0, roll)
	delta = eye:ToObjectSpace(leaned)
	camera.CFrame = leaned
end

-- gun pose for a retraction of 0..1: slides back first, then raises the muzzle
local function retraction(amount: number): CFrame
	local back = math.min(amount / 0.4, 1) * 0.3
	local tilt = math.clamp((amount - 0.25) / 0.75, 0, 1)
	return CFrame.new(0, -0.1 * tilt, back)
		* PIVOT
		* CFrame.fromOrientation(math.rad(80) * tilt, math.rad(22) * tilt, math.rad(12) * tilt)
		* PIVOT:Inverse()
end

local function extremes(weapon): { Vector3 }
	local points, best = {}, table.create(#DIRECTIONS, -math.huge)
	for v = 0, weapon.count - 1 do
		local p = weapon.current[v]
		for i, direction in DIRECTIONS do
			local value = p:Dot(direction)
			if value > best[i] then
				best[i], points[i] = value, p * weapon.scale
			end
		end
	end
	return points
end

function WallLean.guard(weapon, cf: CFrame, dt: number): CFrame
	cf *= CFrame.Angles(0, 0, roll * 0.5)
	local eye = workspace.CurrentCamera.CFrame.Position
	local points = extremes(weapon)
	local planes = {}
	for _, p in points do
		local reach = cf:PointToWorldSpace(p) - eye
		if reach.Magnitude > 0.01 then
			local hit = cast(eye, reach + reach.Unit * GAP)
			if hit then
				table.insert(planes, hit)
			end
		end
	end
	local goal = 0
	if #planes > 0 then
		goal = WallMath.retract(function(amount)
			local posed = cf * retraction(amount)
			for _, p in points do
				local world = posed:PointToWorldSpace(p)
				for _, plane in planes do
					if (world - plane.Position):Dot(plane.Normal) < GAP then
						return false
					end
				end
			end
			return true
		end)
	end
	-- pushes back at once so it cannot clip, eases forward again
	if goal >= retracted then
		retracted = goal
	else
		retracted += (goal - retracted) * (1 - math.exp(-9 * math.min(dt, 0.1)))
	end
	return cf * retraction(retracted)
end

RunService:BindToRenderStep("WallLeanRestore", Enum.RenderPriority.Camera.Value - 2, function()
	local camera = workspace.CurrentCamera
	camera.CFrame *= delta:Inverse()
	delta = CFrame.identity
end)

-- body lean, shown on every player's character
local remote = ReplicatedStorage:WaitForChild("LeanEvent", 10)
local sent, sentAt = 0, 0
local joints = setmetatable({}, { __mode = "k" })

local function bodyJoint(character: Model): (Motor6D?, boolean)
	local upper = character:FindFirstChild("UpperTorso")
	if upper then
		return upper:FindFirstChild("Waist") :: Motor6D?, false
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	return root and root:FindFirstChild("RootJoint") :: Motor6D?, true
end

RunService.PreSimulation:Connect(function(dt)
	local amount = math.clamp(shift / 2, -1, 1)
	if remote and os.clock() - sentAt > 0.1 and (math.abs(amount - sent) > 0.05 or (amount == 0 and sent ~= 0)) then
		sent, sentAt = amount, os.clock()
		remote:FireServer(amount)
	end
	for _, other in Players:GetPlayers() do
		local character = other.Character
		if not character then
			continue
		end
		local joint, r6 = bodyJoint(character)
		if not joint then
			continue
		end
		local state = joints[joint] or { lean = 0, offset = CFrame.identity, written = CFrame.identity }
		joints[joint] = state
		local wanted = if other == player then amount else character:GetAttribute("Lean") or 0
		state.lean += (wanted - state.lean) * (1 - math.exp(-12 * dt))
		local base = joint.Transform
		if base == state.written then -- no animation rewrote it, so take our last lean off
			base *= state.offset:Inverse()
		end
		local angle = -state.lean * BODY_ROLL
		state.offset = if r6 then CFrame.Angles(0, angle, 0) else CFrame.Angles(0, 0, angle)
		joint.Transform = base * state.offset
		state.written = joint.Transform
	end
end)

return WallLean

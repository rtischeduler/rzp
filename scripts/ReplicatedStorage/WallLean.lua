-- Peeks around wall edges (client only)
--   WallLean.apply(dt)           -- each frame, after the camera and WeaponFeel
--   cf = WallLean.gun(cf)
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local WallMath = require(ReplicatedStorage:WaitForChild("WallMath"))

local ENGAGE = 3 -- studs: how close a wall must be to start leaning
local BEYOND = 4 -- studs of clear view past that wall that count as "open"
local ROLL = math.rad(9)
local BODY_ROLL = math.rad(20)
local HEAD = 0.35 -- room kept between the camera and a side wall

local player = Players.LocalPlayer
local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Exclude
params.RespectCanCollide = true

local WallLean = {}

local shift, roll, speed, lean = 0, 0, 0, 0
-- the lean being held: fixed to the wall it started on, not to where the player is looking
local held: { side: number, offset: number, inward: Vector3, axis: Vector3, lost: number }? = nil
local axis = Vector3.xAxis
local delta = CFrame.identity

local function cast(origin: Vector3, direction: Vector3): RaycastResult?
	params.FilterDescendantsInstances = { workspace.CurrentCamera, player.Character }
	return workspace:Raycast(origin, direction, params)
end

local function open(eye: Vector3, inward: Vector3, sideways: Vector3, distance: number): boolean
	return cast(eye + sideways, inward * (distance + BEYOND)) == nil
end

-- starts a lean when the player faces a wall that has an edge within reach
local function engage(eye: CFrame, flat: Vector3)
	local hit = cast(eye.Position, flat * ENGAGE)
	if not hit or -flat:Dot(hit.Normal) < 0.45 then
		return
	end
	local inward = Vector3.new(-hit.Normal.X, 0, -hit.Normal.Z)
	if inward.Magnitude < 0.5 then
		return
	end
	inward = inward.Unit
	local right = inward:Cross(Vector3.yAxis)
	local wall = cast(eye.Position, inward * ENGAGE)
	if not wall then
		return
	end
	local side, offset = WallMath.choose(0, function(way, distance)
		return cast(eye.Position, right * way * (distance + HEAD)) == nil
	end, function(way, distance)
		return open(eye.Position, inward, right * way * distance, wall.Distance)
	end)
	if side ~= 0 then
		held = { side = side, offset = offset + 0.3, inward = inward, axis = right, lost = 0 }
		axis = right
	end
end

-- holds while still behind that wall and past its edge, wherever the player looks around it
local function update(eye: CFrame, dt: number)
	local look = eye.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	flat = if flat.Magnitude > 0.05 then flat.Unit else Vector3.zero
	local current = held
	if not current then
		if flat ~= Vector3.zero then
			engage(eye, flat)
		end
		return
	end
	local wall = cast(eye.Position, current.inward * (ENGAGE + 0.75))
	local keep = wall ~= nil
		and WallMath.keep(
			flat:Dot(current.inward),
			open(eye.Position, current.inward, current.axis * current.side * current.offset, wall.Distance)
		)
	current.lost = if keep then 0 else current.lost + dt
	if current.lost > 0.15 then
		held = nil
	end
end

function WallLean.apply(dt: number)
	dt = math.clamp(dt, 0, 1 / 20)
	local camera = workspace.CurrentCamera
	local eye = camera.CFrame
	update(eye, dt)
	local goal = if held then held.side * held.offset else 0
	-- critically damped spring: eases out and back without bouncing
	speed += ((goal - shift) * 81 - speed * 18) * dt
	shift += speed * dt

	if shift ~= 0 then -- never push the head through a side wall
		local direction = axis * math.sign(shift)
		local hit = cast(eye.Position, direction * (math.abs(shift) + HEAD))
		if hit then
			local most = math.max(0, hit.Distance - HEAD)
			if math.abs(shift) > most then
				shift, speed = math.sign(shift) * most, 0
			end
		end
	end
	-- tilt and body lean follow how sideways the lean is from where the player now looks
	lean = math.clamp(shift / 2 * axis:Dot(eye.RightVector), -1, 1)
	roll = -lean * ROLL
	local leaned = (eye + axis * shift - Vector3.yAxis * (math.min(math.abs(shift) / 2, 1) * 0.18))
		* CFrame.Angles(0, 0, roll)
	delta = eye:ToObjectSpace(leaned)
	camera.CFrame = leaned
end

-- the gun cants a little further than the view while leaned
function WallLean.gun(cf: CFrame): CFrame
	return cf * CFrame.Angles(0, 0, roll * 0.5)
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
	local amount = lean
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

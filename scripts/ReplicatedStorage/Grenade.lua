local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Weapons = require(ReplicatedStorage:WaitForChild("Weapons"))
local WeaponFx = require(ReplicatedStorage:WaitForChild("WeaponFx"))

local SPEED = 62
local LOFT = 16
local GRAVITY = 95
local RADIUS = 0.22
local FUSE = 2
local LIMIT = 7
local COCK = 0.3
local SWING = 0.65
local RELEASE = 0.76
local FINISH = 1.1

local Grenade = {}

local hand, ball = nil, nil
local state = nil
local live = {}
local lowered = 0

local function place(model, frame: CFrame)
	model.body.part.CFrame = frame
end

local function launch(origin: CFrame)
	if not ball then
		return
	end
	local model = ball
	ball = nil
	local character = Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local ignore = { workspace.CurrentCamera }
	if character then
		table.insert(ignore, character)
	end
	local folder = workspace:FindFirstChild("WeaponFx")
	if folder then
		table.insert(ignore, folder)
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	params.RespectCanCollide = true

	local eye = origin.Position
	local from = (origin * CFrame.new(0.35, -0.1, -1.4)).Position
	local blocked = workspace:Spherecast(eye, RADIUS, from - eye, params)
	if blocked then
		from = eye + (from - eye).Unit * math.max(blocked.Distance - 0.05, 0)
	end
	local active = Weapons.active
	model:Step(0, CFrame.new(from), folder)
	Weapons.active = active
	table.insert(live, {
		model = model, position = from, params = params, rotation = CFrame.identity,
		velocity = origin.LookVector * SPEED + Vector3.yAxis * LOFT
			+ (if root then root.AssemblyLinearVelocity * 0.6 else Vector3.zero),
		spin = Vector3.new(-11, 2, 5), fuse = nil, age = 0,
	})
end

local function fly(g, dt: number)
	g.velocity -= Vector3.yAxis * GRAVITY * dt
	local move = g.velocity * dt
	if move.Magnitude < 1e-4 then
		return
	end
	local hit = workspace:Spherecast(g.position, RADIUS, move, g.params)
	if not hit then
		g.position += move
		return
	end
	local n = hit.Normal
	g.position += move.Unit * math.max(hit.Distance - 0.02, 0)
	local into = n * g.velocity:Dot(n)
	g.velocity = (g.velocity - into) * 0.66 - into * 0.32
	g.spin = g.spin * 0.6 + n:Cross(g.velocity) * 0.4
	if n.Y > 0.6 then
		g.fuse = g.fuse or FUSE
		if g.velocity.Magnitude < 5 then
			g.velocity, g.spin = Vector3.zero, Vector3.zero
			g.still = true
		end
	end
end

function Grenade.busy(): boolean
	return state ~= nil
end

function Grenade.lowered(): number
	return lowered * lowered * (3 - 2 * lowered)
end

function Grenade.begin(): boolean
	if state then
		return false
	end
	local mine = { time = 0, step = 0, ready = false }
	state = mine
	task.spawn(function()
		local first = Weapons.load("v_grenade")
		local second = Weapons.load("g_grenade", 1 / 18)
		if state ~= mine or not (first and second) then
			if first then
				first:Destroy()
			end
			if second then
				second:Destroy()
			end
			if state == mine then
				state = nil
			end
			return
		end
		hand, ball = first, second
		hand:Play(0, 0)
		mine.ready = true
	end)
	return true
end

function Grenade.step(dt: number, origin: CFrame)
	lowered = math.clamp(lowered + dt * (if state then 7 else -5), 0, 1)
	if not (state and state.ready) then
		return
	end
	state.time += dt
	local t = state.time
	if state.step == 0 and t >= COCK then
		state.step = 1
		hand:Play(2, 3, 7)
	elseif state.step == 1 and t >= SWING then
		state.step = 2
		hand:Play(4, 6, 10)
	elseif state.step == 2 and t >= RELEASE then
		state.step = 3
		launch(origin)
	elseif state.step == 3 and t >= FINISH then
		hand:Destroy()
		hand, state = nil, nil
		return
	end
	local rise = 1 - math.clamp(t / 0.18, 0, 1)
	hand:Step(dt, origin * CFrame.new(0, -rise * rise * 1.2, 0))
end

RunService:BindToRenderStep("GrenadeFlight", Enum.RenderPriority.Camera.Value + 1, function(dt: number)
	dt = math.min(dt, 1 / 20)
	for i = #live, 1, -1 do
		local g = live[i]
		g.age += dt
		if not g.still then
			for _ = 1, 3 do
				fly(g, dt / 3)
				if g.still then
					break
				end
			end
			local turn = g.spin * dt
			g.rotation = CFrame.Angles(turn.X, turn.Y, turn.Z) * g.rotation
		end
		place(g.model, CFrame.new(g.position) * g.rotation)
		if g.fuse then
			g.fuse -= dt
		end
		if (g.fuse and g.fuse <= 0) or g.age >= LIMIT or g.position.Y < workspace.FallenPartsDestroyHeight + 20 then
			g.model:Destroy()
			table.remove(live, i)
			WeaponFx.explode(g.position)
		end
	end
end)

return Grenade

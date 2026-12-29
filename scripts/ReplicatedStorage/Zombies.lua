local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Model = require(ReplicatedStorage:WaitForChild("ZombieModel"))
local WeaponFx = require(ReplicatedStorage:WaitForChild("WeaponFx"))
local Gore = require(ReplicatedStorage:WaitForChild("Gore"))
local GoreMath = require(ReplicatedStorage:WaitForChild("GoreMath"))
local Anim = require(ReplicatedStorage:WaitForChild("ZombieAnim"))
local HealthBar = require(ReplicatedStorage:WaitForChild("ZombieHealthBar"))
local Ragdoll = require(ReplicatedStorage:WaitForChild("ZombieRagdoll"))
local Ammo = require(ReplicatedStorage:WaitForChild("Ammo"))

local COUNT = 5
local HEALTH = 150
local BODY = 1.25
local HIP = 2
local LEG = 2
local ARM = 1.5
local GAITS = {
	{ speed = 4.2, stride = 2.4, swing = 0.4, lean = 0.2, lift = 0.35 },
	{ speed = 5.2, stride = 2.8, swing = 0.4, lean = 0.24, lift = 0.4 },
	{ speed = 9, stride = 4.2, swing = 0.52, lean = 0.36, lift = 0.6 },
}
local DAMAGE = { v_357 = 90, v_kar = 100, v_karscope = 100, v_spring = 110, v_ptrs = 250, v_m1 = 70, v_gewehr = 70 }
local SHOTGUN = 180
local UP = Vector3.yAxis
local random = Random.new()

local Zombies = {}
local list = {}
local folder: Folder
local params = RaycastParams.new()
local waiting = 0

local function v(x: number, y: number, z: number): Vector3
	return Vector3.new(x, y, z)
end

local function flat(a: Vector3): Vector3
	return Vector3.new(a.X, 0, a.Z)
end

local function refreshParams()
	local ignore = { folder, workspace.CurrentCamera }
	local fx = workspace:FindFirstChild("WeaponFx")
	if fx then
		table.insert(ignore, fx)
	end
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(ignore, player.Character)
		end
	end
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	params.RespectCanCollide = true
end

local function spring()
	return { x = 0, v = 0 }
end

local function settle(s, stiffness: number, damping: number, dt: number)
	s.v += (-stiffness * s.x - damping * s.v) * dt
	s.x = math.clamp(s.x + s.v * dt, -0.9, 0.9)
end

local function solve(z, from: Vector3, wanted: Vector3, length: number, radius: number): (Vector3, Vector3)
	local u = if wanted.Magnitude > 1e-4 then wanted.Unit else UP
	for attempt = 1, 4 do
		local hit = workspace:Spherecast(from, radius, u * length, params)
		if not hit then
			break
		end
		local n = hit.Normal
		local c = math.clamp((radius + 0.03 - (from - hit.Position):Dot(n)) / length, -1, 1)
		if u:Dot(n) >= c - 1e-3 or attempt == 4 then
			u = (u + n * 0.5).Unit
		else
			local along = u - n * u:Dot(n)
			if along.Magnitude < 1e-3 then
				along = n:Cross(if math.abs(n.Y) < 0.9 then UP else Vector3.xAxis)
			end
			u = (n * c + along.Unit * math.sqrt(1 - c * c)).Unit
		end
	end
	local tip = from + u * length
	for _, block in z.blocks do
		if tip.Y > block.low and tip.Y < block.high then
			local away = flat(tip - block.at)
			local need = block.radius + radius
			if away.Magnitude < need and away.Magnitude > 1e-3 then
				u = (tip + away.Unit * (need - away.Magnitude) - from).Unit
				tip = from + u * length
			end
		end
	end
	return from + u * length, u
end

local function basis(at: Vector3, up: Vector3, front: Vector3): CFrame
	local u = up.Unit
	local f = front - u * front:Dot(u)
	if f.Magnitude < 1e-3 then
		f = u:Cross(if math.abs(u.X) < 0.9 then Vector3.xAxis else Vector3.zAxis)
	end
	f = f.Unit
	return CFrame.fromMatrix(at, u:Cross(-f), u, -f)
end

local function floorAt(position: Vector3, above: number): number?
	local hit = workspace:Raycast(position + UP * above, -UP * (above + 30), params)
	return hit and hit.Position.Y
end

local function move(z, delta: Vector3)
	local position = z.position
	for _ = 1, 3 do
		if delta.Magnitude < 1e-4 then
			break
		end
		local best, distance = nil, math.huge
		for _, height in { 2.0, 3.8 } do
			local hit = workspace:Spherecast(position + UP * height, BODY, delta, params)
			if hit and hit.Distance < distance and delta:Dot(hit.Normal) < 0 then
				best, distance = hit, hit.Distance
			end
		end
		if not best then
			position += delta
			break
		end
		local travel = delta.Unit * math.max(distance - 0.03, 0)
		position += travel
		local n = flat(best.Normal)
		if n.Magnitude < 1e-3 then
			break
		end
		n = n.Unit
		delta -= travel
		delta -= n * math.min(delta:Dot(n), 0)
	end
	for _, height in { 2.0, 3.8 } do
		for i = 0, 7 do
			local angle = i * math.pi / 4
			local out = v(math.cos(angle), 0, math.sin(angle))
			local hit = workspace:Raycast(position + UP * height, out * BODY, params)
			if hit then
				position -= out * (BODY - hit.Distance)
			end
		end
	end
	z.position = position
end

local function route(z, goal: Vector3): Vector3
	local from = z.position + UP * 2.5
	local toward = goal + UP * 2.5 - from
	if not workspace:Spherecast(from, 1.1, toward, params) then
		z.path = nil
		return goal
	end
	if not z.pathing and os.clock() >= z.repath then
		z.pathing, z.repath = true, os.clock() + 1
		task.spawn(function()
			local path = PathfindingService:CreatePath({ AgentRadius = 1.5, AgentHeight = 5.5 })
			local ok = pcall(path.ComputeAsync, path, z.position + UP, goal + UP)
			if ok and path.Status == Enum.PathStatus.Success then
				z.path, z.step = path:GetWaypoints(), 2
			end
			z.pathing = false
		end)
	end
	while z.path and z.path[z.step] and flat(z.path[z.step].Position - z.position).Magnitude < 1.5 do
		z.step += 1
	end
	return if z.path and z.path[z.step] then z.path[z.step].Position else goal
end

local function neutral(z, side: number): Vector3
	local body = CFrame.new(z.position) * CFrame.Angles(0, z.yaw, 0)
	local spot = body:PointToWorldSpace(v(side * 0.5, 0, if side > 0 then 0.2 else -0.15))
	local blocked = workspace:Spherecast(z.position + UP * 1.4, 0.3, spot - z.position, params)
	if blocked then
		spot = z.position + flat(spot - z.position) * 0.3
	end
	return v(spot.X, floorAt(spot, 2.5) or z.position.Y, spot.Z)
end

local function feet(z, dt: number, velocity: Vector3)
	local gait = z.gait
	local speed = velocity.Magnitude
	local drift = 0
	for _, foot in z.feet do
		drift = math.max(drift, flat(foot.at - neutral(z, foot.side)).Magnitude)
	end
	local rate = if speed > 0.6 then speed / gait.stride elseif drift > 0.7 then 1.1 else 0
	z.phase = (z.phase + rate * dt) % 1
	local period = 1 / math.max(rate, 0.5)
	for i, foot in z.feet do
		local t = (z.phase + (i - 1) * 0.5) % 1
		if rate > 0 and t < gait.swing then
			if not foot.from then
				foot.from = foot.at
			end
			local k = t / gait.swing
			local ahead = velocity * ((gait.swing - t) * period + (1 - gait.swing) * period * 0.5)
			local target = neutral(z, foot.side) + ahead * (if foot.side == z.limp then 0.55 + z.drag * 0.45 else 1)
			local ground = floorAt(target, 2.5)
			if ground then
				target = v(target.X, ground, target.Z)
			end
			local drag = if foot.side == z.limp then z.drag else 1
			foot.at = foot.from:Lerp(target, k * k * (3 - 2 * k)) + UP * math.sin(k * math.pi) * gait.lift * drag
		else
			if foot.from then
				foot.from = nil
				local ground = floorAt(foot.at, 1.5)
				if ground then
					foot.at = v(foot.at.X, ground, foot.at.Z)
				end
			end
			if flat(foot.at - z.position).Magnitude > 1.6 then
				foot.at = foot.at:Lerp(neutral(z, foot.side), 1 - math.exp(-dt * 12))
			end
		end
	end
end

local function pose(z, dt: number)
	local body = CFrame.new(z.position) * CFrame.Angles(0, z.yaw, 0)
	local turn = body.Rotation
	local cycle = z.phase * math.pi * 2
	local moving = math.clamp(z.pace / z.gait.speed, 0, 1)
	local twist, lean, roll = z.twist.x, z.lean.x, z.roll.x
	local clock = os.clock()
	local attack = z.attack
	local act = if attack then Anim.sample(attack, attack.time) else nil
	local weight = if act then act.weight else 0
	local hipYaw = math.sin(cycle) * 0.1 * moving
	local limp = math.max(math.sin(cycle + (if z.limp > 0 then math.pi else 0)), 0) * z.hobble * moving
	local breathe = math.sin(clock * z.breath + z.seed) * 0.03
	local forward = z.gait.lean * (0.4 + 0.6 * moving) + breathe + lean + z.hunch
		+ math.noise(clock * 0.8, z.seed, 2.2) * 0.12
	roll += math.noise(clock * 0.6, z.seed, 5.4) * 0.16
	twist += math.noise(clock * 0.5, z.seed, 8.6) * 0.18
	local nod, crouch = 0, 0
	if act then
		forward += act.lean * weight
		twist += act.twist * weight * attack.side
		roll += act.roll * weight * attack.side
		nod, crouch = act.nod * weight, act.crouch * weight
	end
	local sway = math.sin(cycle) * z.sway * moving
	local stretch = 0
	for i, foot in z.feet do
		if not foot.from then
			local hip = body:PointToWorldSpace(v(foot.side * 0.5, 0, 0))
			stretch = math.max(stretch, flat(foot.at - hip).Magnitude)
		end
	end
	local height = math.sqrt(math.max(HIP * HIP - stretch * stretch, 2.6)) - limp - math.abs(z.sag.x) * 0.5 - crouch
	local ground = floorAt(z.position, 2.5) or z.position.Y
	local pelvis = body:PointToWorldSpace(v(sway, height, 0))
	pelvis = v(pelvis.X, math.max(pelvis.Y, ground + 0.55), pelvis.Z)
	local hips = turn * CFrame.Angles(-forward * 0.5, twist * 0.35 + hipYaw, roll * 0.5)
	local torso = turn * CFrame.Angles(-forward, twist - hipYaw, roll + math.sin(cycle) * 0.06 * moving)

	local neck, upper = solve(z, pelvis, torso.UpVector, 2, 0.55)
	local chestFrame = basis(pelvis, upper, torso.LookVector)

	local loll = math.noise(clock * 0.9, z.seed, 11.5) * 0.45
	local glance = math.noise(clock * 0.55, z.seed, 17.3) * 0.5 * (1 - weight)
	local look = turn * CFrame.Angles(-forward * 0.35 - z.nod.x - nod, twist * 0.45 + z.turnHead.x + glance,
		roll + z.tilt + loll)
	local _, crown = solve(z, neck, look.UpVector, 0.65, 0.55)
	local headFrame = basis(neck, crown, look.LookVector)

	local frames = z.frames
	frames.chest, frames.head = chestFrame, headFrame

	local blend = 1 - math.exp(-dt * (if attack then 24 else z.armRate))
	local mid = pelvis + upper * 1.5
	for _, side in { -1, 1 } do
		local tag = if side < 0 then "L" else "R"
		local joint = mid + chestFrame.RightVector * side * 1.5
		local shoulder = solve(z, mid, joint - mid, (joint - mid).Magnitude, 0.45)
		local wanted = v(Anim.carry(z.style, side, z.reach, cycle, clock, z.seed, z.gait.run))
		if act then
			local arm = if side == attack.side then act.a else act.b
			wanted = wanted:Lerp(v(side * arm[1], arm[2], arm[3]), weight)
		end
		z.arms[side] = z.arms[side]:Lerp(wanted, blend)
		local flinch = v(0, z.flinch[side].x * 0.6, z.flinch[side].x)
		local _, along = solve(z, shoulder, chestFrame.Rotation:VectorToWorldSpace(z.arms[side] + flinch), ARM - 0.45, 0.45)
		frames["upperArm" .. tag] = basis(shoulder, along, chestFrame.UpVector)
	end

	local right = hips.RightVector
	for i, foot in z.feet do
		local side = foot.side
		local tag = if i == 1 then "L" else "R"
		local hip = pelvis + right * side * 0.5
		local d = foot.at - hip
		local reach = math.clamp(d.Magnitude, 1.45, LEG)
		local line = if d.Magnitude > 1e-3 then d.Unit else -UP
		local _, leg = solve(z, hip, line, reach - 0.45, 0.45)
		frames["thigh" .. tag] = basis(hip + leg * (reach - LEG), leg, turn.LookVector)
	end

	z.axis = pelvis
	table.clear(z.parts)
	table.clear(z.cframes)
	for _, piece in z.pieces do
		local frame = frames[piece.bone]
		table.insert(z.parts, piece.part)
		table.insert(z.cframes, frame * piece.offset)
		for _, part in piece.visuals do
			table.insert(z.parts, part)
			table.insert(z.cframes, frame * piece.base)
		end
	end
	for _, piece in z.pieces do
		Gore.wounds(piece, frames[piece.bone] * piece.base, z.parts, z.cframes)
	end
	workspace:BulkMoveTo(z.parts, z.cframes, Enum.BulkMoveMode.FireCFrameChanged)
end

local function spawnPoint(origin: Vector3): Vector3?
	for _ = 1, 24 do
		local angle = random:NextNumber(0, math.pi * 2)
		local offset = v(math.cos(angle), 0, math.sin(angle)) * random:NextNumber(14, 34)
		local from = origin + UP
		if not workspace:Spherecast(from, 1.3, offset, params) then
			local ground = floorAt(from + offset, 0)
			if ground and math.abs(ground - (origin.Y - 3)) < 6 then
				local at = v(origin.X + offset.X, ground, origin.Z + offset.Z)
				local free = not workspace:Spherecast(at + UP * 7, 1.3, -UP * 5, params)
				for _, other in list do
					free = free and flat(other.position - at).Magnitude > 4
				end
				if free then
					return at
				end
			end
		end
	end
	return nil
end

local function spawnZombie(at: Vector3, toward: Vector3)
	local model, pieces = Model.create()
	for _, piece in pieces do
		Gore.dress(piece, model)
	end
	local humanoid = Instance.new("Humanoid")
	humanoid.RequiresNeck = false
	humanoid.BreakJointsOnDeath = false
	humanoid.EvaluateStateMachine = false
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.MaxHealth = HEALTH
	humanoid.Health = HEALTH
	humanoid.Parent = model
	local side = if random:NextNumber() < 0.5 then -1 else 1
	local d = flat(toward - at)
	local function roll(): number
		return random:NextNumber()
	end
	local base = GAITS[random:NextInteger(1, #GAITS)]
	local gait = {
		speed = base.speed * random:NextNumber(0.92, 1.12), stride = base.stride * random:NextNumber(0.88, 1.12),
		swing = base.swing * random:NextNumber(0.92, 1.1), lean = base.lean * random:NextNumber(0.6, 1.4),
		lift = base.lift * random:NextNumber(0.75, 1.3), run = base.speed > 8,
	}
	local z = {
		model = model, humanoid = humanoid, pieces = pieces, parts = {}, cframes = {}, frames = {},
		position = at, yaw = math.atan2(-d.X, -d.Z), phase = random:NextNumber(), pace = 0,
		gait = gait, seed = random:NextNumber(0, 10), style = Anim.style(roll), last = nil,
		limp = if random:NextNumber() < 0.5 then -1 else 1, drag = random:NextNumber(0.25, 1),
		hobble = random:NextNumber(0.02, 0.16), breath = random:NextNumber(1.6, 2.8), hunch = random:NextNumber(-0.1, 0.16),
		sway = random:NextNumber(0.06, 0.2), armRate = random:NextNumber(6, 11), twitch = random:NextNumber(0.5, 3),
		reach = side, tilt = random:NextNumber(-0.18, 0.18),
		twist = spring(), lean = spring(), roll = spring(), sag = spring(), nod = spring(), turnHead = spring(),
		flinch = { [-1] = spring(), [1] = spring() },
		arms = { [-1] = -UP, [1] = -UP },
		push = Vector3.zero, velocity = Vector3.zero, hurt = {}, blocks = {}, repath = 0, cooldown = 0, axis = at + UP * HIP,
	}
	z.feet = { { side = -1, at = Vector3.zero }, { side = 1, at = Vector3.zero } }
	for _, foot in z.feet do
		foot.at = neutral(z, foot.side)
	end
	for _, piece in pieces do
		if piece.bone == "head" then
			z.bar = HealthBar.create(piece.part, model)
		end
	end
	table.insert(list, z)
	pose(z, 1)
	model.Parent = folder
end

local function damageFor(name: string, pellets: number): number
	if pellets > 1 then
		return SHOTGUN / pellets
	end
	return DAMAGE[name] or 34
end

function Zombies.hit(result: RaycastResult, direction: Vector3, weapon: string, pellets: number, bullet: { [any]: boolean }?)
	local model = result.Instance:FindFirstAncestorOfClass("Model")
	local z
	for _, other in list do
		if other.model == model then
			z = other
			break
		end
	end
	-- the rest of a shotgun blast still tears up a body it has just killed
	if not z or (z.dead and (pellets == 1 or z.dead > 0)) then
		return
	end
	local bone = result.Instance:GetAttribute("Bone") or "chest"
	for _, piece in z.pieces do
		if piece.part == result.Instance then
			Gore.shot(piece, z.model, result.Position, result.Normal, pellets)
			break
		end
	end
	WeaponFx.blood(result.Position, result.Normal, direction, if pellets > 1 then 0.4 else 1)
	local body = CFrame.new(z.position) * CFrame.Angles(0, z.yaw, 0)
	local d = body:VectorToObjectSpace(direction)
	local r = body:PointToObjectSpace(result.Position)
	local force = if pellets > 1 then 2.5 / pellets else 1
	local torque = math.clamp(r.Z * d.X - r.X * d.Z, -1, 1)
	local side = if r.X < 0 then -1 else 1
	z.twist.v += torque * 9 * force
	z.lean.v += -d.Z * 2.6 * force
	z.roll.v += (-d.X * 2 - r.X * 1.6) * force
	z.push += flat(direction) * 3.5 * force
	if bone == "head" then
		z.nod.v += -d.Z * 9 * force
		z.turnHead.v += math.clamp(d.X - r.X * d.Z * 3, -1, 1) * 8 * force
	elseif string.find(bone, "Arm") or string.find(bone, "hand") then
		z.flinch[side].v += 8 * force
		z.twist.v += side * d.Z * -4 * force
	elseif string.find(bone, "thigh") or string.find(bone, "shin") or string.find(bone, "foot") then
		z.sag.v += 5 * force
		z.roll.v += -side * 2.5 * force
	end
	local damage = damageFor(weapon, pellets)
	-- a piercing bullet only takes health from each body once
	if not (bullet and bullet[z]) then
		if bullet then
			bullet[z] = true
		end
		z.humanoid.Health -= damage * (if bone == "head" then 2.5 else 1)
	end
	local total = if pellets > 1 then SHOTGUN else damage
	local lost = false
	if GoreMath.hard(total, pellets) and GoreMath.wound(z.hurt, bone, damage) then
		for _, piece in z.pieces do
			if piece.bone == bone then
				lost = Gore.blow(piece, z.model, folder, result.Position, direction)
				break
			end
		end
	end
	if lost and (bone == "head" or string.find(bone, "thigh")) then
		z.humanoid.Health = 0
	end
	if z.humanoid.Health <= 0 and not z.dead then
		z.dead, z.attack = 0, nil
		Ammo.kill()
		z.shot = { direction = direction, bone = bone, force = if pellets > 1 then 1.8 else 1 }
	end
end

function Zombies.blast(center: Vector3)
	local reach, gib = 16, 6.5
	local cover = RaycastParams.new()
	cover.FilterType = Enum.RaycastFilterType.Exclude
	local ignore = { folder, workspace.CurrentCamera, workspace:FindFirstChild("WeaponFx") }
	if Players.LocalPlayer.Character then
		table.insert(ignore, Players.LocalPlayer.Character)
	end
	cover.FilterDescendantsInstances = ignore
	cover.RespectCanCollide = true
	for _, z in list do
		local chest = if z.dead then z.pieces[2].part.Position else z.position + UP * 2.5
		local offset = chest - center
		local distance = offset.Magnitude
		if distance > reach or workspace:Raycast(center, offset, cover) then
			continue
		end
		local direction = if distance > 0.1 then offset.Unit else UP
		local power = 1 - distance / reach
		if z.dead then
			if z.doll and not z.doll.frozen then
				for _, piece in z.pieces do
					piece.part:ApplyImpulse((direction + UP * 0.6) * 30 * power * piece.part.AssemblyMass)
				end
			end
			continue
		end
		z.humanoid.Health -= 300 * power
		WeaponFx.blood(chest - direction * 0.6, -direction, direction, 1)
		if distance < gib then
			for _, piece in z.pieces do
				if random:NextNumber() < 0.45 then
					Gore.blow(piece, z.model, folder, piece.part.Position - direction * 0.4, direction)
				end
			end
			z.humanoid.Health = 0
		end
		if z.humanoid.Health <= 0 then
			z.dead, z.attack = 0, nil
			Ammo.kill()
			z.shot = { direction = direction, bone = "chest", force = 2 + power * 4, lift = 10 + power * 28 }
		else
			z.push += flat(direction) * 30 * power
			z.lean.v += 8 * power
		end
	end
end

local function update(dt: number)
	dt = math.min(dt, 1 / 20)
	local player = Players.LocalPlayer
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if not root then
		return
	end
	refreshParams()
	if #list < COUNT and os.clock() >= waiting then
		waiting = os.clock() + 1.5
		local at = spawnPoint(root.Position)
		if at then
			spawnZombie(at, root.Position)
		end
	end
	for i = #list, 1, -1 do
		local z = list[i]
		if z.dead then
			if not z.doll then
				for _, piece in z.pieces do
					piece.part.CanQuery = false
				end
				z.doll = Ragdoll.start(z.pieces, z.model, z.shot, z.velocity, player.Character)
			end
			z.dead += dt
			Ragdoll.step(z.doll, z.dead)
			HealthBar.update(z.bar, 0, dt)
			if z.dead > 6 then
				local fade = (z.dead - 6) / 1.5
				for _, piece in z.pieces do
					Gore.fade(piece, math.clamp(fade, 0, 1))
				end
				if fade >= 1 then
					for _, piece in z.pieces do
						Gore.destroy(piece)
					end
					z.model:Destroy()
					table.remove(list, i)
					waiting = os.clock() + 2
				end
			end
			continue
		end
		table.clear(z.blocks)
		table.insert(z.blocks, { at = root.Position, low = root.Position.Y - 3, high = root.Position.Y + 2.5, radius = 0.9 })
		for _, other in list do
			if other ~= z and not other.dead and flat(other.position - z.position).Magnitude < 7 then
				table.insert(z.blocks, { at = other.axis, low = other.position.Y, high = other.position.Y + 5.4, radius = 0.7 })
			end
		end
		settle(z.twist, 70, 9, dt)
		settle(z.lean, 80, 10, dt)
		settle(z.roll, 80, 10, dt)
		settle(z.sag, 90, 11, dt)
		settle(z.nod, 130, 12, dt)
		settle(z.turnHead, 130, 12, dt)
		settle(z.flinch[-1], 100, 11, dt)
		settle(z.flinch[1], 100, 11, dt)

		local velocity = Vector3.zero
		local to = flat(root.Position - z.position)
		local distance = to.Magnitude
		local level = math.abs(root.Position.Y - 3 - z.position.Y) < 4
		z.cooldown -= dt
		if z.attack then
			z.attack.time += dt
			if z.attack.time >= z.attack.duration then
				z.attack = nil
				z.cooldown = if random:NextNumber() < 0.25 then 0 else random:NextNumber(0.25, 1.1)
			end
		elseif distance < 4.6 and level and z.cooldown <= 0 then
			z.attack = Anim.pick(function()
				return random:NextNumber()
			end, z.last)
			z.last = z.attack.name
		end
		z.twitch -= dt
		if z.twitch <= 0 then
			z.twitch = random:NextNumber(0.7, 4)
			local kind = random:NextInteger(1, 4)
			if kind == 1 then
				z.turnHead.v += random:NextNumber(-6, 6)
			elseif kind == 2 then
				z.nod.v += random:NextNumber(-4, 5)
			elseif kind == 3 then
				z.flinch[if random:NextNumber() < 0.5 then -1 else 1].v += random:NextNumber(2, 5)
			else
				z.twist.v += random:NextNumber(-2.5, 2.5)
			end
		end
		local goal = route(z, v(root.Position.X, z.position.Y, root.Position.Z))
		local heading = flat(goal - z.position)
		if heading.Magnitude > 0.1 then
			local wanted = math.atan2(-heading.X, -heading.Z)
			if distance > 8 then
				wanted += math.noise(os.clock() * 0.45, z.seed, 21.7) * 0.6
			end
			local turn = (wanted - z.yaw + math.pi) % (math.pi * 2) - math.pi
			z.yaw += math.clamp(turn, -4 * dt, 4 * dt)
			if not z.attack and (distance > 3.6 or not level) then
				local hurt = 1 - math.min(math.abs(z.twist.x) + math.abs(z.sag.x), 0.8)
				local surge = 1 + math.sin(z.phase * math.pi * 4) * 0.18 + math.noise(os.clock() * 0.7, z.seed, 26.1) * 0.4
				velocity = heading.Unit * z.gait.speed * hurt * surge * math.max(math.cos(turn), 0.15)
			end
		end
		if z.attack and distance > 2.8 and level then
			local act = Anim.sample(z.attack, z.attack.time)
			velocity += CFrame.Angles(0, z.yaw, 0).LookVector * act.lunge * act.weight
		end
		for _, other in list do
			if other ~= z and not other.dead then
				local away = flat(z.position - other.position)
				if away.Magnitude < 2.8 and away.Magnitude > 1e-3 then
					velocity += away.Unit * (2.8 - away.Magnitude) * 4
				end
			end
		end
		if distance < 2.8 and level and distance > 1e-3 then
			velocity -= to.Unit * (2.8 - distance) * 6
		end

		local before = z.position
		move(z, (velocity + z.push) * dt)
		z.push *= math.exp(-dt * 7)
		local ground = floorAt(z.position, 2.2)
		if ground then
			local y = z.position.Y
			y = if ground < y - 0.4 then math.max(ground, y - 30 * dt) else y + (ground - y) * (1 - math.exp(-dt * 15))
			z.position = v(z.position.X, y, z.position.Z)
		end
		local travelled = flat(z.position - before) / math.max(dt, 1e-4)
		z.pace += (travelled.Magnitude - z.pace) * (1 - math.exp(-dt * 8))
		z.velocity = travelled
		feet(z, dt, travelled)
		HealthBar.update(z.bar, z.humanoid.Health / HEALTH, dt)
		pose(z, dt)
	end
	Gore.step(dt, { folder, workspace.CurrentCamera, player.Character })
end

function Zombies.start()
	if folder then
		return
	end
	folder = Instance.new("Folder")
	folder.Name = "Zombies"
	folder.Parent = workspace
	WeaponFx.onFlesh = Zombies.hit
	WeaponFx.onBlast = Zombies.blast
	WeaponFx.pierce = function(weapon: string, pellets: number): number
		return GoreMath.pierce(damageFor(weapon, pellets), pellets)
	end
	waiting = os.clock() + 1
	RunService:BindToRenderStep("Zombies", Enum.RenderPriority.Camera.Value - 1, update)
end

return Zombies

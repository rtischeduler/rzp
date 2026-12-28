local AssetService = game:GetService("AssetService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Casings = {}

local MESHES = {
	{ mesh = "rbxassetid://85397544258700", size = Vector3.new(1.1200, 1.0919, 2.3000), rot = CFrame.new(0, 0, 0, -1.00000, 0.00000, 0.00000, 0.00000, 1.00000, -0.00000, -0.00000, -0.00000, -1.00000) },
	{ mesh = "rbxassetid://128599205933755", size = Vector3.new(1.2000, 1.1699, 4.8000), rot = CFrame.new(0, 0, 0, -1.00000, 0.00000, 0.00000, 0.00000, 1.00000, -0.00000, -0.00000, -0.00000, -1.00000) },
	{ mesh = "rbxassetid://135809574237553", size = Vector3.new(1.4400, 1.4039, 2.7000), rot = CFrame.new(0, 0, 0, -1.00000, 0.00000, 0.00000, 0.00000, 1.00000, -0.00000, -0.00000, -0.00000, -1.00000) },
	{ mesh = "rbxassetid://106728979742444", size = Vector3.new(1.6000, 1.5599, 1.3000), rot = CFrame.new(0, 0, 0, -1.00000, 0.00000, 0.00000, 0.00000, 1.00000, -0.00000, -0.00000, -0.00000, -1.00000) },
}

local BRASS = Color3.fromRGB(196, 154, 72)
local HULL = Color3.fromRGB(150, 28, 24)
local SIZE = 1.2 / 32
local NEAR = 0.45
local STAY = 6
local FADE = 1.5
local LIMIT = 90

local KINDS = {
	pistol = { radius = 0.55, pieces = { { index = 1, offset = 0, color = BRASS } } },
	rifle = { radius = 0.6, pieces = { { index = 2, offset = 0, color = BRASS } } },
	shell = {
		radius = 0.8,
		pieces = { { index = 3, offset = -0.65, color = HULL }, { index = 4, offset = 1.3, color = BRASS } },
	},
}

local function gun(kind: string, x: number, y: number, z: number, extra)
	local result = { kind = kind, port = Vector3.new(1.4 - y, z, -x), delay = 0, reload = nil, scale = 1 }
	for key, value in extra or {} do
		result[key] = value
	end
	return result
end

local GUNS = {
	v_colt = gun("pistol", 23, -3.6, -2.5),
	v_biatch_right = gun("pistol", 25, -6.2, -3),
	v_biatch_left = gun("pistol", 25, 6.2, -3),
	v_357 = gun("pistol", 26, -8.4, -4, { reload = 6, scale = 1.15 }),
	v_thomp = gun("pistol", 24, -6.2, -7),
	v_mp40 = gun("pistol", 36, -11.5, -9),
	v_mp5k = gun("pistol", 27, -10.3, -8),
	v_ppsh = gun("pistol", 24, -7.5, -5),
	v_type = gun("pistol", 36, -3.7, -11),
	v_bar = gun("rifle", 20, -3.9, -6),
	v_browning = gun("rifle", 30, -7.5, -9),
	v_fg = gun("rifle", 30, -11.7, -7),
	v_gewehr = gun("rifle", 27, -5.2, -6.5),
	v_kar = gun("rifle", 18, -5.5, -4.5, { delay = 0.3 }),
	v_karscope = gun("rifle", 18, -5.1, -5, { delay = 0.3 }),
	v_spring = gun("rifle", 18, -5.4, -4.5, { delay = 0.3 }),
	v_m1 = gun("rifle", 27, -7.4, -4),
	v_m1a1 = gun("rifle", 22, -5.4, -5, { scale = 0.8 }),
	v_m16 = gun("rifle", 22, -6.1, -7, { scale = 0.85 }),
	v_mg = gun("rifle", 22, -6.7, -7),
	v_stg = gun("rifle", 30, -9.9, -9, { scale = 0.85 }),
	v_ptrs = gun("rifle", 35, -5.9, -6, { scale = 1.6 }),
	v_deathmachine = gun("rifle", 45, -20.9, -21),
	v_trench = gun("shell", 14, -5.6, -5, { delay = 0.2 }),
	v_db = gun("shell", 13, -6, -4.5, { reload = 2 }),
	v_sawnoff = gun("shell", 13, -5.9, -5, { reload = 2 }),
	v_snuff_right = gun("shell", 5, -2.8, -3, { reload = 2 }),
	v_snuff_left = gun("shell", 5, 2.8, -3, { reload = 2 }),
}

local folder = workspace:FindFirstChild("WeaponFx") or Instance.new("Folder")
folder.Name = "WeaponFx"
folder.Parent = workspace

local random = Random.new()
local templates = {}
local asked = false
local live, waiting = {}, {}
local anchors, spent = {}, {}

function Casings.prepare()
	if asked then
		return
	end
	asked = true
	for index, info in MESHES do
		task.spawn(function()
			local ok, part = pcall(function()
				return AssetService:CreateMeshPartAsync(Content.fromUri(info.mesh))
			end)
			if ok then
				templates[index] = part
			else
				warn("[Casings] mesh unavailable: " .. tostring(part))
			end
		end)
	end
end

local function piece(spec, radius: number, scale: number): (BasePart, CFrame)
	local template, info = templates[spec.index], MESHES[spec.index]
	local part, rot
	if template then
		part = template:Clone()
		part.Size = info.size * scale
		rot = info.rot
	else
		part = Instance.new("Part")
		part.Size = Vector3.new(radius * 2, radius * 2, 2.3) * scale
		rot = CFrame.identity
	end
	part.Name = "Casing"
	part.Material = Enum.Material.Metal
	part.Color = spec.color
	part.Anchored, part.CanCollide, part.CanQuery, part.CanTouch = true, false, false, false
	part.CastShadow = false
	return part, CFrame.new(0, 0, spec.offset * scale) * rot
end

local function place(casing)
	local view = workspace.CurrentCamera.CFrame
	local close = view:PointToObjectSpace(casing.cframe.Position).Z > -NEAR
	for _, item in casing.items do
		item.part.LocalTransparencyModifier = if close then 1 else 0
		item.part.CFrame = casing.cframe * item.offset
	end
end

local function remove(index: number)
	for _, item in live[index].items do
		item.part:Destroy()
	end
	table.remove(live, index)
end

local function anchor(weapon, info): number
	local found = anchors[weapon.name]
	if found then
		return found
	end
	local best, nearest = 0, math.huge
	for i = 0, weapon.triangles * 3 - 1 do
		local v = buffer.readu16(weapon.indices, i * 2)
		local distance = (weapon:Rest(v) - info.port).Magnitude
		if distance < nearest then
			best, nearest = v, distance
		end
	end
	anchors[weapon.name] = best
	return best
end

local function eject(weapon, info)
	local body = weapon.body
	if not (body and body.part.Parent) then
		return
	end
	local v = anchor(weapon, info)
	local frame = body.part.CFrame
	local position = frame:PointToWorldSpace((info.port + weapon.current[v] - weapon:Rest(v)) * weapon.scale)
	local view = workspace.CurrentCamera.CFrame
	local velocity = view.RightVector * random:NextNumber(6, 9) + view.UpVector * random:NextNumber(2, 4)
		+ view.LookVector * random:NextNumber(4, 6)
	local character = Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root then
		velocity += root.AssemblyLinearVelocity
	end
	local kind = KINDS[info.kind]
	local scale = SIZE * info.scale
	local items = {}
	for _, spec in kind.pieces do
		local part, offset = piece(spec, kind.radius, scale)
		table.insert(items, { part = part, offset = offset })
	end
	local casing = {
		items = items,
		position = position,
		velocity = velocity,
		radius = kind.radius * scale,
		cframe = CFrame.new(position) * frame.Rotation,
		spin = Vector3.new(random:NextNumber(-18, 18), random:NextNumber(-18, 18), random:NextNumber(-8, 8)),
		age = 0,
		rest = nil,
	}
	place(casing)
	for _, item in items do
		item.part.Parent = folder
	end
	table.insert(live, casing)
	if #live > LIMIT then
		remove(1)
	end
end

local function later(weapon, info, delay: number)
	table.insert(waiting, { weapon = weapon, info = info, at = os.clock() + delay })
end

function Casings.fired(weapon)
	local info = GUNS[weapon.name]
	if not info then
		return
	end
	if info.reload then
		spent[weapon.name] = math.min((spent[weapon.name] or 0) + 1, info.reload)
	elseif info.delay > 0 then
		later(weapon, info, info.delay)
	else
		eject(weapon, info)
	end
end

function Casings.reload(weapon, duration: number)
	local info = GUNS[weapon.name]
	if not (info and info.reload) then
		return
	end
	for i = 1, spent[weapon.name] or 0 do
		later(weapon, info, duration * 0.3 + i * 0.03)
	end
	spent[weapon.name] = nil
end

local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Exclude
params.RespectCanCollide = true

local function fall(casing, dt: number)
	local velocity = casing.velocity - Vector3.yAxis * workspace.Gravity * dt * 0.5
	casing.velocity -= Vector3.yAxis * workspace.Gravity * dt
	local move = velocity * dt
	local reach = if move.Magnitude > 0 then move.Unit * casing.radius else Vector3.zero
	local hit = workspace:Raycast(casing.position, move + reach, params)
	if not hit then
		casing.position += move
		casing.cframe = CFrame.new(casing.position) * casing.cframe.Rotation
			* CFrame.Angles(casing.spin.X * dt, casing.spin.Y * dt, casing.spin.Z * dt)
		return
	end
	local normal = hit.Normal
	casing.position = hit.Position + normal * casing.radius
	local into = casing.velocity:Dot(normal)
	local along = casing.velocity - normal * into
	casing.velocity = along * 0.55 - normal * into * 0.3
	casing.spin *= 0.6
	casing.cframe = CFrame.new(casing.position) * casing.cframe.Rotation
	if normal.Y > 0.6 and casing.velocity.Magnitude < 4 then
		local angle = random:NextNumber(-math.pi, math.pi)
		local heading = Vector3.new(math.cos(angle), 0, math.sin(angle))
		heading = (heading - normal * heading:Dot(normal)).Unit
		casing.cframe = CFrame.lookAlong(casing.position, heading, normal)
		casing.rest = 0
	end
end

local function step(dt: number)
	dt = math.min(dt, 1 / 20)
	local now = os.clock()
	for i = #waiting, 1, -1 do
		local item = waiting[i]
		if not item.weapon.body then
			table.remove(waiting, i)
		elseif now >= item.at then
			table.remove(waiting, i)
			eject(item.weapon, item.info)
		end
	end
	local ignore = { folder, workspace.CurrentCamera }
	local character = Players.LocalPlayer.Character
	if character then
		table.insert(ignore, character)
	end
	params.FilterDescendantsInstances = ignore
	for i = #live, 1, -1 do
		local casing = live[i]
		casing.age += dt
		if not casing.rest then
			fall(casing, dt)
			place(casing)
			if casing.age > 8 then
				remove(i)
			end
			continue
		end
		casing.rest += dt
		place(casing)
		if casing.rest >= STAY + FADE then
			remove(i)
		elseif casing.rest > STAY then
			for _, item in casing.items do
				item.part.Transparency = (casing.rest - STAY) / FADE
			end
		end
	end
end

RunService:BindToRenderStep("Casings", Enum.RenderPriority.Camera.Value + 4, step)

return Casings

local AssetService = game:GetService("AssetService")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local FAMILY = "rbxassetid://12187372847"
local CREAM = Color3.fromRGB(205, 196, 176)
local DIM = Color3.fromRGB(178, 170, 154)
local GOLD = Color3.fromRGB(214, 181, 110)
local WHITE = Color3.fromRGB(232, 232, 232)

local HudPanels = {}

local parts = nil
local points = 500
local shownSteps = nil
local ready = false
local inputKind = Enum.UserInputType.Keyboard
local ringImage: EditableImage? = nil

local function segment(px, py, ax, ay, bx, by)
	local dx, dy = bx - ax, by - ay
	local t = math.clamp(((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy), 0, 1)
	local x, y = ax + dx * t - px, ay + dy * t - py
	return math.sqrt(x * x + y * y), t
end

local function over(pixel, r, g, b, a)
	if a <= 0 then
		return
	end
	local out = a + pixel[4] * (1 - a)
	pixel[1] = (r * a + pixel[1] * pixel[4] * (1 - a)) / out
	pixel[2] = (g * a + pixel[2] * pixel[4] * (1 - a)) / out
	pixel[3] = (b * a + pixel[3] * pixel[4] * (1 - a)) / out
	pixel[4] = out
end

local function render(image: EditableImage, shade)
	local w, h = image.Size.X, image.Size.Y
	local pixels = buffer.create(w * h * 4)
	local pixel = { 0, 0, 0, 0 }
	for y = 0, h - 1 do
		for x = 0, w - 1 do
			pixel[1], pixel[2], pixel[3], pixel[4] = 0, 0, 0, 0
			shade(x + 0.5, y + 0.5, pixel)
			local i = (y * w + x) * 4
			buffer.writeu8(pixels, i, math.floor(pixel[1]))
			buffer.writeu8(pixels, i + 1, math.floor(pixel[2]))
			buffer.writeu8(pixels, i + 2, math.floor(pixel[3]))
			buffer.writeu8(pixels, i + 3, math.floor(pixel[4] * 255))
		end
	end
	image:WritePixelsBuffer(Vector2.zero, image.Size, pixels)
end

local function canvas(w: number, h: number, shade): EditableImage?
	local ok, result = pcall(function()
		local image = assert(AssetService:CreateEditableImage({ Size = Vector2.new(w, h) }), "out of image memory")
		render(image, shade)
		return image
	end)
	if not ok then
		warn("[HudPanels] image unavailable:", result)
		return nil
	end
	return result
end

local function stroke(pixel, px, py, a, b, width, from, to)
	local d, t = segment(px, py, a[1], a[2], b[1], b[2])
	local cover = math.clamp(width / 2 + 0.5 - d, 0, 1)
	over(pixel, from[1] + (to[1] - from[1]) * t, from[2] + (to[2] - from[2]) * t, from[3] + (to[3] - from[3]) * t,
		cover * (from[4] + (to[4] - from[4]) * t))
end

local function slotShade(x, y, pixel)
	local dim, faint, bright = { 130, 130, 128, 0.55 }, { 110, 110, 108, 0.45 }, { 238, 238, 238, 1 }
	stroke(pixel, x, y, { 5, 5 }, { 79, 5 }, 5, faint, dim)
	stroke(pixel, x, y, { 5, 5 }, { 5, 63 }, 5, faint, bright)
	stroke(pixel, x, y, { 79, 5 }, { 79, 63 }, 5, dim, bright)
	stroke(pixel, x, y, { 5, 63 }, { 42, 80 }, 7, bright, bright)
	stroke(pixel, x, y, { 42, 80 }, { 79, 63 }, 7, bright, bright)
end

local function badgeShade(x, y, pixel)
	local outline = { { 4, 9 }, { 11, 5 }, { 18, 3 }, { 25, 5 }, { 32, 9 }, { 29, 27 }, { 18, 37 }, { 7, 27 }, { 4, 9 } }
	local gold = { 226, 196, 122, 1 }
	for i = 1, #outline - 1 do
		stroke(pixel, x, y, outline[i], outline[i + 1], 3, gold, gold)
	end
end

local function grenadeShade(x, y, pixel)
	local body = ((x - 17) / 14) ^ 2 + ((y - 28) / 15) ^ 2
	if body < 1 then
		local light = math.clamp(150 - math.sqrt((x - 12) ^ 2 + (y - 22) ^ 2) * 5, 55, 150)
		if math.abs(y - 25) < 1.2 or math.abs(y - 33) < 1.2 or math.abs(x - 12) < 1.2 or math.abs(x - 22) < 1.2 then
			light *= 0.55
		end
		over(pixel, light, light, light * 0.96, math.clamp((1 - body) * 8, 0, 1))
	end
	if x > 10 and x < 24 and y > 6 and y < 14 then
		over(pixel, 165, 163, 155, 1)
	end
	local metal = { 180, 177, 168, 1 }
	stroke(pixel, x, y, { 20, 6 }, { 32, 12 }, 4, metal, metal)
	stroke(pixel, x, y, { 32, 12 }, { 32, 26 }, 4, metal, metal)
end

local function radius(t: number, width: number): number
	if t < 0.42 then
		return width * math.sin(t / 0.42 * math.pi / 2) ^ 0.85
	elseif t > 0.6 and t < 0.66 then
		return width * 0.76
	end
	return width
end

local function bullet(pixel, x, y, tip, base, width)
	local dx, dy = base[1] - tip[1], base[2] - tip[2]
	local length = math.sqrt(dx * dx + dy * dy)
	local ux, uy = dx / length, dy / length
	local u = (x - tip[1]) * ux + (y - tip[2]) * uy
	local v = (y - tip[2]) * ux - (x - tip[1]) * uy
	if u < -3 or u > length + 3 then
		return
	end
	local r = radius(math.clamp(u / length, 0.01, 1), width)
	local inside = math.min(r - math.abs(v), u, length - u)
	local edge = math.clamp(inside + 3.5, 0, 1)
	over(pixel, 222, 212, 192, edge)
	local fill = math.clamp(inside + 0.5, 0, 1)
	local across = v / math.max(r, 1)
	local light = 52 + 120 * math.max(1 - math.abs(across + 0.35) * 1.8, 0) + math.noise(x * 0.35, y * 0.35) * 26
	light = math.clamp(light, 30, 200)
	over(pixel, light, light, light, fill)
end

local function bulletShade(x, y, pixel)
	bullet(pixel, x, y, { 40, 57 }, { 206, 166 }, 18)
	bullet(pixel, x, y, { 54, 121 }, { 191, 209 }, 15)
end

local function ringShade(progress: number, active: boolean)
	return function(x, y, pixel)
		local dx, dy = x - 136, y - 136
		local d = math.sqrt(dx * dx + dy * dy)
		local cover = math.clamp(4.5 - math.abs(d - 129), 0, 1)
		if cover <= 0 then
			return
		end
		local angle = (math.atan2(dx, -dy) / (math.pi * 2)) % 1
		if progress > 0 and angle <= progress then
			if active then
				over(pixel, 255, 232, 170, cover)
			else
				over(pixel, GOLD.R * 255, GOLD.G * 255, GOLD.B * 255, cover * 0.85)
			end
		else
			over(pixel, 190, 185, 175, cover * 0.2)
		end
	end
end

local function group(parent: Instance, size: Vector2, anchor: Vector2, position: UDim2)
	local frame = Instance.new("Frame")
	frame.BackgroundTransparency = 1
	frame.Size = UDim2.fromOffset(size.X, size.Y)
	frame.AnchorPoint = anchor
	frame.Position = position
	local scale = Instance.new("UIScale")
	scale.Parent = frame
	frame.Parent = parent
	return frame, scale
end

local function text(parent: Instance, size: number, weight: Enum.FontWeight, color: Color3, box: Vector2,
	anchor: Vector2, position: Vector2, align: Enum.TextXAlignment?): TextLabel
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.FontFace = Font.new(FAMILY, weight)
	label.TextSize = size
	label.TextColor3 = color
	label.TextStrokeTransparency = 0.75
	label.Size = UDim2.fromOffset(box.X, box.Y)
	label.AnchorPoint = anchor
	label.Position = UDim2.fromOffset(position.X, position.Y)
	label.TextXAlignment = align or Enum.TextXAlignment.Center
	label.Parent = parent
	return label
end

local function picture(parent: Instance, image: EditableImage?, size: Vector2, position: Vector2): ImageLabel
	local label = Instance.new("ImageLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromOffset(size.X, size.Y)
	label.Position = UDim2.fromOffset(position.X, position.Y)
	if image then
		label.ImageContent = Content.fromObject(image)
	end
	label.Parent = parent
	return label
end

local function round(parent: Instance, radiusOf: UDim)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = radiusOf
	corner.Parent = parent
end

local function outline(parent: Instance, color: Color3, thickness: number)
	local line = Instance.new("UIStroke")
	line.Color = color
	line.Thickness = thickness
	line.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	line.Parent = parent
end

local function keycap(parent: Instance, name: string, x: number): Frame
	local cap = Instance.new("Frame")
	cap.AnchorPoint = Vector2.new(0.5, 0.5)
	cap.Position = UDim2.fromOffset(x, 181)
	cap.Size = UDim2.fromOffset(34, 17)
	cap.BackgroundColor3 = Color3.new(0, 0, 0)
	cap.BackgroundTransparency = 0.45
	cap.BorderSizePixel = 0
	round(cap, UDim.new(0, 7))
	outline(cap, CREAM, 1.5)
	text(cap, 14, Enum.FontWeight.Bold, WHITE, Vector2.new(34, 17), Vector2.zero, Vector2.zero).Text = name
	cap.Parent = parent
	return cap
end

local function buildCard(gui: ScreenGui)
	local card, scale = group(gui, Vector2.new(330, 140), Vector2.new(0, 1), UDim2.new(0, 24, 1, -24))

	local face = Instance.new("ImageLabel")
	face.Position = UDim2.fromOffset(6, 6)
	face.Size = UDim2.fromOffset(119, 119)
	face.BackgroundColor3 = Color3.fromRGB(34, 30, 27)
	face.BorderSizePixel = 0
	face.Image = `rbxthumb://type=AvatarHeadShot&id={Players.LocalPlayer.UserId}&w=150&h=150`
	round(face, UDim.new(1, 0))
	outline(face, GOLD, 6)
	face.Parent = card

	local badge = canvas(36, 40, badgeShade)
	for i = 0, 2 do
		picture(card, badge, Vector2.new(18, 20), Vector2.new(36 + i * 20, 96))
	end

	local score = text(card, 54, Enum.FontWeight.Medium, DIM, Vector2.new(190, 54), Vector2.new(0, 0.5),
		Vector2.new(144, 57), Enum.TextXAlignment.Left)
	score.Text = tostring(points)

	local slot = canvas(84, 86, slotShade)
	for i = 0, 3 do
		picture(card, slot, Vector2.new(42, 43), Vector2.new(137 + i * 47, 95))
	end
	return card, scale, score
end

local function buildArsenal(gui: ScreenGui, activate: () -> ())
	local panel, scale = group(gui, Vector2.new(270, 196), Vector2.new(1, 1), UDim2.new(1, -20, 1, -20))
	local weapon = Instance.new("Frame")
	weapon.BackgroundTransparency = 1
	weapon.Size = UDim2.fromScale(1, 1)
	weapon.Parent = panel

	local clip = text(weapon, 60, Enum.FontWeight.Medium, CREAM, Vector2.new(120, 52), Vector2.new(0.5, 0.5),
		Vector2.new(24, 30))
	local reserve = text(weapon, 25, Enum.FontWeight.Regular, DIM, Vector2.new(80, 24), Vector2.new(0.5, 0.5),
		Vector2.new(25, 65))
	picture(weapon, canvas(36, 46, grenadeShade), Vector2.new(18, 23), Vector2.new(63, 42))
	local grenades = text(weapon, 34, Enum.FontWeight.Regular, CREAM, Vector2.new(30, 34), Vector2.new(0.5, 0.5),
		Vector2.new(99, 54))
	local name = text(weapon, 24, Enum.FontWeight.Medium, DIM, Vector2.new(220, 24), Vector2.new(1, 0.5),
		Vector2.new(120, 87), Enum.TextXAlignment.Right)

	local button = Instance.new("TextButton")
	button.Name = "Ability"
	button.Text = ""
	button.AutoButtonColor = false
	button.BackgroundTransparency = 1
	button.Position = UDim2.fromOffset(132, 20)
	button.Size = UDim2.fromOffset(136, 136)
	round(button, UDim.new(1, 0))
	button.Parent = panel
	button.Activated:Connect(activate)

	ringImage = canvas(272, 272, ringShade(0, false))
	picture(button, ringImage, Vector2.new(136, 136), Vector2.zero)
	local bullets = picture(button, canvas(272, 272, bulletShade), Vector2.new(136, 136), Vector2.zero)

	local left = keycap(panel, "LB", 165)
	local plus = text(panel, 20, Enum.FontWeight.Medium, DIM, Vector2.new(20, 20), Vector2.new(0.5, 0.5),
		Vector2.new(194, 180))
	plus.Text = "+"
	local right = keycap(panel, "RB", 223)
	local single = keycap(panel, "X", 200)

	return {
		arsenal = panel, arsenalScale = scale, weapon = weapon, clip = clip, reserve = reserve,
		grenades = grenades, name = name, bullets = bullets, pad = { left, plus, right }, single = single,
	}
end

local function prompts(kind: Enum.UserInputType)
	inputKind = kind
	if not parts then
		return
	end
	local pad = kind.Name:sub(1, 7) == "Gamepad"
	local touch = kind == Enum.UserInputType.Touch
	for _, item in parts.pad do
		item.Visible = pad
	end
	parts.single.Visible = not pad and (not touch or ready)
	parts.single:FindFirstChildOfClass("TextLabel").Text = if touch then "TAP" else "X"
end

local function layout()
	if not parts then
		return
	end
	local view = workspace.CurrentCamera.ViewportSize
	local scale = math.clamp(view.Y / 900, 0.55, 1.5)
	parts.cardScale.Scale = scale
	parts.arsenalScale.Scale = scale
	if UserInputService.TouchEnabled then
		parts.card.AnchorPoint = Vector2.new(0, 0)
		parts.card.Position = UDim2.fromOffset(60, 64)
		parts.arsenal.Position = UDim2.new(1, -12, 1, -8)
	else
		parts.card.AnchorPoint = Vector2.new(0, 1)
		parts.card.Position = UDim2.new(0, 24, 1, -24)
		parts.arsenal.Position = UDim2.new(1, -20, 1, -20)
	end
end

function HudPanels.start(activate: () -> ())
	if parts then
		return
	end
	local gui = Instance.new("ScreenGui")
	gui.Name = "PlayerHud"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 25
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	local card, cardScale, score = buildCard(gui)
	parts = buildArsenal(gui, activate)
	parts.card, parts.cardScale, parts.score = card, cardScale, score
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

	layout()
	workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(layout)
	prompts(UserInputService:GetLastInputType())
	UserInputService.LastInputTypeChanged:Connect(prompts)
end

function HudPanels.setPoints(value: number)
	points = value
	if parts then
		parts.score.Text = tostring(value)
	end
end

function HudPanels.update(armed: boolean, name: string, state, grenades: number, charge: number, active: boolean)
	if not parts then
		return
	end
	parts.weapon.Visible = armed
	parts.name.Text = string.upper(name)
	parts.grenades.Text = if active then "∞" else tostring(grenades)
	if not state then
		parts.clip.Text, parts.reserve.Text = "", ""
	else
		local infinite = active or state.size >= 999
		parts.clip.TextSize = if state.left then 42 else 60
		parts.clip.Text = if infinite then "∞"
			elseif state.left then `{state.left} | {state.right}`
			else tostring(state.right)
		parts.reserve.Text = if infinite then "" else tostring(state.reserve)
	end
	local steps = if active then math.ceil(charge * 60) else math.floor(charge * 60 + 0.01)
	local key = if active then -steps else steps
	if key ~= shownSteps then
		shownSteps = key
		ready = not active and steps >= 60
		parts.bullets.ImageTransparency = if active or ready then 0 else 0.6
		if ringImage then
			render(ringImage, ringShade(steps / 60, active))
		end
		prompts(inputKind)
	end
end

return HudPanels

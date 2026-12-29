local AssetService = game:GetService("AssetService")

local CREAM = Color3.fromRGB(205, 196, 176)
local GOLD = Color3.fromRGB(214, 181, 110)
local DARK = Color3.fromRGB(14, 11, 10)
local FAMILY = "rbxassetid://12187372847"
local SIZE = 96

local TouchStyle = {}

TouchStyle.Cream = CREAM
TouchStyle.Gold = GOLD
TouchStyle.Dark = DARK
TouchStyle.Font = Font.new(FAMILY, Enum.FontWeight.SemiBold)

local icons = {}

local function segment(x: number, y: number, a, b): number
	local dx, dy = b[1] - a[1], b[2] - a[2]
	local t = math.clamp(((x - a[1]) * dx + (y - a[2]) * dy) / (dx * dx + dy * dy), 0, 1)
	local px, py = a[1] + dx * t - x, a[2] + dy * t - y
	return math.sqrt(px * px + py * py)
end

local function lines(x: number, y: number, path, width: number): number
	local d = math.huge
	for i = 1, #path - 1 do
		d = math.min(d, segment(x, y, path[i], path[i + 1]))
	end
	return math.clamp(width / 2 + 0.5 - d, 0, 1)
end

local function inside(x: number, y: number, polygon): boolean
	local result = false
	local j = #polygon
	for i = 1, #polygon do
		local a, b = polygon[i], polygon[j]
		if (a[2] > y) ~= (b[2] > y) and x < (b[1] - a[1]) * (y - a[2]) / (b[2] - a[2]) + a[1] then
			result = not result
		end
		j = i
	end
	return result
end

local function fill(x: number, y: number, polygon): number
	local count = 0
	for i = -1, 1 do
		for j = -1, 1 do
			if inside(x + i / 3, y + j / 3, polygon) then
				count += 1
			end
		end
	end
	return count / 9
end

local function arc(x: number, y: number, r: number, width: number, from: number, to: number): number
	local dx, dy = x - 48, y - 48
	local angle = (math.atan2(dx, -dy) / (math.pi * 2)) % 1
	if angle < from or angle > to then
		return 0
	end
	return math.clamp(width / 2 + 0.5 - math.abs(math.sqrt(dx * dx + dy * dy) - r), 0, 1)
end

local BULLET = { { 48, 8 }, { 57, 20 }, { 62, 36 }, { 62, 70 }, { 59, 74 }, { 62, 78 }, { 62, 88 }, { 34, 88 },
	{ 34, 78 }, { 37, 74 }, { 34, 70 }, { 34, 36 }, { 39, 20 } }

local SHAPES = {
	fire = function(x, y)
		return fill(x, y, BULLET)
	end,
	aim = function(x, y)
		return math.max(
			arc(x, y, 28, 5, 0, 1),
			lines(x, y, { { 48, 8 }, { 48, 34 } }, 5),
			lines(x, y, { { 48, 62 }, { 48, 88 } }, 5),
			lines(x, y, { { 8, 48 }, { 34, 48 } }, 5),
			lines(x, y, { { 62, 48 }, { 88, 48 } }, 5)
		)
	end,
	jump = function(x, y)
		return math.max(
			lines(x, y, { { 22, 46 }, { 48, 22 }, { 74, 46 } }, 8),
			lines(x, y, { { 22, 72 }, { 48, 48 }, { 74, 72 } }, 8)
		)
	end,
	reload = function(x, y)
		return math.max(arc(x, y, 28, 8, 0.14, 0.9), fill(x, y, { { 52, 6 }, { 76, 25 }, { 50, 36 } }))
	end,
	grenade = function(x, y)
		local body = ((x - 45) / 25) ^ 2 + ((y - 59) / 28) ^ 2
		local shade = math.clamp((1 - body) * 14, 0, 1)
		if math.abs(y - 52) < 2 or math.abs(y - 68) < 2 or math.abs(x - 45) < 2 then
			shade *= 0.45
		end
		return math.max(
			shade,
			fill(x, y, { { 33, 18 }, { 57, 18 }, { 57, 33 }, { 33, 33 } }),
			lines(x, y, { { 52, 18 }, { 72, 28 }, { 72, 56 } }, 7)
		)
	end,
	previous = function(x, y)
		return lines(x, y, { { 58, 22 }, { 34, 48 }, { 58, 74 } }, 9)
	end,
	next = function(x, y)
		return lines(x, y, { { 38, 22 }, { 62, 48 }, { 38, 74 } }, 9)
	end,
}

local function icon(kind: string): EditableImage?
	if icons[kind] ~= nil then
		return icons[kind] or nil
	end
	local ok, result = pcall(function()
		local image = assert(AssetService:CreateEditableImage({ Size = Vector2.new(SIZE, SIZE) }), "out of image memory")
		local pixels = buffer.create(SIZE * SIZE * 4)
		for y = 0, SIZE - 1 do
			for x = 0, SIZE - 1 do
				local i = (y * SIZE + x) * 4
				buffer.writeu8(pixels, i, 232)
				buffer.writeu8(pixels, i + 1, 224)
				buffer.writeu8(pixels, i + 2, 206)
				buffer.writeu8(pixels, i + 3, math.floor(SHAPES[kind](x + 0.5, y + 0.5) * 255))
			end
		end
		image:WritePixelsBuffer(Vector2.zero, image.Size, pixels)
		return image
	end)
	if not ok then
		warn("[TouchStyle] icon unavailable:", result)
		icons[kind] = false
		return nil
	end
	icons[kind] = result
	return result
end

local function round(parent: Instance)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = parent
end

local function ring(parent: Instance, color: Color3, transparency: number): UIStroke
	local line = Instance.new("UIStroke")
	line.Color = color
	line.Thickness = 2
	line.Transparency = transparency
	line.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	line.Parent = parent
	return line
end

function TouchStyle.circle(parent: Instance, size: number, transparency: number, color: Color3): Frame
	local frame = Instance.new("Frame")
	frame.Size = UDim2.fromOffset(size, size)
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.BackgroundColor3 = DARK
	frame.BackgroundTransparency = transparency
	frame.BorderSizePixel = 0
	round(frame)
	ring(frame, color, 0.35)
	frame.Parent = parent
	return frame
end

function TouchStyle.button(parent: Instance, kind: string): TextButton
	local b = Instance.new("TextButton")
	b.Name = kind
	b.Text = ""
	b.AutoButtonColor = false
	b.BackgroundColor3 = DARK
	b.BackgroundTransparency = 0.5
	b.BorderSizePixel = 0
	round(b)
	ring(b, CREAM, 0.35)

	local picture = Instance.new("ImageLabel")
	picture.BackgroundTransparency = 1
	picture.AnchorPoint = Vector2.new(0.5, 0.5)
	picture.Position = UDim2.fromScale(0.5, 0.5)
	picture.Size = UDim2.fromScale(0.62, 0.62)
	local image = icon(kind)
	if image then
		picture.ImageContent = Content.fromObject(image)
	else
		b.Text = string.upper(kind)
		b.FontFace = TouchStyle.Font
		b.TextColor3 = CREAM
		b.TextSize = 13
	end
	picture.Parent = b

	b.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
			b.BackgroundColor3 = GOLD
			local ended
			ended = input.Changed:Connect(function()
				if input.UserInputState == Enum.UserInputState.End or input.UserInputState == Enum.UserInputState.Cancel then
					b.BackgroundColor3 = DARK
					ended:Disconnect()
				end
			end)
		end
	end)
	b.Parent = parent
	return b
end

function TouchStyle.place(object: GuiObject, right: number, bottom: number, size: number)
	local camera = workspace.CurrentCamera
	local function apply()
		local k = math.clamp(camera.ViewportSize.Y / 390, 0.9, 1.5)
		object.AnchorPoint = Vector2.new(0.5, 0.5)
		object.Position = UDim2.new(1, -right * k, 1, -bottom * k)
		object.Size = UDim2.fromOffset(size * k, size * k)
	end
	apply()
	camera:GetPropertyChangedSignal("ViewportSize"):Connect(apply)
end

return TouchStyle

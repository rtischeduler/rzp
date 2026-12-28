local HealthBar = {}

local SEGMENTS = 10
local HOLD = 0.35
local DRAIN = 6
local LEFT, WIDTH, TOP, HEIGHT = 0.14, 0.83, 0.25, 0.25

local function make(class: string, props: { [string]: any }, parent: Instance): any
	local object = Instance.new(class)
	for key, value in props do
		(object :: any)[key] = value
	end
	object.Parent = parent
	return object
end

local function frame(parent: Instance, position: UDim2, size: UDim2, color: Color3, transparency: number, layer: number): Frame
	return make("Frame", {
		Position = position, Size = size, BackgroundColor3 = color, BackgroundTransparency = transparency,
		BorderSizePixel = 0, ZIndex = layer,
	}, parent)
end

local function shade(parent: Instance, top: Color3, middle: Color3, bottom: Color3)
	make("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, top),
			ColorSequenceKeypoint.new(0.45, middle),
			ColorSequenceKeypoint.new(1, bottom),
		}),
	}, parent)
end

function HealthBar.create(head: BasePart, model: Model)
	local gui = make("BillboardGui", {
		Name = "HealthBar", Adornee = head, Size = UDim2.fromScale(3.5, 0.8), StudsOffsetWorldSpace = Vector3.new(0, 1.45, 0),
		LightInfluence = 0, MaxDistance = 90, Enabled = false, ResetOnSpawn = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, model)

	for i = 1, 5 do
		local grow = i * 0.07
		local glow = frame(gui, UDim2.fromScale(LEFT - grow * 0.14, TOP - grow),
			UDim2.fromScale(WIDTH + grow * 0.28, HEIGHT + grow * 2), Color3.fromRGB(255, 30, 24), 0.88 + i * 0.022, 1)
		make("UIGradient", {
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.7),
				NumberSequenceKeypoint.new(0.18, 0),
				NumberSequenceKeypoint.new(0.82, 0),
				NumberSequenceKeypoint.new(1, 0.7),
			}),
		}, glow)
	end

	make("TextLabel", {
		Position = UDim2.fromScale(LEFT, TOP + HEIGHT + 0.05), Size = UDim2.fromScale(0.4, 0.24), BackgroundTransparency = 1,
		Text = "ZOMBIE", TextScaled = true, TextXAlignment = Enum.TextXAlignment.Left, Font = Enum.Font.Gotham,
		TextColor3 = Color3.fromRGB(245, 232, 230), TextStrokeColor3 = Color3.fromRGB(40, 0, 0), TextStrokeTransparency = 0.5,
		ZIndex = 3,
	}, gui)

	local diamond = frame(gui, UDim2.fromScale(0.057, TOP + HEIGHT / 2), UDim2.fromScale(0.069, 0.3), Color3.new(1, 1, 1), 0, 3)
	diamond.AnchorPoint = Vector2.new(0.5, 0.5)
	diamond.Rotation = 45
	shade(diamond, Color3.fromRGB(255, 104, 88), Color3.fromRGB(232, 30, 30), Color3.fromRGB(148, 4, 14))
	make("UIStroke", { Color = Color3.fromRGB(8, 0, 0), Thickness = 1.5, LineJoinMode = Enum.LineJoinMode.Miter }, diamond)

	local back = frame(gui, UDim2.fromScale(LEFT, TOP), UDim2.fromScale(WIDTH, HEIGHT), Color3.fromRGB(22, 6, 7), 0.15, 2)
	make("UIStroke", { Color = Color3.fromRGB(8, 0, 0), Thickness = 1.5, LineJoinMode = Enum.LineJoinMode.Miter }, back)

	local trail = frame(back, UDim2.fromScale(0, 0), UDim2.fromScale(1, 1), Color3.new(1, 1, 1), 0, 3)
	shade(trail, Color3.fromRGB(148, 38, 34), Color3.fromRGB(112, 16, 18), Color3.fromRGB(66, 4, 8))

	local fill = frame(back, UDim2.fromScale(0, 0), UDim2.fromScale(1, 1), Color3.new(1, 1, 1), 0, 4)
	shade(fill, Color3.fromRGB(255, 104, 88), Color3.fromRGB(232, 30, 30), Color3.fromRGB(148, 4, 14))

	local shine = frame(fill, UDim2.fromScale(0, 0.08), UDim2.fromScale(1, 0.24), Color3.fromRGB(255, 220, 210), 0.72, 5)

	for i = 1, SEGMENTS - 1 do
		local line = frame(back, UDim2.new(i / SEGMENTS, 0, 0, 0), UDim2.new(0, 1, 1, 0), Color3.fromRGB(24, 0, 2), 0.75, 6)
		line.Name = "Divider"
	end

	local faded = {}
	for _, object in gui:GetDescendants() do
		if object:IsA("GuiObject") then
			table.insert(faded, { object = object, key = "BackgroundTransparency", base = object.BackgroundTransparency })
			if object:IsA("TextLabel") then
				table.insert(faded, { object = object, key = "TextTransparency", base = 0 })
				table.insert(faded, { object = object, key = "TextStrokeTransparency", base = object.TextStrokeTransparency })
			end
		elseif object:IsA("UIStroke") then
			table.insert(faded, { object = object, key = "Transparency", base = 0 })
		end
	end

	return { gui = gui, fill = fill, trail = trail, faded = faded, shown = 1, lag = 1, wait = 0, gone = 0, done = false }
end

function HealthBar.update(bar, ratio: number, dt: number)
	ratio = math.clamp(ratio, 0, 1)
	if bar.done or (ratio >= 1 and not bar.gui.Enabled) then
		return
	end
	bar.gui.Enabled = true
	if ratio < bar.shown then
		bar.wait = HOLD
	end
	bar.shown = ratio
	bar.wait -= dt
	if bar.lag < ratio then
		bar.lag = ratio
	elseif bar.wait <= 0 then
		bar.lag = math.max(ratio, bar.lag - math.max((bar.lag - ratio) * DRAIN, 0.12) * dt)
	end
	bar.fill.Size = UDim2.fromScale(ratio, 1)
	bar.fill.Visible = ratio > 0
	bar.trail.Size = UDim2.fromScale(bar.lag, 1)
	bar.trail.Visible = bar.lag > 0
	if ratio <= 0 then
		bar.gone += dt
		local amount = math.clamp((bar.gone - 0.9) / 0.5, 0, 1)
		for _, item in bar.faded do
			item.object[item.key] = item.base + (1 - item.base) * amount
		end
		if amount >= 1 then
			bar.gui.Enabled = false
			bar.done = true
		end
	end
end

return HealthBar

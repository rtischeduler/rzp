local AssetService = game:GetService("AssetService")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local WHITE = Color3.fromRGB(238, 238, 238)
local RED = Color3.fromRGB(219, 81, 64)
local MARK_TIME = 0.12

local Hud = {}

local crosshair: Frame? = nil
local marker: Frame? = nil
local bars = {}
local markUntil = 0

local function screen(name: string, order: number): ScreenGui
	local gui = Instance.new("ScreenGui")
	gui.Name = name
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.ScreenInsets = Enum.ScreenInsets.None
	gui.DisplayOrder = order
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	return gui
end

local function frame(parent: Instance, size: UDim2, position: UDim2): Frame
	local f = Instance.new("Frame")
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Size = size
	f.Position = position
	f.BorderSizePixel = 0
	f.BackgroundTransparency = 1
	f.Parent = parent
	return f
end

local function line(parent: Instance, size: UDim2, position: UDim2): Frame
	local f = frame(parent, size, position)
	f.BackgroundColor3 = Color3.new(1, 1, 1)
	f.BackgroundTransparency = 0.08
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.new(0, 0, 0)
	stroke.Transparency = 0.5
	stroke.Thickness = 1
	stroke.Parent = f
	return f
end

local function vignette(parent: ScreenGui)
	local n = 256
	local image = AssetService:CreateEditableImage({ Size = Vector2.new(n, n) })
	local pixels = buffer.create(n * n * 4)
	for y = 0, n - 1 do
		for x = 0, n - 1 do
			local u, v = (x + 0.5) / n * 2 - 1, (y + 0.5) / n * 2 - 1
			local r = math.sqrt((u * u + v * v) / 2)
			local alpha = math.clamp((r - 0.45) / 0.55, 0, 1) * 128
			local i = (y * n + x) * 4
			buffer.writeu8(pixels, i, 3)
			buffer.writeu8(pixels, i + 1, 5)
			buffer.writeu8(pixels, i + 2, 4)
			buffer.writeu8(pixels, i + 3, math.floor(alpha + math.random()))
		end
	end
	image:WritePixelsBuffer(Vector2.zero, image.Size, pixels)
	local label = Instance.new("ImageLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.ImageContent = Content.fromObject(image)
	label.Parent = parent
end

function Hud.start()
	if crosshair then
		return
	end
	local back = screen("Vignette", -10)
	local gui = screen("Hud", 10)

	local cross = frame(gui, UDim2.fromOffset(30, 30), UDim2.fromScale(0.5, 0.5))
	line(cross, UDim2.fromOffset(2, 8), UDim2.new(0.5, 0, 0, 4))
	line(cross, UDim2.fromOffset(2, 8), UDim2.new(0.5, 0, 1, -4))
	line(cross, UDim2.fromOffset(8, 2), UDim2.new(0, 4, 0.5, 0))
	line(cross, UDim2.fromOffset(8, 2), UDim2.new(1, -4, 0.5, 0))
	cross.Visible = false
	crosshair = cross

	local mark = frame(gui, UDim2.fromScale(34 / 480, 34 / 480), UDim2.fromScale(0.5, 0.5))
	mark.SizeConstraint = Enum.SizeConstraint.RelativeYY
	for _, corner in { { -1, -1, 45 }, { 1, -1, -45 }, { -1, 1, -45 }, { 1, 1, 45 } } do
		local bar = line(mark, UDim2.new(0.34, 0, 0, 2), UDim2.fromScale(0.5 + corner[1] * 0.27, 0.5 + corner[2] * 0.27))
		bar.Rotation = corner[3]
		table.insert(bars, bar)
	end
	mark.Visible = false
	marker = mark

	task.spawn(function()
		local ok, problem = pcall(vignette, back)
		if not ok then
			warn("[Hud] vignette unavailable:", problem)
		end
	end)
end

function Hud.shot(struck: boolean)
	markUntil = os.clock() + MARK_TIME
	for _, bar in bars do
		bar.BackgroundColor3 = if struck then RED else WHITE
	end
end

function Hud.update(armed: boolean, aim: number)
	if not crosshair or not marker then
		return
	end
	UserInputService.MouseIconEnabled = false
	crosshair.Visible = armed and aim < 0.5
	marker.Visible = armed and os.clock() < markUntil
end

return Hud

local SIZE = 256
local TILE = 14

local WeaponFinish = {}

local textures = {}

local function hash(x: number, y: number, seed: number): number
	local n = math.sin(x * 127.1 + y * 311.7 + seed * 74.7) * 43758.5453
	return n - math.floor(n)
end

local function noise(u: number, v: number, px: number, py: number, seed: number): number
	local x, y = u * px, v * py
	local x0, y0 = math.floor(x), math.floor(y)
	local fx, fy = x - x0, y - y0
	fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
	local a, b = hash(x0 % px, y0 % py, seed), hash((x0 + 1) % px, y0 % py, seed)
	local c, d = hash(x0 % px, (y0 + 1) % py, seed), hash((x0 + 1) % px, (y0 + 1) % py, seed)
	return (a + (b - a) * fx) * (1 - fy) + (c + (d - c) * fx) * fy
end

local function fbm(u: number, v: number, px: number, py: number, seed: number): number
	return noise(u, v, px, py, seed) * 0.55 + noise(u, v, px * 2, py * 2, seed + 1) * 0.28
		+ noise(u, v, px * 4, py * 4, seed + 2) * 0.17
end

local function step(low: number, high: number, x: number): number
	local t = math.clamp((x - low) / (high - low), 0, 1)
	return t * t * (3 - 2 * t)
end

local function mix(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function steel(u, v, r, g, b)
	local light = 0.299 * r + 0.587 * g + 0.114 * b
	local high, low = math.max(r, g, b), math.min(r, g, b)
	if (high - low) / math.max(high, 1) < 0.3 then
		local base = 18 + light * 0.34
		r, g, b = base * 1.02, base, base * 0.97
	else
		r, g, b = r * 0.66, g * 0.64, b * 0.66
	end
	local shade = 0.78 + fbm(u, v, 5, 5, 3) * 0.46
	r, g, b = r * shade, g * shade, b * shade
	local rough, metal = 0.38 + fbm(u, v, 9, 9, 5) * 0.16, 0.7

	local grime = step(0.52, 0.72, fbm(u, v, 6, 6, 11))
	r, g, b = mix(r, 34, grime * 0.7), mix(g, 26, grime * 0.7), mix(b, 18, grime * 0.7)
	rough, metal = mix(rough, 0.85, grime), mix(metal, 0.2, grime)

	local wear = step(0.62, 0.8, fbm(u, v, 8, 8, 23)) * step(0.35, 0.7, fbm(u, v, 24, 24, 29))
	r, g, b = mix(r, 128, wear * 0.55), mix(g, 122, wear * 0.55), mix(b, 112, wear * 0.55)
	rough, metal = mix(rough, 0.3, wear), mix(metal, 0.9, wear)

	local warp = noise(u, v, 4, 4, 31) * 2
	local scratch = step(0.86, 0.95, noise(u + v * 0.0, v + warp * 0.012, 7, 96, 37))
		* step(0.55, 0.75, noise(u, v, 11, 11, 41))
	r, g, b = mix(r, 150, scratch * 0.6), mix(g, 144, scratch * 0.6), mix(b, 134, scratch * 0.6)
	rough = mix(rough, 0.25, scratch)

	local dust = step(0.8, 0.92, noise(u, v, 128, 128, 43))
	r, g, b = mix(r, 112, dust * 0.35), mix(g, 100, dust * 0.35), mix(b, 80, dust * 0.35)
	return r, g, b, rough, metal
end

local function wood(u, v, r, g, b)
	r, g, b = r * 0.56, g * 0.52, b * 0.5
	local bend = fbm(u, v, 3, 4, 51) * 3.2
	local ring = 0.5 + 0.5 * math.sin((v * 17 + bend) * math.pi * 2)
	local line = ring * ring * ring
	local fibre = noise(u, v, 6, 128, 53)
	local shade = (0.82 + fbm(u, v, 3, 12, 57) * 0.55) * (1 - line * 0.42) * (0.82 + fibre * 0.36)
	r, g, b = r * shade, g * shade, b * shade
	local pore = step(0.78, 0.9, noise(u, v, 40, 160, 59))
	r, g, b = mix(r, 14, pore * 0.7), mix(g, 8, pore * 0.7), mix(b, 4, pore * 0.7)
	local grime = step(0.55, 0.78, fbm(u, v, 5, 5, 61))
	r, g, b = mix(r, 24, grime * 0.55), mix(g, 17, grime * 0.55), mix(b, 11, grime * 0.55)
	local rough = mix(0.48 + pore * 0.25, 0.8, grime)
	local wear = step(0.68, 0.84, fbm(u, v, 7, 7, 67)) * noise(u, v, 24, 96, 71)
	r, g, b = mix(r, 122, wear * 0.45), mix(g, 82, wear * 0.45), mix(b, 50, wear * 0.45)
	return r, g, b, rough, 0
end

local function kindOf(material: string): string?
	if material == "Wood" or material == "WoodPlanks" then
		return "wood"
	elseif material == "Metal" or material == "Plastic" or material == "SmoothPlastic" then
		return "steel"
	end
	return nil
end

function WeaponFinish.handles(material: string): boolean
	return kindOf(material) ~= nil
end

function WeaponFinish.paint(material: string, r: number, g: number, b: number, size: number)
	local shade = if kindOf(material) == "wood" then wood else steel
	local plastic = material == "Plastic" or material == "SmoothPlastic"
	local color, rough, metal = buffer.create(size * size * 4), buffer.create(size * size * 4), buffer.create(size * size * 4)
	for y = 0, size - 1 do
		for x = 0, size - 1 do
			local cr, cg, cb, cRough, cMetal = shade(x / size, y / size, r, g, b)
			if plastic then
				cRough, cMetal = math.max(cRough, 0.55), cMetal * 0.2
			end
			local at = (y * size + x) * 4
			buffer.writeu32(color, at, 0xFF000000 + math.clamp(cb // 1, 0, 255) * 65536
				+ math.clamp(cg // 1, 0, 255) * 256 + math.clamp(cr // 1, 0, 255))
			buffer.writeu32(rough, at, 0xFF000000 + (math.clamp(cRough, 0, 1) * 255 // 1) * 0x010101)
			buffer.writeu32(metal, at, 0xFF000000 + (math.clamp(cMetal, 0, 1) * 255 // 1) * 0x010101)
		end
	end
	return color, rough, metal
end

function WeaponFinish.skin(w: number, h: number, pixels: buffer)
	local k = math.clamp(256 // math.max(w, h), 1, 4)
	local width, height = w * k, h * k
	local color = buffer.create(width * height * 4)
	local rough, metal = buffer.create(width * height * 4), buffer.create(width * height * 4)
	for y = 0, height - 1 do
		for x = 0, width - 1 do
			local from = ((y // k) * w + x // k) * 4
			local r, g, b = buffer.readu8(pixels, from), buffer.readu8(pixels, from + 1), buffer.readu8(pixels, from + 2)
			local high, low = math.max(r, g, b), math.min(r, g, b)
			local saturation = (high - low) / math.max(high, 1)
			local brown = r > g and g >= b and saturation > 0.3 and g < r * 0.76 and r < 200
			local u, v = x / width, y / height
			local cr, cg, cb, cRough, cMetal
			if brown then
				cr, cg, cb, cRough, cMetal = wood(u, v, r, g, b)
			elseif saturation < 0.3 then
				cr, cg, cb, cRough, cMetal = steel(u, v, r, g, b)
			else
				local shade = 0.7 + fbm(u, v, 9, 9, 83) * 0.4
				cr, cg, cb, cRough, cMetal = r * shade, g * shade, b * shade, 0.6, 0.2
			end
			local at = (y * width + x) * 4
			buffer.writeu32(color, at, 0xFF000000 + math.clamp(cb // 1, 0, 255) * 65536
				+ math.clamp(cg // 1, 0, 255) * 256 + math.clamp(cr // 1, 0, 255))
			buffer.writeu32(rough, at, 0xFF000000 + (math.clamp(cRough, 0, 1) * 255 // 1) * 0x010101)
			buffer.writeu32(metal, at, 0xFF000000 + (math.clamp(cMetal, 0, 1) * 255 // 1) * 0x010101)
		end
	end
	return width, height, color, rough, metal
end

function WeaponFinish.image(width: number, height: number, pixels: buffer): EditableImage
	local AssetService = game:GetService("AssetService")
	local image = assert(AssetService:CreateEditableImage({ Size = Vector2.new(width, height) }), "out of image memory")
	image:WritePixelsBuffer(Vector2.zero, Vector2.new(width, height), pixels)
	return image
end

function WeaponFinish.appearance(color: EditableImage, rough: EditableImage, metal: EditableImage): SurfaceAppearance
	return game:GetService("AssetService"):CreateSurfaceAppearanceAsync({
		ColorMap = Content.fromObject(color),
		RoughnessMap = Content.fromObject(rough),
		MetalnessMap = Content.fromObject(metal),
	})
end

function WeaponFinish.unwrap(mesh: EditableMesh, size: Vector3?)
	local low, high = Vector3.one * math.huge, -Vector3.one * math.huge
	for _, v in mesh:GetVertices() do
		local p = mesh:GetPosition(v)
		low, high = low:Min(p), high:Max(p)
	end
	local extent = (high - low):Max(Vector3.one * 1e-4)
	local factor = if size then size / extent else Vector3.one
	local length = extent * factor
	for _, face in mesh:GetFaces() do
		local ids = mesh:GetFaceVertices(face)
		local p = {}
		for i, v in ids do
			p[i] = mesh:GetPosition(v) * factor
		end
		local normal = (p[2] - p[1]):Cross(p[3] - p[1]):Abs()
		local u, w = "X", "Y"
		if normal.X >= normal.Y and normal.X >= normal.Z then
			u, w = "Z", "Y"
		elseif normal.Y >= normal.Z then
			u, w = "Z", "X"
		end
		if (length :: any)[w] > (length :: any)[u] then
			u, w = w, u
		end
		local uvs = {}
		for i, point in p do
			uvs[i] = mesh:AddUV(Vector2.new((point :: any)[u], (point :: any)[w]) / TILE)
		end
		mesh:SetFaceUVs(face, uvs)
	end
end

function WeaponFinish.apply(part: MeshPart, material: string, rgb: { number })
	if not kindOf(material) then
		return
	end
	local key = `{material}:{table.concat(rgb, ",")}`
	local ok, problem = pcall(function()
		local made = textures[key]
		if not made then
			local color, rough, metal = WeaponFinish.paint(material, rgb[1], rgb[2], rgb[3], SIZE)
			made = {
				WeaponFinish.image(SIZE, SIZE, color), WeaponFinish.image(SIZE, SIZE, rough),
				WeaponFinish.image(SIZE, SIZE, metal),
			}
			textures[key] = made
		end
		local look = WeaponFinish.appearance(made[1], made[2], made[3])
		local old = part:FindFirstChildOfClass("SurfaceAppearance")
		if old then
			old:Destroy()
		end
		look.Parent = part
	end)
	if not ok then
		warn("[WeaponFinish] " .. material .. " finish unavailable: " .. tostring(problem))
	end
end

return WeaponFinish

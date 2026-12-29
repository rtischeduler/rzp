local WeaponFinish = {}

local function grey(r: number, g: number, b: number): boolean
	local high, low = math.max(r, g, b), math.min(r, g, b)
	return (high - low) / math.max(high, 1) < 0.3
end

function WeaponFinish.shade(r: number, g: number, b: number): (number, number, number, boolean)
	if grey(r, g, b) then
		local base = 16 + (0.299 * r + 0.587 * g + 0.114 * b) * 0.36
		return base * 1.02, base, base * 0.96, false
	elseif r > g and g >= b and g < r * 0.76 and r < 200 then
		return r * 0.56, g * 0.52, b * 0.5, true
	end
	return r * 0.72, g * 0.7, b * 0.68, false
end

function WeaponFinish.apply(part: BasePart, material: string, rgb: { number })
	local wood = material == "Wood" or material == "WoodPlanks"
	if not (wood or material == "Metal" or material == "Plastic" or material == "SmoothPlastic") then
		return
	end
	local r, g, b
	if wood then
		r, g, b = rgb[1] * 0.68, rgb[2] * 0.66, rgb[3] * 0.66
	else
		r, g, b = WeaponFinish.shade(rgb[1], rgb[2], rgb[3])
		r, g, b = r * 1.25, g * 1.25, b * 1.25
	end
	part.Material = if wood then Enum.Material.Wood else Enum.Material.Metal
	part.MaterialVariant = if wood then "RzpWood" else "RzpSteel"
	part.Color = Color3.fromRGB(math.min(r, 255), math.min(g, 255), math.min(b, 255))
end

return WeaponFinish

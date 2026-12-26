--!native
--!optimize 2
-- Motion blur composition, safe to run in parallel. `source` is a traced copy of a view `overscan`
-- times wider than the screen, 8 bytes per pixel: r, g, b, kind (0 sky, 1 world, 2 stays sharp),
-- f32 depth. Writes rows firstRow..lastRow as RGBA, plus one depth layer byte per pixel.
local Blur = {}

-- distances of the floating planes the blur is drawn on; anything nearer than a plane covers it
Blur.Planes = { 2 } -- one image: Roblox updates only one EditableImage per frame

local SKY_DEPTH = 1e5

function Blur.compose(source: buffer, out: buffer, layers: buffer, w: number, h: number,
	firstRow: number, lastRow: number, tanX: number, tanY: number, sourceCF: CFrame, nowCF: CFrame,
	beforeCF: CFrame, taps: number, maxLength: number, opacity: number, overscan: number)
	local nowToSource = sourceCF:ToObjectSpace(nowCF)
	local nowToBefore = beforeCF:ToObjectSpace(nowCF)
	local maxPixels = maxLength * w
	local midX, midY = (w - 1) / 2, (h - 1) / 2
	local lastR, lastG, lastB = 0, 0, 0

	local function project(p: Vector3): (boolean, number, number)
		local z = -p.Z
		if z < 0.1 then
			return false, 0, 0
		end
		return true, (p.X / z / tanX + 1) * 0.5 * w - 0.5, (1 - p.Y / z / tanY) * 0.5 * h - 0.5
	end
	-- screen pixel -> nearest source pixel offset
	local function pixel(x: number, y: number): number
		x = math.clamp((midX + (x - midX) / overscan + 0.5) // 1, 0, w - 1)
		y = math.clamp((midY + (y - midY) / overscan + 0.5) // 1, 0, h - 1)
		return (y * w + x) * 8
	end

	for j = firstRow, lastRow do
		local ny = (1 - (j + 0.5) / h * 2) * tanY
		for i = 0, w - 1 do
			local index = (j - firstRow) * w + i
			local middle = pixel(i, j)
			local depth = if buffer.readu8(source, middle + 3) == 0 then SKY_DEPTH else buffer.readf32(source, middle + 4)
			local point = Vector3.new(((i + 0.5) / w * 2 - 1) * tanX, ny, -1) * depth
			local okBefore, bx, by = project(nowToBefore:PointToWorldSpace(point))
			local okSource, sx, sy = project(nowToSource:PointToWorldSpace(point))
			local alpha, layer = 0, 0
			local here = if okSource then pixel(sx, sy) else middle
			-- only draw over solid things: never onto sky or the sharp surfaces
			if buffer.readu8(source, here + 3) == 1 then
				lastR, lastG, lastB = buffer.readu8(source, here), buffer.readu8(source, here + 1), buffer.readu8(source, here + 2)
				local z = buffer.readf32(source, here + 4)
				for k = #Blur.Planes, 2, -1 do
					if Blur.Planes[k] < z * 0.8 then
						layer = k - 1
						break
					end
				end
				if okBefore and okSource then
					local vx, vy = i - bx, j - by
					local length = math.sqrt(vx * vx + vy * vy)
					if length > maxPixels then
						vx, vy, length = vx * maxPixels / length, vy * maxPixels / length, maxPixels
					end
					local strength = math.clamp((length - 1.5) / 3, 0, 1)
					if strength > 0 then
						local red, green, blue, hits, total = 0, 0, 0, 0, 0
						local cx0, cy0 = midX + (sx - midX) / overscan, midY + (sy - midY) / overscan
						for tap = 0, taps - 1 do
							local t = ((tap + 0.5) / taps - 0.5) / overscan
							local x = math.clamp(cx0 + vx * t, 0, w - 1.001)
							local y = math.clamp(cy0 + vy * t, 0, h - 1.001)
							local x0, y0 = x // 1, y // 1
							local fx, fy = x - x0, y - y0
							for corner = 0, 3 do
								local cx, cy = corner % 2, corner // 2
								local weight = (if cx == 1 then fx else 1 - fx) * (if cy == 1 then fy else 1 - fy)
								local from = ((y0 + cy) * w + x0 + cx) * 8
								local sample = buffer.readu8(source, from + 3)
								if sample ~= 2 then
									total += weight
									if sample == 1 then
										hits += weight
										red += buffer.readu8(source, from) * weight
										green += buffer.readu8(source, from + 1) * weight
										blue += buffer.readu8(source, from + 2) * weight
									end
								end
							end
						end
						if hits > 0 then
							lastR, lastG, lastB = red / hits, green / hits, blue / hits
							alpha = strength * opacity * (hits / total)
						end
					end
				end
			end
			-- clear pixels keep a nearby colour so upscaling never blends in black
			buffer.writeu8(out, index * 4, lastR)
			buffer.writeu8(out, index * 4 + 1, lastG)
			buffer.writeu8(out, index * 4 + 2, lastB)
			buffer.writeu8(out, index * 4 + 3, alpha * 255)
			buffer.writeu8(layers, index, layer)
		end
	end
end

return Blur

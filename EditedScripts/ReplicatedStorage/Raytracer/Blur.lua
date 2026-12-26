--!native
--!optimize 2
-- Motion blur composition. `source` is a traced copy of the view, 8 bytes per pixel:
-- r, g, b, kind (0 sky, 1 world, 2 own character), f32 depth along the camera axis.
local Blur = {}

local SKY_DEPTH = 1e5

-- cameras: the one the source was traced from, the current one, and where the current one was
-- one shutter time ago
function Blur.compose(source: buffer, out: buffer, w: number, h: number, tanX: number, tanY: number,
	sourceCF: CFrame, nowCF: CFrame, beforeCF: CFrame, taps: number, maxLength: number, opacity: number, overscan: number): boolean
	local nowToSource = sourceCF:ToObjectSpace(nowCF)
	local nowToBefore = beforeCF:ToObjectSpace(nowCF)
	local maxPixels = maxLength * w
	local visible = false

	local function project(p: Vector3): (boolean, number, number)
		local z = -p.Z
		if z < 0.1 then
			return false, 0, 0
		end
		return true, (p.X / z / tanX + 1) * 0.5 * w - 0.5, (1 - p.Y / z / tanY) * 0.5 * h - 0.5
	end

	for j = 0, h - 1 do
		local ny = (1 - (j + 0.5) / h * 2) * tanY
		for i = 0, w - 1 do
			local index = j * w + i
			local at = index * 4
			-- the source covers a wider view than the screen
			local mi = math.floor((w - 1) / 2 + (i - (w - 1) / 2) / overscan + 0.5)
			local mj = math.floor((h - 1) / 2 + (j - (h - 1) / 2) / overscan + 0.5)
			local middle = (mj * w + mi) * 8
			local kind = buffer.readu8(source, middle + 3)
			local alpha, red, green, blue = 0, 0, 0, 0
			if kind ~= 2 then -- the character follows the camera and stays sharp
				local ray = Vector3.new(((i + 0.5) / w * 2 - 1) * tanX, ny, -1)
				local depth = if kind == 0 then SKY_DEPTH else buffer.readf32(source, middle + 4)
				local point = ray * depth
				local okBefore, bx, by = project(nowToBefore:PointToWorldSpace(point))
				local okSource, sx, sy = project(nowToSource:PointToWorldSpace(point))
				sx = (w - 1) / 2 + (sx - (w - 1) / 2) / overscan
				sy = (h - 1) / 2 + (sy - (h - 1) / 2) / overscan
				-- never paint onto sky: what is now at this pixel must be something solid
				local seen = 0
				if okSource then
					local x = math.clamp((sx + 0.5) // 1, 0, w - 1)
					local y = math.clamp((sy + 0.5) // 1, 0, h - 1)
					seen = buffer.readu8(source, (y * w + x) * 8 + 3)
				end
				if okBefore and okSource and seen == 1 then
					local vx, vy = i - bx, j - by
					local length = math.sqrt(vx * vx + vy * vy)
					if length > maxPixels then
						vx, vy, length = vx * maxPixels / length, vy * maxPixels / length, maxPixels
					end
					local strength = math.clamp((length - 1.5) / 3, 0, 1)
					if strength > 0 then
						local hits, total = 0, 0
						local low, high = 765, 0
						for tap = 0, taps - 1 do
							local t = (tap + 0.5) / taps - 0.5
							-- nearest sample: a quarter of the reads, and the upscale smooths it
							local x = math.clamp((sx + vx * t / overscan + 0.5) // 1, 0, w - 1)
							local y = math.clamp((sy + vy * t / overscan + 0.5) // 1, 0, h - 1)
							local from = (y * w + x) * 8
							local sample = buffer.readu8(source, from + 3)
							if sample ~= 2 then
								total += 1
								if sample == 1 then
									hits += 1
									local light = buffer.readu8(source, from) + buffer.readu8(source, from + 1) + buffer.readu8(source, from + 2)
									low, high = math.min(low, light), math.max(high, light)
									red += buffer.readu8(source, from)
									green += buffer.readu8(source, from + 1)
									blue += buffer.readu8(source, from + 2)
								end
							end
						end
						if hits > 0 then
							red, green, blue = red / hits, green / hits, blue / hits
							-- edges against the sky turn see-through, like a real smeared silhouette
							-- the traced copy has no textures, so only cover edges; flat areas keep the real render
							local edge = if hits < total then 1 else math.clamp((high - low - 30) / 90, 0, 1)
							alpha = strength * opacity * (hits / total) * edge
							if alpha > 0 then
								visible = true
							end
						end
					end
				end
			end
			buffer.writeu8(out, at, red)
			buffer.writeu8(out, at + 1, green)
			buffer.writeu8(out, at + 2, blue)
			buffer.writeu8(out, at + 3, alpha * 255)
		end
	end
	-- clear pixels take a neighbour's colour, otherwise upscaling blends black into the edges
	if visible then
		for j = 0, h - 1 do
			for i = 0, w - 1 do
				local at = (j * w + i) * 4
				if buffer.readu8(out, at + 3) == 0 then
					local r, g, b, n = 0, 0, 0, 0
					for y = math.max(j - 1, 0), math.min(j + 1, h - 1) do
						for x = math.max(i - 1, 0), math.min(i + 1, w - 1) do
							local from = (y * w + x) * 4
							if buffer.readu8(out, from + 3) > 0 then
								r += buffer.readu8(out, from)
								g += buffer.readu8(out, from + 1)
								b += buffer.readu8(out, from + 2)
								n += 1
							end
						end
					end
					if n > 0 then
						buffer.writeu8(out, at, r / n)
						buffer.writeu8(out, at + 1, g / n)
						buffer.writeu8(out, at + 2, b / n)
					end
				end
			end
		end
	end
	return visible
end

return Blur

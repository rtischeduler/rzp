return {
	-- quality presets: width, height, max bounces
	Presets = {
		{ name = "Low", w = 240, h = 135, bounces = 3 },
		{ name = "Medium", w = 320, h = 180, bounces = 5 },
		{ name = "High", w = 480, h = 270, bounces = 6 },
		{ name = "Ultra", w = 640, h = 360, bounces = 8 },
	},
	DefaultPreset = 2,
	Workers = 8,
	BudgetSeconds = 0.008, -- trace time per worker per frame
	MaxSamples = 1024,
	MaxDistance = 2000,
	Exposure = 1.0,
	SunStrength = 3.5,
	SunRadius = 0.015, -- angular size, controls shadow softness
	SkyStrength = 0.9,
	EmissionStrength = 5,
	FireflyClamp = 6,
	-- the clean preview is shown up to BlendStart samples, then fades into path tracing
	BlendStart = 8,
	BlendEnd = 48,
	Aperture = 0, -- studs; above 0 enables depth of field
	FocusDistance = 30,
}

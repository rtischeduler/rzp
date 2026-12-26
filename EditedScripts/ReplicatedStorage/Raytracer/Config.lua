return {
	-- quality presets: width, height, max bounces
	Presets = {
		{ name = "Low", w = 240, h = 135, bounces = 3 },
		{ name = "Medium", w = 320, h = 180, bounces = 5 },
		{ name = "High", w = 480, h = 270, bounces = 6 },
		{ name = "Ultra", w = 640, h = 360, bounces = 8 },
	},
	DefaultPreset = 2,
	Workers = 6,
	BudgetSeconds = 0.004, -- trace time per worker per frame while refining
	LoadBudgetSeconds = 0.012, -- larger budget until the lighting first appears
	MaxSamples = 1024,
	SettleSeconds = 0.2, -- camera must be still this long before tracing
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
	-- surface lighting: Roblox draws materials, sunlight and sharp shadows,
	-- the overlay only adds what Roblox lacks (occlusion, bounce light, neon light)
	TexelsPerStud = 2.5,
	PatchStuds = 16, -- large faces are split into patches this size
	Range = 24, -- studs that occlusion, bounce and neon light reach
	AtlasSize = 1024,
	MaxFaceTexels = 320, -- longest side of one face image
	MaxPatches = 600,
	Stages = { 2, 6, 16 }, -- the whole scene updates when every patch reaches a stage; last = BakePasses
	FadeSeconds = 0.6,
	BakePasses = 16, -- final quality
	RaysPerPass = 6,
	Bounces = 2,
	ShadowSoftness = 0.04,
	BounceStrength = 1,
	Strength = 1, -- overall strength of the overlay
	-- camera motion blur
	MotionBlur = true,
	BlurWidth = 192,
	BlurHeight = 108,
	BlurWorkers = 6,
	BlurSourceRate = 15, -- how often the traced copy of the view is refreshed per second
	BlurExposure = 1 / 48, -- shutter time in seconds; longer gives longer streaks
	BlurTaps = 12,
	BlurOverscan = 1.25, -- the traced copy is this much wider than the screen, so its border stays out of view
	BlurMaxLength = 0.12, -- longest streak as a share of screen width
	BlurOpacity = 0.9,
	BlurMinTurn = 1.2, -- radians per second before turning blurs
	BlurMinSpeed = 30, -- studs per second before moving blurs (above walking speed)
}

# rzp: traced indirect lighting for Roblox (EditableImage)

Roblox draws materials, sunlight and sharp shadows. This adds what it leaves out on anchored block faces: ambient occlusion, multi-bounce colour bleeding and soft light from neon parts, as a mostly transparent overlay (one shared EditableImage atlas, Parallel Luau actors). Starts by itself; no button or key. Technique follows Razorboot/radiosity_engine_luau (own implementation).

For the best result set `Lighting.LightingStyle` to **Realistic** in Studio (scripts cannot set it).

Per-part attribute: `Emission` (brightness of a neon part).

## Required once
- Experience Settings > Security > **Allow Mesh / Image APIs** (owner must be ID verified).
- Repo secret `ROBLOX_API_KEY` with place publish and asset read access.

## Publishing
Pushing any `.lua` file into `EditedScripts/` on `main` publishes the place live, then clears the folder.

## Ideas from
cosypa123/roblox-path-tracer (tiled actors, accumulation), and DevForum projects Radius, Penumbra and "Realtime Raytracing" (row buffers with `WritePixelsBuffer`). No code copied.

## Reflections
`Reflections.client.lua` ray traces reflections on glass, metal and reflective balls and blocks, plus refraction through glass balls. Set `Reflections = false` in `Config.lua` to turn it off. Meshes, wedges, cylinders and terrain water are not covered.

## Motion blur
Roblox does not let scripts read the screen, so `MotionBlur.client.lua` ray traces a small copy of the view and stretches it along each point's screen motion (EditableImage). It only appears during fast turns or fast travel. Set `MotionBlur = false` in `Config.lua` to turn it off.

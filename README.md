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

## Motion blur
`MotionBlur.client.lua` drives a `BlurEffect` from camera turn speed and very fast travel. It softens the whole screen (no directional streaks) at very little cost. Set `MotionBlur = false` in `Config.lua` to turn it off.

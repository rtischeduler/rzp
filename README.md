# rzp: realtime path tracer for Roblox (EditableImage)

Paints ray traced soft shadows, ambient occlusion, bounce light, neon glow and reflections onto block faces at runtime, using one shared EditableImage atlas on Parallel Luau actors. Starts by itself. **R** toggles it. Technique follows Razorboot/radiosity_engine_luau (own implementation).

Per-part attributes: `Roughness`, `Metallic`, `Emission`, `IOR`.

## Required once
- Experience Settings > Security > **Allow Mesh / Image APIs** (owner must be ID verified).
- Repo secret `ROBLOX_API_KEY` with place publish and asset read access.

## Publishing
Pushing any `.lua` file into `EditedScripts/` on `main` publishes the place live, then clears the folder.

## Ideas from
cosypa123/roblox-path-tracer (tiled actors, accumulation), and DevForum projects Radius, Penumbra and "Realtime Raytracing" (row buffers with `WritePixelsBuffer`). No code copied.

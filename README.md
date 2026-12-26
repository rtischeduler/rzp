# rzp: realtime path tracer for Roblox (EditableImage)

Client-side CPU path tracer running on Parallel Luau actors. Press **R** (or the button) to toggle, **Q** to change quality. The image sharpens while the camera is still.

Features: GGX metals and plastics, soft sun shadows, global illumination, mirror reflections, refracting glass, terrain colors, Neon lights, ACES tone mapping, optional depth of field (`Config.Aperture`).

Per-part attributes: `Roughness`, `Metallic`, `Emission`, `IOR`.

## Required once
- Experience Settings > Security > **Allow Mesh / Image APIs** (owner must be ID verified).
- Repo secret `ROBLOX_API_KEY` with place publish and asset read access.

## Publishing
Pushing any `.lua` file into `EditedScripts/` on `main` publishes the place live, then clears the folder.

## Ideas from
cosypa123/roblox-path-tracer (tiled actors, accumulation), and DevForum projects Radius, Penumbra and "Realtime Raytracing" (row buffers with `WritePixelsBuffer`). No code copied.

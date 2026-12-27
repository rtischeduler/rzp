# rzp: traced indirect lighting for Roblox (EditableImage)

Roblox draws materials, sunlight and sharp shadows. This adds what it leaves out on anchored block faces: ambient occlusion, multi-bounce colour bleeding and soft light from neon parts, as a mostly transparent overlay (one shared EditableImage atlas, Parallel Luau actors). Starts by itself; no button or key. Technique follows Razorboot/radiosity_engine_luau (own implementation).

For the best result set `Lighting.LightingStyle` to **Realistic** in Studio (scripts cannot set it).

Per-part attribute: `Emission` (brightness of a neon part).

## Required once
- Experience Settings > Security > **Allow Mesh / Image APIs** (owner must be ID verified).
- Repo secret `ROBLOX_API_KEY` with place publish and asset read access.

## Publishing
Pushing any `.lua` file into `EditedScripts/` on `main` publishes the place live, then clears the folder. A file containing only `--@delete` removes that script.

## Ideas from
cosypa123/roblox-path-tracer (tiled actors, accumulation), and DevForum projects Radius, Penumbra and "Realtime Raytracing" (row buffers with `WritePixelsBuffer`). No code copied.

## Motion blur
Roblox does not let scripts read the screen, so `MotionBlur.client.lua` ray traces a small copy of the view and stretches it along each point's screen motion (EditableImage). It only appears during fast turns or fast travel. Set `MotionBlur = false` in `Config.lua` to turn it off.

## Weapons
`ReplicatedStorage.Weapons` holds NZ:P weapon meshes, skins and vertex animations, built at run time with EditableMesh and EditableImage. Press V in game to test (Q/E change, F fire, R reload). Regenerate with `tools/convert_weapons.py`. Ray gun, Tesla and monkey bomb models are left out (Call of Duty designs).

Weapon assets are from [nzp-team/assets](https://github.com/nzp-team/assets), (C) NZ:P Team, [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/), converted to Luau modules. Credit them in the game description; the converted data stays under the same license.

## Arms
`Weapons/Arms` is a shared bare-arm rig (skeleton, skin and texture) that replaces the hands and sleeves baked into a view model. To add it to another weapon, add an entry to `Arms/Grips.lua`: wrist CFrame, elbow position, finger curl angles, palm vertex indices from the original hand, and `hideBelow` (the skin V coordinate where the old arm texture starts).

## PBR materials
`tools/materials/generate.py` makes seamless 1024px colour, normal, roughness and metalness maps for ten materials (Concrete, Plaster, Brick, WoodPlanks, Wood, Metal, CorrodedMetal, Cobblestone, Asphalt, Ground). Pushing to `tools/materials/` uploads new or changed images with `ROBLOX_API_KEY` (needs asset write), adds them as `MaterialService` overrides, so every part using those materials picks them up, and publishes the place. Asset ids are cached in `tools/materials/assets.json`.

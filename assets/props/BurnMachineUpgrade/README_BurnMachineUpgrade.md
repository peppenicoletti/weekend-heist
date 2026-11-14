# BurnMachineUpgrade: the upgraded BURN slot machine

Agent A, 2026-11-14. Built from the user's six-view reference sheet. The original in-game machine (`Workspace/Casino/BurnMachines/BurnMachine1`, B's) is untouched. Since 2026-11-14 this model is in the place as the burn machine's second transformation (HOT MACHINES Lv 8); see "In game" below.

## Files

| File | What it is |
|---|---|
| `BurnMachineUpgrade.blend` | Editable source. The model is in the `Cabinet`, `Moving` and `Glow` collections. `VFX_Preview_Only` and `Render_Setup` hold preview-only things. |
| `build_burn_machine_upgrade.py` | Rebuilds the `.blend` from scratch. Every size is in reference-sheet pixels × `S`, so `TOTAL_HEIGHT` resizes the whole machine uniformly. The VFX timing constants (`BURN_FRAMES` and so on) are at the top. |
| `render_views.py`, `compose_sheet.py` | Six-view sheet (Cycles) and the comparison with the reference. |
| `render_vfx.py`, `make_gifs.py` | Idle and burning previews (EEVEE). |
| `export_roblox.py` | Writes the exports: GLB, FBX and `BurnMachineUpgrade_parts.json` (every part's pivot, size, tris and suggested Studio settings). It also runs the LihFolk gate. |
| `make_roblox_vfx_assets.py` | Writes the textures for the Roblox VFX. |
| `make_import_glb.py` | Writes `BurnMachineUpgrade_import.glb`, the copy imported into Studio: every mesh unique, so the importer never reuses one with the wrong vertex colours. |
| `bake_anim_data.py` | Writes the in-game animation data (`exports/.../anim/*.luau`: `Base`, `Idle_1`, `Burning_1`, `Jackpot_1`) in B's GltfNodeAnim format. The clip curves are defined here. |
| `deliverables/` | The six-view sheet, the comparison, the VFX GIFs and the key frames. |
| `../../../exports/props/BurnMachineUpgrade/` | `BurnMachineUpgrade.glb` (use this one), `.fbx` (copy, untested in Studio) and `vfx/` textures. |

Rebuild everything:
```
blender -b --factory-startup --python build_burn_machine_upgrade.py
blender -b BurnMachineUpgrade.blend --python render_views.py
blender -b BurnMachineUpgrade.blend --python export_roblox.py
```

## Size and scale

| | Original v1 | Upgrade | Ratio |
|---|---|---|---|
| Height (floor to emblem) | 7.96 | **10.50** | 1.32x |
| Width (base caps) | 3.93 | **7.25** (7.54 with the lever) | 1.85x |
| Depth | 2.79 | **5.53** (5.80 with the control ledge) | 1.98x |

The reference is much squatter and deeper than the original: height : width : depth ≈ 1.45 : 1 : 0.78, against the original's 2.0 : 1 : 0.7.

The size target was "about 1.5x taller and wider, keep the reference's proportions". 1.5x in both height and width would mean stretching the design, so the reference's proportions are kept. The size is chosen so that the height and width grow by about 1.55x on average.

To change the size, change `TOTAL_HEIGHT` and rebuild, or use `Model:ScaleTo()` in Studio. Everything scales together.

Other numbers:
- 35 parts, 7,716 triangles. The largest mesh is `Cabinet_Body` (2,412).
- One vertex-colour material per part.
- Gate: passed on `Cabinet_Body`, `Cabinet_Base`, `Lever` and `Reel_1`.
  - All four are watertight, with no n-gons and no flipped or overlapping caps.
  - Box unions overlap between shells, which is expected for a voxel build.

## Parts

All pivots are in `BurnMachineUpgrade_parts.json`. Blender coordinates: +Z up, front = -Y. In the GLB: +Y up, front = +Z.

- **Static:** `Cabinet_Base` stays on the floor; `Cabinet_Body` is everything above it.
- **Moving:**
  - `Lever`: pivot at its hinge on the right side of the cabinet (Blender (3.01, -1.15, 4.50)); it pulls forward around X.
  - `Reel_1-3`: octagonal drums with a flame on every other face; they spin around X, pivot on their axis.
  - `Button_L/C/R`.
- **Glow** (set Material Neon in Studio): `Marquee_Letters`, `Emblem_Flame`, `SideFlame_L/R`, `Furnace_Glow`, `Furnace_Bar_1-7` and 14 bulbs (`Bulb_Beam_1-5/L/R`, `Bulb_Pillar_L1/L2/R1/R2`, `Bulb_Ledge_1-3`).

## In game (2026-11-14): the second transformation

The user asked for it as the burn machine's **second transformation**, added without replacing anything. It is per player, like B's evolutions, and is played by B's `StarterPlayerScripts/BurnMachineAnimator` as stage 3, theme `Blaze`.

Since the user's follow-ups the same day there is one evolution every 3 levels, and every level is bigger than the one before. This machine is the **first evolution**:
- v1: Lv 1-3;
- this machine: **Lv 4-6** (`STAGES[2]`, Size 1.0: 9.17 / 9.51 / 9.84 studs tall);
- gold v2: Lv 7-9;
- infernal v3: Lv 10-11.

The full size table is in the vault note "Weekend Heist - Burn Machine Upgrade" (## Levels and sizes).

- **Template:** `ReplicatedStorage/Assets/BurnMachineUpgrade`.
  - 35 MeshParts with the attributes `Node` and `BaseTransparency`, plus `Root` with `AnimOrigin`.
  - `AnimScale` 0.78125 (8.2 studs tall at growth 1). Its STAGES `Size` is 1.0, with the level growth on top (×1.12 to ×1.2 at Lv 4-6).
  - Colour is white (vertex colours). Neon on the bulbs, flames, BURN letters, furnace glow and bars: Neon keeps the vertex colours. Every part is anchored with no collisions.
- **Animation data:** `ReplicatedStorage/Shared/BurnMachineUpgrade/Data`, ModuleScripts in B's `GltfNodeAnim` format:
  - `Base`: 46 nodes. Pivots `Body`, `Emblem_Pivot`, `SideFlame_*_Pivot` and the `Att_*` VFX points.
  - `Idle_1` (3.2 s loop): breathing cabinet, bulbs pulsing in two groups, flickering flames and furnace bars.
  - `Burning_1` (4 s loop, sped to the burn):
    - lever pull, buttons, and the reels spinning 6/7/8 turns and stopping one by one on a flame;
    - cabinet throbbing at 4 Hz;
    - bulb chase along the top beam;
    - roaring flames.
  - `Jackpot_1` (2.6 s): lever, a crouch, then a 1.1-unit jump that lands at 0.9 s, a small hop, the reels stopping together, flashing bulbs, and the emblem, side flames and furnace flaring.
- **Generated by:** `bake_anim_data.py` from `exports/.../BurnMachineUpgrade_import.glb`, output `exports/.../anim/*.luau`.
  - The modules were pasted into Studio's script editor: `InsertService:LoadLocalAsset` is not allowed from the MCP.
- **Animator changes (B's script, user request):**
  - the `STAGES[3]` entry (v3 moved to `[4]`);
  - the `Blaze` theme (evolution shot) and `V1_FX_COPIES_BLAZE` (v1's fire rings sized for this machine);
  - `blazeImpact`: fire shockwaves, coins, dust and shake when it lands from the jackpot jump.
  - It reuses v3's point VFX (furnace sparks, embers, core glow, crown smoke, jackpot coins, fire fountain) from its `Att_*` nodes, without the lava.
  - Effects that belong to v2 or v3 are now keyed by theme (`Gold` or `Infernal`) instead of the stage number.
- **Import:** `make_import_glb.py` writes `BurnMachineUpgrade_import.glb`, which has one vertex moved by at most 0.002 studs per mesh. Without that, the importer would reuse one upload for meshes with the same shape and their vertex colours could come out wrong.
  - The 3D Importer used scale unit Stud. The meshes were uploaded by the experience owner's account, so no permission grants are needed.
- **Checked in a playtest:**
  - Lv 8 runs the evolution shot to this machine.
  - Burning: the lever pulled 40° with a 6° overshoot, the reels turned 2,529° (7 turns), and the body, bulbs, bars and emblem moved. The base stayed on the floor.
  - Jackpot: a 1.10-stud jump that landed after 0.58 s, with the light pillar, the impact and coins.
  - Lv 11 still evolves to v3, with all 33 lava segments lit.
  - No new console errors.
- **Not checked:** phones, several players, and a real deposit (the burn was simulated with the `FeedLeft` / `BatchesCompleted` attributes).

## Studio import (reference)

1. Import `BurnMachineUpgrade_import.glb` with the 3D Importer (scale unit: stud).
2. Check the size against the table above and the facing: the front should face -Z like the current machine; turn it 180° if needed.
3. Set every MeshPart's Color to **white**: the colours are vertex colours, written the way this project's imports need.
4. Set the glow parts to **Neon**.
5. Anchor everything.
   - Collision: Box on `Cabinet_Base` and `Cabinet_Body` only.
   - CanCollide, CanTouch and CanQuery off on the small parts.
   - CastShadow off on the bulbs.

## VFX

Everything in the Blender preview is preview-only: the lights, the particles, the animated emission, the body bounce, the lever pull and the reel spin. None of it transfers into Roblox; it shows what to build.

Previews: `deliverables/vfx_idle.gif` and `deliverables/vfx_burning.gif`. The burning GIF runs burning, then the finish flare, then back to idle.

Textures in `exports/.../vfx/`:
- `Ember_Square.png`: a white square ember; tint it with `ParticleEmitter.Color`.
- `Flame_Block_Flipbook.png`: 2x2 blocky flames (`FlipbookLayout = Grid2x2`).
- `Glow_Soft.png`: a halo for the flare.

Recreate the effects on the client with a small state machine, Idle → Burning(duration) → Flare → Idle:

| State | Roblox setup |
|---|---|
| **Idle** | `Furnace_Glow` and the bars: Neon, colour slowly flickering between dark orange and orange. A PointLight in the furnace (orange, Range ~10, Brightness 1-2, flicker). Bulbs, emblem and side flames on steadily. Embers: ParticleEmitter at the furnace mouth (Ember_Square, Rate 3, Lifetime 1-1.6 s, Speed 1.5-2.5, Acceleration (0, 1, 0), Size 0.15 → 0, orange → yellow, LightEmission 1), plus Rate 1 off the emblem. |
| **Burning** (lasts the gameplay burn duration) | Bars and glow brighter (bright yellow), furnace light Brightness 4-6 with fast flicker. Fire: ParticleEmitter inside the furnace behind the bars (Flame_Block_Flipbook, Rate ~40, Lifetime 0.3-0.5 s, Speed 3, Size 0.6-0.9, LightEmission 1). Embers Rate ~20. PointLights at the marquee and the side flames pulsing at 2 Hz. Bulb chase: one beam bulb lit at a time, every 0.12 s, the others dim. Reels spin and stop one after another on a flame. Lever pulled -38° at the start. Body bounce: `Cabinet_Body` and the parts welded to it bob ±0.05 studs at 4 Hz while `Cabinet_Base` stays put. |
| **Flare** (0.75 s) | Furnace light up to ~12, then decays. `Embers:Emit(45)` with higher speed. All bulbs flash twice. Optional `Glow_Soft` burst. |
| **Back to idle** (1.25 s) | Tween everything back to its idle values. |

Make the durations configurable: use the burn time the server already uses, plus 0.75 s for the flare and 1.25 s to return.

Integration with B's `BurnMachineAnimator` (v1/v2/v3, growth, VFX) needs agreeing first. This model does not replace B's v2/v3.

At 7.25 studs wide, the machine is wider than the gap between the conveyor ends at the current spot (feed mouths at x ±2). Placing it would need the feed points adjusted.

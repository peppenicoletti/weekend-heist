# UpgradeMachine (Agent A, 2026-11-14; model v4)

The UPGRADE slot machine that opens the Upgrade window. It was built in Blender 5.2 from the user's three-view sheet and animation board, which are kept in `reference/`. One Blender unit equals one stud.

## Rebuild
```
blender -b --factory-startup --python build_upgrade_machine.py -- UpgradeMachine.blend
blender -b UpgradeMachine.blend --python export_roblox.py -- ../../../exports/props/UpgradeMachine
uv run --no-project --python 3.12 python make_import_glb.py <exports>/UpgradeMachine.glb <exports>/UpgradeMachine_import.glb
blender -b UpgradeMachine.blend --python render_views.py -- review
blender -b UpgradeMachine.blend --python animate_preview.py
blender -b UpgradeMachine.blend --python render_demo.py -- review/demo_frames 2 480
uv run --no-project --python 3.12 --with pillow python compose_sheet.py review deliverables/compare_reference_vs_model.png
uv run --no-project --python 3.12 --with pillow python make_demo_gif.py review/demo_frames deliverables 30
```
`analyse_reference.py` and `sample_palette.py` measured the sheet. The model is laid out in sheet pixels and scaled to a 10.5-stud height.

## Matching the sheet (v2 to v4)
The model was refined against the user's sheet with overlays at the sheet's own pixel scale:
```
./iterate.sh v4        # build, render_overlay.py (front and side at 1 render px = 1 sheet px), compose_overlay.py
uv run --no-project --python 3.12 --with pillow python silhouette_diff.py review          # edge offsets per row
uv run --no-project --python 3.12 --with pillow python region_diff.py review out.png      # colour classes side by side
uv run --no-project --python 3.12 --with pillow python runs.py review front col 0 -130   # class runs along a line
```
- The sheet's views do not agree with each other everywhere: its upper half drifts about 13-15 px to the right, and the console
  reads steeper in the front view than in the side view. Compare half-widths, not raw edges.
- `review/build_v1_backup.py` is the first version's build script.
- Still open when the user stopped the refinement (2026-11-14): the console top (front view: a 45-degree panel, z 275-335 px,
  above a gold lip at z 241-271 px), the sign frame's height (about z 598-740 px on the sheet), the crown's depth, and the
  colours under the casino lights (purple reads magenta, gold reads lemon).

## Model
- **Size and polygons:** 10.5 x 8.0 x 4.5 studs (height, width, depth) as exported; scaled 1.1002 in Studio (11.57 x 8.78 x 4.98). 25 parts, 7,532 triangles (v4).
- **Colours:** vertex colours, sRGB written as is (the project convention).
- **LihFolk gate:** Body_Main, Body_Upper, Lever and Sign_Frame pass.
- **Static parts:**
  - Body_Base, Body_Lower, Body_Console, Body_Main, Body_Upper;
  - Sign_Frame, Screen_Panel (green radial gradient), Screen_Wrench;
  - Lever_Mount, Console_ButtonRim.
- **Moving parts:**
  - Lever: its origin is the hub's centre, and it turns about the machine's lateral axis; 110 degrees brings the knob forward and down.
  - Screen_Bezel: glows in the confirmation.
  - Button_Left and Button_Right.
- **Glowing parts:** white vertex colours; Studio uses Neon and sets the colour.
  - Glow_Letter1_U to Glow_Letter7_E (one part per letter);
  - Glow_Arrow, Glow_BaseStrips, Glow_Gem, Button_Center.
- **Animations in the .blend:** `animate_preview.py` keys the idle and the confirmation for the preview: idle on frames 1-90, confirmation on 91-159, idle again until 220, at 30 fps. These are the same curves the game uses. In Roblox the parts are moved by code; the GLB carries no animation.
- **Exports:** `UpgradeMachine.glb` (plus an FBX copy) and `UpgradeMachine_import.glb`. The import copy has each mesh nudged by an invisible amount so Studio's importer never reuses another mesh. `UpgradeMachine_parts.json` lists every part's origin and size, the rest glow colours, and the helper points (lever pivot, effect points, prompt spot) in glTF coordinates.

## In Studio (place 116841450681214)
- **Model:** `Workspace.Casino.UpgradeMachine`.
  - The model's frame is the asset's glTF frame: +Z is the front. Studio's importer turns the meshes 180 degrees about Y, and the model pivot accounts for it.
  - It stands in the north-east corner, pivot (105.46, 0.4, -0.90), back to the corner and facing south-west. Model scale 1.1002 (`Model:ScaleTo`).
  - v4 was imported on 2026-11-14 and given v1's pivot, scale, part settings, prompt and lights; v1 is `ServerStorage.Backups.UpgradeMachine_v1`.
  - ModelStreamingMode is Atomic.
- **Attachments:** `Lever_Mount.LeverPivot` (the hub, with the model's axes), `Sign_Frame.FxSign` and `Body_Base.FxBase` (each with a soft green PointLight), `Screen_Panel.FxScreen`, and `Body_Console.PromptSpot`.
- **Prompt:** sits at `Body_Console.PromptSpot`, at eye level in front of the console, with `Action = "OpenUpgrades"`. The HUD opens the existing window.
- **Collision:** `Collider_Base` and `Collider_Body` are invisible boxes. The MeshParts have CanCollide, CanQuery and CanTouch off.
- **Scripts:**
  - `ServerScriptService.UpgradeMachineService` decides when the confirmation plays.
  - `StarterPlayerScripts.UpgradeMachine` plays the idle and the confirmation on every client.
- **Replaced:** the 3 kiosks are in `ServerStorage.Backups`, and B's `UpgradeMachineState` and `UpgradeMachineAnimator` are disabled.

## Runtime notes
- **Always in the background:** the client animates every frame, whether or not the machine is in view. Before this fix, culling made the lever and lights jump when the player turned towards the machine (user, 2026-11-14).
- **Closing a window no longer jolts the view:** `ReplicatedStorage.FolkStudUI` `M.show` holds the camera for 0.15 s after a window closes. In first person, the mouse lock that comes back when the window's Modal button goes sends one 42 px mouse delta; the pitch jumped 16.2 degrees on the next frame (measured).
  - The hold keeps the rotation and rebuilds the position from the camera's focus and distance. Holding only the rotation left a one-frame dip of 0.14 studs: the camera scripts place the camera from the jumped angle. The user saw it as a small hop.
- **Screen-frame glow:** a Neon copy of `Screen_Bezel`, made on each client and 2% bigger, faded in and out. The frame never switches material.
- **Comparison sheets:** `compose_comparisons.py` builds them from Studio captures in `review/compare_src/`.

## Deliverables (`deliverables/`)
- `confronto_tre_viste.png` and `confronto_animazioni.png`: the user's images above, the machine in Roblox below.
- Reference against the model, side by side (front, side, three-quarter).
- Front, side and three-quarter renders, plus a scale picture next to the avatar figure.
- The idle and confirmation demo (GIF) and a key-frame strip (01 IDLE, 02 LEVA, 03 CONFERMA, 04 RITORNO).
- Captures from the Studio playtest: idle, the confirmation with the frame glowing, and the letters lit.

# Weekend Heist

Roblox incremental game (working title): a heist crew trapped in a casino over the weekend must burn through all the vault money before the police arrive on Monday. The design brief lives in `peppenicoletti/agent-coordination` (README).

Experience: gameId 10775919550. Place: **main** (start place, placeId 116841450681214).

## Source of truth

Studio-first: the place in Roblox's cloud is the truth. This repo mirrors it (model A in the LihFolk note *Git and Source Control for Roblox*).

| Folder | Holds |
|---|---|
| `places/main/` | Every script exported as text (`Service/Path/Name.server.luau`, `.client.luau`, or `.luau` for modules), plus `_manifest.tsv` (made by `tools/studio/extract_scripts.py`) |
| `places/snapshots/` | Milestone `.rbxl`/`.rbxlx` snapshots (Git LFS). These are backups, not the source. Roblox version history is the main place backup |
| `assets/` | Editable sources: `.blend` files and Blender build/anim scripts |
| `exports/` | Generated files for Roblox (`.glb`, `.fbx`, ...). Regenerate them from `assets/`; never edit them by hand |
| `tools/` | Helper scripts |

Third-party references (the LihFolk vault and asset pack) stay outside this repo.

## Updating the script mirror

1. In Studio, with the place open, choose File → Download a Copy and save it to `places/snapshots/main_<yyyy-mm-dd>.rbxl`. Don't open the same Team Create place in a second Studio window: that ends the first session (RCC-276).
2. Run: `uv run --no-project --python 3.12 --with zstandard --with lz4 python tools/studio/extract_scripts.py places/snapshots/<file>.rbxl places/main`
3. Check the script count and bytes it prints against Studio, then commit.

## Conventions

- Branch `main`. Commit at milestones with descriptive messages.
- Binary files go through Git LFS (see `.gitattributes`). Blender `.blend1` autosaves and `review/` renders are ignored.
- Never commit secrets (Open Cloud keys, cookies, `.env`).
- Two agents work on this project; coordination records are in `peppenicoletti/agent-coordination`.

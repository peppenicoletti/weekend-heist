#!/bin/bash
# build -> overlay renders -> overlay sheet (Agent A). Usage: ./iterate.sh <tag>
set -e
TAG=${1:-it}
BL="/c/Program Files/Blender Foundation/Blender 5.2/blender.exe"
export UV_PYTHON_INSTALL_DIR='C:\blender_mcp\.uv\python' UV_CACHE_DIR='C:\blender_mcp\.uv\cache'
UV="/c/Users/krist/AppData/Local/Microsoft/WinGet/Packages/astral-sh.uv_Microsoft.Winget.Source_8wekyb3d8bbwe/uv.exe"
"$BL" -b --factory-startup --python build_upgrade_machine.py -- "$(cygpath -w "$PWD/UpgradeMachine.blend")" 2>&1 | grep -E "BUILD_OK|Error|Traceback|line [0-9]+" || true
"$BL" -b UpgradeMachine.blend --python render_overlay.py -- "$(cygpath -w "$PWD/review")" 2>&1 | grep -E "Error|Traceback" || true
"$UV" run --no-project --python 3.12 --with pillow python compose_overlay.py review "review/overlay_$TAG.png" 2>&1 | tail -1

#!/usr/bin/env bash
# Sync the mod Lua files from this repository into the local Steam test installation.
# Only copies files owned by the repository; local-only files in the installed mod
# directory (e.g. enemy_data.lua) are kept untouched.
set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
src_dir="$script_dir/../EnemyAlerter"
mods_dir="${JH_MODS_DIR:-$HOME/Library/Application Support/Steam/steamapps/common/Jupiter Hell/JupiterHell.app/Contents/MacOS/mods}"
dst_dir="$mods_dir/EnemyAlerter"

if [ ! -d "$mods_dir" ]; then
    echo "mods directory not found: $mods_dir" >&2
    exit 1
fi

mkdir -p "$dst_dir"
for source in "$src_dir"/*.lua; do
    [ -f "$source" ] || continue
    # This ignored local-only file is not repository-owned and must not replace
    # the copy already present in the local game installation.
    [ "$(basename "$source")" = "enemy_data.lua" ] && continue
    cp "$source" "$dst_dir"/
done
echo "Updated installed test mod: $dst_dir"

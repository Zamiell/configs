#!/bin/bash

set -euo pipefail # Exit on errors and undefined variables.

# Get the directory of this script:
# https://stackoverflow.com/questions/59895/getting-the-source-directory-of-a-bash-script-from-within
DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &> /dev/null && pwd)

QUIET=false
for arg in "$@"; do
  if [[ "$arg" == "--quiet" ]]; then
    QUIET=true
    break
  fi
done

# The OpenCode desktop app on Windows keeps its settings in a SQLite database instead of a file, as
# the JSON value of the "settings.v3" row. The source file is merged into that value, key by key.
# Each keybind replaces the default keybind of that command, so the source file repeats the
# defaults. "navigation.mode" is "sessions" for vertical tabs and "tabs" for horizontal tabs.
SETTINGS_PATH_SRC="$DIR/settings.json"
DATABASE_PATH="/mnt/c/Users/$USER/AppData/Roaming/rune-opencode.stable/opencode.sqlite"

if [[ ! -f "$DATABASE_PATH" ]]; then
  echo "Error: The \"$DATABASE_PATH\" file does not exist. Launch the OpenCode desktop app once to create it." >&2
  exit 1
fi

# The app overwrites the database from memory, and SQLite locks do not work across the WSL file
# system boundary, so it must not be running.
if tasklist.exe /FI "IMAGENAME eq opencode-desktop.exe" /NH | grep --quiet --ignore-case "opencode-desktop.exe"; then
  echo "Error: The OpenCode desktop app is running. Quit it (including from the system tray) and try again." >&2
  exit 1
fi

SETTINGS_PATH_SRC="$SETTINGS_PATH_SRC" DATABASE_PATH="$DATABASE_PATH" QUIET="$QUIET" python3 - << 'EOF'
import difflib
import json
import os
import sqlite3
import sys
import time

settings_path_src = os.environ["SETTINGS_PATH_SRC"]
database_path = os.environ["DATABASE_PATH"]
quiet = os.environ["QUIET"] == "true"

with open(settings_path_src) as file:
    settings_src = json.load(file)


def merge(old, src):
    merged = dict(old)
    for key, value in src.items():
        if isinstance(value, dict) and isinstance(merged.get(key), dict):
            merged[key] = merge(merged[key], value)
        else:
            merged[key] = value
    return merged

connection = sqlite3.connect(database_path)
with connection:
    row = connection.execute(
        "SELECT value FROM state WHERE name = 'opencode.global.dat' AND key = 'settings.v3'"
    ).fetchone()
    if row is None:
        sys.exit(f'Error: The "settings.v3" row does not exist in "{database_path}". Launch the OpenCode desktop app once to create it.')

    settings_old = json.loads(row[0])
    settings_new = merge(settings_old, settings_src)

    if settings_new == settings_old:
        if not quiet:
            print(f'The OpenCode settings in "{database_path}" are already up to date.')
        sys.exit()

    diff = difflib.unified_diff(
        json.dumps(settings_old, indent=2, sort_keys=True).splitlines(),
        json.dumps(settings_new, indent=2, sort_keys=True).splitlines(),
        lineterm="",
    )
    print("\n".join(diff))

    connection.execute(
        "UPDATE state SET value = ?, updated_at = ? WHERE name = 'opencode.global.dat' AND key = 'settings.v3'",
        (json.dumps(settings_new, separators=(",", ":")), int(time.time() * 1000)),
    )

    # The app paints its first frame from a cached copy of the settings. It trusts that cache only
    # when "application_id" matches the cache generation, so changing it makes the app reread the
    # settings from the table (the same thing the app does when it changes a setting).
    application_id = connection.execute("PRAGMA application_id").fetchone()[0]
    next_application_id = (application_id + 1 + 2**31) % 2**32 - 2**31
    connection.execute(f"PRAGMA application_id = {next_application_id}")
connection.close()

print(f'Successfully updated the OpenCode settings in "{database_path}".')
EOF

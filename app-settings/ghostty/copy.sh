#!/bin/bash

set -euo pipefail # Exit on errors and undefined variables.

# Get the directory of this script:
# https://stackoverflow.com/questions/59895/getting-the-source-directory-of-a-bash-script-from-within
DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &> /dev/null && pwd)

CONFIG_PATH_SRC="$DIR/config.ghostty"
CONFIG_PATH_DST="$HOME/Library/Application Support/com.mitchellh.ghostty/config.ghostty"

if [[ -f "$CONFIG_PATH_DST" ]] && cmp --silent "$CONFIG_PATH_SRC" "$CONFIG_PATH_DST"; then
  echo "The \"$CONFIG_PATH_DST\" file is already up to date."
  exit 0
fi

if [[ -f "$CONFIG_PATH_DST" ]]; then
  diff --unified --color=auto "$CONFIG_PATH_DST" "$CONFIG_PATH_SRC" || true
fi

mkdir -p "$(dirname "$CONFIG_PATH_DST")"
cp "$CONFIG_PATH_SRC" "$CONFIG_PATH_DST"
echo "Successfully updated: $CONFIG_PATH_DST"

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

echo-already-up-to-date() {
  local path="$1"

  if [[ "$QUIET" == "false" ]]; then
    echo "The \"$path\" file is already up to date."
  fi
}

show-diff() {
  local src="$1"
  local dst="$2"

  if [[ -f "$dst" ]]; then
    diff --unified --color=auto "$dst" "$src" || true
  fi
}

SETTINGS_PATH_SRC="$DIR/settings.json"
SETTINGS_PATH_DST="$HOME/.copilot/settings.json"

# Machine-specific settings that should not be committed to this repository (e.g. work plugins)
# are placed in this file. They are deep-merged on top of the repository settings.
SETTINGS_OVERRIDES_PATH="$HOME/.copilot/settings.overrides.json"
if [[ ! -f "$SETTINGS_OVERRIDES_PATH" ]]; then
  echo "Error: The \"$SETTINGS_OVERRIDES_PATH\" file does not exist. If this machine has no overrides, create it with:" >&2
  echo "mkdir -p \"$(dirname "$SETTINGS_OVERRIDES_PATH")\" && echo '{}' > \"$SETTINGS_OVERRIDES_PATH\"" >&2
  exit 1
fi

# First, copy the main settings file.
mkdir -p "$(dirname "$SETTINGS_PATH_DST")"

SETTINGS_PATH_MERGED=$(mktemp)
trap 'rm --force "$SETTINGS_PATH_MERGED"' EXIT
jq --slurp '.[0] * .[1]' "$SETTINGS_PATH_SRC" "$SETTINGS_OVERRIDES_PATH" > "$SETTINGS_PATH_MERGED"

if [[ -f "$SETTINGS_PATH_DST" ]] && cmp --silent "$SETTINGS_PATH_MERGED" "$SETTINGS_PATH_DST"; then
  echo-already-up-to-date "$SETTINGS_PATH_DST"
else
  show-diff "$SETTINGS_PATH_MERGED" "$SETTINGS_PATH_DST"
  cp "$SETTINGS_PATH_MERGED" "$SETTINGS_PATH_DST"
  echo "Successfully updated: $SETTINGS_PATH_DST"
fi

# Second, handle the instructions. Machine-specific instructions that should not be committed to
# this repository (e.g. work accounts) are placed in the custom file. They are inserted directly
# below the title of the repository instructions.
INSTRUCTIONS_PATH_SRC="$DIR/copilot-instructions.md"
INSTRUCTIONS_PATH_DST="$HOME/.copilot/copilot-instructions.md"
INSTRUCTIONS_CUSTOM_PATH="$HOME/.copilot/copilot-instructions-custom.md"

INSTRUCTIONS_PATH_MERGED=$(mktemp)
trap 'rm --force "$SETTINGS_PATH_MERGED" "$INSTRUCTIONS_PATH_MERGED"' EXIT
if [[ -f "$INSTRUCTIONS_CUSTOM_PATH" ]]; then
  {
    head --lines=2 "$INSTRUCTIONS_PATH_SRC"
    cat "$INSTRUCTIONS_CUSTOM_PATH"
    echo
    tail --lines=+3 "$INSTRUCTIONS_PATH_SRC"
  } > "$INSTRUCTIONS_PATH_MERGED"
else
  cp "$INSTRUCTIONS_PATH_SRC" "$INSTRUCTIONS_PATH_MERGED"
fi

if [[ -f "$INSTRUCTIONS_PATH_DST" ]] && cmp --silent "$INSTRUCTIONS_PATH_MERGED" "$INSTRUCTIONS_PATH_DST"; then
  echo-already-up-to-date "$INSTRUCTIONS_PATH_DST"
else
  show-diff "$INSTRUCTIONS_PATH_MERGED" "$INSTRUCTIONS_PATH_DST"
  cp "$INSTRUCTIONS_PATH_MERGED" "$INSTRUCTIONS_PATH_DST"
  echo "Successfully updated: $INSTRUCTIONS_PATH_DST"
fi

# Third, handle the hooks.
# The sound hook requires PyYAML, which is not built into Python. Fail early if it is missing.
# On Ubuntu, install it with: sudo apt-get install python3-yaml
python3 -c "import yaml"

HOOK_PATH_SRC="$DIR/hooks/sound.json"
HOOK_PATH_DST="$HOME/.copilot/hooks/sound.json"

mkdir -p "$(dirname "$HOOK_PATH_DST")"
install --mode=755 "$DIR/../../bash/commands/say.sh" "$HOME/.copilot/hooks/say.sh"
install --mode=755 "$DIR/hooks/sound.sh" "$HOME/.copilot/hooks/sound.sh"

if [[ -f "$HOOK_PATH_DST" ]] && cmp --silent "$HOOK_PATH_SRC" "$HOOK_PATH_DST"; then
  echo-already-up-to-date "$HOOK_PATH_DST"
else
  show-diff "$HOOK_PATH_SRC" "$HOOK_PATH_DST"
  cp "$HOOK_PATH_SRC" "$HOOK_PATH_DST"
  echo "Successfully updated: $HOOK_PATH_DST"
fi

TIMING_HOOK_PATH_SRC="$DIR/hooks/prompt-timing.json"
TIMING_HOOK_PATH_DST="$HOME/.copilot/hooks/prompt-timing.json"

if [[ -f "$TIMING_HOOK_PATH_DST" ]] && cmp --silent "$TIMING_HOOK_PATH_SRC" "$TIMING_HOOK_PATH_DST"; then
  echo-already-up-to-date "$TIMING_HOOK_PATH_DST"
else
  show-diff "$TIMING_HOOK_PATH_SRC" "$TIMING_HOOK_PATH_DST"
  cp "$TIMING_HOOK_PATH_SRC" "$TIMING_HOOK_PATH_DST"
  echo "Successfully updated: $TIMING_HOOK_PATH_DST"
fi

TIMING_SCRIPT_PATH_SRC="$DIR/hooks/prompt-timing.sh"
TIMING_SCRIPT_PATH_DST="$HOME/.copilot/hooks/prompt-timing.sh"

if [[ -x "$TIMING_SCRIPT_PATH_DST" ]] && cmp --silent "$TIMING_SCRIPT_PATH_SRC" "$TIMING_SCRIPT_PATH_DST"; then
  echo-already-up-to-date "$TIMING_SCRIPT_PATH_DST"
else
  show-diff "$TIMING_SCRIPT_PATH_SRC" "$TIMING_SCRIPT_PATH_DST"
  install --mode=755 "$TIMING_SCRIPT_PATH_SRC" "$TIMING_SCRIPT_PATH_DST"
  echo "Successfully updated: $TIMING_SCRIPT_PATH_DST"
fi

ENTRA_LOGIN_HOOK_PATH_SRC="$DIR/hooks/entra-login.json"
ENTRA_LOGIN_HOOK_PATH_DST="$HOME/.copilot/hooks/entra-login.json"

if [[ -f "$ENTRA_LOGIN_HOOK_PATH_DST" ]] && cmp --silent "$ENTRA_LOGIN_HOOK_PATH_SRC" "$ENTRA_LOGIN_HOOK_PATH_DST"; then
  echo-already-up-to-date "$ENTRA_LOGIN_HOOK_PATH_DST"
else
  show-diff "$ENTRA_LOGIN_HOOK_PATH_SRC" "$ENTRA_LOGIN_HOOK_PATH_DST"
  cp "$ENTRA_LOGIN_HOOK_PATH_SRC" "$ENTRA_LOGIN_HOOK_PATH_DST"
  echo "Successfully updated: $ENTRA_LOGIN_HOOK_PATH_DST"
fi

ENTRA_LOGIN_SCRIPT_PATH_SRC="$DIR/hooks/entra-login.sh"
ENTRA_LOGIN_SCRIPT_PATH_DST="$HOME/.copilot/hooks/entra-login.sh"

if [[ -x "$ENTRA_LOGIN_SCRIPT_PATH_DST" ]] && cmp --silent "$ENTRA_LOGIN_SCRIPT_PATH_SRC" "$ENTRA_LOGIN_SCRIPT_PATH_DST"; then
  echo-already-up-to-date "$ENTRA_LOGIN_SCRIPT_PATH_DST"
else
  show-diff "$ENTRA_LOGIN_SCRIPT_PATH_SRC" "$ENTRA_LOGIN_SCRIPT_PATH_DST"
  install --mode=755 "$ENTRA_LOGIN_SCRIPT_PATH_SRC" "$ENTRA_LOGIN_SCRIPT_PATH_DST"
  echo "Successfully updated: $ENTRA_LOGIN_SCRIPT_PATH_DST"
fi

# Fourth, handle the skills. Copy every file so that helper scripts are included, and keep the file
# modes so that they stay executable.
while IFS= read -r -d '' SKILL_FILE_PATH_SRC; do
  SKILL_FILE_PATH_DST="$HOME/.copilot/skills/${SKILL_FILE_PATH_SRC#"$DIR/skills/"}"

  if [[ -f "$SKILL_FILE_PATH_DST" ]] && cmp --silent "$SKILL_FILE_PATH_SRC" "$SKILL_FILE_PATH_DST"; then
    echo-already-up-to-date "$SKILL_FILE_PATH_DST"
  else
    show-diff "$SKILL_FILE_PATH_SRC" "$SKILL_FILE_PATH_DST"
    install -D --mode="$(stat --format=%a "$SKILL_FILE_PATH_SRC")" "$SKILL_FILE_PATH_SRC" "$SKILL_FILE_PATH_DST"
    echo "Successfully updated: $SKILL_FILE_PATH_DST"
  fi
done < <(find "$DIR/skills" -type f -print0)

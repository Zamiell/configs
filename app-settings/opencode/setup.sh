#!/bin/bash

# Copies the SSH keys from this machine to the OpenCode Coder workspace.

set -euo pipefail # Exit on errors and undefined variables.

WORKSPACE="opencode"
QUIET=false
for arg in "$@"; do
  if [[ "$arg" == "--quiet" ]]; then
    QUIET=true
  else
    WORKSPACE="$arg"
  fi
done

SSH_DIRECTORY_PATH="$HOME/.ssh"
KEY_PATHS=(
  "id_ed25519"
  "id_ed25519.pub"
  "work/id_rsa"
  "work/id_rsa.pub"
)

if ! command -v coder > /dev/null 2>&1; then
  echo "Error: The \"coder\" command is not installed." >&2
  exit 1
fi

for key_path in "${KEY_PATHS[@]}"; do
  if [[ ! -f "$SSH_DIRECTORY_PATH/$key_path" ]]; then
    echo "Error: Failed to find the key: $SSH_DIRECTORY_PATH/$key_path" >&2
    exit 1
  fi
done

get_key_mode() {
  local key_path="$1"

  if [[ $key_path == *.pub ]]; then
    echo "644"
  else
    echo "600"
  fi
}

EXPECTED_STATE=""
for key_path in "${KEY_PATHS[@]}"; do
  checksum=$(sha256sum "$SSH_DIRECTORY_PATH/$key_path" | cut --delimiter=" " --fields=1)
  EXPECTED_STATE+="$(get_key_mode "$key_path") $checksum $key_path"$'\n'
done

# shellcheck disable=SC2016
STATE_SCRIPT='
for key_path in "$@"; do
  dst="$HOME/.ssh/$key_path"
  if [[ -f $dst ]]; then
    echo "$(stat --format="%a" "$dst") $(sha256sum "$dst" | cut --delimiter=" " --fields=1) $key_path"
  else
    echo "missing $key_path"
  fi
done
'

ACTUAL_STATE=$(coder ssh "$WORKSPACE" -- bash -c "$(printf "%q" "$STATE_SCRIPT")" _ "${KEY_PATHS[@]}")

if [[ "$ACTUAL_STATE"$'\n' == "$EXPECTED_STATE" ]]; then
  if [[ $QUIET == "false" ]]; then
    echo "The SSH keys in the \"$WORKSPACE\" workspace are already up to date."
  fi
  exit 0
fi

# The archive goes over stdin so that the private keys never appear in a command line.
# shellcheck disable=SC2016
INSTALL_SCRIPT='
set -euo pipefail
TEMP_DIRECTORY_PATH=$(mktemp --directory)
trap "rm -rf \"$TEMP_DIRECTORY_PATH\"" EXIT
tar --extract --directory="$TEMP_DIRECTORY_PATH"
install --directory --mode=700 "$HOME/.ssh" "$HOME/.ssh/work"
for key_path in $(cd "$TEMP_DIRECTORY_PATH" && find . -type f -printf "%P\n"); do
  src="$TEMP_DIRECTORY_PATH/$key_path"
  dst="$HOME/.ssh/$key_path"
  mode=600
  if [[ $key_path == *.pub ]]; then
    mode=644
  fi
  if [[ ! -f $dst ]] || [[ $(stat --format="%a" "$dst") != "$mode" ]] || ! cmp --silent "$src" "$dst"; then
    install --mode="$mode" "$src" "$dst"
    echo "Successfully updated ($WORKSPACE): $dst"
  fi
done
'

tar --create --directory="$SSH_DIRECTORY_PATH" "${KEY_PATHS[@]}" \
  | coder ssh "$WORKSPACE" -- env WORKSPACE="$WORKSPACE" bash -c "$(printf "%q" "$INSTALL_SCRIPT")"

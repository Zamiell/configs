#!/bin/bash

# Copies the SSH keys from this machine to the OpenCode Coder workspace.

set -euo pipefail # Exit on errors and undefined variables.

WORKSPACE="${1:-opencode}"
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

# The archive goes over stdin so that the private keys never appear in a command line.
# shellcheck disable=SC2016
REMOTE_SCRIPT='
set -euo pipefail
TEMP_DIRECTORY_PATH=$(mktemp --directory)
trap "rm -rf \"$TEMP_DIRECTORY_PATH\"" EXIT
tar --extract --directory="$TEMP_DIRECTORY_PATH"
mkdir -p "$HOME/.ssh/work"
chmod 700 "$HOME/.ssh" "$HOME/.ssh/work"
for key_path in $(cd "$TEMP_DIRECTORY_PATH" && find . -type f -printf "%P\n"); do
  src="$TEMP_DIRECTORY_PATH/$key_path"
  dst="$HOME/.ssh/$key_path"
  mode=600
  if [[ $key_path == *.pub ]]; then
    mode=644
  fi
  if [[ ! -f $dst ]] || [[ $(stat --format="%a" "$dst") != "$mode" ]] || ! cmp --silent "$src" "$dst"; then
    install --mode="$mode" "$src" "$dst"
    echo "Successfully updated: $dst"
  fi
done
'

tar --create --directory="$SSH_DIRECTORY_PATH" "${KEY_PATHS[@]}" \
  | coder ssh "$WORKSPACE" -- bash -c "$(printf "%q" "$REMOTE_SCRIPT")"

echo "Successfully copied the SSH keys to the \"$WORKSPACE\" workspace."

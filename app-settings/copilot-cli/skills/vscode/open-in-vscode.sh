#!/usr/bin/env bash
# Open files in the VS Code window that is already open (WSL remote).
# Usage: open-in-vscode.sh <path>[:line[:col]] [...]
set -euo pipefail

if [[ $# -eq 0 ]]; then
  echo "usage: $0 <path>[:line[:col]] [...]" >&2
  exit 2
fi

newest-first() {
  find "$@" -printf '%T@ %p\n' 2> /dev/null | sort -rn | cut -d ' ' -f 2-
}

# shellcheck disable=SC2310
code_cli="$(newest-first "$HOME"/.vscode-server/bin/*/bin/remote-cli/code \
  "$HOME"/.vscode-server/cli/servers/*/server/bin/remote-cli/code | head -n 1 || true)"
if [[ -z "$code_cli" ]]; then
  echo "No VS Code remote CLI found under ~/.vscode-server. Is VS Code connected to WSL?" >&2
  exit 1
fi

# Stale sockets from closed windows stay on disk, so find the newest one that accepts a connection.
socket=""
if [[ -n "${VSCODE_IPC_HOOK_CLI:-}" && -S "$VSCODE_IPC_HOOK_CLI" ]]; then
  candidates=("$VSCODE_IPC_HOOK_CLI")
else
  candidates=()
fi
# shellcheck disable=SC2310
while IFS= read -r s; do candidates+=("$s"); done < <(newest-first /run/user/"$(id -u)"/vscode-ipc-*.sock || true)

for s in "${candidates[@]}"; do
  if python3 -c 'import socket,sys; c=socket.socket(socket.AF_UNIX); c.settimeout(1); c.connect(sys.argv[1])' "$s" 2> /dev/null; then
    socket="$s"
    break
  fi
done
if [[ -z "$socket" ]]; then
  echo "No live VS Code IPC socket found. Open a VS Code window connected to WSL first." >&2
  exit 1
fi

args=()
for f in "$@"; do
  path="${f%%:*}"
  rest="${f#"$path"}"
  args+=("$(realpath -m -- "$path")$rest")
done

VSCODE_IPC_HOOK_CLI="$socket" "$code_cli" --reuse-window --goto "${args[@]}"
echo "Opened in VS Code: ${args[*]}"

# The IPC open does not raise the window, so raise it from the Windows side.
# WSL interop calls fail at random ("UtilAcceptVsock ... accept4 failed"), so retry.
last="${args[-1]%%:*}"
path_b64="$(printf %s "$last" | base64 -w0)"
ps1="$(wslpath -w "$(dirname -- "$(realpath -- "${BASH_SOURCE[0]}")")/focus-vscode.ps1")"
for _ in 1 2 3; do
  if timeout 20 powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$ps1" "$path_b64" > /dev/null 2>&1; then
    exit 0
  fi
done
echo "Warning: opened the file, but could not bring the VS Code window to the front." >&2

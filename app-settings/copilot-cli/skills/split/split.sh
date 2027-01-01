#!/bin/bash

set -euo pipefail # Exit on errors and undefined variables.

SCRIPT_PATH=$(realpath "${BASH_SOURCE[0]}")

if [[ "${1:-}" == "--run" ]]; then
  RUN=true
  shift
else
  RUN=false
fi

if [[ $# -ne 3 ]]; then
  echo "Usage: $0 <child session UUID> <parent session ID> <brief path>" >&2
  exit 1
fi

CHILD_SESSION_ID="$1"
PARENT_SESSION_ID="$2"
BRIEF_PATH="$3"
# Windows Terminal treats a semicolon as a command separator.
TITLE=$(sed -n '1s/^# Split: //p' "$BRIEF_PATH" | tr ';' ',')
if [[ -z "$TITLE" ]]; then
  echo "The first line of the brief must be \"# Split: <title>\": $BRIEF_PATH" >&2
  exit 1
fi
NAME="split: $TITLE"
PROMPT="Task: $TITLE. You are split from session $PARENT_SESSION_ID. Read $BRIEF_PATH. The \"Your only job\" section is your entire task."

if [[ "$RUN" == "true" ]]; then
  # On a relaunch, the session already has the original prompt, so only ask it to continue.
  if [[ -d "$HOME/.copilot/session-state/$CHILD_SESSION_ID" ]]; then
    COPILOT_ARGS=("--resume=$CHILD_SESSION_ID" -i "Your tab was closed. Continue your task from the brief at $BRIEF_PATH.")
  else
    COPILOT_ARGS=("--session-id=$CHILD_SESSION_ID" "--name=$NAME" -i "$PROMPT")
  fi

  # Use an interactive shell so that the "copilot" alias (and its permission flags) applies. Then
  # keep the tab open with a shell after Copilot exits.
  # shellcheck disable=SC2016
  exec bash -ic 'copilot "$@"; exec bash -i' bash "${COPILOT_ARGS[@]}"
fi

if [[ -n "${WT_SESSION:-}" && -n "${WSL_DISTRO_NAME:-}" ]] && command -v wt.exe &> /dev/null; then
  if wt.exe -w 0 new-tab --title "$NAME" --suppressApplicationTitle wsl.exe -d "$WSL_DISTRO_NAME" --cd "$PWD" --exec "$SCRIPT_PATH" --run "$@"; then
    echo "Opened a new Windows Terminal tab for session: $CHILD_SESSION_ID"
    exit 0
  fi
  echo "Failed to open a new Windows Terminal tab." >&2
fi

single_quote() {
  echo "'${1//\'/\'\\\'\'}'"
}

printf "Run this command in a new terminal:\n\ncopilot --session-id=%s --name=%s -i %s\n" "$CHILD_SESSION_ID" "$(single_quote "$NAME")" "$(single_quote "$PROMPT")"

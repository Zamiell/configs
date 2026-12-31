#!/bin/bash

set -euo pipefail # Exit on errors and undefined variables.

DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &> /dev/null && pwd)

# The "say.sh" file depends on definitions from the interactive shell, which hooks do not load.
is-mac-os() {
  [[ "$(uname)" == "Darwin" ]]
}
WINDOWS_POWERSHELL_PATH="/mnt/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe"

# shellcheck source=../../../bash/commands/say.sh
source "$DIR/say.sh"

STATE_DIRECTORY="${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}/copilot-speech-$UID"
SPEECH_TIMEOUT_SECONDS=30
install --directory --mode=700 "$STATE_DIRECTORY"

# Multiple sessions can finish at the same time, so speech is serialized to avoid overlap.
if [[ "${1:-}" == "speak" ]]; then
  exec 9> "$STATE_DIRECTORY/sound.lock"
  flock --exclusive 9

  # The speech runs in a Windows process that outlives this script unless the whole process group
  # is killed. This script is a process group leader because it is started with "setsid".
  trap 'trap - TERM; kill -- -$$' TERM
  say "session $2" &
  SPEECH_PID=$!

  # A hung Windows interop call would otherwise hold the lock forever and silence every session.
  {
    sleep "$SPEECH_TIMEOUT_SECONDS"
    kill -TERM $$
  } &
  WATCHDOG_PID=$!

  wait "$SPEECH_PID" || true
  kill "$WATCHDOG_PID"
  exit 0
fi

INPUT=$(cat)

# Subagents fire the same hooks as the main agent, but with an "agentId" field.
if jq --exit-status '.agentId != null' <<< "$INPUT" > /dev/null; then
  exit 0
fi

SESSION_ID=$(jq --exit-status --raw-output '.sessionId | select(type == "string")' <<< "$INPUT")
if [[ ! "$SESSION_ID" =~ ^[[:alnum:]-]+$ ]]; then
  echo "Error: Invalid Copilot session ID." >&2
  exit 1
fi

TRIGGER_PATH="$STATE_DIRECTORY/$SESSION_ID.trigger"

# When background work (e.g. a shell or subagent) completes, the runtime starts a new turn with a
# synthetic prompt. Only turns started by the user should play a sound when they end.
case "${1:-}" in
  prompt)
    if jq --exit-status '.prompt | startswith("<system_notification>")' <<< "$INPUT" > /dev/null; then
      printf "notification\n" > "$TRIGGER_PATH"
    else
      printf "user\n" > "$TRIGGER_PATH"
    fi
    exit 0
    ;;
  stop)
    if [[ -f "$TRIGGER_PATH" ]] && [[ "$(< "$TRIGGER_PATH")" == "notification" ]]; then
      exit 0
    fi
    ;;
  *)
    echo "Usage: sound.sh <prompt|stop>" >&2
    exit 1
    ;;
esac

SESSION_NAME=$(
  python3 - "${COPILOT_HOME:-$HOME/.copilot}/session-state/$SESSION_ID/workspace.yaml" << 'PY'
import sys

import yaml

with open(sys.argv[1], encoding="utf-8") as workspace_file:
    workspace = yaml.load(workspace_file, Loader=yaml.BaseLoader)

if not isinstance(workspace, dict):
    sys.exit("Error: Invalid Copilot workspace metadata.")

name = workspace.get("name")
if not isinstance(name, str) or not name.strip():
    sys.exit("Error: Copilot session name is missing or empty.")

# Non-interactive sessions are not given a title, so their name is the raw prompt.
is_raw_prompt = "\n" in name or len(name) > 80
if workspace.get("user_named") != "true" and is_raw_prompt:
    sys.exit(0)

print(name, end="")
PY
)

if [[ -z "$SESSION_NAME" ]]; then
  exit 0
fi

# Speak in a detached process so that the turn does not wait for the speech to finish.
setsid "${BASH_SOURCE[0]}" speak "$SESSION_NAME" < /dev/null >> "$STATE_DIRECTORY/sound.log" 2>&1 &

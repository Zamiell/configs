# Emulate the macOS "say" command on WSL. (We must not blow away the real command on macOS.)
if ! is-mac-os; then
  say() (
    set -euo pipefail # Exit on errors and undefined variables.

    if [[ -z "$*" ]]; then
      echo "Error: Text is required. Usage: ${FUNCNAME[0]} <text>" >&2
      return 1
    fi

    local max_length=100
    local text
    text=$(printf '%s' "$*" | tr --squeeze-repeats '[:space:]' ' ')
    if ((${#text} > max_length)); then
      text="${text:0:max_length}"
      text="${text% *}"
    fi

    # shellcheck disable=SC2016
    printf '%s' "$text" | "$WINDOWS_POWERSHELL_PATH" -NoProfile -Command '
      $ErrorActionPreference = "Stop"
      [Console]::InputEncoding = [System.Text.Encoding]::UTF8
      Add-Type -AssemblyName System.Speech
      $s = New-Object System.Speech.Synthesis.SpeechSynthesizer
      try {
        $s.Speak([Console]::In.ReadToEnd())
      } finally {
        $s.Dispose()
      }
    '
  )
fi

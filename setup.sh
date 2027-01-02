#!/bin/bash

# Adds the code snippet from the "README.md" file to the right Bash startup file for this operating
# system, so that every new shell loads the Bash configs.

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

case "$(uname -s)" in
  MINGW* | MSYS* | CYGWIN*)
    STARTUP_FILE_PATH="$HOME/.bash_profile"
    ;;
  Darwin)
    STARTUP_FILE_PATH="$HOME/.profile"
    ;;
  *)
    STARTUP_FILE_PATH="$HOME/.bashrc"
    ;;
esac

if [[ -f "$STARTUP_FILE_PATH" ]] && grep --quiet "Load the commands from the \"configs\"" "$STARTUP_FILE_PATH"; then
  if [[ $QUIET == "false" ]]; then
    echo "The Bash configs are already loaded from: $STARTUP_FILE_PATH"
  fi
  exit 0
fi

cat >> "$STARTUP_FILE_PATH" << SNIPPET

# Load the commands from the "configs" GitHub repository: https://github.com/Zamiell/configs
CONFIGS_REPO_PATH="$DIR"
# shellcheck source=/dev/null
source "\$CONFIGS_REPO_PATH/bash/bashrc.sh"
SNIPPET

echo "Successfully updated: $STARTUP_FILE_PATH"
echo "Open a new terminal to load the Bash configs."

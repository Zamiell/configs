#!/bin/bash

# Sets up the OpenCode Coder workspace, similar to what "setup-wsl.sh" does for WSL.
#
# Git uses HTTPS for GitHub, because the workspace cannot use SSH. (Both the Coder NetworkPolicy and
# the Palo Alto firewall allow only HTTPS to the internet.) Azure DevOps over HTTPS already works,
# because the Coder template installs a credential helper.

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

if ! command -v coder > /dev/null 2>&1; then
  echo "Error: The \"coder\" command is not installed." >&2
  exit 1
fi

if [[ -z "${GITHUB_TOKEN_PERSONAL_CLASSIC:-}" ]]; then
  echo "Error: The \"GITHUB_TOKEN_PERSONAL_CLASSIC\" environment variable is not set." >&2
  exit 1
fi

TOKEN_CHECKSUM=$(printf "%s" "$GITHUB_TOKEN_PERSONAL_CLASSIC" | sha256sum | cut --delimiter=" " --fields=1)

# shellcheck disable=SC2016
GITHUB_CHECK_SCRIPT='
token_checksum=$(gh auth token --hostname github.com 2> /dev/null | tr -d "\n" | sha256sum | cut --delimiter=" " --fields=1)
[[ $token_checksum == "$1" ]] \
  && git config --global --get-all "credential.https://github.com.helper" | grep --quiet "gh auth git-credential" \
  && [[ $(git config --global --get "url.https://github.com/.insteadOf") == "git@github.com:" ]]
'

# The token goes over stdin so that it never appears in a command line.
# shellcheck disable=SC2016
GITHUB_INSTALL_SCRIPT='
set -euo pipefail
gh auth login --hostname github.com --git-protocol https --with-token
gh auth setup-git --hostname github.com
git config --global "url.https://github.com/.insteadOf" "git@github.com:"
'

if ! coder ssh "$WORKSPACE" -- bash -c "$(printf "%q" "$GITHUB_CHECK_SCRIPT")" _ "$TOKEN_CHECKSUM"; then
  echo "Setting up Git over HTTPS for GitHub."
  printf "%s" "$GITHUB_TOKEN_PERSONAL_CLASSIC" \
    | coder ssh "$WORKSPACE" -- bash -c "$(printf "%q" "$GITHUB_INSTALL_SCRIPT")"
fi

# shellcheck disable=SC2016
SETUP_SCRIPT='
set -euo pipefail
export PATH="$HOME/.local/bin:$PATH"

REPOSITORIES_DIR="$HOME/repositories"
mkdir -p "$REPOSITORIES_DIR"
if [[ ! -d "$REPOSITORIES_DIR/configs" ]]; then
  echo "Cloning the \"configs\" repository."
  git clone https://github.com/Zamiell/configs.git "$REPOSITORIES_DIR/configs"
  (cd "$REPOSITORIES_DIR/configs" && bun ci)
else
  git -C "$REPOSITORIES_DIR/configs" pull --ff-only --quiet
fi

# The Git settings use delta as the pager. The workspace has no sudo, so apt cannot install it.
if ! command -v delta > /dev/null 2>&1; then
  echo "Installing delta."
  TEMP_DIRECTORY_PATH=$(mktemp --directory)
  trap "rm -rf \"$TEMP_DIRECTORY_PATH\"" EXIT
  gh release download --repo dandavison/delta --pattern "delta-*-x86_64-unknown-linux-gnu.tar.gz" --dir "$TEMP_DIRECTORY_PATH"
  tar --extract --gzip --directory="$TEMP_DIRECTORY_PATH" --file "$TEMP_DIRECTORY_PATH"/delta-*.tar.gz
  install -D --mode=755 "$TEMP_DIRECTORY_PATH"/delta-*/delta "$HOME/.local/bin/delta"
fi

# The workspace user is always "workspace", so use the Coder owner name to get the personal settings.
USER="$CODER_WORKSPACE_OWNER_NAME" "$REPOSITORIES_DIR/configs/bash/other/set-git-settings.sh"

"$REPOSITORIES_DIR/configs/setup.sh" --quiet
'

coder ssh "$WORKSPACE" -- bash -c "$(printf "%q" "$SETUP_SCRIPT")"

if [[ $QUIET == "false" ]]; then
  echo "Successfully set up the \"$WORKSPACE\" workspace."
fi

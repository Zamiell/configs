#!/bin/bash

# Sets up Git over HTTPS for GitHub in the OpenCode Coder workspace. The workspace cannot use SSH,
# because both the Coder NetworkPolicy and the Palo Alto firewall allow only HTTPS to the internet.
# (Azure DevOps over HTTPS already works, because the Coder template installs a credential helper.)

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
CHECK_SCRIPT='
token_checksum=$(gh auth token --hostname github.com 2> /dev/null | tr -d "\n" | sha256sum | cut --delimiter=" " --fields=1)
[[ $token_checksum == "$1" ]] \
  && git config --global --get-all "credential.https://github.com.helper" | grep --quiet "gh auth git-credential" \
  && [[ $(git config --global --get "url.https://github.com/.insteadOf") == "git@github.com:" ]]
'

if coder ssh "$WORKSPACE" -- bash -c "$(printf "%q" "$CHECK_SCRIPT")" _ "$TOKEN_CHECKSUM"; then
  if [[ $QUIET == "false" ]]; then
    echo "Git over HTTPS for GitHub in the \"$WORKSPACE\" workspace is already up to date."
  fi
  exit 0
fi

# The token goes over stdin so that it never appears in a command line.
# shellcheck disable=SC2016
INSTALL_SCRIPT='
set -euo pipefail
gh auth login --hostname github.com --git-protocol https --with-token
gh auth setup-git --hostname github.com
git config --global "url.https://github.com/.insteadOf" "git@github.com:"
'

printf "%s" "$GITHUB_TOKEN_PERSONAL_CLASSIC" \
  | coder ssh "$WORKSPACE" -- bash -c "$(printf "%q" "$INSTALL_SCRIPT")"

echo "Successfully set up Git over HTTPS for GitHub in the \"$WORKSPACE\" workspace."

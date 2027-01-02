#!/bin/bash

# To install WSL:
# wsl --install Ubuntu

# To install WSL to a specific location:
# wsl --install Ubuntu --location "D:\VMs\WSL"

# To import an existing WSL installation:
# wsl --import-in-place Ubuntu "D:\WSL\Ubuntu\ext4.vhdx"

# To delete a WSL distribution:
# wsl --unregister Ubuntu

# Once WSL is installed, run this script with:
# curl --silent --fail --show-error --location https://raw.githubusercontent.com/Zamiell/configs/refs/heads/main/app-settings/wsl/setup-wsl.sh | bash

set -euo pipefail # Exit on errors and undefined variables.

PERSONAL=$([[ "$USER" == "james" ]] && echo "true" || echo "false")
for arg in "$@"; do
  if [[ "$arg" == "--personal" ]]; then
    PERSONAL=true
    break
  fi
done
if [[ -f "$HOME/.personal" ]]; then
  PERSONAL=true
fi

if [[ ! -s "/etc/os-release" ]]; then
  echo "Error: This script is intended to be run inside Ubuntu WSL (Windows Subsystem for Linux)." >&2
  exit 1
fi

# shellcheck source=/dev/null
source /etc/os-release

if [[ "${ID:-}" != "ubuntu" ]]; then
  echo "Error: This script is intended to be run inside Ubuntu WSL (Windows Subsystem for Linux)." >&2
  exit 1
fi

# region: Subroutines
# -----------
# Subroutines
# -----------

is-james() {
  [[ "$USER" == "james" ]] || [[ "$USER" == "jnesta" ]]
}

get-github-latest-release-url() {
  local repository="$1"
  if [[ -z "$repository" ]]; then
    echo "Error: You must pass this function the GitHub author and repository name as the first argument." >&2
    return 1
  fi

  local filename_template="$2"
  if [[ -z "$filename_template" ]]; then
    echo "Error: You must pass this function the filename template as the second argument." >&2
    return 1
  fi

  local latest_release_json
  latest_release_json=$(curl --silent --fail --show-error --location "https://api.github.com/repos/${repository}/releases/latest")

  local tag_name
  tag_name=$(jq --raw-output '.tag_name' <<< "$latest_release_json")

  # Check if TAG_NAME is empty or literal "null" (which jq returns if the key is missing).
  if [[ -z "$tag_name" ]] || [[ "$tag_name" == "null" ]]; then
    echo "Error: Failed to fetch the latest version of: $repository" >&2
    return 1
  fi

  local tag_version
  tag_version="${tag_name##*/}"

  local version
  version="${tag_version#v}"

  local filename
  filename="${filename_template//\{tag_name\}/$tag_name}"
  filename="${filename//\{tag_version\}/$tag_version}"
  filename="${filename//\{version\}/$version}"
  echo "https://github.com/${repository}/releases/download/${tag_name}/${filename}"
}

install-binary-from-tar-url() {
  local download_url="$1"
  if [[ -z "$download_url" ]]; then
    echo "Error: You must pass this function the tar download URL as the first argument." >&2
    return 1
  fi

  local binary_name="$2"
  if [[ -z "$binary_name" ]]; then
    echo "Error: You must pass this function the binary name as the second argument." >&2
    return 1
  fi

  local filename
  filename="${download_url##*/}"

  local tmp_path
  tmp_path="/tmp/$filename"

  curl --silent --fail --show-error --location --output "$tmp_path" "$download_url"
  tar -xzf "$tmp_path" -C /tmp

  local destination_path="$HOME/.local/bin/"
  mkdir -p "$destination_path"
  mv "/tmp/$binary_name" "$destination_path"
  rm "$tmp_path"
}

ensure-microsoft-package-repository() {
  if dpkg -s packages-microsoft-prod > /dev/null 2>&1; then
    return
  fi

  local deb_path="/tmp/packages-microsoft-prod.deb"
  curl --silent --fail --show-error --location --output "$deb_path" \
    "https://packages.microsoft.com/config/ubuntu/$VERSION_ID/packages-microsoft-prod.deb"
  sudo dpkg --install "$deb_path"
  rm "$deb_path"
  sudo apt-get update
}

# HashiCorp rotates its signing key, so the keyring must be refreshed even when Terraform is already
# installed. Otherwise, "apt-get update" fails with "NO_PUBKEY".
ensure-hashicorp-keyring() {
  local keyring_path="/usr/share/keyrings/hashicorp-archive-keyring.gpg"
  local tmp_path="/tmp/hashicorp-archive-keyring.gpg"
  curl --silent --fail --show-error --location https://apt.releases.hashicorp.com/gpg \
    | gpg --dearmor --yes --output "$tmp_path"
  if ! cmp --silent "$tmp_path" "$keyring_path"; then
    sudo install --mode=644 "$tmp_path" "$keyring_path"
  fi
  rm "$tmp_path"
}

install-vscode-extensions() {
  if [[ -z "${1:-}" ]]; then
    echo "Error: You must pass this function the file path as the first argument." >&2
    return 1
  fi
  local file_path="$1"

  if [[ ! -s "$file_path" ]]; then
    echo "Error: The file does not exist at: $file_path" >&2
    return 1
  fi

  local jq_filter
  case "$file_path" in
    *.code-workspace)
      jq_filter='.extensions | if type == "array" then .[] else .recommendations[] end'
      ;;
    *.json)
      jq_filter=".recommendations[]"
      ;;
    *)
      echo "Error: The file must be a \".json\" file or a \".code-workspace\" file: $file_path" >&2
      return 1
      ;;
  esac

  # "code" is located at: /mnt/c/Users/$USER/AppData/Local/Programs/Microsoft VS Code/bin/code
  if ! command -v code &> /dev/null; then
    echo "Error: The \"code\" command is not available. Install the \"WSL\" extension in Visual Studio Code and then re-run this script." >&2
    return 1
  fi

  local extensions_output
  if ! extensions_output=$(
    "$HOME/.bun/bin/bunx" json5 "$file_path" | jq --raw-output "$jq_filter"
  ); then
    echo "Error: Failed to parse the Visual Studio Code extensions from: $file_path" >&2
    return 1
  fi

  local -a extensions
  mapfile -t extensions <<< "$extensions_output"

  local -A installed_extensions
  local installed_extension
  while IFS= read -r installed_extension; do
    installed_extensions["${installed_extension,,}"]=1
  done < <(code --list-extensions)

  local extension
  for extension in "${extensions[@]}"; do
    if [[ -z "${installed_extensions[${extension,,}]:-}" ]]; then
      echo "Installing Visual Studio Code extension: $extension"
      code --install-extension "$extension"
    fi
  done
}

# endregion

# region: Main setup
# ----------
# Main setup
# ----------

# Update the system.
ensure-hashicorp-keyring
sudo apt-get update -qq
sudo apt-get upgrade -qq --yes
sudo apt-get auto-remove -qq --yes

# Install some operating system packages.
declare -a packages=(
  "bind9-dnsutils"
  "build-essential"
  "earlyoom"
  "ffmpeg"
  "git-delta"
  "gvproxy" # Needed for "podman machine start" to work.
  "jq"
  "musl-tools" # Crypto library needed for building Rust things.
  "podman"
  "podman-compose"
  "postgresql"
  "python-is-python3"
  "python3-pip"
  "python3-yaml"
  "qemu-system-x86" # Required for "podman machine init" to work.
  "ripgrep"
  "rootlesskit" # Required for rootless BuildKit.
  "runc"        # Required for BuildKit.
  "shellcheck"
  "tree"
  "unzip"
  "virtiofsd" # Needed for "podman machine start" to work.
  "zip"
)

for package in "${packages[@]}"; do
  if ! dpkg -s "$package" > /dev/null 2>&1; then
    echo "Installing aptitude package: $package"
    sudo apt-get install -qq --yes "$package"
  fi
done

# When WSL runs out of memory, the kernel does not kill anything. Instead, it swaps until the whole
# VM freezes and Windows must be restarted. earlyoom kills the largest process first. "-s 100" makes
# it act on low RAM alone, before swapping starts. Build tools run as "node", "rustc", and so on.
# Claude Code processes are named after their version, such as "2.1.334-dd2480e".
EARLYOOM_CONFIG_PATH="/etc/default/earlyoom"
EARLYOOM_CONFIG='EARLYOOM_ARGS="-m 5 -s 100 -r 0 --prefer ^(node|clippy-driver|rustc|chrome)$ --avoid ^([0-9]+[.][0-9]+[.][0-9]+.*|postgres|systemd|init)$"'
if [[ "$(cat "$EARLYOOM_CONFIG_PATH" 2> /dev/null)" != "$EARLYOOM_CONFIG" ]]; then
  echo "Configuring earlyoom."
  echo "$EARLYOOM_CONFIG" | sudo tee "$EARLYOOM_CONFIG_PATH" > /dev/null
  sudo systemctl enable earlyoom
  sudo systemctl restart earlyoom
fi

# By default, WSL appends the entire Windows PATH, which makes looking up a missing command slow,
# since every Windows directory must be scanned. The Windows directories that we need are added back
# in "env-path.sh". (This takes effect after running "wsl.exe --shutdown".)
WSL_CONFIG_PATH="/etc/wsl.conf"
if ! grep --quiet "^appendWindowsPath" "$WSL_CONFIG_PATH" 2> /dev/null; then
  echo "Disabling the Windows PATH in WSL."
  printf '\n[interop]\nappendWindowsPath=false\n' | sudo tee -a "$WSL_CONFIG_PATH" > /dev/null
fi

# Set up the company certificate.
if [[ $PERSONAL == "false" ]]; then
  CERT_PATH="/usr/local/share/ca-certificates/company-root-certificate.crt"
  if [[ ! -s "$CERT_PATH" ]]; then
    HOST_CERT_PATHS=("/mnt/c/Users/$USER"/OneDrive*/Documents/Backup/tls/company-root-certificate.crt)
    if [[ ${#HOST_CERT_PATHS[@]} -ne 1 ]]; then
      echo "Error: Expected exactly one company certificate at: /mnt/c/Users/$USER/OneDrive*/Documents/Backup/tls/company-root-certificate.crt" >&2
      exit 1
    fi
    HOST_CERT_PATH="${HOST_CERT_PATHS[0]}"
    if [[ ! -f "$HOST_CERT_PATH" || ! -s "$HOST_CERT_PATH" ]]; then
      echo "Error: The company certificate is missing or empty at: $HOST_CERT_PATH" >&2
      exit 1
    fi

    echo "Installing the company certificate to: $CERT_PATH"
    sudo cp "$HOST_CERT_PATH" "$CERT_PATH"
    sudo update-ca-certificates
  fi
fi

# Set up SSH.
mkdir -p "$HOME/.ssh"
# shellcheck disable=SC2310
if is-james; then
  PRIVATE_KEY_FILE_NAME="id_ed25519"
  PUBLIC_KEY_FILE_NAME="$PRIVATE_KEY_FILE_NAME.pub"

  HOST_SSH_DIRECTORY_PATH="/mnt/c/Users/$USER/.ssh"
  GUEST_SSH_DIRECTORY_PATH="$HOME/.ssh"
  mkdir -p "$GUEST_SSH_DIRECTORY_PATH"

  SSH_PRIVATE_KEY_PATH_PERSONAL_SRC="$HOST_SSH_DIRECTORY_PATH/$PRIVATE_KEY_FILE_NAME"
  SSH_PRIVATE_KEY_PATH_PERSONAL_DST="$GUEST_SSH_DIRECTORY_PATH/$PRIVATE_KEY_FILE_NAME"

  if [[ ! -f "$SSH_PRIVATE_KEY_PATH_PERSONAL_SRC" ]]; then
    echo "Error: Failed to find the personal private key source: $SSH_PRIVATE_KEY_PATH_PERSONAL_SRC" >&2
    exit 1
  fi

  if [[ ! -f "$SSH_PRIVATE_KEY_PATH_PERSONAL_DST" ]] \
    || [[ $(stat --format="%a" "$SSH_PRIVATE_KEY_PATH_PERSONAL_DST") != "600" ]] \
    || ! cmp --silent "$SSH_PRIVATE_KEY_PATH_PERSONAL_SRC" "$SSH_PRIVATE_KEY_PATH_PERSONAL_DST"; then
    install --mode=600 "$SSH_PRIVATE_KEY_PATH_PERSONAL_SRC" "$SSH_PRIVATE_KEY_PATH_PERSONAL_DST"
    echo "Successfully updated: $SSH_PRIVATE_KEY_PATH_PERSONAL_DST"
  fi

  SSH_PUBLIC_KEY_PATH_PERSONAL_SRC="$HOST_SSH_DIRECTORY_PATH/$PUBLIC_KEY_FILE_NAME"
  SSH_PUBLIC_KEY_PATH_PERSONAL_DST="$GUEST_SSH_DIRECTORY_PATH/$PUBLIC_KEY_FILE_NAME"

  if [[ ! -f "$SSH_PUBLIC_KEY_PATH_PERSONAL_SRC" ]]; then
    echo "Error: Failed to find the personal public key source: $SSH_PUBLIC_KEY_PATH_PERSONAL_SRC" >&2
    exit 1
  fi

  if [[ ! -f "$SSH_PUBLIC_KEY_PATH_PERSONAL_DST" ]] \
    || [[ $(stat --format="%a" "$SSH_PUBLIC_KEY_PATH_PERSONAL_DST") != "644" ]] \
    || ! cmp --silent "$SSH_PUBLIC_KEY_PATH_PERSONAL_SRC" "$SSH_PUBLIC_KEY_PATH_PERSONAL_DST"; then
    install --mode=644 "$SSH_PUBLIC_KEY_PATH_PERSONAL_SRC" "$SSH_PUBLIC_KEY_PATH_PERSONAL_DST"
    echo "Successfully updated: $SSH_PUBLIC_KEY_PATH_PERSONAL_DST"
  fi

  if [[ $PERSONAL == "false" ]]; then
    PRIVATE_KEY_FILE_NAME_WORK="id_rsa"
    PUBLIC_KEY_FILE_NAME_WORK="$PRIVATE_KEY_FILE_NAME_WORK.pub"

    HOST_SSH_DIRECTORY_PATH_WORK="$HOST_SSH_DIRECTORY_PATH/work"
    GUEST_SSH_DIRECTORY_PATH_WORK="$GUEST_SSH_DIRECTORY_PATH/work"
    mkdir -p "$GUEST_SSH_DIRECTORY_PATH_WORK"

    SSH_PRIVATE_KEY_PATH_WORK_SRC="$HOST_SSH_DIRECTORY_PATH_WORK/$PRIVATE_KEY_FILE_NAME_WORK"
    SSH_PRIVATE_KEY_PATH_WORK_DST="$GUEST_SSH_DIRECTORY_PATH_WORK/$PRIVATE_KEY_FILE_NAME_WORK"

    if [[ ! -f "$SSH_PRIVATE_KEY_PATH_WORK_SRC" ]]; then
      echo "Error: Failed to find the work private key source: $SSH_PRIVATE_KEY_PATH_WORK_SRC" >&2
      exit 1
    fi

    if [[ ! -f "$SSH_PRIVATE_KEY_PATH_WORK_DST" ]] \
      || [[ $(stat --format="%a" "$SSH_PRIVATE_KEY_PATH_WORK_DST") != "600" ]] \
      || ! cmp --silent "$SSH_PRIVATE_KEY_PATH_WORK_SRC" "$SSH_PRIVATE_KEY_PATH_WORK_DST"; then
      install --mode=600 "$SSH_PRIVATE_KEY_PATH_WORK_SRC" "$SSH_PRIVATE_KEY_PATH_WORK_DST"
      echo "Successfully updated: $SSH_PRIVATE_KEY_PATH_WORK_DST"
    fi

    SSH_PUBLIC_KEY_PATH_WORK_SRC="$HOST_SSH_DIRECTORY_PATH_WORK/$PUBLIC_KEY_FILE_NAME_WORK"
    SSH_PUBLIC_KEY_PATH_WORK_DST="$GUEST_SSH_DIRECTORY_PATH_WORK/$PUBLIC_KEY_FILE_NAME_WORK"

    if [[ ! -f "$SSH_PUBLIC_KEY_PATH_WORK_SRC" ]]; then
      echo "Error: Failed to find the work public key source: $SSH_PUBLIC_KEY_PATH_WORK_SRC" >&2
      exit 1
    fi

    if [[ ! -f "$SSH_PUBLIC_KEY_PATH_WORK_DST" ]] \
      || [[ $(stat --format="%a" "$SSH_PUBLIC_KEY_PATH_WORK_DST") != "644" ]] \
      || ! cmp --silent "$SSH_PUBLIC_KEY_PATH_WORK_SRC" "$SSH_PUBLIC_KEY_PATH_WORK_DST"; then
      install --mode=644 "$SSH_PUBLIC_KEY_PATH_WORK_SRC" "$SSH_PUBLIC_KEY_PATH_WORK_DST"
      echo "Successfully updated: $SSH_PUBLIC_KEY_PATH_WORK_DST"
    fi
  fi
fi

# Before installing things, add the standard binary location to the PATH.
export PATH="$HOME/.local/bin:$PATH"

# endregion

# region: Install programming languages - JavaScript/TypeScript
# -----------------------------------------------------
# Install programming languages - JavaScript/TypeScript
# ------------------------------------------------------

# Install fnm.
# https://github.com/Schniz/fnm
if [[ ! -x "$HOME/.local/share/fnm/fnm" ]]; then
  echo "Installing fnm."
  # "--skip-shell" is necessary to prevent the installer from modifying the ".bashrc" file.
  curl --silent --fail --show-error --location https://fnm.vercel.app/install | bash -s -- --skip-shell
fi

# Add fnm to PATH.
if ! command -v fnm > /dev/null 2>&1; then
  echo "Adding fnm to PATH."
  export PATH="$HOME/.local/share/fnm:$PATH"
  eval "$(fnm env --shell bash)"
fi

# Install Node.js (using fnm).
INSTALLED_NODE_VERSIONS=$(fnm list)
if ! grep --quiet "lts-" <<< "$INSTALLED_NODE_VERSIONS"; then
  echo "Installing Node.js."
  fnm install --lts
fi

# Install Bun.
# https://bun.sh/
# (This is needed before cloning repositories so that we can install the dependencies at the same
# time.)
if [[ ! -x "$HOME/.bun/bin/bun" ]]; then
  echo "Installing bun."
  # "PATH" is necessary to prevent the installer from modifying the ".bashrc" file.
  curl --silent --fail --show-error --location https://bun.com/install | PATH="$HOME/.bun/bin:$PATH" bash
fi

# Add bun to PATH.
if ! command -v bun > /dev/null 2>&1; then
  export PATH="$HOME/.bun/bin:$PATH"
fi

# Install pnpm.
# https://pnpm.io/installation#on-posix-systems
if [[ ! -x "$HOME/.local/share/pnpm/bin/pnpm" ]]; then
  echo "Installing pnpm."
  # "PNPM_NO_MODIFY_PATH" prevents the installer from modifying shell profiles.
  curl --silent --fail --show-error --location https://get.pnpm.io/install.sh | PNPM_NO_MODIFY_PATH=1 sh
fi

# Add pnpm to PATH.
if ! command -v pnpm > /dev/null 2>&1; then
  export PATH="$HOME/.local/share/pnpm/bin:$PATH"
fi

# endregion

# region: Install programming languages - Other
# -------------------------------------
# Install programming languages - Other
# -------------------------------------

# Install Golang.
# https://go.dev/doc/install
if [[ ! -x "/usr/local/go/bin/go" ]]; then
  echo "Installing Golang."
  LATEST_GO_VERSION=$(curl --silent --fail --show-error --location https://go.dev/VERSION?m=text | head --lines=1)
  curl --silent --fail --location --output /tmp/go.tar.gz "https://go.dev/dl/$LATEST_GO_VERSION.linux-amd64.tar.gz"
  sudo tar -C /usr/local -xzf /tmp/go.tar.gz
  rm /tmp/go.tar.gz
  export PATH="/usr/local/go/bin:$PATH"
fi

# Install the .NET 10 SDK.
# https://learn.microsoft.com/en-us/dotnet/core/install/linux-ubuntu-install
if ! command -v dotnet > /dev/null 2>&1 || ! grep --quiet '^10\.0\.' < <(dotnet --list-sdks); then
  echo "Installing the .NET 10 SDK."
  ensure-microsoft-package-repository
  sudo apt-get install dotnet-sdk-10.0 --yes
fi

# Install PowerShell.
# https://learn.microsoft.com/en-us/powershell/scripting/install/install-ubuntu
if [[ ! -x "/usr/bin/pwsh" ]]; then
  echo "Installing PowerShell."
  ensure-microsoft-package-repository
  if apt-cache show powershell &> /dev/null; then
    sudo apt-get install powershell --yes
  else
    # In some cases, the version of Ubuntu can be so new that there is no corresponding aptitude
    # package.
    DOWNLOAD_URL=$(get-github-latest-release-url "PowerShell/PowerShell" "powershell_{version}-1.deb_amd64.deb")
    DEB_PATH="/tmp/${DOWNLOAD_URL##*/}"
    curl --silent --fail --show-error --location --output "$DEB_PATH" "$DOWNLOAD_URL"
    sudo apt-get install "$DEB_PATH" --yes
    rm "$DEB_PATH"
  fi
fi

# Install uv (for Python).
# https://docs.astral.sh/uv/getting-started/installation/
if [[ ! -x "$HOME/.local/bin/uv" ]]; then
  echo "Installing uv."
  # "UV_NO_MODIFY_PATH" is necessary to prevent the installer from modifying the ".bashrc" file.
  curl --silent --fail --show-error --location https://astral.sh/uv/install.sh | UV_NO_MODIFY_PATH=1 sh
fi

# Install Rust.
# https://rust-lang.org/tools/install/
if [[ ! -x "$HOME/.cargo/bin/rustup" ]]; then
  echo "Installing Rust."
  # "--no-modify-path" is necessary to prevent the installer from modifying the ".bashrc" file.
  curl --silent --fail --show-error --location --proto '=https' --tlsv1.2 https://sh.rustup.rs | sh -s -- -y --no-modify-path
  # shellcheck source=/dev/null
  source "$HOME/.cargo/env"
fi

# endregion

# region: Install quality of life software
# --------------------------------
# Install quality of life software
# --------------------------------

# Install zoxide.
# https://github.com/ajeetdsouza/zoxide
if [[ ! -x "$HOME/.local/bin/zoxide" ]]; then
  echo "Installing zoxide."
  curl --silent --fail --show-error --location https://raw.githubusercontent.com/ajeetdsouza/zoxide/main/install.sh | sh
fi

# Install fzf.
# https://github.com/junegunn/fzf
if [[ ! -x "$HOME/.local/bin/fzf" ]]; then
  echo "Installing fzf."
  DOWNLOAD_URL=$(get-github-latest-release-url "junegunn/fzf" "fzf-{version}-linux_amd64.tar.gz")
  install-binary-from-tar-url "$DOWNLOAD_URL" "fzf"
fi

# endregion

# region: Install tools
# -------------
# Install tools
# -------------

# Install age. (The version in the Ubuntu repositories is too old to support post-quantum keys.)
# https://github.com/FiloSottile/age
if [[ ! -x "$HOME/.local/bin/age" ]]; then
  echo "Installing age."
  DOWNLOAD_URL=$(get-github-latest-release-url "FiloSottile/age" "age-{tag_name}-linux-amd64.tar.gz")
  curl --silent --fail --show-error --location "$DOWNLOAD_URL" | tar -xzf - -C "$HOME/.local/bin/" --strip-components=1 --wildcards "age/age*"
fi

# Install agenix.
# https://github.com/ryantm/agenix
if [[ ! -x "$HOME/.nix-profile/bin/agenix" ]]; then
  if [[ ! -x "/nix/var/nix/profiles/default/bin/nix" ]]; then
    echo "Installing Nix."
    NIX_INSTALLER_PATH="/tmp/install-nix"
    curl --silent --fail --show-error --location --output "$NIX_INSTALLER_PATH" https://nixos.org/nix/install
    sh "$NIX_INSTALLER_PATH" --daemon --yes
    rm "$NIX_INSTALLER_PATH"
  fi

  echo "Installing agenix."
  # shellcheck source=/dev/null
  source /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
  nix profile install github:ryantm/agenix --extra-experimental-features "nix-command flakes"
fi

# Install the Azure CLI.
# https://learn.microsoft.com/en-us/cli/azure/install-azure-cli-linux?view=azure-cli-latest&pivots=apt#option-1-install-with-one-command
if [[ ! -x /usr/bin/az ]]; then
  echo "Installing the Azure CLI."
  curl --silent --fail --show-error --location https://aka.ms/InstallAzureCLIDeb | sudo bash

  if [[ $PERSONAL == "false" ]]; then
    # Install the company certificate.
    REQUESTS_CA_BUNDLE=$("/opt/az/bin/python3" -c "import certifi; print(certifi.where())")
    if [[ ! -s "$REQUESTS_CA_BUNDLE" ]]; then
      echo "Error: Failed to find the Azure CLI CA bundle at: $REQUESTS_CA_BUNDLE" >&2
      exit 1
    fi

    export REQUESTS_CA_BUNDLE
    {
      echo
      echo "# company-root-certificate"
      cat "$CERT_PATH"
    } | sudo tee -a "$REQUESTS_CA_BUNDLE" > /dev/null
  fi
fi

# Install BuildKit.
# https://github.com/moby/buildkit#linux-setup
if [[ ! -x "$HOME/.local/bin/buildkitd" ]]; then
  echo "Installing BuildKit."
  DOWNLOAD_URL=$(get-github-latest-release-url "moby/buildkit" "buildkit-{tag_name}.linux-amd64.tar.gz")
  curl --silent --fail --show-error --location "$DOWNLOAD_URL" | tar -xzf - -C "$HOME/.local/"
fi

# Install the GitHub CLI.
# https://github.com/cli/cli/blob/trunk/docs/install_linux.md#debian
if [[ ! -x /usr/bin/gh ]]; then
  echo "Installing the GitHub CLI."
  sudo mkdir -p -m 755 /etc/apt/keyrings
  curl --silent --fail --show-error --location https://cli.github.com/packages/githubcli-archive-keyring.gpg | sudo tee /etc/apt/keyrings/githubcli-archive-keyring.gpg > /dev/null
  sudo chmod go+r /etc/apt/keyrings/githubcli-archive-keyring.gpg
  sudo mkdir -p -m 755 /etc/apt/sources.list.d
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" | sudo tee /etc/apt/sources.list.d/github-cli.list > /dev/null
  sudo apt-get update
  sudo apt-get install gh --yes

  # By default, the GitHub CLI will use HTTPS as the protocol when checking out pull requests.
  /usr/bin/gh config set git_protocol ssh --host github.com
fi

# Install Claude Code.
if [[ ! -x "$HOME/.local/bin/claude" ]]; then
  echo "Installing Claude Code."
  curl -fsSL https://claude.ai/install.sh | bash
fi

# Install the GitHub Copilot CLI.
# https://github.com/features/copilot/cli/
if [[ ! -x "$HOME/.local/bin/copilot" ]]; then
  echo "Installing the GitHub Copilot CLI."

  COPILOT_CERT_ARGS=()
  if [[ $PERSONAL == "false" ]]; then
    COPILOT_CERT_ARGS+=(--cacert "$CERT_PATH")
  fi

  # "PREFIX" is necessary to prevent the installer from prompting us about adding itself to the
  # PATH.
  curl --silent --fail --show-error --location "${COPILOT_CERT_ARGS[@]}" https://gh.io/copilot-install | PREFIX="$HOME/.local" bash
fi

# Install Gitleaks.
# https://github.com/gitleaks/gitleaks
if [[ ! -x "$HOME/.local/bin/gitleaks" ]]; then
  echo "Installing Gitleaks."
  DOWNLOAD_URL=$(get-github-latest-release-url "gitleaks/gitleaks" "gitleaks_{version}_linux_x64.tar.gz")
  install-binary-from-tar-url "$DOWNLOAD_URL" "gitleaks"
fi

# Install Helm.
# https://helm.sh/docs/intro/install/
if [[ ! -x "/usr/sbin/helm" ]]; then
  echo "Installing Helm."
  curl --silent --fail --show-error --location https://packages.buildkite.com/helm-linux/helm-debian/gpgkey | gpg --dearmor | sudo tee /usr/share/keyrings/helm.gpg > /dev/null
  echo "deb [signed-by=/usr/share/keyrings/helm.gpg] https://packages.buildkite.com/helm-linux/helm-debian/any/ any main" | sudo tee /etc/apt/sources.list.d/helm-stable-debian.list
  sudo apt-get update
  sudo apt-get install helm --yes
fi

# Install helmfmt.
# https://github.com/digitalstudium/helmfmt
if [[ ! -x "$HOME/.local/bin/helmfmt" ]]; then
  echo "Installing helmfmt."
  curl --silent --fail --show-error --location https://github.com/digitalstudium/helmfmt/releases/latest/download/helmfmt_Linux_x86_64.tar.gz | tar -xzf - -C "$HOME/.local/bin/" helmfmt
fi

# Install kubectl and kubelogin.
# https://learn.microsoft.com/en-us/cli/azure/aks?view=azure-cli-latest#az-aks-install-cli
# The latest kubectl version is listed at: https://kubernetes.io/releases/
# The latest kubelogin version is listed at: https://github.com/Azure/kubelogin/releases
# The "SSL_CERT_FILE" and "REQUESTS_CA_BUNDLE" are both needed to prevent the error:
# ERROR: Connection error while attempting to download client (<urlopen error [SSL: CERTIFICATE_VERIFY_FAILED] certificate verify failed: Missing Authority Key Identifier (_ssl.c:1032)>)
# The "--client-version" and "--kubelogin-version" flags are needed to prevent warnings from appearing.
if [[ ! -x "/usr/local/bin/kubectl" ]]; then
  echo "Installing kubectl and kubelogin."
  export KUBECTL_VERSION="1.35.2" \
    && export KUBELOGIN_VERSION="0.2.16" \
    && sudo az aks install-cli --client-version "$KUBECTL_VERSION" --kubelogin-version "$KUBELOGIN_VERSION"
fi

# Install kustomize.
if [[ ! -x "$HOME/.local/bin/kustomize" ]]; then
  echo "Installing kustomize."
  DOWNLOAD_URL=$(get-github-latest-release-url "kubernetes-sigs/kustomize" "kustomize_{tag_version}_linux_amd64.tar.gz")
  install-binary-from-tar-url "$DOWNLOAD_URL" "kustomize"
fi

# Install the OPA CLI.
# https://www.openpolicyagent.org/docs/cli
if [[ ! -x "$HOME/.local/bin/opa" ]]; then
  echo "Installing the OPA CLI."
  OPA_BINARY_PATH="/tmp/opa"
  curl --silent --fail --show-error --location --output "$OPA_BINARY_PATH" https://openpolicyagent.org/downloads/latest/opa_linux_amd64
  install --verbose "$OPA_BINARY_PATH" "$HOME/.local/bin/"
  rm "$OPA_BINARY_PATH"
fi

# Install OpenCode.
if [[ ! -x "$HOME/.opencode/bin/opencode" ]]; then
  echo "Installing OpenCode."
  # "--no-modify-path" is necessary to prevent the installer from modifying the ".bashrc" file.
  curl --silent --fail --show-error --location https://opencode.ai/install | bash -s -- --no-modify-path
fi

# Install Pulumi.
if [[ ! -x "$HOME/.pulumi/bin/pulumi" ]]; then
  echo "Installing Pulumi."
  # "--no-edit-path" is necessary to prevent the installer from modifying the ".bashrc" file.
  curl --silent --fail --show-error --location https://get.pulumi.com | sh -s -- --no-edit-path
  export PATH="$HOME/.pulumi/bin:$PATH"
fi

# Install Terraform.
# https://developer.hashicorp.com/terraform/tutorials/aws-get-started/install-cli
if [[ ! -x /usr/bin/terraform ]]; then
  echo "Installing Terraform."
  echo "deb [signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] https://apt.releases.hashicorp.com $(lsb_release -cs) main" \
    | sudo tee /etc/apt/sources.list.d/hashicorp.list
  sudo apt-get update
  sudo apt-get install terraform --yes
fi

# Install `terraform-docs`.
# https://github.com/terraform-docs/terraform-docs
if [[ ! -x "$HOME/.local/bin/terraform-docs" ]]; then
  echo "Installing terraform-docs."
  DOWNLOAD_URL=$(get-github-latest-release-url "terraform-docs/terraform-docs" "terraform-docs-v{version}-linux-amd64.tar.gz")
  install-binary-from-tar-url "$DOWNLOAD_URL" "terraform-docs"
fi

# Install TFLint.
# https://github.com/terraform-linters/tflint
if [[ ! -x "$HOME/.local/bin/tflint" ]]; then
  echo "Installing TFLint."
  TFLINT_ZIP_PATH="/tmp/tflint_linux_amd64.zip"
  TFLINT_CHECKSUMS_PATH="/tmp/tflint_checksums.txt"
  curl --silent --fail --show-error --location --output "$TFLINT_ZIP_PATH" \
    https://github.com/terraform-linters/tflint/releases/latest/download/tflint_linux_amd64.zip
  curl --silent --fail --show-error --location --output "$TFLINT_CHECKSUMS_PATH" \
    https://github.com/terraform-linters/tflint/releases/latest/download/checksums.txt
  (cd /tmp && sha256sum --ignore-missing --check "$TFLINT_CHECKSUMS_PATH")
  unzip -o "$TFLINT_ZIP_PATH" -d /tmp
  TFLINT_BINARY_PATH="/tmp/tflint"
  install --verbose "$TFLINT_BINARY_PATH" "$HOME/.local/bin/"
  rm "$TFLINT_ZIP_PATH" "$TFLINT_CHECKSUMS_PATH" "$TFLINT_BINARY_PATH"
fi

# endregion

# region: Repositories
# ------------
# Repositories
# ------------

# Clone personal repositories.
if ! ssh-keygen -F github.com &> /dev/null; then
  echo "Installing the GitHub SSH key."
  ssh-keyscan github.com >> "$HOME/.ssh/known_hosts" 2> /dev/null
fi
REPOSITORIES_DIR="$HOME/repositories"
mkdir -p "$REPOSITORIES_DIR"
cd "$REPOSITORIES_DIR"
if [[ ! -d "$REPOSITORIES_DIR/configs" ]]; then
  echo "Cloning the \"configs\" repository."
  if [[ -s "$HOME/.ssh/id_ed25519" ]]; then
    git clone git@github.com:Zamiell/configs.git
  else
    git clone https://github.com/Zamiell/configs.git
  fi
  (cd "$REPOSITORIES_DIR/configs" && "$HOME/.bun/bin/bun" ci)
fi
# shellcheck disable=SC2310
if is-james; then
  if [[ ! -d "$REPOSITORIES_DIR/notes" ]]; then
    echo "Cloning the \"notes\" repository."
    git clone git@github.com:Zamiell/notes.git
  fi
  if [[ ! -d "$REPOSITORIES_DIR/secrets" ]]; then
    echo "Cloning the \"secrets\" repository."
    git clone git@github.com:Zamiell/secrets.git
  fi
fi

# Load Git settings.
"$REPOSITORIES_DIR/configs/bash/other/set-git-settings.sh"
# shellcheck disable=SC2310
if is-james; then
  CONFIG_SRC="$REPOSITORIES_DIR/configs/app-settings/ssh/config"
  CONFIG_DST="$HOME/.ssh/config"
  if ! cmp --silent "$CONFIG_SRC" "$CONFIG_DST"; then
    echo "Installing the SSH config to: $CONFIG_DST"
    cp "$CONFIG_SRC" "$CONFIG_DST"
  fi
fi

# Load the Bash configs.
BASHRC_PATH="$HOME/.bashrc"
if ! grep --quiet "Load the commands from the \"configs\"" "$BASHRC_PATH"; then
  echo "Modifying: $BASHRC_PATH"
  # shellcheck disable=SC2016
  echo '
# --------------------------------------------------------------------------------------------------

# Load the commands from the "configs" GitHub repository: https://github.com/Zamiell/configs
CONFIGS_REPO_PATH="$HOME/repositories/configs"
# shellcheck source=/dev/null
source "$CONFIGS_REPO_PATH/bash/bashrc.sh"' >> "$BASHRC_PATH"
fi

# Install the wslview shim. (See the comments in the "wslview" script.) Use a symlink so that changes
# to the script take effect without running this script again.
WSLVIEW_PATH_SRC="$REPOSITORIES_DIR/configs/bash/other/wslview"
WSLVIEW_PATH_DST="$HOME/.local/bin/wslview"
if [[ "$(readlink "$WSLVIEW_PATH_DST")" != "$WSLVIEW_PATH_SRC" ]]; then
  echo "Installing wslview."
  ln --symbolic --force "$WSLVIEW_PATH_SRC" "$WSLVIEW_PATH_DST"
fi

# Install "graphl" on the PATH so that non-interactive shells (e.g. coding agents) can run it. (See
# the comments in the "graphl" script.)
GRAPHL_PATH_SRC="$REPOSITORIES_DIR/configs/bash/other/graphl"
GRAPHL_PATH_DST="$HOME/.local/bin/graphl"
if [[ "$(readlink "$GRAPHL_PATH_DST")" != "$GRAPHL_PATH_SRC" ]]; then
  echo "Installing graphl."
  ln --symbolic --force "$GRAPHL_PATH_SRC" "$GRAPHL_PATH_DST"
fi

# Decrypt the age identity.
# shellcheck disable=SC2310
if is-james && [[ ! -s "$HOME/.age/key.txt" ]]; then
  echo "Decrypting: $HOME/.age/key.txt"
  mkdir -p "$HOME/.age"
  chmod 700 "$HOME/.age"
  age --decrypt --output "$HOME/.age/key.txt" "$REPOSITORIES_DIR/secrets/key.txt.age"
  chmod 600 "$HOME/.age/key.txt"
fi

# Decrypt environment variables.
# shellcheck disable=SC2310
if is-james && [[ ! -s "$HOME/.env" ]]; then
  echo "Decrypting: $HOME/.env"
  age --decrypt --identity "$HOME/.age/key.txt" --output "$HOME/.env" "$REPOSITORIES_DIR/secrets/.env.age"
  chmod 600 "$HOME/.env"
fi

# Prepare for cloning work repositories.
if ! ssh-keygen -F ssh.dev.azure.com &> /dev/null; then
  echo "Installing the Azure DevOps SSH key."
  ssh-keyscan ssh.dev.azure.com >> "$HOME/.ssh/known_hosts" 2> /dev/null
fi

# endregion

# region: Configure applications
# ----------------------
# Configure applications
# ----------------------

# Install GitHub Copilot CLI settings.
# shellcheck disable=SC2310
if is-james; then
  bash "$REPOSITORIES_DIR/configs/app-settings/copilot-cli/copy.sh" --quiet
fi

# Set up podman.
if ! podman machine inspect podman-machine-default > /dev/null 2>&1; then
  echo "Setting up podman."

  # On the latest version of Ubuntu (26.04), "podman machine init" does not work anymore without the
  # "qemu-utils" dependency also installed.
  podman machine init

  # On the latest version of Ubuntu (26.04), "podman machine start" does not work anymore without
  # some other manual fixes.
  sudo mkdir -p /usr/libexec/podman
  sudo ln -sf /usr/bin/gvproxy /usr/libexec/podman/gvproxy
  sudo ln -sf /usr/libexec/virtiofsd /usr/local/bin/virtiofsd
  sudo usermod -aG kvm "$USER"
  # The above "usermod" command requires a restart of the shell to take effect, so we cannot
  # immediately invoke "podman machine start".
fi

# Install Visual Studio Code extensions.
install-vscode-extensions "$REPOSITORIES_DIR/configs/.vscode/extensions.json"
if [[ $PERSONAL == "false" ]]; then
  install-vscode-extensions "$REPOSITORIES_DIR/infrastructure/infrastructure.code-workspace"
fi

# endregion

echo -e "\nSuccessfully set up WSL."

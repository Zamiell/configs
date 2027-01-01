#!/bin/bash

# This script sets up a new Ubuntu Server to have all of the configuration and software that I need.

set -euo pipefail # Exit on errors and undefined variables.
set -x            # Echo commands for easier troubleshooting.

# Constants
GITHUB_USERNAME="Zamiell"
GITHUB_EMAIL="5511220+Zamiell@users.noreply.github.com"
POST_INSTALL_PATH="/post-install"

# ----------
# Validation
# ----------

if [[ "$EUID" -eq 0 ]]; then
  echo "Error: This script cannot be run as root." >&2
  exit 1
fi

# Wait for an internet connection. (We require a wired connection because WiFi is not set up yet.)
SECONDS=0
until curl --silent --fail --location --max-time 5 --output /dev/null https://github.com; do
  if ((SECONDS >= 60)); then
    # Make the error message easy to see so that it does not get lost in the spam of the initial boot.
    echo "---------------------------------------------------------------" >&2
    echo "Error: You must have an internet connection to run this script." >&2
    echo "Connect an Ethernet cable and reboot to try again." >&2
    echo "---------------------------------------------------------------" >&2
    exit 1
  fi
  sleep 1
done

# -----------------
# Phase 1 - Pre-GUI
# -----------------

# Patch the OS.
sudo apt-get update -qq
sudo apt-get upgrade -qq --yes

# Install basic software.
sudo apt-get install -qq --yes zip unzip

# Disable the message of the day.
if [[ ! -f "$HOME/.hushlogin" ]]; then
  touch "$HOME/.hushlogin"
fi

# Install Git.
if [[ ! -x "/usr/bin/git" ]]; then
  sudo apt-get install -qq --yes git
  git config --global user.name "$GITHUB_USERNAME"
  git config --global user.email "$GITHUB_EMAIL"
fi

# Install the GitHub CLI.
if [[ ! -x "/usr/bin/gh" ]]; then
  # From: https://github.com/cli/cli/blob/trunk/docs/install_linux.md#debian
  sudo mkdir -p -m 755 /etc/apt/keyrings \
    && curl --silent --fail --show-error --location https://cli.github.com/packages/githubcli-archive-keyring.gpg | sudo tee /etc/apt/keyrings/githubcli-archive-keyring.gpg &> /dev/null \
    && sudo chmod go+r /etc/apt/keyrings/githubcli-archive-keyring.gpg \
    && sudo mkdir -p -m 755 /etc/apt/sources.list.d \
    && echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" | sudo tee /etc/apt/sources.list.d/github-cli.list &> /dev/null \
    && sudo apt-get update -qq \
    && sudo apt-get install -qq --yes gh

  # gh uses HTTPS by default.
  /usr/bin/gh config set git_protocol ssh
fi

# Install our SSH keys, which are copied from the installation media by "autoinstall.yaml".
SSH_PATH="$HOME/.ssh"
if [[ ! -d "$SSH_PATH" ]]; then
  mkdir "$SSH_PATH"
  chmod 700 "$SSH_PATH"
fi
SSH_PRIVATE_KEY_PATH="$SSH_PATH/id_ed25519"
if [[ ! -s "$SSH_PRIVATE_KEY_PATH" ]]; then
  install --mode=600 "$POST_INSTALL_PATH/.ssh/id_ed25519" "$SSH_PRIVATE_KEY_PATH"
fi
SSH_PUBLIC_KEY_PATH="$SSH_PATH/id_ed25519.pub"
if [[ ! -s "$SSH_PUBLIC_KEY_PATH" ]]; then
  install --mode=644 "$POST_INSTALL_PATH/.ssh/id_ed25519.pub" "$SSH_PUBLIC_KEY_PATH"
fi

# Install the public key for "github.com".
if ! ssh-keygen -F github.com &> /dev/null; then
  ssh-keyscan github.com >> "$HOME/.ssh/known_hosts"
fi

# Set up the "repositories" directory.
REPOSITORIES_PATH="$HOME/repositories"
mkdir -p "$REPOSITORIES_PATH"

# -------
# configs
# -------

# Set up the "configs" repository.
CONFIGS_PATH="$REPOSITORIES_PATH/configs"
if [[ -d "$CONFIGS_PATH" ]]; then
  # Make sure this repository is up to date.
  git -C "$CONFIGS_PATH" pull
else
  # Clone this repository.
  git clone git@github.com:Zamiell/configs.git "$CONFIGS_PATH"
fi

# Load the Bash configs.
BASHRC_PATH="$HOME/.bashrc"
if ! grep --quiet "Load the commands from the \"configs\"" "$BASHRC_PATH"; then
  cat << 'EOF' >> "$BASHRC_PATH"

# Load the commands from the "configs" GitHub repository: https://github.com/Zamiell/configs
CONFIGS_REPO_PATH="$HOME/repositories/configs"
# shellcheck source=/dev/null
source "$CONFIGS_REPO_PATH/bash/bashrc.sh"
EOF
fi

# Set up the SSH config.
SSH_CONFIG_SRC="$CONFIGS_PATH/app-settings/ssh/config"
SSH_CONFIG_DST="$SSH_PATH/config"
if ! cmp --silent "$SSH_CONFIG_SRC" "$SSH_CONFIG_DST"; then
  cp "$SSH_CONFIG_SRC" "$SSH_CONFIG_DST"
fi

# -------
# secrets
# -------

# Set up the "secrets" repository.
SECRETS_PATH="$REPOSITORIES_PATH/secrets"
if [[ -d "$SECRETS_PATH" ]]; then
  # Make sure this repository is up to date.
  git -C "$SECRETS_PATH" pull
else
  # Clone this repository.
  git clone git@github.com:Zamiell/secrets.git "$SECRETS_PATH"
fi

# Install age, which is necessary to decrypt secrets. (The "encrypt" function from the Bash configs
# can be used to encrypt secrets.)
sudo apt-get install -qq --yes age

# Install our age identity, which is copied from the installation media by "autoinstall.yaml".
AGE_IDENTITY_PATH="$HOME/.age/key.txt"
if [[ ! -s "$AGE_IDENTITY_PATH" ]]; then
  mkdir -p "$(dirname "$AGE_IDENTITY_PATH")"
  chmod 700 "$(dirname "$AGE_IDENTITY_PATH")"
  install --mode=600 "$POST_INSTALL_PATH/.age/key.txt" "$AGE_IDENTITY_PATH"
fi

# Set the ".env" file.
age --decrypt --identity "$AGE_IDENTITY_PATH" --output "$HOME/.env" "$SECRETS_PATH/.env.age"
chmod 600 "$HOME/.env"

# -------------
# Phase 2 - GUI
# -------------

# Install the Cinnamon desktop environment. (The "ubuntucinnamon-desktop-minimal" package does not
# include Cinnamon itself.)
sudo apt-get install -qq --yes cinnamon-core gnome-terminal lightdm slick-greeter ubuntucinnamon-environment

# Set automatic login. (LightDM is the login manager.)
sed "s|{{USER}}|$USER|g" "$CONFIGS_PATH/ubuntu-auto-install/post-install/etc/lightdm/lightdm.conf.d/50-autologin.conf" | sudo tee /etc/lightdm/lightdm.conf.d/50-autologin.conf > /dev/null

# Disable Bluetooth.
sudo systemctl disable bluetooth.service
sudo systemctl stop bluetooth.service

# Install the Windows 10 cursors.
# From: https://store.kde.org/p/1258818
if [[ ! -d "$HOME/.icons/PRA-DMZ" ]]; then
  mkdir -p "$HOME/.icons"
  tar -xf "$CONFIGS_PATH/ubuntu-auto-install/post-install/misc/PRA-DMZ.tar.gz" -C "$HOME/.icons/"
fi

# Set the Cinnamon settings.
dconf load / < "$CONFIGS_PATH/ubuntu-auto-install/post-install/.config/cinnamon.dconf"

# -----------------
# Phase 3 - Hotkeys
# -----------------

# Install Autokey.
if ! dpkg --status autokey-qt &> /dev/null; then
  # https://github.com/autokey/autokey/wiki/Installing#debian-and-derivatives
  LATEST_AUTOKEY_VERSION=$(curl --silent --fail --show-error --location --output /dev/null --write-out "%{url_effective}" https://github.com/autokey/autokey/releases/latest | sed 's|.*/||' | sed 's/^v//')

  AUTOKEY_COMMON_PATH="/tmp/autokey-common.deb"
  curl --silent --fail --show-error --location --output "$AUTOKEY_COMMON_PATH" "https://github.com/autokey/autokey/releases/download/v${LATEST_AUTOKEY_VERSION}/autokey-common_${LATEST_AUTOKEY_VERSION}_all.deb"
  sudo apt-get install -qq --yes "$AUTOKEY_COMMON_PATH"
  rm "$AUTOKEY_COMMON_PATH"

  AUTOKEY_QT_PATH="/tmp/autokey-qt.deb"
  curl --silent --fail --show-error --location --output "$AUTOKEY_QT_PATH" "https://github.com/autokey/autokey/releases/download/v${LATEST_AUTOKEY_VERSION}/autokey-qt_${LATEST_AUTOKEY_VERSION}_all.deb"
  sudo apt-get install -qq --yes "$AUTOKEY_QT_PATH"
  rm "$AUTOKEY_QT_PATH"

  mkdir -p "$HOME/.config/autokey"
  cp "$CONFIGS_PATH/app-settings/autokey/autokey.json" "$HOME/.config/autokey/"
  # The "userCodeDir" setting is only for custom modules and does not specify the destination
  # directory. Thus, we revert to linking the entire data directory.
  ln --symbolic "$CONFIGS_PATH/app-settings/autokey/data" "$HOME/.config/autokey/data"
fi

# --------------------------------
# Phase 4 - Uninstall Applications
# --------------------------------

sudo apt-get purge --yes byobu # Byobu Terminal
sudo apt-get autoremove --yes

# ------------------------------
# Phase 5 - Install Applications
# ------------------------------

# Install Google Chrome.
if ! dpkg --status google-chrome-stable &> /dev/null; then
  GOOGLE_CHROME_PATH="/tmp/google-chrome.deb"
  curl --silent --fail --show-error --location --output "$GOOGLE_CHROME_PATH" https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb
  sudo apt-get install -qq --yes "$GOOGLE_CHROME_PATH"
  rm "$GOOGLE_CHROME_PATH"
fi

# Install Visual Studio Code.
if [[ ! -x "/snap/bin/code" ]]; then
  sudo snap install --classic code
fi

# Install Bun.
if [[ ! -x "$HOME/.bun/bin/bun" ]]; then
  curl --silent --fail --show-error --location https://bun.sh/install | bash

  # Bun does not have a flag like fnm's "--skip-shell", so the added entries to the ".bashrc" file
  # have to be manually deleted.
  sed --in-place "/^# bun$/,+3d" "$HOME/.bashrc" 2> /dev/null
fi

# Alias Python.
sudo apt-get install -qq --yes python-is-python3

# Install uv.
if [[ ! -x "$HOME/.local/bin/uv" ]]; then
  curl --silent --fail --show-error --location https://astral.sh/uv/install.sh | sh
fi

# Install other software.
sudo apt-get install -qq --yes podman

# -----------------
# Phase 6 - Network
# -----------------

# On Ubuntu, Netplan is the default system for configuring network interfaces, but Cinnamon's network
# applet only shows connections that are managed by NetworkManager. Thus, we need to pass control to
# NetworkManager. This will kill network connectivity until the next reboot, so we must do this as
# the last thing in the script.
NETWORK_MANAGER_YAML_PATH="/etc/netplan/01-network-manager.yaml"
if [[ ! -s "$NETWORK_MANAGER_YAML_PATH" ]]; then
  sudo find /etc/netplan -type f -name "*.yaml" -delete
  sudo cp "$CONFIGS_PATH/ubuntu-auto-install/post-install/etc/netplan/01-network-manager.yaml" "$NETWORK_MANAGER_YAML_PATH"
  sudo chmod 600 "$NETWORK_MANAGER_YAML_PATH"
  sudo netplan apply
  sudo systemctl stop systemd-networkd-wait-online.service
  sudo systemctl disable systemd-networkd-wait-online.service
  sudo systemctl stop systemd-networkd.service
  sudo systemctl disable systemd-networkd.service
  sudo systemctl enable NetworkManager.service
  sudo systemctl start NetworkManager.service
  sudo systemctl enable NetworkManager-wait-online.service
fi

# -------
# Cleanup
# -------

# Stop the automatic execution of this script.
sudo rm --force /etc/profile.d/post-install.sh
sudo rm --recursive --force "$POST_INSTALL_PATH"

# Enable the sudo password. (We only needed it to be disabled in order to run this script without any
# prompts.) If the GUI was just installed for the first time, also reboot the system to load it.
if [[ -z "${DISPLAY:-}" ]] && [[ -z "${SSH_CONNECTION:-}" ]]; then
  sudo sh -c "rm --force /etc/sudoers.d/post-install && reboot"
else
  sudo rm --force /etc/sudoers.d/post-install
fi

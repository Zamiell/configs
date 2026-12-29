# shellcheck shell=sh

# The first account on the system always has a UID of 1000.
if [ "$(id -u)" -eq 1000 ]; then
  /post-install/post-install.sh 2>&1 | tee "$HOME/post-install.log"
fi

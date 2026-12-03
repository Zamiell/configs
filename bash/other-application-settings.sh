# ssh
mkdir -p "$HOME/.ssh" # The directory has to exist for the "ssh-keygen" command to work.
if ! ssh-keygen -F github.com &> /dev/null; then
  # Install the public key for "github.com".
  ssh-keyscan github.com >> "$HOME/.ssh/known_hosts" 2> /dev/null
fi

update-npmrc

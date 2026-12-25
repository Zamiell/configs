# Load operating system information.
if [[ -s "/etc/os-release" ]]; then
  # shellcheck source=/dev/null
  source /etc/os-release
fi

# Load secret environment variables that cannot be committed to Git.
if [[ -s "$HOME/.env" ]]; then
  # shellcheck source=/dev/null
  source "$HOME/.env"
fi

# Fix self-signed certs.
if [[ -s "/usr/local/share/ca-certificates/company-root-certificate.crt" ]]; then
  export COMPANY_CERT_PATH="/usr/local/share/ca-certificates/company-root-certificate.crt"
elif [[ -s "/c/tls/company-root-certificate.crt" ]]; then
  export COMPANY_CERT_PATH="/c/tls/company-root-certificate.crt"
fi
if [[ -n "${COMPANY_CERT_PATH-}" ]]; then
  export NODE_EXTRA_CA_CERTS="$COMPANY_CERT_PATH"
  export CURL_CA_BUNDLE="$COMPANY_CERT_PATH"
fi
if [[ -z "${REQUESTS_CA_BUNDLE:-}" ]]; then
  if [[ -s "/c/Program Files/Microsoft SDKs/Azure/CLI2/lib/site-packages/certifi/cacert.pem" ]]; then
    export REQUESTS_CA_BUNDLE="/c/Program Files/Microsoft SDKs/Azure/CLI2/lib/site-packages/certifi/cacert.pem"
  elif [[ -s "/c/Program Files (x86)/Microsoft SDKs/Azure/CLI2/lib/site-packages/certifi/cacert.pem" ]]; then
    export REQUESTS_CA_BUNDLE="/c/Program Files (x86)/Microsoft SDKs/Azure/CLI2/lib/site-packages/certifi/cacert.pem"
  elif [[ -x "/opt/az/bin/python3" ]]; then
    AZURE_CLI_CA_BUNDLE=$("/opt/az/bin/python3" -c "import certifi; print(certifi.where())")
    if [[ ! -s "$AZURE_CLI_CA_BUNDLE" ]]; then
      echo "Error: Failed to find the Azure CLI CA bundle at: $AZURE_CLI_CA_BUNDLE" >&2
      return 1
    fi
    export REQUESTS_CA_BUNDLE="$AZURE_CLI_CA_BUNDLE"
    unset AZURE_CLI_CA_BUNDLE
  fi
fi
if [[ -n "${COMPANY_CERT_PATH:-}" ]]; then
  add-company-cert-to-requests-ca-bundle
fi

if is-git-bash; then
  # Change the symbolic link mode from "deepcopy" to "nativestrict" so that symbolic links work
  # properly on Windows.
  # https://www.msys2.org/docs/symlinks/
  export MSYS=winsymlinks:nativestrict
fi

# Attempt to find the user's "repositories" directory.
if [[ -d "$HOME/Repositories" ]]; then # Windows / macOS
  REPOSITORIES_DIR="$HOME/Repositories"
elif [[ -d "$HOME/repositories" ]]; then # Linux
  REPOSITORIES_DIR="$HOME/repositories"
elif [[ -d "/d/Repositories" ]]; then # Windows D drive (should have priority over C drive)
  REPOSITORIES_DIR="/d/Repositories"
elif [[ -d "/c/Repositories" ]]; then # Windows C drive
  REPOSITORIES_DIR="/c/Repositories"
fi
if [[ -n "$REPOSITORIES_DIR" ]]; then
  # Now that it has been located, other commands will attempt to use the global environment
  # variable.
  export REPOSITORIES_DIR

  # By default, it is useful for shells to open in the repositories directory instead of the home
  # directory. (But only do this if the shell is interactive and we are starting in the home
  # directory.) If a "home" repository exists, prefer that instead.
  if [[ $- == *i* ]] && [[ "$PWD" == "$HOME" ]]; then
    if [[ -d "$REPOSITORIES_DIR/home" ]]; then
      # shellcheck disable=SC2164
      builtin cd "$REPOSITORIES_DIR/home"
    else
      # The directory was confirmed to exist above.
      # shellcheck disable=SC2164
      builtin cd "$REPOSITORIES_DIR"
    fi
  fi
fi

# Add WSL browser support.
if is-wsl && [[ -s "/usr/local/bin/wslview" ]]; then
  export BROWSER="wslview"
  export GH_BROWSER="wslview"
fi

# The Windows PATH is disabled on WSL, so we specify the full path to the Windows programs that we
# need. (Git Bash mounts the C drive at a different location.)
if [[ -d "/mnt/c/Windows" ]]; then
  WINDOWS_SYSTEM_DIR="/mnt/c/Windows/System32"
else
  WINDOWS_SYSTEM_DIR="/c/Windows/System32"
fi
# shellcheck disable=SC2034
WINDOWS_CLIP_PATH="$WINDOWS_SYSTEM_DIR/clip.exe"
# This is only for commands that must interact with Windows. Otherwise, use "pwsh".
# shellcheck disable=SC2034
WINDOWS_POWERSHELL_PATH="$WINDOWS_SYSTEM_DIR/WindowsPowerShell/v1.0/powershell.exe"

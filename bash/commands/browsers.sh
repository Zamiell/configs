if command -v google-chrome &> /dev/null && ! command -v chrome &> /dev/null; then
  alias chrome="google-chrome"
fi

if command -v microsoft-edge &> /dev/null && ! command -v msedge &> /dev/null; then
  alias msedge="microsoft-edge"
fi

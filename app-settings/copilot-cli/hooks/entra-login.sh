#!/bin/bash

# Blocks commands from coding agents that open an Entra ID sign-in page without the dedicated Edge
# profile, the login hint, and the automatic window close. Those sign-ins need clicks, and tools
# like "Connect-MgGraph -ContextScope Process" prompt again in every session.

set -uo pipefail # Exit on undefined variables. (A failed hook denies the tool call.)

INPUT=$(cat)
COMMAND=$(jq --raw-output '
  .toolArgs
  | if type == "string" then (fromjson? // {}) else . end
  | .command // ""
' <<< "$INPUT" 2> /dev/null) || COMMAND=""

deny() {
  jq --compact-output --null-input --arg reason "$1" \
    '{permissionDecision: "deny", permissionDecisionReason: $reason}'
  exit 0
}

if grep --quiet --ignore-case --extended-regexp '\bConnect-(MgGraph|AzAccount)\b' <<< "$COMMAND" \
  && ! grep --quiet --ignore-case --extended-regexp -- '-(AccessToken|Identity)\b' <<< "$COMMAND"; then
  deny "Interactive Connect-MgGraph and Connect-AzAccount are blocked because they prompt in every session. For Microsoft Graph, get a token with 'graphl [scope...]' (e.g. az rest --headers \"Authorization=Bearer \$(graphl)\" --url ...), or pass one with 'Connect-MgGraph -AccessToken (ConvertTo-SecureString (graphl) -AsPlainText -Force)'. For Azure Resource Manager, use the Azure CLI."
fi

if grep --quiet --extended-regexp '(^|[^[:alnum:]_/-])az[[:space:]]+login\b' <<< "$COMMAND" \
  && ! grep --quiet --extended-regexp -- '--(identity|service-principal|federated-token)\b|with-entra-login-window' <<< "$COMMAND"; then
  deny "Direct 'az login' is blocked because it shows the account picker and leaves the window open. For the admin account, run 'bash -ic azl'. For another account, run 'ENTRA_LOGIN_HINT=<upn> ~/repositories/configs/bash/other/with-entra-login-window az login ...' (e.g. with AZURE_CONFIG_DIR=\"\$HOME/.azure-azdo\")."
fi

printf "{}\n"

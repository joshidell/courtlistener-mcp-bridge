#!/usr/bin/env bash
# stdio MCP bridge to the official CourtListener MCP server, authenticated
# with a CourtListener API token read from a chmod 600 file at launch.
#
# The token is passed to mcp-remote through an environment variable that
# mcp-remote expands inside the header, so it never appears in the process
# arguments or the MCP client config, and this script never prints it.
#
# Environment (all optional):
#   COURTLISTENER_TOKEN_FILE  token file (default: $SECRETS_DIR/COURTLISTENER_API_TOKEN
#                             if SECRETS_DIR is set, else ~/.config/courtlistener/token)
#   COURTLISTENER_MCP_URL     server URL (default: https://mcp.courtlistener.com/)
#   MCP_REMOTE_VERSION        mcp-remote npm version to run (default: 0.17.4)
set -euo pipefail

BRIDGE_NAME="courtlistener-mcp"
# shellcheck source=../lib/token-file.sh
source "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")/../lib/token-file.sh"

if [[ -n "${SECRETS_DIR:-}" ]]; then
  default_file="$SECRETS_DIR/COURTLISTENER_API_TOKEN"
else
  default_file="$HOME/.config/courtlistener/token"
fi
token_file="${COURTLISTENER_TOKEN_FILE:-$default_file}"
url="${COURTLISTENER_MCP_URL:-https://mcp.courtlistener.com/}"

require_cmd npx
MCP_BRIDGE_AUTH_TOKEN="$(read_token_file "$token_file" "CourtListener")"
export MCP_BRIDGE_AUTH_TOKEN

# Single quotes are intentional: mcp-remote, not the shell, expands ${...}.
# No space after the colon avoids a known arg-splitting issue in some clients.
# shellcheck disable=SC2016
exec npx -y "mcp-remote@${MCP_REMOTE_VERSION:-0.17.4}" "$url" \
  --transport http-only \
  --header 'Authorization:Token ${MCP_BRIDGE_AUTH_TOKEN}'

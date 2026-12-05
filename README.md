# courtlistener-mcp-bridge

A small, auditable bash launcher (a "stdio MCP bridge") that lets any MCP
client use the official CourtListener MCP server with your CourtListener API
token, without ever putting the token in the client config or on a command
line.

## Disclaimer

- This is not legal advice, and using it creates no attorney-client
  relationship.
- Results come from third-party data and AI tools and may be wrong,
  incomplete or out of date. Verify anything that matters with a licensed
  attorney.
- The software is provided "as is" under the MIT License, without warranty or
  liability of any kind.
- Not affiliated with or endorsed by Free Law Project or CourtListener.

**Setting this up with an AI assistant?** Point it at [AGENTS.md](AGENTS.md):
a step-by-step guide with prerequisites, exact commands, client configs
(Grok Bot, Claude Desktop, Cursor), verification checks and troubleshooting.

## What is a stdio MCP bridge?

Many MCP clients launch local servers as a child process and speak JSON-RPC
over its stdin/stdout ("stdio transport"). The CourtListener MCP server is
remote, speaks streamable HTTP, and wants an API token in an
`Authorization: Token <token>` header.

`bin/courtlistener-mcp.sh` is a tiny launcher the client runs as if it were a
local stdio server. It reads the token from a file, then `exec`s
[`mcp-remote`](https://github.com/punkpeye/mcp-remote), which relays stdio to
the remote endpoint and adds the header.

## Why the token-file pattern?

The token lives in its own file with mode `600`, owned by the user who runs
the MCP client:

- **Not in the connector config.** Client config files get synced, pasted
  into chats, screenshotted and committed. A path is safe to share; a token
  is not.
- **Not in process arguments.** Anything in argv is visible to every user on
  the machine (`ps`, `/proc/<pid>/cmdline`) and often ends up in logs. The
  bridge exports the token in an environment variable and passes mcp-remote a
  *literal* `${MCP_BRIDGE_AUTH_TOKEN}` placeholder, which mcp-remote expands
  itself when it builds the header. (Verified: the token never appears in
  any process command line.)
- **Read at launch.** Rotating the token means replacing the file and
  restarting the client; nothing else changes.
- **Never logged.** The script never echoes the token. Error messages name
  the file, never its contents.
- **Refuses loose permissions.** If the file is missing, empty, or readable
  by group or others, the bridge exits with a clear message on stderr instead
  of starting.

## Setup

Requirements: `bash` and Node.js 18+ with `npx`. Get a free API token from
your CourtListener account profile.

```bash
git clone https://github.com/joshidell/courtlistener-mcp-bridge.git ~/courtlistener-mcp-bridge

# Store the token (paste it, press Enter, then Ctrl-D).
mkdir -p ~/.config/courtlistener && chmod 700 ~/.config/courtlistener
install -m 600 /dev/null ~/.config/courtlistener/token
cat > ~/.config/courtlistener/token
```

Token file location (first match wins):

1. `COURTLISTENER_TOKEN_FILE=/path/to/file`
2. `$SECRETS_DIR/COURTLISTENER_API_TOKEN` if `SECRETS_DIR` is set
3. `~/.config/courtlistener/token`

All settings and defaults are in [`.env.example`](.env.example) and the
script's header comment. The script reads them from the environment; it does
not load `.env` files itself.

## Adding it to an MCP client

Most clients use a JSON config shaped like this (the file name and top-level
key vary by client). Use an absolute path. The `env` block holds only paths
and URLs, never the token.

```json
{
  "mcpServers": {
    "courtlistener": {
      "command": "/home/<user>/courtlistener-mcp-bridge/bin/courtlistener-mcp.sh",
      "args": [],
      "env": {
        "COURTLISTENER_TOKEN_FILE": "/home/<user>/.config/courtlistener/token"
      }
    }
  }
}
```

Quick manual check (should print the server's `initialize` result):

```bash
printf '%s\n' '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","capabilities":{},"clientInfo":{"name":"test","version":"0"}}}' \
  | timeout 20 ./bin/courtlistener-mcp.sh
```

## Security notes

- `chmod 600` the token file and `chmod 700` its directory. The bridge
  refuses to start if group or others can read the file.
- Environment variables are visible to the same user (and root) via
  `/proc/<pid>/environ`. That is the same trust boundary as the token file
  itself, but the bridge does not protect the token from other processes
  running as your user.
- `mcp-remote` is pinned (`MCP_REMOTE_VERSION`, default `0.17.4`) so a new
  npm release can't silently change what handles your token. Review before
  bumping it.
- Rotate the token by overwriting the file (keep mode 600) and restarting the
  client. Revoke old tokens in your CourtListener account.
- `.gitignore` excludes common token-file names, but never keep a real token
  inside the repo folder at all.

## Credits / third-party

- **CourtListener** and its API and MCP server are run by
  [Free Law Project](https://free.law/), a non-profit. Use is subject to
  CourtListener's terms and API usage limits. This project only connects to
  the service; it includes none of its code or data.
- **[mcp-remote](https://github.com/punkpeye/mcp-remote)** 0.17.4
  (MIT License, by Glen Maddern; copyright Cloudflare, Inc.) does the
  stdio-to-HTTP relay. It is downloaded by `npx` at run time, not bundled
  here.

## Development

```bash
shellcheck -x bin/courtlistener-mcp.sh lib/token-file.sh
```

## License

MIT, see [LICENSE](LICENSE).

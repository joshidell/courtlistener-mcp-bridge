# AGENTS.md: end-to-end setup guide for AI assistants

This file tells an AI coding or ops assistant how to install and verify
`courtlistener-mcp-bridge` for a user who has never seen it. Follow the
steps in order and run each **Verify** check before moving on. Read the
Disclaimer in [README.md](README.md) and pass it on to the user: results are
not legal advice.

## Ground rules for the assistant

- **Never print, echo, log, paste or commit the API token.** Don't put it in
  chat, in an MCP client config, in a command line, or in this repo folder.
  The only place it lives is the token file (mode 600).
- When checking whether the token leaked, count matches; never display them.
- Ask the user to paste the token into the file themselves (step 3), or to
  give it to you through a secret-entry mechanism your platform provides.
- Everything below is read-only against CourtListener except creating the
  token file. Don't call tools that create, change or delete alerts, tags or
  prayers during setup.

## 1. Prerequisites

| Tool | Version | Check |
| --- | --- | --- |
| bash | 4.0+ (macOS: `brew install bash` if `/bin/bash` is 3.2) | `bash --version` |
| Node.js with npx | 18+ (tested with 24) | `node --version && npx --version` |
| git | any | `git --version` |
| mcp-remote | 0.17.4, fetched by npx on first run | nothing to install |
| python3 | 3.8+, only for the smoke test below | `python3 --version` |

Network: outbound HTTPS to `mcp.courtlistener.com` and, on first run, to
the npm registry.

**Verify:** every check command prints a version.

## 2. Get the code

```bash
git clone https://github.com/joshidell/courtlistener-mcp-bridge.git ~/courtlistener-mcp-bridge
cd ~/courtlistener-mcp-bridge
chmod 755 bin/courtlistener-mcp.sh
```

**Verify** (no token yet, so it must exit cleanly with an error, not hang):

```bash
COURTLISTENER_TOKEN_FILE=/nonexistent ./bin/courtlistener-mcp.sh </dev/null; echo "exit=$?"
# Expect: "courtlistener-mcp: CourtListener token file not found: /nonexistent ..." and exit=1
```

## 3. Get a free CourtListener API token and store it

1. The user signs up (free) or logs in at https://www.courtlistener.com/.
2. They open their profile's **Developer Tools / API** page
   (https://www.courtlistener.com/profile/api/) and copy their API token.
3. Create the token file and have the user paste the token in:

```bash
mkdir -p ~/.config/courtlistener
chmod 700 ~/.config/courtlistener
install -m 600 /dev/null ~/.config/courtlistener/token
# User pastes the token, presses Enter, then Ctrl-D:
cat > ~/.config/courtlistener/token
chmod 600 ~/.config/courtlistener/token
```

**Verify** (no token shown):

```bash
stat -c '%a %U' ~/.config/courtlistener/token 2>/dev/null || stat -f '%Lp %Su' ~/.config/courtlistener/token
# Expect: 600 <the user>
test -s ~/.config/courtlistener/token && echo "token file is non-empty"
```

## 4. Variables

All optional. Set them in the MCP client's `env` block or the shell. They
hold **paths and URLs only**.

| Variable | Meaning | Default |
| --- | --- | --- |
| `COURTLISTENER_TOKEN_FILE` | Path to the token file | `$SECRETS_DIR/COURTLISTENER_API_TOKEN` if `SECRETS_DIR` is set, else `~/.config/courtlistener/token` |
| `SECRETS_DIR` | A directory of token files, each named `<NAME>_API_TOKEN` | unset |
| `COURTLISTENER_MCP_URL` | MCP server endpoint | `https://mcp.courtlistener.com/` |
| `MCP_REMOTE_VERSION` | mcp-remote npm version | `0.17.4` |
| `MCP_BRIDGE_AUTH_TOKEN` | **Internal.** Set by the script from the token file. Never set it yourself. | n/a |

## 5. Verify the bridge end to end

Save this smoke test once (it never prints the token):

```bash
cat > /tmp/mcp-smoke.py <<'PY'
# Usage: python3 /tmp/mcp-smoke.py <bridge-script> [tool_name json_args]
# Prints the server name, the tool count, and (optionally) the size of one
# tool result. Never prints environment variables or tokens.
import json, subprocess, sys, select, time
p = subprocess.Popen([sys.argv[1]], stdin=subprocess.PIPE, stdout=subprocess.PIPE)
def send(m): p.stdin.write((json.dumps(m) + "\n").encode()); p.stdin.flush()
def recv(i, t=90):
    end = time.time() + t
    while time.time() < end:
        if select.select([p.stdout], [], [], 1)[0]:
            line = p.stdout.readline()
            if not line: return None
            try: m = json.loads(line)
            except ValueError: continue
            if m.get("id") == i: return m
    return None
send({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2025-03-26", "capabilities": {}, "clientInfo": {"name": "smoke", "version": "0"}}})
r = recv(1); print("initialize:", r["result"]["serverInfo"]["name"] if r and "result" in r else r)
send({"jsonrpc": "2.0", "method": "notifications/initialized"})
send({"jsonrpc": "2.0", "id": 2, "method": "tools/list", "params": {}})
r = recv(2); print("tools:", len(r["result"]["tools"]) if r and "result" in r else r)
if len(sys.argv) > 3:
    send({"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {"name": sys.argv[2], "arguments": json.loads(sys.argv[3])}})
    r = recv(3); res = (r or {}).get("result", {})
    print("call", sys.argv[2] + ":", "isError" if res.get("isError") else "ok", f"({len(json.dumps(res))} bytes)")
p.terminate()
PY
```

```bash
python3 /tmp/mcp-smoke.py ~/courtlistener-mcp-bridge/bin/courtlistener-mcp.sh
# Expect: "initialize: CourtListener" and "tools: <N>" (27 at the time of writing)

# One read-only sample query (a case-law search, 3 results):
python3 /tmp/mcp-smoke.py ~/courtlistener-mcp-bridge/bin/courtlistener-mcp.sh \
  search '{"q": "caseName:miranda", "type": "o", "court": "scotus", "num_results": 3}'
# Expect: "call search: ok (... bytes)"
```

The first run may take 10-30 seconds while npx downloads mcp-remote.

**Verify the token is not in any process command line** while the bridge
runs (prints a count, never the token):

```bash
( sleep 30 | ~/courtlistener-mcp-bridge/bin/courtlistener-mcp.sh >/dev/null 2>&1 & )
sleep 8
python3 - <<'PY'
import glob, os
tok = open(os.path.expanduser("~/.config/courtlistener/token"), "rb").read().strip()
hits = 0
for f in glob.glob("/proc/[0-9]*/cmdline"):
    try: hits += tok in open(f, "rb").read()
    except OSError: pass
print("processes with the token in argv:", hits)   # Expect 0
PY
pkill -f 'mcp-remote@0.17.4 https://mcp.courtlistener.com' || true
```

On macOS (no /proc), use: `ps -axww -o args= | grep -cF -f ~/.config/courtlistener/token`
(expect 0). That command prints only a count.

## 6. Add it to an MCP client

Use the absolute path to the script. Replace `<user>` with the real home
directory. Restart (or reload) the client afterwards.

**Grok Bot.** Add a custom connector of type **stdio** (command-based) in its
connector settings:

- Command: `/home/<user>/courtlistener-mcp-bridge/bin/courtlistener-mcp.sh`
- Arguments: none
- Environment (optional): `COURTLISTENER_TOKEN_FILE=/home/<user>/.config/courtlistener/token`

**Claude Desktop.** Edit `claude_desktop_config.json` (macOS:
`~/Library/Application Support/Claude/`; Windows: `%APPDATA%\Claude\`; on
Windows, run the bridge inside WSL and point `command` at `wsl.exe` with the
script path as an argument):

```json
{
  "mcpServers": {
    "courtlistener": {
      "command": "/Users/<user>/courtlistener-mcp-bridge/bin/courtlistener-mcp.sh",
      "args": [],
      "env": { "COURTLISTENER_TOKEN_FILE": "/Users/<user>/.config/courtlistener/token" }
    }
  }
}
```

**Cursor.** Edit `~/.cursor/mcp.json` (global) or `.cursor/mcp.json`
(per project):

```json
{
  "mcpServers": {
    "courtlistener": {
      "command": "/home/<user>/courtlistener-mcp-bridge/bin/courtlistener-mcp.sh",
      "args": [],
      "env": { "COURTLISTENER_TOKEN_FILE": "/home/<user>/.config/courtlistener/token" }
    }
  }
}
```

GUI apps often don't inherit your shell `PATH`. If the client reports
`npx` not found, see Troubleshooting.

**Verify:** the client lists the `courtlistener` server with its tools.
Ask it a read-only question such as "Search CourtListener for Supreme Court
opinions named Miranda and list three." Avoid tools that change account
state (alerts, tags, prayers) unless the user asks.

## 7. Troubleshooting

| Symptom | Cause | Fix |
| --- | --- | --- |
| `token file not found` / `is empty` | Wrong path or empty file | Check `COURTLISTENER_TOKEN_FILE` / `SECRETS_DIR`; redo step 3 |
| `has mode 644; it must not be readable by group or others` | File permissions too open | `chmod 600 <file>` and `chmod 700` its directory |
| HTTP **401** / "Invalid token" / auth errors in the client log | Token wrong, revoked, has stray characters, or was pasted with quotes | Re-copy it from the CourtListener API page into the file (first line only, no quotes or `Token ` prefix); the script trims spaces and CR |
| `required command not found on PATH: npx` or the client says `spawn npx ENOENT` | Node not installed, or the GUI client's PATH lacks it | Install Node 18+; or add `"PATH": "/usr/local/bin:/usr/bin:/bin"` (wherever `which npx` points) to the client's `env` block |
| Hangs on first start | npx is downloading mcp-remote, or the network blocks npm | Wait 30 s; run `npx -y mcp-remote@0.17.4 --help` once by hand |
| HTTP 429 | CourtListener rate limit | Wait and retry; check usage with the `get_api_usage` tool |
| The token shows up in `ps` / `/proc/*/cmdline` | An old-style wrapper is running that passes `--header "Authorization:Token $TOKEN"` (the shell expands it into argv) | Use this script and restart the client. It exports `MCP_BRIDGE_AUTH_TOKEN` and passes mcp-remote the **literal** text `'Authorization:Token ${MCP_BRIDGE_AUTH_TOKEN}'` in single quotes; mcp-remote reads the env var itself when it builds the header, so argv only ever contains the placeholder. Rerun the step 5 count after restarting; already-running old processes keep the token until they exit |
| Header split into two args on Windows-based clients | A space after `Authorization:` | The script deliberately uses `Authorization:Token` with no space; keep it that way |

## 8. What NOT to expose or commit

- The token itself, anywhere: chat, issues, screenshots, client configs,
  shell history (`echo TOKEN > file` puts it in history; use `cat >` and
  paste instead), CI logs, or this repo.
- Token files, `.env` files with real values, or a `secrets/` folder.
  `.gitignore` blocks the common names, but keep token files outside the
  repo entirely.
- Output of `env`, `printenv`, `set` or `/proc/<pid>/environ` from a
  running bridge (it contains `MCP_BRIDGE_AUTH_TOKEN`).
- Full client debug logs, unless you've checked them for the token first
  (count matches, don't print).
- Personal paths, hostnames or account names when sharing configs; use
  placeholders like `/home/<user>`.

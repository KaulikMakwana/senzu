# 01 — Installation

## Requirements

- **zsh 5.9+** (Linux/macOS)
- **PowerShell 7+** (Windows — see [08 — Windows](08-windows.md))
- `fzf` for the interactive picker (optional but recommended)

senzu has no other dependencies. The tools your aliases invoke (`nmap`,
`nxc`, `ssh`, etc.) are your own — senzu doesn't install them.

## Install (Linux)

```bash
git clone https://github.com/KaulikMakwana/senzu.git /tmp/senzu
bash /tmp/senzu/install.sh
rm -rf /tmp/senzu
exec zsh
```

The installer:

1. Copies the engine to `${XDG_DATA_HOME:-~/.local/share}/senzu/senzu.zsh`
2. Creates config skeleton at `~/.config/senzu/`
3. Adds a `source` line to `~/.zshrc` (or rewrites an existing one in place)
4. Refreshes shipped default aliases and armory packs
5. Installs a p10k prompt segment (if `~/.p10k.zsh` exists)
6. Backs up `~/.zshrc` before any change

**After install, the clone is disposable.** Delete it.

## Update

Same as install — clone and re-run:

```bash
git clone https://github.com/KaulikMakwana/senzu.git /tmp/senzu
bash /tmp/senzu/install.sh
rm -rf /tmp/senzu
```

The installer **never** touches:

- Aliases you authored (only shipped defaults are refreshed)
- Contexts, variables, or notes
- Armory packs you created by hand

## Install options

| Flag | Effect |
|------|--------|
| `--no-defaults` | Skip refreshing shipped default aliases |

## What gets installed where

| What | Where |
|------|-------|
| Engine | `~/.local/share/senzu/senzu.zsh` |
| Config | `~/.config/senzu/` |
| Source line | `~/.zshrc` |
| p10k segment | `~/.p10k.zsh` (if present) |

The engine is **sourced**, not executed (no exec bit, `chmod 0644`). It
registers shell functions in your live session. That's why it lives in a
data dir, not `~/.local/bin`.

## Uninstall

1. Remove the `source` line from `~/.zshrc`
2. Delete `~/.local/share/senzu/`
3. Delete `~/.config/senzu/` (this removes all your data)
4. Open a new terminal

## Verify

```bash
senzu help          # should print the command reference
list                # should list contexts (* marks active)
senzu armory        # should show shipped packs
```

## Troubleshooting

| Problem | Fix |
|---------|-----|
| `senzu: command not found` | `source ~/.zshrc` or open a new terminal |
| Bare alias names don't work | Check `SENZU_NO_FUNCS` isn't set |
| fzf picker doesn't appear | Install `fzf`: `sudo apt install fzf` |
| p10k segment missing | Re-run `install.sh`, check `~/.p10k.zsh` exists |

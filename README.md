<h1 align="center">senzu</h1>
<p align="center"><i>Write the command once. Switch what it aims at. Type the name and go.</i></p>

<p align="center">
  <img src="https://img.shields.io/badge/shell-zsh%205.9%2B-blue">
  <img src="https://img.shields.io/badge/shell-pwsh%207%2B-blue">
  <img src="https://img.shields.io/badge/platform-linux%20%7C%20windows-lightgrey">
  <img src="https://img.shields.io/github/license/KaulikMakwana/senzu">
</p>

<p align="center">
  <img src="docs/senzu-demo.gif" alt="senzu — recon to root: a full pentest lifecycle driven from one context" width="760">
</p>

---

senzu turns the commands you retype into short named aliases, while the
values that change (IPs, creds, ports) live as variables you set once.
Switch context, same aliases, different target. No daemon, no database,
no dependencies beyond the tools your own aliases call.

```bash
senzu add scan --cmd 'nmap -sV -Pn $ip'   # write the command once
senzu set ip 10.10.10.5                    # point at a target
scan                                       # bare name runs it
```

## Quick start

```bash
git clone https://github.com/KaulikMakwana/senzu.git /tmp/senzu
bash /tmp/senzu/install.sh
rm -rf /tmp/senzu
exec zsh
```

That's it. The clone is disposable after install.

**Windows (PowerShell 7):**

```powershell
git clone https://github.com/KaulikMakwana/senzu.git $env:TEMP\senzu
& "$env:TEMP\senzu\windows\install.ps1"
Remove-Item -Recurse -Force "$env:TEMP\senzu"
```

> [!NOTE]
> senzu is **sourced**, not executed. It registers shell functions in your
> live session so `cd` aliases move your prompt and `$vars` resolve. That's
> why the engine lives in a data dir with a `source` line, not in `~/.local/bin`.

## Features

- **Bare-name execution** — type the alias name directly, no `senzu` prefix
- **Context switching** — one set of aliases, many targets
- **Global + context layering** — globals always available, context overlays them
- **Armory** — template pack library for reusable alias sets (pentest, utils)
- **Multi-line alias bodies** — loops, pipelines, `$@`, anything zsh parses
- **Per-context notes** — scratch pad with sub-notes, cross-context search
- **Tab completion** — commands, aliases, contexts, variables, armory packs
- **fzf picker** — bare `senzu` opens an interactive alias picker
- **Windows port** — PowerShell 7 engine, same model

## The model

Four concepts: **alias**, **variable**, **context**, **armory pack**.

```
 alias    "nxc smb $ip -u $user -p $pass"     <- WHAT to run (written once)
                    |
                    v
 context  ip=10.10.10.5  user=admin  pass=...  <- VALUES (per target)
```

Write a generic alias once. Switch context to point it at a target. Run it.

## Example — pentest workflow

```bash
# create an engagement context with creds + scope tools
senzu ctx new acme --from pentest

# define the scope
scope add 10.10.10.0/24
scope add acme.com
scope add https://portal.acme.com

# store discovered credentials (key=value for any shape, legacy shorthand for network creds)
creds add user=admin pass='Summer2024!' host=10.10.10.5 --service smb
creds add user=svc_backup pass='Backup#99' host=10.10.10.20 --service ssh
creds add company_code=ACME user=admin otc="YMHA-KY62" --service portal --type otc
creds add -hash administrator:aad3b435b51404ee:fc525c9683e8@10.10.10.5 smb

# check scope boundaries
scope check 10.10.10.100         # ✓ in scope (CIDR match)
scope check evil.com             # ✗ out of scope

# set target vars for your generic aliases
senzu set ip 10.10.10.5
senzu set user admin
senzu set pass 'Summer2024!'
scan                             # your nmap alias hits 10.10.10.5

# switch to the next box
senzu ctx new other-box --from pentest
senzu set ip 10.10.10.20
scan                             # same alias, different target

# back to acme — data is intact
use acme
creds list                       # all creds still there
```

## Example — daily workflow

```bash
# global aliases — always available
senzu add scan --cmd 'nmap -sV -Pn $ip'
senzu add smb  --cmd 'nxc smb $ip -u $user -p $pass'

# global vars — shared infra
senzu setg box_ip 10.0.0.1

# context-pinned alias — only in this engagement
senzu add loot --ctx acme --cmd 'scp $user@$ip:/tmp/dump.sql ./loot/'

# notes
note "SMB signing disabled on 10.10.10.5"
note -n findings
note findings "SQLi on /login — error-based, confirmed"
note -g "sqli"                   # search all notes across all contexts

# peek another context without switching
senzu get --ctx acme ip
note --ctx acme findings
```

## Armory — template pack library

Packs live in `~/.config/senzu/armory/<pack>/`. Each pack holds alias
scripts and an optional `_setup` recipe that runs once on load.
Scripts can be zsh, Python, Ruby, Perl, Lua, JavaScript, or Metasploit
resource files — senzu dispatches each to its interpreter automatically.

> A pack's `_setup` and its scripts run as you. Only install armory packs you trust — treat them like any shell plugin.

```bash
senzu armory                             # list all packs
senzu armory pentest                     # list scripts in a pack
senzu armory load utils                  # copy scripts to active context
senzu armory load pentest --ctx mybox    # load into a specific context
senzu armory unload utils                # remove pack's scripts from context
senzu ctx new engagement --from pentest  # create + load in one shot
```

### Import from existing directories

```bash
senzu armory add recon ~/scripts/recon   # files → one pack
senzu armory add tools ~/scripts/        # subdirs → one pack each
```

### Shipped packs

| Pack | Scripts | Purpose |
|------|---------|---------|
| `pentest` | `creds`, `scope` | Dynamic key-value credential store (JSONL) and scope boundary manager |
| `senzu_shortcuts` | `list`, `show`, `use` | Senzu convenience wrappers (auto-loaded, always active) |
| `utils` | `Chat`, `serve`, `ts` | Occasional tools — load when needed |

### Create your own pack

```bash
senzu armory add recon                   # create empty pack
senzu armory recon subdomains            # opens $EDITOR — write the script
senzu armory recon portscan              # add another script
senzu armory load recon                  # deploy to active context
```

## Directory layout

```
~/.config/senzu/
  templates.d/<name>              global aliases (always registered)
  armory/
    senzu_shortcuts/<name>        auto-loaded aliases (list, show, use)
    pentest/<name>                pentest pack (creds, scope)
    utils/<name>                  utility pack (Chat, serve, ts)
    <your-pack>/<name>            your custom packs
  context/
    _base/vars                    global variables (setg)
    active                        name of the active context
    <ctx>/
      vars                        context variables (set)
      aliases/<name>              context-pinned aliases
      note.md                     default note
      notes/<name>.md             sub-notes
      creds.jsonl                  credential store (from pentest pack)
      scope                       scope entries (from pentest pack)
```

## Documentation

Full chapter-wise docs in [`docs/`](docs/):

| Chapter | Topic |
|---------|-------|
| [01 — Installation](docs/01-installation.md) | Install, update, uninstall, requirements |
| [02 — Aliases](docs/02-aliases.md) | Add, edit, remove, global vs context, bodies, execution |
| [03 — Variables](docs/03-variables.md) | Set, get, global layer, multi-line, creds shortcut |
| [04 — Contexts](docs/04-contexts.md) | New, use, switch, show, wipe, rename, peek |
| [05 — Armory](docs/05-armory.md) | Packs, load/unload, import, multi-language scripts, shipped packs |
| [06 — Notes](docs/06-notes.md) | Default notes, sub-notes, cross-context search |
| [07 — Configuration](docs/07-configuration.md) | Directory layout, file formats, p10k segment |
| [08 — Windows](docs/08-windows.md) | PowerShell port, install, differences |

## Command reference

```
ALIASES
  <name> [args]                                run an alias (bare name)
  senzu                                        fzf picker
  senzu add <name> [--desc D] [--cmd 'C'] [--ctx [name]]
  senzu edit|remove <name> [--ctx [name]]
  senzu list [-a|--all] [--ctx <name>]

VARIABLES
  senzu set <k> <v|-e>          senzu unset <k>
  senzu setg <k> <v|-e>        senzu unsetg <k>
  senzu get [-a|--all] [--ctx <name>] [key]

CONTEXTS
  senzu ctx ls|use|new|wipe|rename [args]
  senzu ctx new <name> --from <pack>
  senzu ctx show [<name>] [--mask] [-a]
  senzu global [--mask]

ARMORY
  senzu armory                                 list packs
  senzu armory add <pack> [<path>]             create pack, or import from dir
  senzu armory <pack> <name>                   edit/create script
  senzu armory load <pack> [--ctx <name>]      load into context + run _setup
  senzu armory unload <pack> [--ctx <name>]    remove pack's scripts from context
  senzu armory rm <pack> [name]                remove pack/script

NOTES
  note [text]                                  show or append
  note -n <name>                               create sub-note
  note <name> [text]                           show or append to sub-note
  note -l                                      list sub-notes
  note -g [term]                               search across all contexts
  note --ctx <name> [...]                      peek another context

  senzu help                                   full help
```

## Requirements

- **Linux:** zsh 5.9+, `fzf` (optional, for picker)
- **Windows:** PowerShell 7+
- Plus whichever tools your aliases invoke (`nmap`, `nxc`, `ssh`, etc.)

## License

Released under the [MIT License](LICENSE) © 2026 Kaulik Makwana.
Provided "as is", without warranty of any kind — use at your own risk.

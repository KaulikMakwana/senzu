# 05 — Armory

The armory is a template pack library. Each pack is a directory of alias
scripts that can be loaded into a context in one shot.

## Concepts

- **Pack** — a directory under `~/.config/senzu/armory/<pack>/` containing alias scripts
- **Load** — copying a pack's scripts into a context's aliases directory
- **Unload** — removing a pack's scripts from a context
- **`_setup`** — an optional recipe script that runs once after load (e.g. create project dirs)
- **`senzu_shortcuts`** — a special pack that auto-loads without explicit load
- **Multi-language** — packs can hold `.py`, `.rb`, `.pl`, `.rc`, `.lua`, `.js` scripts alongside zsh

## List packs

```bash
senzu armory
```

```
pentest
  creds      per-context credential store
  scope      per-context scope boundary manager
senzu_shortcuts
  list       list contexts
  show       show active context
  use        switch context
utils
  Chat       quick claude chat
  serve      local HTTP server
  ts         timestamp
```

Non-zsh scripts show a language tag in listings: `scanner [py]`,
`enum [rb]`.

## Load a pack

```bash
senzu armory load pentest               # to active context
senzu armory load pentest --ctx mybox   # to a specific context
```

Load copies every script in the pack to the target context's aliases
directory. If the pack has a `_setup` script, it runs once after
copying.

> `apply` still works as a backward-compatible alias for `load`.

### Create + load in one shot

```bash
senzu ctx new engagement --from pentest
```

This creates the context and immediately loads the pack.

## Unload a pack

```bash
senzu armory unload utils               # from active context
senzu armory unload utils --ctx mybox   # from a specific context
```

Unload matches the pack's filenames against the context's aliases and
removes them. Functions are re-registered automatically.

## Create a pack

```bash
senzu armory add recon                   # creates ~/.config/senzu/armory/recon/
```

## Import from a directory

```bash
senzu armory add recon ~/scripts/recon   # files → one pack named "recon"
senzu armory add tools ~/scripts/        # subdirs → one pack per child dir
```

When the source path contains **only files**, they become a single pack
named by the first argument. When it contains **only subdirectories**,
each child becomes its own pack (the first argument is ignored as a
naming hint — each pack takes its directory's name).

Mixed files and subdirectories are refused — sort the source first.

### Collision guard

If two scripts resolve to the same bare name after extension stripping
(e.g. `scanner.py` and `scanner.rb` both → `scanner`), the import is
refused with a collision error. Fix by removing or renaming one.

## Multi-language scripts

Packs can contain scripts in languages other than zsh. Supported
extensions and their interpreters:

| Extension | Interpreter | Example |
|-----------|-------------|---------|
| `.py` | `python3` | `scanner.py` → bare name `scanner` |
| `.rb` | `ruby` | `enum.rb` → bare name `enum` |
| `.pl` | `perl` | `parser.pl` → bare name `parser` |
| `.rc` | `msfconsole -r` | `exploit.rc` → bare name `exploit` |
| `.lua` | `lua` | `fuzz.lua` → bare name `fuzz` |
| `.js` | `node` | `report.js` → bare name `report` |

### How it works

1. **Registration** strips known extensions — `scanner.py` registers as
   `scanner` (the bare name you type to run it)
2. **Dispatch** detects the extension on the resolved file and calls the
   right interpreter: `python3 scanner.py "$@"`
3. **Listings** show a language tag: `scanner [py]`

Files without a known extension (plain names, `.sh`, `.zsh`) run as zsh
via `eval` in the current shell, same as always.

### Writing a multi-language pack script

The script receives arguments via `$1`, `$2`, etc. (the interpreter's
argv). senzu context variables are **not** automatically available as
environment variables — read them from the senzu config files or pass
them as arguments from a wrapper.

```python
#!/usr/bin/env python3
# desc: scan subdomains with custom logic
import sys
domain = sys.argv[1] if len(sys.argv) > 1 else None
if not domain:
    print("usage: subdomains <domain>", file=sys.stderr)
    sys.exit(2)
# ...
```

The `# desc:` header works the same as zsh scripts — senzu reads it for
listings.

## Add scripts to a pack

```bash
senzu armory recon subdomains            # opens $EDITOR — write the script
senzu armory recon portscan              # add another
```

Scripts follow the same format as regular aliases — a `# desc:` header
and a body:

```bash
# desc: enumerate subdomains with subfinder + dnsx
[[ -z "$domain" ]] && { printf '%s\n' "usage: subdomains (set \$domain first)" >&2; return 2; }
subfinder -d "$domain" -silent | dnsx -silent | sort -u | tee "subs-${domain}.txt"
printf '%s\n' "saved to subs-${domain}.txt"
```

## Remove a pack or script

```bash
senzu armory rm recon                    # delete entire pack
senzu armory rm recon subdomains         # delete one script
```

## Shipped packs

### pentest

Credential store and scope boundary manager for engagements.

**creds** — per-context credential store in TSV format:

```bash
creds add admin:Summer2024!@10.10.10.5 smb
creds add -hash administrator:aad3b435b51404ee:fc525c9683e8@10.10.10.5 smb
creds list
creds users                              # unique usernames
creds hosts                              # unique hosts
creds services                           # unique services
creds count
creds rm 3                               # remove by line number
creds clear                              # wipe all (asks first)
```

Stored in `context/<ctx>/creds.tsv`. Format: `user<TAB>secret<TAB>host<TAB>service<TAB>type`.

**scope** — per-context scope boundary manager:

```bash
scope add 10.10.10.0/24
scope add acme.com
scope add https://portal.acme.com/api

scope check 10.10.10.100                 # ✓ in scope (CIDR match)
scope check sub.acme.com                 # ✓ in scope (subdomain match)
scope check evil.com                     # ✗ out of scope

scope list                               # all entries, categorized
scope hosts                              # IPs and CIDRs only
scope domains                            # domains only
scope urls                               # URLs only
scope export                             # one entry per line, no headers
scope count
scope rm 2
scope clear
```

Supports IPs, CIDR ranges, domains (with subdomain matching), and URLs
(with prefix matching).

### senzu_shortcuts

Auto-loaded convenience wrappers. These are **always active** — they
register alongside globals without an explicit load.

| Script | Maps to |
|--------|---------|
| `list` | `senzu ctx ls` |
| `show` | `senzu ctx show` |
| `use` | `senzu ctx use` |

### utils

Occasional tools — load when needed:

| Script | Purpose |
|--------|---------|
| `Chat` | Quick Claude chat session |
| `serve` | Local HTTP server |
| `ts` | Timestamp utility |

## The _setup recipe

If a pack contains a file named `_setup`, it runs once when the pack
is loaded into a context. Use it for first-time setup like creating
directories:

```bash
# desc: pentest context setup
mkdir -p "$PWD/evidence" "$PWD/loot" "$PWD/scans"
printf '%s\n' "project dirs created in $PWD"
```

`_setup` is not copied to the context's aliases — it only runs at
load time.

## Priority chain

When an alias name exists in multiple places:

1. **Context aliases** (pinned or loaded from a pack)
2. **senzu_shortcuts** (auto-loaded)
3. **Global aliases** (`templates.d/`)

A context alias always wins over a shortcut or global with the same
name.

## Directory layout

```
~/.config/senzu/armory/
  pentest/
    creds                        # credential store script
    scope                        # scope manager script
  senzu_shortcuts/
    list                         # auto-loaded
    show
    use
  utils/
    Chat
    serve
    ts
  recon/                         # your custom pack
    subdomains
    portscan.py                  # Python script → registers as "portscan"
    _setup                       # runs once on load
```

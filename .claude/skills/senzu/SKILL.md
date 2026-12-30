---
name: senzu
description: "Always active — senzu is the operational state store for any engagement, lab, or CTF. All target variables, credentials, scope, notes, aliases, contexts, and armory packs go through senzu. Use this skill whenever: starting or resuming an engagement; storing IPs, creds, domains, or scope; taking notes or findings; switching targets; managing aliases or armory packs; or any penetration testing workflow. If the user mentions senzu, contexts, engagement state, creds, scope, notes, or armory — this skill applies."
---

# senzu — operational state store

senzu is a zsh-native alias/context/variable engine sourced into the
user's interactive shell. All engagement state lives in senzu. Never
create `.env`, `creds.txt`, `notes.md`, or ad-hoc files for engagement
data.

---

## How to call senzu from Claude Code

Claude's Bash tool spawns a non-interactive zsh where senzu's functions
are not loaded **and** the `bareglobqual` option is off (breaking
senzu's `*(N.)` glob qualifiers). **Every Bash call that touches senzu
must fix both before running any command:**

```bash
setopt bareglobqual; source ~/.local/share/senzu/senzu.zsh 2>/dev/null; senzu ctx show
```

```bash
setopt bareglobqual; source ~/.local/share/senzu/senzu.zsh 2>/dev/null; note "SMB signing disabled"
```

```bash
setopt bareglobqual; source ~/.local/share/senzu/senzu.zsh 2>/dev/null; creds list
```

Three parts, always in this order:
1. `setopt bareglobqual` — re-enables zsh glob qualifiers that senzu needs
2. `source ... 2>/dev/null` — loads the engine (suppress compdef warnings)
3. the actual senzu command

Bare-name functions (`note`, `creds`, `scope`, `list`, `show`, `use`,
and any registered alias) only exist after sourcing. Without it, the
shell says `command not found` and Claude falls back to raw file
manipulation — which breaks the tool. Never manipulate senzu's config
files directly; always go through the CLI.

**Shorthand for multi-command sequences** — source once, then chain:

```bash
setopt bareglobqual; source ~/.local/share/senzu/senzu.zsh 2>/dev/null
senzu ctx new htb-keeper --from pentest
senzu set ip 10.10.10.1
senzu set user admin
note -n recon
note recon "ports: 22, 80, 445"
```

**Context switching in non-interactive shells**: `senzu ctx use` and
`senzu ctx wipe` can crash during `_senzu_register` in non-interactive
zsh. Workaround — write the `active` file directly and re-source:

```bash
echo "htb-keeper" > ~/.config/senzu/context/active
setopt bareglobqual; source ~/.local/share/senzu/senzu.zsh 2>/dev/null; senzu ctx show
```

This is the **only** case where writing a senzu config file directly is
acceptable.

---

## Engagement start

Auto-derive a context name from the target. Do not ask the user for a
name — infer it and announce the choice.

| Target type | Pattern | Example |
|---|---|---|
| HTB machine | `htb-<machine>` | `htb-keeper` |
| THM room | `thm-<room>` | `thm-advent` |
| Client pentest | `pt-<client>` | `pt-acmecorp` |
| CTF challenge | `ctf-<event>-<chall>` | `ctf-dc32-pwn1` |
| Bare IP / unknown | `target-<hostname-or-lastoctet>` | `target-172` |

Create the context with the pentest pack so `creds` and `scope` are
immediately available:

```bash
setopt bareglobqual; source ~/.local/share/senzu/senzu.zsh 2>/dev/null
senzu ctx new htb-keeper --from pentest
```

If the context already exists, just switch to it:

```bash
setopt bareglobqual; source ~/.local/share/senzu/senzu.zsh 2>/dev/null
senzu ctx new htb-keeper --from pentest 2>/dev/null || true
echo "htb-keeper" > ~/.config/senzu/context/active
```

---

## Contexts

```bash
senzu ctx ls                       # list all contexts (* = active)
senzu ctx use <name>               # switch active context
senzu ctx new <name>               # create empty context
senzu ctx new <name> --from <pack> # create + load armory pack
senzu ctx rename <old> <new>       # rename
senzu ctx show                     # vars + aliases + notes overview
senzu ctx show --mask              # same, with secrets masked
senzu ctx show -a                  # include globals
# senzu ctx wipe <name>            # NEVER without Sensei confirmation
```

Always-active shortcuts (from senzu_shortcuts pack):

```bash
list                               # = senzu ctx ls
show                               # = senzu ctx show
use <name>                         # = senzu ctx use <name>
```

---

## Variables

Target-specific values that aliases and tools consume.

```bash
senzu set ip 10.10.10.5
senzu set port 8080
senzu set user administrator
senzu set pass 'S3cr3t!'
senzu set domain htb.local
senzu set dc dc01.htb.local

senzu get ip                       # read one var
senzu get                          # list all vars (context + global)
senzu unset port                   # remove from active context
```

**Global vars** (shared across all contexts):

```bash
senzu setg vpn_ip 10.10.14.5
senzu setg listener 10.10.14.5
senzu unsetg vpn_ip
```

Only `setg` for values genuinely shared across all engagements (VPN IP,
listener, wordlist paths). Never `setg` credentials or target secrets.

**In alias bodies**, vars resolve directly as `$ip`, `$user`, `$pass` —
they are zsh parameters, not subshell calls. Never write
`$(senzu get ip)` in an alias body; write `$ip`.

**When announcing** a `senzu set` for a sensitive value (password, hash,
token), mask the value in output: `→ senzu set pass ****`.

---

## Notes

Contextual scratch pad for findings, recon, timelines.

```bash
# default note
note                               # show
note "SMB signing disabled"        # append a line
note -e                            # open in $EDITOR
note -c                            # clear (asks first)

# sub-notes — categorize once a category has 3+ entries
note -n findings                   # create sub-note
note -n recon
note -n timeline

note findings "SQLi on /login — error-based confirmed"
note recon "nmap: 22/80/443/8080 open"
note timeline "$(date +%H:%M) — foothold via SQLi"

note findings                      # show sub-note
note -l                            # list sub-notes + line counts
note findings -e                   # edit in $EDITOR
note findings -d                   # delete sub-note (asks first)
note findings -r vulns             # rename sub-note

# cross-context search
note -g "sqli"                     # search all contexts + sub-notes
note -g                            # dump everything

# peek another context (read-only)
note --ctx acme findings
```

---

## Credentials (pentest pack)

Available after loading the pentest pack (`--from pentest` or
`senzu armory load pentest`). The `creds` bare-name function manages a
per-context JSONL credential store with dynamic key-value fields.

**Key-value mode** (any credential shape — use when fields don't fit
user:pass@host):

```bash
creds add company_code=SBX-ACME username=dev otc="YMHA-KY62-G5TY" --service portal --type otc
creds add company_code=DEMO username=admin password=YKpFtwqxumv0mu8G --service portal
creds add api_key=sk-proj-abc123 --service openai --type token
creds add connection="mongodb://admin:pass@db:27017/prod" --service mongodb --type token
```

**Legacy shorthand** (network creds — still works):

```bash
creds add admin:Summer2024!@10.10.10.5 smb
creds add -hash administrator:aad3b435b51404ee:fc525c9683e8@10.10.10.5 smb
creds add svc_backup:Backup#99@10.10.10.20 ssh
```

**Queries and mutations:**

```bash
creds list                         # show all (card format, secrets masked)
creds list --unmask                # show secrets in clear
creds list --service smb           # filter by service
creds list --type hash             # filter by type
creds list --host 10.10.10        # filter by host (substring)
creds list --user admin            # filter by user/username
creds list --field company_code=SBX  # filter by any field
creds users                        # unique usernames
creds hosts                        # unique hosts
creds services                     # unique services
creds count
creds rm 3                         # remove by line number
creds clear                        # wipe all (asks first)
creds export                       # raw JSONL dump
```

**Mode detection**: if any argument contains `=`, kv-mode; if first
argument contains `@`, legacy mode. Use `--service` and `--type` flags
in kv-mode.

**Auto-masking**: fields named pass, password, secret, hash, token, otc,
key, api_key, pin, ntlm (and `_pass`, `_secret` etc. suffixes) are
masked in `creds list`. Use `--unmask` to reveal.

Stored in `context/<ctx>/creds.jsonl` with `0600` permissions. Old
`creds.tsv` files are auto-migrated on first access.

---

## Scope (pentest pack)

Available after loading the pentest pack. The `scope` bare-name
function manages per-context scope boundaries.

```bash
scope add 10.10.10.0/24
scope add acme.com
scope add https://portal.acme.com/api

scope check 10.10.10.100           # ✓ in scope (CIDR match)
scope check sub.acme.com           # ✓ in scope (subdomain match)
scope check evil.com               # ✗ out of scope

scope list                         # all entries, categorized
scope hosts                        # IPs and CIDRs
scope domains                      # domains
scope urls                         # URLs
scope export                       # one per line, no headers
scope count
scope rm 2
scope clear
```

---

## Aliases

Recurring commands registered as bare-name shell functions.

```bash
# global alias (all contexts)
senzu add scan --cmd 'nmap -sV -Pn $ip'
senzu add smb --desc 'netexec SMB auth' --cmd 'nxc smb $ip -u $user -p $pass'

# context-pinned alias (this context only)
senzu add loot --ctx --cmd 'scp $user@$ip:/tmp/dump.sql ./loot/'

# multi-line body (opens $EDITOR)
senzu add full-enum --ctx --desc 'full enumeration'

senzu list                         # context + shortcuts
senzu list -a                      # + globals
senzu edit scan                    # edit in $EDITOR
senzu remove scan                  # delete
senzu                              # fzf picker (if fzf installed)
```

**Bare-name execution**: after sourcing, `scan` runs the alias
directly. No `senzu` prefix needed.

**Var expansion**: alias bodies use `$ip`, `$user`, `$pass` etc.
directly — these are zsh parameters set by `senzu set`, not subshell
calls.

---

## Armory

Template pack library for reusable alias sets.

```bash
senzu armory                       # list all packs
senzu armory <pack>                # list scripts in a pack
senzu armory load <pack>           # copy scripts to active context
senzu armory load <pack> --ctx box # load into specific context
senzu armory unload <pack>         # remove pack's scripts from context
senzu armory add <pack>            # create empty pack
senzu armory add <pack> <path>     # import from directory
senzu armory <pack> <name>         # open script in $EDITOR
senzu armory rm <pack> [name]      # remove pack or single script
```

**Directory import**: if `<path>` contains files, they become one pack.
If it contains subdirectories, each child becomes its own pack.

**Multi-language scripts**: packs can hold `.py`, `.rb`, `.pl`, `.rc`
(Metasploit), `.lua`, `.js` files. senzu strips the extension for the
bare name (`scanner.py` → `scanner`) and dispatches via the right
interpreter. Listings show a language tag: `scanner [py]`.

**Shipped packs**: `pentest` (creds, scope), `senzu_shortcuts` (list,
show, use — always active), `utils` (Chat, serve, ts).

---

## Check state before each phase

Before starting a new engagement phase (recon → enum → exploit →
post-ex), review what's already captured:

```bash
setopt bareglobqual; source ~/.local/share/senzu/senzu.zsh 2>/dev/null
senzu ctx show --mask              # full picture, secrets masked
note -l                            # sub-notes with line counts
creds count 2>/dev/null            # cred count (if pentest pack loaded)
scope count 2>/dev/null            # scope entry count
```

This prevents re-running work and ensures continuity.

---

## Hard rules

1. **Never `senzu ctx wipe`** without explicit user confirmation.
2. **Never `senzu setg`** credentials, hashes, or target-specific secrets.
3. **Always announce** context switches and var sets. Mask passwords/hashes/tokens as `****` in output.
4. **No ad-hoc state files.** No `.env`, `creds.txt`, `notes.md`, no custom scripts storing engagement state. Everything goes through senzu.
5. **Check state before each phase** to avoid duplicate work.
6. **Always `setopt bareglobqual; source ... 2>/dev/null`** before any senzu command in Bash. The only file you may write directly is `~/.config/senzu/context/active` (for context switching workaround).

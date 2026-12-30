# 07 — Configuration

senzu stores everything as plain text files under `~/.config/senzu/`.
No database, no daemon, no serialization.

## Directory layout

```
~/.config/senzu/
├── templates.d/                 # global aliases
│   ├── cl
│   ├── copy
│   ├── goku
│   ├── note
│   └── reporting
├── armory/                      # template pack library
│   ├── pentest/
│   │   ├── creds
│   │   └── scope
│   ├── senzu_shortcuts/         # auto-loaded (list, show, use)
│   │   ├── list
│   │   ├── show
│   │   └── use
│   └── utils/
│       ├── Chat
│       ├── serve
│       └── ts
└── context/
    ├── active                   # one line: name of the active context
    ├── _base/
    │   └── vars                 # global variables (setg)
    └── <ctx>/
        ├── vars                 # context variables (set)
        ├── aliases/             # context-pinned aliases
        │   ├── creds            # from pentest pack
        │   └── scope
        ├── note.md              # default note
        ├── notes/               # sub-notes
        │   └── findings.md
        ├── creds.tsv            # credential data (from creds alias)
        └── scope                # scope entries (from scope alias)
```

## Engine location

```
~/.local/share/senzu/senzu.zsh   # or $XDG_DATA_HOME/senzu/senzu.zsh
```

The engine is sourced from `~/.zshrc`. It is not executable — it
registers functions in the calling shell.

## File formats

### Alias files

Plain text. Optional `# desc:` header, then the script body:

```
# desc: quick nmap scan
nmap -sV -Pn $ip "$@"
```

Legacy `cmd:` one-liner format is still read. Editing converts to the
new format.

### Variable files

One `key=value` per line:

```
ip=10.10.10.5
user=admin
pass=Summer2024!
```

Newlines in values are stored as literal `\n`. A real backslash
round-trips unchanged.

### Credential files (creds.tsv)

Tab-separated: `user<TAB>secret<TAB>host<TAB>service<TAB>type`

```
admin	Summer2024!	10.10.10.5	smb	password
administrator	aad3b435b51404ee:fc525c9683e8	10.10.10.5	smb	hash
```

Created with `0600` permissions via `umask 077` subshell.

### Scope files

One entry per line. Type is inferred from format:

```
10.10.10.0/24
10.10.10.5
acme.com
https://portal.acme.com/api
```

### Active context file

One line — the name of the active context:

```
acme
```

## Environment variables

| Variable | Effect |
|----------|--------|
| `SENZU_NO_FUNCS=1` | Disables bare-name registration (only `senzu <name>` works) |
| `EDITOR` | Used by `senzu add`, `senzu edit`, `note -e`, `senzu set -e` |
| `XDG_DATA_HOME` | Overrides engine install location (default `~/.local/share`) |
| `XDG_CONFIG_HOME` | Overrides config location (default `~/.config`) |

## p10k prompt segment

The installer adds a powerlevel10k segment that shows the active context
name in your prompt. It's added to `~/.p10k.zsh` if that file exists.

The segment watches for context changes and updates the prompt
automatically.

## Mtime-based reload

senzu watches modification times on:

- The active context's vars and aliases
- Global templates.d/
- armory/senzu_shortcuts/

When any of these change (file edit, `senzu set`, `senzu add`), the
next prompt reloads only what changed. No manual `source` needed.

## Security notes

- **Values are stored in plaintext.** senzu is a convenience store
  for a personal machine, not a secrets manager.
- Credential files are created with `0600` permissions (owner read/write
  only).
- Keep the config directory locked down: `chmod 700 ~/.config/senzu`
- SSH aliases should lean on `~/.ssh/config` and `ControlMaster`
- RDP/VNC clients that need inline passwords read them from variables
  by design

## Backup

The entire state is in `~/.config/senzu/`. Copy it, tar it, or symlink
it to a git-tracked dotfiles repo. The engine at `~/.local/share/senzu/`
can be reinstalled from the repo.

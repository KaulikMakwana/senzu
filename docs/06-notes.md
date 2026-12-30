# 06 — Notes

`note` is a per-context scratch pad for text you only ever read back —
findings, creds, port lists, foothold paths. Each context has a default
note and optional named sub-notes.

## Default note

```bash
note                             # show this context's notes
note "SMB signing disabled"      # append a line
note -e                          # open in $EDITOR
note -c                          # clear (asks first)
note -h                          # usage + which file it writes to
note -- -oN scan.txt             # append text that starts with a dash
```

Stored at `context/<ctx>/note.md`.

## Sub-notes

Named sections within a context for categorized notes.

### Create

```bash
note -n findings                 # creates findings.md
note -n recon
note -n creds
```

Names without an extension are stored as `.md` automatically. The
`.md` is hidden in all CLI output — listings, headers, confirmations,
tab completion all show bare names.

Names allow dots and `@` (e.g. `test.com`, `admin@target.com`). Files
created with an explicit extension (`note -n data.csv`) keep their
extension.

### Read and write

```bash
note findings                    # show sub-note
note findings "SQLi on /login — error-based confirmed"   # append
note findings -e                 # edit sub-note in $EDITOR
```

### Manage

```bash
note findings -c                 # clear sub-note (asks first)
note findings -d                 # delete sub-note (asks first)
note findings -r newname         # rename sub-note
note -l                          # list sub-notes with line counts
```

Example `note -l` output:

```
acme
├── findings       12 lines
├── recon           7 lines
└── creds           3 lines
```

## Cross-context search

Search default notes and all sub-notes across **every** context:

```bash
note -g "sql"                    # search for a term
note -g                          # dump everything (no filter)
```

Output format: `[ctx]` for default note hits, `[ctx > subname]` for
sub-note hits, with colorized headers and dim line numbers.

## Cross-context peek

Read another context's notes without switching:

```bash
note --ctx otherbox              # show otherbox's default note
note --ctx otherbox findings     # show otherbox's findings sub-note
note --ctx otherbox -l           # list otherbox's sub-notes
```

Write operations are blocked in peek mode — use `senzu ctx use` to
switch first.

## Example — pentest workflow

```bash
# during recon
senzu ctx new acme --from pentest
note -n recon
note -n findings
note -n privesc

note recon "nmap shows 80,443,445,3389 open"
note recon "IIS 10.0 on 443, SMB signing disabled"

# during exploitation
note findings "SQLi on /login — error-based, MSSQL"
note findings "xp_cmdshell enabled — RCE confirmed"

# during post-ex
note privesc "SeImpersonatePrivilege — potato path"
note privesc "Juicy Potato worked — SYSTEM shell"

# later, searching across all engagements
note -g "potato"
# [acme > privesc] SeImpersonatePrivilege — potato path
# [acme > privesc] Juicy Potato worked — SYSTEM shell
```

## File layout

```
~/.config/senzu/context/<ctx>/
  note.md                        # default note
  notes/
    findings.md                  # sub-note (auto .md)
    recon.md
    data.csv                     # explicit extension kept
```

## Tips

- Sub-notes with `.md` extension render natively in Obsidian
- `note -g` is fast grep across all contexts — use it to find that one
  finding you noted three engagements ago
- Peek mode (`--ctx`) is read-only by design — prevents accidental
  cross-contamination between engagements
- `senzu ctx wipe` removes the context's notes too — back up first if
  you need them

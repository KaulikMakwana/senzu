# 04 — Contexts

A context is a named bag of variables and optionally pinned aliases.
One context is active at a time. Switching context changes which
variables your aliases see — the aliases themselves don't change.

## Create a context

```bash
senzu ctx new acme               # empty context
senzu ctx new acme --from pentest  # bootstrapped from an armory pack
```

`--from <pack>` copies the pack's scripts as context aliases and runs
the `_setup` recipe if one exists.

## Switch context

```bash
senzu ctx use acme               # switch
use acme                         # same (shipped alias)
```

The `use` alias errors on a nonexistent context name instead of silently
creating it. Create the context first with `ctx new`.

## List contexts

```bash
senzu ctx ls                     # all contexts, * marks active
list                             # same (shipped alias)
```

```
  default
* acme
  other-box
```

## Show a context

```bash
senzu ctx show                   # active context: vars + aliases + notes
show                             # same (shipped alias)
senzu ctx show acme              # peek another context
senzu ctx show -a                # include senzu_shortcuts + global layer
senzu ctx show --mask            # hide variable values
```

Example output:

```
acme
├── vars
│   ├── ip               10.10.10.5
│   ├── user             admin
│   └── pass             ********
├── aliases
│   ├── creds            per-context credential store
│   └── scope            per-context scope boundary manager
└── notes
    └── 3 lines
```

## Rename a context

```bash
senzu ctx rename acme acme-prod
```

## Wipe a context

```bash
senzu ctx wipe acme              # deletes the context directory
```

This removes all variables, pinned aliases, notes, creds, and scope
for that context. There is no undo.

## Peek without switching

Several commands accept `--ctx <name>` to read another context's data
without changing the active context:

```bash
senzu get --ctx acme ip          # read a variable
senzu ctx show acme              # show full context
senzu list --ctx acme            # list aliases
note --ctx acme                  # read notes
note --ctx acme findings         # read a sub-note
```

Write operations are blocked in peek mode.

## Context isolation

Each context has its own:

- Variables (`context/<ctx>/vars`)
- Pinned aliases (`context/<ctx>/aliases/`)
- Notes (`context/<ctx>/note.md`, `context/<ctx>/notes/`)
- Credential store (`context/<ctx>/creds.tsv`) — from pentest pack
- Scope entries (`context/<ctx>/scope`) — from pentest pack

Data never leaks between contexts. Switching context unloads the old
context's vars and loads the new one's.

## The global layer

Global variables (`setg`) and global aliases (`templates.d/`) are
always present regardless of which context is active. The active
context overlays them — a context variable with the same name as a
global one wins.

```bash
senzu global                     # show global vars + aliases
senzu global --mask              # with values hidden
```

## Context directory structure

```
~/.config/senzu/context/
  active                         # file containing the active context name
  _base/vars                     # global variables
  default/                       # the default context
    vars
    aliases/
    note.md
    notes/
  acme/                          # an engagement context
    vars
    aliases/
      creds                      # from pentest pack
      scope
    creds.tsv                    # credential data
    scope                        # scope data
    note.md
    notes/
      findings.md
```

# 02 — Aliases

An alias is a named command that runs in your current shell. Variables
like `$ip` and `$user` are expanded at run time from the active context.

## Add an alias

### One-liner (--cmd)

```bash
senzu add scan --cmd 'nmap -sV -Pn $ip'
senzu add smb --desc 'netexec SMB auth' --cmd 'nxc smb $ip -u $user -p $pass'
```

### Multi-line ($EDITOR)

```bash
senzu add deploy --desc 'build and ship'
# opens $EDITOR with a template — write the body, save, quit
```

The body is a full script. Loops, pipelines, heredocs, `$1`/`"$@"`,
comments — anything zsh parses:

```bash
# desc: rebuild and ship to a host
target="${1}"
[[ -n "$target" ]] || { print -r -- 'usage: deploy <host>' >&2; return 2; }
for f in dist/*.tar.gz; do
  echo "shipping ${f:t} -> $target"
  scp "$f" "$target:/opt/app/"
done
```

An empty save cancels — no alias is created.

## Scope: global vs context-pinned

**Everything is global by default.**

```bash
senzu add scan --cmd 'nmap -sV $ip'                    # global
senzu add loot --ctx --cmd 'scp $user@$ip:/dumps ./'   # pinned to active context
senzu add loot --ctx acme --cmd '...'                   # pinned to 'acme'
```

| Where it lives | Visible in | File location |
|---|---|---|
| Global | Every context | `~/.config/senzu/templates.d/<name>` |
| Context-pinned | Only that context | `~/.config/senzu/context/<ctx>/aliases/<name>` |

When a context-pinned alias shares a name with a global one, **the
context wins**. The global is not deleted — just shadowed while that
context is active.

## Run an alias

```bash
scan                 # bare name — preferred
senzu scan           # explicit prefix — same result
senzu                # fzf picker (requires fzf)
```

Bare-name execution works because senzu registers a shell function per
alias when sourced. The function calls `senzu -- <name> "$@"` under the
hood.

### Precedence

1. Context-pinned alias (active context)
2. senzu_shortcuts (auto-loaded from armory)
3. Global alias (`templates.d/`)

If no senzu alias owns the name, your shell's normal command runs. senzu
never shadows what it didn't create.

### Escape hatch

If an alias name collides with a real command:

```bash
command nmap ...     # bypasses the senzu function, runs the real binary
```

> [!WARNING]
> `\nmap` does **not** work — it only suppresses zsh alias expansion, not
> shell functions. Use `command <name>`.

### Self-wrapping caveat

An alias whose body calls the same name it's registered under recurses
until `FUNCNEST`. Fix: rename the alias, or use `command <tool>` in the
body.

```bash
# BAD: alias named 'goshs' that runs goshs
senzu add goshs --cmd 'goshs -p 8080 .'     # infinite recursion

# GOOD: different name, or command prefix
senzu add serve --cmd 'command goshs -p 8080 .'
```

## Edit and remove

```bash
senzu edit scan                  # opens in $EDITOR
senzu edit scan --ctx            # edit the context-pinned copy
senzu remove scan                # delete (global)
senzu remove scan --ctx          # delete (context-pinned)
```

## List aliases

```bash
senzu list                       # context aliases + senzu_shortcuts
senzu list -a                    # + global aliases
senzu list --ctx acme            # peek another context's aliases
```

Output tags each alias `[ctx]`, `[shortcuts]`, or `[global]`. Shadowed
globals are marked `(shadowed)`.

## Alias file format

An alias file is a plain text script:

```
# desc: one-line description shown in listings
<body — runs verbatim in your shell>
```

The `# desc:` line is optional but recommended. Without it, listings
show no description. The body starts at the first non-comment,
non-blank line after the header.

### Legacy format

Older senzu used a `cmd:` one-liner format. These files still work —
the reader accepts both shapes. Editing one converts it to the new
format automatically.

## Runs in your shell

**zsh scripts** (no extension, `.sh`, `.zsh`) execute in the current
shell via `eval`. This means:

| In the body | Effect |
|---|---|
| `cd /path` | Your prompt moves |
| `exit 1` | **Closes your terminal** — use `return` |
| `set -e` | Stays on after the alias ends |
| `${VAR:?msg}` | Exits your shell if `VAR` is unset |

`add` and `edit` warn about `exit`, `set -e`, and `${:?}` in the body.

**Non-zsh scripts** (`.py`, `.rb`, `.pl`, `.rc`, `.lua`, `.js`) run in
a subprocess via their interpreter (`python3`, `ruby`, etc.). They
cannot modify your shell state. See [05 — Armory](05-armory.md) for
the full language table.

## Off switch

```bash
SENZU_NO_FUNCS=1    # set before senzu loads — disables bare-name registration
```

With this set, only `senzu <name>` works.

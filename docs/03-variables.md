# 03 — Variables

Variables hold the values that change between targets — IPs, usernames,
passwords, ports. Aliases reference them as `$ip`, `$user`, etc. and
they resolve at run time from the active context.

## Set a variable

```bash
senzu set ip 10.10.10.5          # in the active context
senzu set user admin
senzu set pass 'Summer2024!'
```

## Set a global variable

```bash
senzu setg box_ip 10.0.0.1      # available in every context
senzu setg kali_ip 192.168.13.26
```

Global variables live in `context/_base/vars` and are always loaded.
A context variable with the same name **overrides** the global for
that context only.

## Read a variable

```bash
senzu get ip                     # prints: 10.10.10.5
senzu get                        # list all vars (context + global)
senzu get -a                     # same as above with headers
```

### Peek another context

```bash
senzu get --ctx acme ip          # read without switching
senzu get --ctx acme             # list all vars in that context
```

## Remove a variable

```bash
senzu unset ip                   # from the active context
senzu unsetg box_ip              # from the global layer
```

## Multi-line variables

Use `-e` to open `$EDITOR` for multi-line values:

```bash
senzu set jwt -e                 # opens editor — paste the token, save
```

Or use zsh `$'...'` quoting:

```bash
senzu set payload $'line1\nline2\nline3'
```

Newlines are stored as `\n` in the flat file so each var stays one
physical line. Decoded losslessly on `get`. A literal backslash in a
value (Windows path, regex) round-trips unchanged.

> [!NOTE]
> `"line1\nline2"` (double quotes) stores the literal characters `\n`,
> not a newline. Use `-e` or `$'...'` for real line breaks.

## The creds shortcut

The key name `creds` has special behavior — setting it auto-splits on
the first `:` into `$user` and `$pass`:

```bash
senzu set creds admin:hunter2
# now: $creds = admin:hunter2
#      $user  = admin
#      $pass  = hunter2
```

## Variable file format

Variables are stored as `key=value` lines in plain text:

```
ip=10.10.10.5
user=admin
pass=Summer2024!
```

Files:

| Scope | File |
|-------|------|
| Context | `~/.config/senzu/context/<ctx>/vars` |
| Global | `~/.config/senzu/context/_base/vars` |

## Masking

```bash
senzu ctx show --mask            # hides variable values in output
senzu global --mask
```

Useful when screen-sharing. The `--mask` flag only affects display, not
storage.

# senzu for Windows (PowerShell 7)

A sibling port of the zsh `senzu` for **PowerShell 7+**. Same model — **aliases, contexts, variables** — but alias bodies are **PowerShell**, not shell script (that part does not port). Built for driving a Windows host (e.g. starting/stopping a VirtualBox VM) with the same muscle memory.

> Requires **PowerShell 7** (`pwsh`). Windows PowerShell 5.1 is not targeted.

## Install

```powershell
pwsh -NoProfile -File .\install.ps1            # with the default VBox aliases
pwsh -NoProfile -File .\install.ps1 -NoDefaults
```

The installer:
- copies the engine to `%LOCALAPPDATA%\senzu\senzu.psm1`,
- creates config under `%APPDATA%\senzu` (both **outside** `Documents`, so Syncthing ignores them),
- hooks your profile (`$PROFILE.CurrentUserAllHosts`) with `Import-Module …` — idempotent, with a timestamped backup,
- seeds two globals (`vbm` = VBoxManage path, `kali_vm` = VM name) and the `kali-*` aliases.

Open a new PowerShell 7 window (or `Import-Module "$env:LOCALAPPDATA\senzu\senzu.psm1" -Force`).

## Layout

```
%LOCALAPPDATA%\senzu\senzu.psm1          engine
%APPDATA%\senzu\
  context\active                         active context name
  context\_base\vars                     global vars  (key=value)
  context\<ctx>\vars                     context vars
  context\<ctx>\aliases\<name>           context-pinned alias (PowerShell body)
  templates.d\<name>                     global aliases (PowerShell body)
```

## Commands

| | |
|---|---|
| `<name> [args]` | run an alias by bare name (context-pinned overrides global) |
| `senzu add <name> [--desc D] [--cmd 'C'] [--ctx [ctx]]` | add an alias (no `--cmd` opens `$env:EDITOR`) |
| `senzu edit\|remove <name> [--ctx [ctx]]` | edit / delete |
| `senzu list` | all aliases (global + context) |
| `senzu set\|setg <k> <v>` | set a context / global variable |
| `senzu get [k]` | no key: list **all** variables; with key: print one (bare, scriptable) |
| `senzu unset\|unsetg <k>` | remove a context / global variable |
| `senzu ctx <ls\|use\|new\|wipe\|show> [name]` | manage contexts |
| `senzu help` | help |

Variables load into `$env:<key>` (active context overlays global), so alias bodies **and** spawned programs (`VBoxManage`, `ssh`, …) see them.

## Shipped aliases

`kali-up` (headless start), `kali-down` (ACPI shutdown), `kali-save` (savestate), `kali-kill` (poweroff), `kali-stat` (list running VMs) — all over `$env:vbm` + `$env:kali_vm`, so you retune the VM name or VBoxManage path in one place with `senzu setg`.

## Not ported from the zsh version

- the fzf picker (`senzu` with no args shows help instead)
- alias **bodies** (they are shell script there, PowerShell here)

Variable files (`key=value`) share the same flat format across both.

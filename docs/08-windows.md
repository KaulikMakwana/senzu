# 08 — Windows (PowerShell 7)

A sibling port of the zsh engine for PowerShell 7+. Same model —
aliases, contexts, variables — but alias bodies are PowerShell, not
shell script.

## Requirements

- **PowerShell 7+** (`pwsh`). Windows PowerShell 5.1 is not supported.

## Install

```powershell
git clone https://github.com/KaulikMakwana/senzu.git $env:TEMP\senzu
pwsh -NoProfile -File "$env:TEMP\senzu\windows\install.ps1"
Remove-Item -Recurse -Force "$env:TEMP\senzu"
```

The installer:

1. Copies the engine to `%LOCALAPPDATA%\senzu\senzu.psm1`
2. Creates config under `%APPDATA%\senzu`
3. Hooks `$PROFILE.CurrentUserAllHosts` with `Import-Module` (idempotent, with backup)
4. Seeds default globals and aliases

Open a new PowerShell 7 window to activate.

### Skip defaults

```powershell
pwsh -NoProfile -File .\install.ps1 -NoDefaults
```

## Directory layout

```
%LOCALAPPDATA%\senzu\
  senzu.psm1                     engine

%APPDATA%\senzu\
  context\
    active                       active context name
    _base\vars                   global variables
    <ctx>\vars                   context variables
    <ctx>\aliases\<name>         context-pinned aliases (PowerShell)
  templates.d\<name>             global aliases (PowerShell)
```

Both paths are outside `Documents`, so sync tools (Syncthing, OneDrive)
ignore them by default.

## Commands

Same command surface as the zsh version:

```
<name> [args]                              run an alias
senzu add <name> [--desc D] [--cmd 'C'] [--ctx [ctx]]
senzu edit|remove <name> [--ctx [ctx]]
senzu list
senzu set|setg <k> <v>
senzu get [k]
senzu unset|unsetg <k>
senzu ctx ls|use|new|wipe|show [name]
senzu help
```

## Variables as environment variables

On Windows, context variables load into `$env:<key>`. This means alias
bodies **and** spawned programs see them:

```powershell
senzu set ip 10.10.10.5
# $env:ip is now "10.10.10.5"
# any program you launch sees it too
```

## Shipped aliases

Default install seeds VirtualBox management aliases:

| Alias | Does |
|-------|------|
| `kali-up` | Headless start |
| `kali-down` | ACPI shutdown |
| `kali-save` | Savestate |
| `kali-kill` | Poweroff |
| `kali-stat` | List running VMs |

All use `$env:vbm` (VBoxManage path) and `$env:kali_vm` (VM name).
Retune with `senzu setg`.

## Alias bodies are PowerShell

Alias scripts on Windows are PowerShell, not shell. The command surface
is the same, but the body language differs:

**zsh (Linux):**
```bash
# desc: quick scan
nmap -sV -Pn $ip "$@"
```

**PowerShell (Windows):**
```powershell
# desc: quick scan
nmap -sV -Pn $env:ip @args
```

## What's not ported

| Feature | Status |
|---------|--------|
| fzf picker | Not available (`senzu` with no args shows help) |
| Armory system | Not yet ported |
| Notes (`note`) | Not yet ported |
| Multi-line `set -e` | Not yet ported |

## Shared format

Variable files (`key=value`) use the same flat format on both
platforms. A config directory can be synced between Linux and Windows —
the variables transfer, alias bodies don't (they're different
languages).

## Example

```powershell
# manage a Kali VM from Windows
senzu setg vbm "C:\Program Files\Oracle\VirtualBox\VBoxManage.exe"
senzu setg kali_vm "kali-2024"

kali-up                          # start headless
kali-stat                        # check it's running

# same context model
senzu ctx new lab
senzu set ip 10.10.10.5
senzu add scan --cmd 'nmap -sV -Pn $env:ip'
scan                             # bare name works
```

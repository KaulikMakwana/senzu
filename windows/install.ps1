# senzu (Windows) installer — copies the engine into %LOCALAPPDATA%\senzu, points your
# PowerShell profile at it, and seeds config in %APPDATA%\senzu. Both live OUTSIDE Documents
# so they are not caught by Syncthing. The checkout is disposable after this runs.
#   pwsh -NoProfile -File .\install.ps1            # with default aliases
#   pwsh -NoProfile -File .\install.ps1 -NoDefaults
param([switch]$NoDefaults)
$ErrorActionPreference = 'Stop'

$src        = $PSScriptRoot
$engineDir  = Join-Path $env:LOCALAPPDATA 'senzu'
$conf       = Join-Path $env:APPDATA 'senzu'

# 1. engine -> %LOCALAPPDATA%\senzu\senzu.psm1
New-Item -ItemType Directory -Path $engineDir -Force | Out-Null
Copy-Item (Join-Path $src 'senzu.psm1') (Join-Path $engineDir 'senzu.psm1') -Force
Unblock-File (Join-Path $engineDir 'senzu.psm1') -ErrorAction SilentlyContinue
"senzu: engine  -> $engineDir\senzu.psm1"

# 2. config skeleton (never clobbers existing files)
foreach ($d in @($conf, "$conf\context", "$conf\context\_base", "$conf\context\default",
                 "$conf\context\default\aliases", "$conf\templates.d")) {
  New-Item -ItemType Directory -Path $d -Force | Out-Null
}
$act = "$conf\context\active"; if (-not (Test-Path $act)) { 'default' | Set-Content $act -NoNewline }
$base = "$conf\context\_base\vars"; if (-not (Test-Path $base)) { New-Item $base -ItemType File -Force | Out-Null }

# seed mesh/VBox vars (create-if-absent)
$bv = @(Get-Content $base -ErrorAction SilentlyContinue)
function Seed([string]$k, [string]$v) {
  if (-not ($script:bv | Where-Object { $_ -match ('^' + [regex]::Escape($k) + '=') })) {
    Add-Content $base ("{0}={1}" -f $k, $v); "senzu: seeded `$env:$k"
  }
}
Seed 'vbm'     "$env:ProgramFiles\Oracle\VirtualBox\VBoxManage.exe"
Seed 'kali_vm' 'kali-linux-2026.2'

# 3. hook the profile (CurrentUser, all hosts) idempotently, with a backup
$prof = $PROFILE.CurrentUserAllHosts
$line = 'Import-Module "$env:LOCALAPPDATA\senzu\senzu.psm1"'
New-Item -ItemType Directory -Path (Split-Path $prof) -Force | Out-Null
$cur = if (Test-Path $prof) { Get-Content $prof -Raw } else { '' }
if ($cur -notmatch [regex]::Escape('senzu\senzu.psm1')) {
  if (Test-Path $prof) { Copy-Item $prof ("{0}.senzu.bak-{1}" -f $prof, (Get-Date -f 'yyyyMMddHHmmss')) }
  Add-Content $prof ("`n# senzu`n{0}`n" -f $line)
  "senzu: profile hooked -> $prof"
} else { "senzu: profile already hooked -> $prof" }

# 4. default aliases — shipped with the tool, so every install refreshes them to
#    this checkout's versions (that is how an upgraded default reaches an existing
#    install). Aliases you authored under other names are never touched.
#    -NoDefaults skips the refresh.
if ($NoDefaults) {
  'senzu: default aliases -> skipped (-NoDefaults)'
} else {
  $dd = Join-Path $src 'defaults'
  if (Test-Path $dd) {
    $n = 0
    foreach ($f in (Get-ChildItem $dd -File)) {
      $t = Join-Path "$conf\templates.d" $f.Name
      Copy-Item $f.FullName $t -Force; $n++
    }
    "senzu: default aliases -> $n refreshed to latest (aliases you authored are untouched)"
  }
}

"senzu: config  -> $conf (nothing you wrote was changed)"
"senzu: done — open a new PowerShell 7 window, or run:  Import-Module `"$env:LOCALAPPDATA\senzu\senzu.psm1`" -Force"

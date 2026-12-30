# senzu (Windows / PowerShell 7) — alias & context engine.
# Sibling of the zsh senzu: same model (aliases / contexts / variables), PowerShell bodies.
# Load from your $PROFILE:  Import-Module "$env:LOCALAPPDATA\senzu\senzu.psm1"
#
# Config lives in %APPDATA%\senzu (override with $env:SENZU_HOME). Alias bodies are PowerShell.

$script:SenzuManaged = @()   # env-var names senzu set (cleared & reloaded on _senzu_load)
$script:SenzuFuncs   = @()   # bare-name alias functions senzu defined

# ---- color ---------------------------------------------------------------
# On only for a real terminal without NO_COLOR; empty when output is redirected,
# piped or captured — so nothing leaks into non-TTY output (mirrors the zsh engine).
$script:C_RST=''; $script:C_HDR=''; $script:C_CMD=''; $script:C_ARG=''; $script:C_DIM=''; $script:C_OK=''; $script:C_WARN=''
function _senzu_colors {
  if (-not [Console]::IsOutputRedirected -and -not $env:NO_COLOR) {
    $e = [char]27
    $script:C_RST="$e[0m"; $script:C_HDR="$e[1;36m"; $script:C_CMD="$e[32m"; $script:C_ARG="$e[33m"
    $script:C_DIM="$e[2m"; $script:C_OK="$e[32m"; $script:C_WARN="$e[33m"
  } else {
    $script:C_RST=''; $script:C_HDR=''; $script:C_CMD=''; $script:C_ARG=''; $script:C_DIM=''; $script:C_OK=''; $script:C_WARN=''
  }
}

# ---- paths ---------------------------------------------------------------
function _senzu_home {
  if ($env:SENZU_HOME) { return $env:SENZU_HOME }
  return (Join-Path $env:APPDATA 'senzu')
}
function _senzu_active {
  $f = Join-Path (_senzu_home) 'context\active'
  if (Test-Path -LiteralPath $f) { $n = (Get-Content -LiteralPath $f -Raw).Trim(); if ($n) { return $n } }
  return 'default'
}
function _senzu_vars_file { Join-Path (_senzu_home) ("context\{0}\vars" -f (_senzu_active)) }
function _senzu_base_file { Join-Path (_senzu_home) 'context\_base\vars' }
function _senzu_aliases_dir { param([string]$ctx) if (-not $ctx) { $ctx = _senzu_active }; Join-Path (_senzu_home) ("context\{0}\aliases" -f $ctx) }
function _senzu_templates_dir { Join-Path (_senzu_home) 'templates.d' }

function _senzu_init_dirs {
  $h = _senzu_home
  foreach ($d in @($h, (Join-Path $h 'context'), (Join-Path $h 'context\_base'),
                   (Join-Path $h 'context\default'), (Join-Path $h 'context\default\aliases'),
                   (Join-Path $h 'templates.d'))) {
    if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
  }
  $act = Join-Path $h 'context\active'
  if (-not (Test-Path -LiteralPath $act)) { 'default' | Set-Content -LiteralPath $act -NoNewline }
}

# ---- validation ----------------------------------------------------------
$script:SenzuDenied = @('PATH','PATHEXT','PSMODULEPATH','TEMP','TMP','OS','COMSPEC',
                        'USERPROFILE','HOMEPATH','HOMEDRIVE','PROMPT','PSHOME','WINDIR','SYSTEMROOT')
function _senzu_valid_key([string]$k)  { $k -match '^[A-Za-z_][A-Za-z0-9_]*$' }
function _senzu_valid_name([string]$n) { $n -match '^[A-Za-z0-9][A-Za-z0-9_.\-]*$' }
function _senzu_valid_ctx([string]$n)  { ($n -match '^[A-Za-z0-9][A-Za-z0-9_.@\-]*$') -and $n -ne 'active' -and $n -ne '_base' }
function _senzu_denied_key([string]$k) { $script:SenzuDenied -contains $k.ToUpper() }

# ---- file parsing --------------------------------------------------------
function _senzu_parse([string]$file) {
  # alias file: "# desc: <text>" header lines, then a raw PowerShell body
  $desc = ''; $body = @(); $inHead = $true
  if (-not (Test-Path -LiteralPath $file)) { return [pscustomobject]@{ Desc=''; Body='' } }
  foreach ($line in (Get-Content -LiteralPath $file)) {
    if ($inHead) {
      if ($line.Trim() -eq '') { continue }
      if ($line -match '^\s*#\s*desc:\s*(.*)$') { if (-not $desc) { $desc = $Matches[1].Trim() }; continue }
      $inHead = $false
    }
    $body += $line
  }
  [pscustomobject]@{ Desc = $desc; Body = ($body -join "`n") }
}

function _senzu_alias_file([string]$name) {
  $c = Join-Path (_senzu_aliases_dir) $name
  if (Test-Path -LiteralPath $c) { return $c }
  $g = Join-Path (_senzu_templates_dir) $name
  if (Test-Path -LiteralPath $g) { return $g }
  return $null
}

# ---- value escaping -------------------------------------------------------
# A vars file is one physical line per key, so newlines are stored as the two
# chars '\n'. To keep that lossless, a literal backslash is doubled on the way
# in; decoding is a single left-to-right pass (a regex MatchEvaluator), so an
# encoded newline ('\n') is never confused with the 'n' after a literal
# backslash ('\\n'). Encode order: backslash first, then newline.
function _senzu_encode([string]$v) {
  $s = $v -replace '\\','\\'          # every backslash -> two backslashes
  $s -replace "`r`n",'\n' -replace "`n",'\n'   # every newline -> \n
}
function _senzu_decode([string]$v) {
  [regex]::Replace($v, '\\(.)', {
    param($m)
    switch ($m.Groups[1].Value) {
      'n'     { "`n" }
      '\'     { '\' }
      default { '\' + $m.Groups[1].Value }
    }
  })
}

# ---- load: variables + bare-name functions -------------------------------
function _senzu_load_vars([string]$file) {
  if (-not (Test-Path -LiteralPath $file)) { return }
  foreach ($line in (Get-Content -LiteralPath $file)) {
    $i = $line.IndexOf('='); if ($i -lt 1) { continue }
    $k = $line.Substring(0, $i); $v = $line.Substring($i + 1)
    if (-not (_senzu_valid_key $k)) { continue }
    if (_senzu_denied_key $k) { continue }
    Set-Item -Path "Env:\$k" -Value (_senzu_decode $v)
    $script:SenzuManaged += $k
  }
}

function _senzu_register {
  foreach ($n in $script:SenzuFuncs) {
    if (Test-Path -LiteralPath "Function:\$n") { Remove-Item -LiteralPath "Function:\$n" -Force -ErrorAction SilentlyContinue }
  }
  $script:SenzuFuncs = @()
  $seen = @{}
  foreach ($d in @((_senzu_aliases_dir), (_senzu_templates_dir))) {
    if (-not (Test-Path -LiteralPath $d)) { continue }
    foreach ($f in (Get-ChildItem -LiteralPath $d -File)) {
      $n = $f.Name
      if ($seen.ContainsKey($n)) { continue }; $seen[$n] = $true
      if (-not (_senzu_valid_name $n)) { continue }
      if ($n -eq 'senzu') { continue }
      $p = _senzu_parse $f.FullName
      try { $sb = [scriptblock]::Create($p.Body) } catch { continue }
      Set-Item -Path "Function:\global:$n" -Value $sb
      $script:SenzuFuncs += $n
    }
  }
}

function _senzu_load {
  foreach ($k in $script:SenzuManaged) { if (Test-Path -LiteralPath "Env:\$k") { Remove-Item -LiteralPath "Env:\$k" -ErrorAction SilentlyContinue } }
  $script:SenzuManaged = @()
  _senzu_load_vars (_senzu_base_file)   # global/base first
  _senzu_load_vars (_senzu_vars_file)   # active context wins
  _senzu_register
}

# ---- variables -----------------------------------------------------------
function _senzu_dump([string]$file, [bool]$Mask = $false) {
  if (-not (Test-Path -LiteralPath $file)) { return }
  foreach ($line in (Get-Content -LiteralPath $file)) {
    $i = $line.IndexOf('='); if ($i -lt 1) { continue }
    $k = $line.Substring(0, $i); $v = $line.Substring($i + 1)
    # keep this broad set in step with creds' `sensitive` and senzu.zsh
    if ($Mask -and $k.ToLower() -match 'pass|pwd|secret|token|cred|hash|ntlm|bearer|cookie|session|private|key|auth|otc|pin') { $v = '******' }
    "  {0}{1,-16}{2} {3}" -f $script:C_CMD, $k, $script:C_RST, $v
  }
}
function _senzu_get([string[]]$args_) {
  $target = ''; $key = ''
  $i = 0
  if ($args_.Count -gt $i -and $args_[$i] -eq '--ctx') {
    $i++; $target = if ($args_.Count -gt $i) { $args_[$i] } else { '' }; $i++
    if (-not $target) { Write-Error 'senzu: get --ctx <name>'; return }
    if (-not (_senzu_valid_ctx $target)) { Write-Error "senzu: invalid context '$target'"; return }
    $h = _senzu_home
    if (-not (Test-Path -LiteralPath (Join-Path $h "context\$target") -PathType Container)) { Write-Error "senzu: no context '$target'"; return }
  }
  if ($args_.Count -gt $i) { $key = $args_[$i] }
  $h = _senzu_home
  $vf = if ($target) { Join-Path $h "context\$target\vars" } else { _senzu_vars_file }
  if (-not $key) {
    "{0}context:{1} {2}" -f $script:C_HDR, $script:C_RST, $(if ($target) { $target } else { _senzu_active })
    _senzu_dump $vf
    "{0}global:{1}" -f $script:C_HDR, $script:C_RST
    _senzu_dump (_senzu_base_file)
    return
  }
  foreach ($file in @($vf, (_senzu_base_file))) {
    if (-not (Test-Path -LiteralPath $file)) { continue }
    foreach ($line in (Get-Content -LiteralPath $file)) {
      $ii = $line.IndexOf('='); if ($ii -lt 1) { continue }
      if ($line.Substring(0, $ii) -eq $key) { return (_senzu_decode ($line.Substring($ii + 1))) }
    }
  }
}
function _senzu_set_in([string]$file, [string]$key, [string]$val) {
  $lines = @()
  if (Test-Path -LiteralPath $file) {
    $lines = @(Get-Content -LiteralPath $file | Where-Object { $_ -notmatch ('^' + [regex]::Escape($key) + '=') })
  } else {
    New-Item -ItemType Directory -Path (Split-Path $file) -Force | Out-Null
  }
  $lines += ("{0}={1}" -f $key, $val)
  Set-Content -LiteralPath $file -Value $lines
}
function _senzu_del_in([string]$file, [string]$key) {
  if (-not (Test-Path -LiteralPath $file)) { return }
  $lines = @(Get-Content -LiteralPath $file | Where-Object { $_ -notmatch ('^' + [regex]::Escape($key) + '=') })
  Set-Content -LiteralPath $file -Value $lines
}
function _senzu_set([string]$key, [string]$val) {
  if (-not (_senzu_valid_key $key)) { Write-Error "senzu: invalid key '$key'"; return }
  if (_senzu_denied_key $key)       { Write-Error "senzu: refusing to set reserved key '$key'"; return }
  if ($val -eq '-e') {
    $tmpf = [System.IO.Path]::GetTempFileName()
    $vf = _senzu_vars_file
    if (Test-Path $vf) {
      foreach ($line in (Get-Content -LiteralPath $vf)) {
        $ii = $line.IndexOf('='); if ($ii -lt 1) { continue }
        if ($line.Substring(0, $ii) -eq $key) { Set-Content -LiteralPath $tmpf -Value (_senzu_decode ($line.Substring($ii + 1))); break }
      }
    }
    $ed = if ($env:EDITOR) { $env:EDITOR } elseif (Get-Command notepad -ErrorAction SilentlyContinue) { 'notepad' } else { 'code --wait' }
    & $ed $tmpf | Out-Null
    if (-not (Test-Path $tmpf)) { Write-Error 'senzu: editor aborted'; return }
    $val = (Get-Content -LiteralPath $tmpf -Raw) -replace '(\r?\n)+$',''   # drop the editor's trailing newline
    Remove-Item -LiteralPath $tmpf -Force -ErrorAction SilentlyContinue
  }
  $stored = _senzu_encode $val
  _senzu_set_in (_senzu_vars_file) $key $stored; _senzu_load
}
function _senzu_setg([string]$key, [string]$val) {
  if (-not (_senzu_valid_key $key)) { Write-Error "senzu: invalid key '$key'"; return }
  if (_senzu_denied_key $key)       { Write-Error "senzu: refusing to set reserved key '$key'"; return }
  if ($val -eq '-e') {
    $tmpf = [System.IO.Path]::GetTempFileName()
    $bf = _senzu_base_file
    if (Test-Path $bf) {
      foreach ($line in (Get-Content -LiteralPath $bf)) {
        $ii = $line.IndexOf('='); if ($ii -lt 1) { continue }
        if ($line.Substring(0, $ii) -eq $key) { Set-Content -LiteralPath $tmpf -Value (_senzu_decode ($line.Substring($ii + 1))); break }
      }
    }
    $ed = if ($env:EDITOR) { $env:EDITOR } elseif (Get-Command notepad -ErrorAction SilentlyContinue) { 'notepad' } else { 'code --wait' }
    & $ed $tmpf | Out-Null
    if (-not (Test-Path $tmpf)) { Write-Error 'senzu: editor aborted'; return }
    $val = (Get-Content -LiteralPath $tmpf -Raw) -replace '(\r?\n)+$',''   # drop the editor's trailing newline
    Remove-Item -LiteralPath $tmpf -Force -ErrorAction SilentlyContinue
  }
  $stored = _senzu_encode $val
  _senzu_set_in (_senzu_base_file) $key $stored; _senzu_load
}
function _senzu_unset([string]$key)  { _senzu_del_in (_senzu_vars_file) $key; _senzu_load }
function _senzu_unsetg([string]$key) { _senzu_del_in (_senzu_base_file) $key; _senzu_load }

# ---- aliases: list / show ------------------------------------------------
function _senzu_list {
  $seen = @{}
  $cd = _senzu_aliases_dir
  if (Test-Path -LiteralPath $cd) {
    foreach ($f in (Get-ChildItem -LiteralPath $cd -File)) {
      $seen[$f.Name] = $true
      "  {0}[ctx]{1}    {2}{3,-16}{4} {5}{6}{7}" -f $script:C_DIM, $script:C_RST, $script:C_CMD, $f.Name, $script:C_RST, $script:C_DIM, (_senzu_parse $f.FullName).Desc, $script:C_RST
    }
  }
  $td = _senzu_templates_dir
  if (Test-Path -LiteralPath $td) {
    foreach ($f in (Get-ChildItem -LiteralPath $td -File)) {
      $sh = if ($seen.ContainsKey($f.Name)) { "  {0}(shadowed by context){1}" -f $script:C_WARN, $script:C_RST } else { '' }
      "  {0}[global]{1} {2}{3,-16}{4} {5}{6}{7}{8}" -f $script:C_DIM, $script:C_RST, $script:C_CMD, $f.Name, $script:C_RST, $script:C_DIM, (_senzu_parse $f.FullName).Desc, $script:C_RST, $sh
    }
  }
}
function _senzu_show([string]$target, [bool]$Mask = $false) {
  $h = _senzu_home
  if ($target) {
    if (-not (_senzu_valid_ctx $target)) { Write-Error "senzu: invalid context '$target'"; return }
    if (-not (Test-Path -LiteralPath (Join-Path $h "context\$target") -PathType Container)) { Write-Error "senzu: no context '$target'"; return }
  }
  $showctx = if ($target) { $target } else { _senzu_active }
  $al = "    {0}{1,-16}{2} {3}{4}{5}"
  "{0}context:{1} {2}" -f $script:C_HDR, $script:C_RST, $showctx
  "  {0}vars{1}" -f $script:C_DIM, $script:C_RST; _senzu_dump (Join-Path $h "context\$showctx\vars") $Mask
  "  {0}aliases{1}" -f $script:C_DIM, $script:C_RST
  $cd = _senzu_aliases_dir $showctx
  if (Test-Path -LiteralPath $cd) { foreach ($f in (Get-ChildItem -LiteralPath $cd -File)) { $al -f $script:C_CMD, $f.Name, $script:C_RST, $script:C_DIM, (_senzu_parse $f.FullName).Desc, $script:C_RST } }
  "{0}global:{1}" -f $script:C_HDR, $script:C_RST
  "  {0}vars{1}" -f $script:C_DIM, $script:C_RST; _senzu_dump (_senzu_base_file) $Mask
  "  {0}aliases{1}" -f $script:C_DIM, $script:C_RST
  $td = _senzu_templates_dir
  if (Test-Path -LiteralPath $td) { foreach ($f in (Get-ChildItem -LiteralPath $td -File)) { $al -f $script:C_CMD, $f.Name, $script:C_RST, $script:C_DIM, (_senzu_parse $f.FullName).Desc, $script:C_RST } }
}

# ---- contexts ------------------------------------------------------------
function _senzu_ctx([string]$sub, [string[]]$rest) {
  $h = _senzu_home
  if (-not $sub) { $sub = 'ls' }
  switch ($sub) {
    'ls' {
      $active = _senzu_active
      foreach ($d in (Get-ChildItem -LiteralPath (Join-Path $h 'context') -Directory)) {
        if ($d.Name -eq '_base') { continue }
        if ($d.Name -eq $active) { "{0}* {1}{2}" -f $script:C_OK, $d.Name, $script:C_RST }
        else { "  {0}{1}{2}" -f $script:C_DIM, $d.Name, $script:C_RST }
      }
    }
    'use' {
      $n = $rest[0]; if (-not $n) { Write-Error 'senzu: ctx use <name>'; return }
      if (-not (_senzu_valid_ctx $n)) { Write-Error "senzu: invalid context '$n'"; return }
      if (-not (Test-Path -LiteralPath (Join-Path $h "context\$n") -PathType Container)) { Write-Error "senzu: no context '$n' — use 'senzu ctx new $n' to create it"; return }
      $n | Set-Content -LiteralPath (Join-Path $h 'context\active') -NoNewline
      _senzu_load
    }
    'new' {
      $n = $rest[0]; if (-not $n) { Write-Error 'senzu: ctx new <name>'; return }
      if (-not (_senzu_valid_ctx $n)) { Write-Error "senzu: invalid context '$n'"; return }
      New-Item -ItemType Directory -Path (Join-Path $h "context\$n\aliases") -Force | Out-Null
      $vf = Join-Path $h "context\$n\vars"; if (-not (Test-Path -LiteralPath $vf)) { '' | Set-Content -LiteralPath $vf -NoNewline }
    }
    'wipe' {
      $t = if ($rest[0]) { $rest[0] } else { _senzu_active }
      if (-not (_senzu_valid_ctx $t)) { Write-Error "senzu: invalid context '$t'"; return }
      $was = _senzu_active
      Remove-Item -LiteralPath (Join-Path $h "context\$t") -Recurse -Force -ErrorAction SilentlyContinue
      if ($t -eq $was) { 'default' | Set-Content -LiteralPath (Join-Path $h 'context\active') -NoNewline }
      New-Item -ItemType Directory -Path (Join-Path $h 'context\default\aliases') -Force | Out-Null
      _senzu_load
    }
    'show' {
      $mask = $false; $t = ''
      foreach ($a in $rest) { if ($a -eq '--mask') { $mask = $true } elseif (-not $t) { $t = $a } }
      _senzu_show $t $mask
    }
    'rename' {
      $old = $rest[0]; $new = $rest[1]
      if (-not $old -or -not $new) { Write-Error 'senzu: ctx rename <old> <new>'; return }
      if (-not (_senzu_valid_ctx $old)) { Write-Error "senzu: invalid context '$old'"; return }
      if (-not (_senzu_valid_ctx $new)) { Write-Error "senzu: invalid context '$new'"; return }
      $oldPath = Join-Path $h "context\$old"
      $newPath = Join-Path $h "context\$new"
      if (-not (Test-Path -LiteralPath $oldPath -PathType Container)) { Write-Error "senzu: no context '$old'"; return }
      if (Test-Path -LiteralPath $newPath) { Write-Error "senzu: context '$new' already exists"; return }
      Rename-Item -LiteralPath $oldPath -NewName $new -Force
      if ((_senzu_active) -eq $old) { $new | Set-Content -LiteralPath (Join-Path $h 'context\active') -NoNewline }
      _senzu_load
      "✔ renamed context '$old' → '$new'"
    }
    default { Write-Error 'senzu: ctx <ls|use|new|wipe|rename|show>' }
  }
}

# ---- add / edit / remove -------------------------------------------------
function _senzu_editor {
  if ($env:EDITOR) { return $env:EDITOR }
  $m = "$env:LOCALAPPDATA\Microsoft\WindowsApps\notepad.exe"   # modern (Store) Notepad, not classic System32
  if (Test-Path -LiteralPath $m) { return $m }
  return 'notepad'
}
function _senzu_write_tpl([string]$file, [string]$desc, [string]$body) {
  New-Item -ItemType Directory -Path (Split-Path $file) -Force | Out-Null
  $out = @("# desc: $desc") + ($body -split "`r?`n")
  Set-Content -LiteralPath $file -Value $out
}
function _senzu_target_file([string]$name, [bool]$ctx, [string]$ctxName) {
  if ($ctx) { Join-Path (_senzu_aliases_dir $ctxName) $name } else { Join-Path (_senzu_templates_dir) $name }
}
function _senzu_add([string[]]$rest) {
  $name = ''; $desc = ''; $cmd = $null; $ctx = $false; $ctxName = ''
  for ($i = 0; $i -lt $rest.Count; $i++) {
    switch -Regex ($rest[$i]) {
      '^--desc$' { $desc = $rest[++$i] }
      '^--cmd$'  { $cmd  = $rest[++$i] }
      '^--ctx$'  { $ctx = $true; if ($i + 1 -lt $rest.Count -and $rest[$i+1] -notmatch '^--') { $ctxName = $rest[++$i] } }
      default    { if (-not $name) { $name = $rest[$i] } }
    }
  }
  if (-not (_senzu_valid_name $name)) { Write-Error "senzu: invalid alias name '$name'"; return }
  $f = _senzu_target_file $name $ctx $ctxName
  if ($null -eq $cmd) {
    $editor = _senzu_editor
    if (-not (Test-Path -LiteralPath $f)) { _senzu_write_tpl $f $desc '' }
    & $editor $f | Out-Null
  } else {
    _senzu_write_tpl $f $desc $cmd
  }
  _senzu_load
}
function _senzu_edit([string[]]$rest) {
  $name = ''; $ctx = $false; $ctxName = ''
  for ($i = 0; $i -lt $rest.Count; $i++) {
    if ($rest[$i] -eq '--ctx') { $ctx = $true; if ($i + 1 -lt $rest.Count -and $rest[$i+1] -notmatch '^--') { $ctxName = $rest[++$i] } }
    elseif (-not $name) { $name = $rest[$i] }
  }
  if (-not (_senzu_valid_name $name)) { Write-Error "senzu: invalid alias name '$name'"; return }
  $f = if ($ctx) { Join-Path (_senzu_aliases_dir $ctxName) $name } else { _senzu_alias_file $name }
  if (-not $f -or -not (Test-Path -LiteralPath $f)) { Write-Error "senzu: no alias '$name'"; return }
  $editor = _senzu_editor
  & $editor $f | Out-Null
  _senzu_load
}
function _senzu_remove([string[]]$rest) {
  $name = ''; $ctx = $false; $ctxName = ''
  for ($i = 0; $i -lt $rest.Count; $i++) {
    if ($rest[$i] -eq '--ctx') { $ctx = $true; if ($i + 1 -lt $rest.Count -and $rest[$i+1] -notmatch '^--') { $ctxName = $rest[++$i] } }
    elseif (-not $name) { $name = $rest[$i] }
  }
  if (-not (_senzu_valid_name $name)) { Write-Error "senzu: invalid alias name '$name'"; return }
  $f = if ($ctx) { Join-Path (_senzu_aliases_dir $ctxName) $name } else { _senzu_alias_file $name }
  if ($f -and (Test-Path -LiteralPath $f)) { Remove-Item -LiteralPath $f -Force; _senzu_load } else { Write-Error "senzu: no alias '$name'" }
}

# ---- run an alias explicitly (senzu <name> ...) --------------------------
function _senzu_run([string]$name, [string[]]$rest) {
  if (-not (_senzu_valid_name $name)) { Write-Error "senzu: unknown command or alias '$name'"; return }
  $f = _senzu_alias_file $name
  if (-not $f) { Write-Error "senzu: unknown command or alias '$name'"; return }
  $sb = [scriptblock]::Create((_senzu_parse $f).Body)
  & $sb @rest
}

# ---- help ----------------------------------------------------------------
function _senzu_help {
  $H = $script:C_HDR; $R = $script:C_RST; $C = $script:C_CMD; $D = $script:C_DIM
  @"
$H senzu$R $D— alias & context engine (Windows / PowerShell 7)$R

$H ALIASES$R
  $C<name> [args]$R                 run an alias (bare name; context-pinned overrides global)
  ${C}senzu <name> [args]$R           same, explicitly
  ${C}senzu add <name> [--desc D] [--cmd 'C'] [--ctx [context]]$R   add alias — GLOBAL by default; --ctx pins to active context, --ctx <name> to that one
  ${C}senzu edit|remove <name> [--ctx [context]]$R                  edit in editor / delete
  ${C}senzu list$R                    global + this context's aliases

$H VARIABLES$R
  ${C}senzu set <k> <v|−e>$R           set a variable (-e opens editor for multi-line)
  ${C}senzu setg <k> <v|−e>$R          set a GLOBAL variable (-e opens editor)
  ${C}senzu get [--ctx <name>] [k]$R   no key: list all vars; with key: read one (--ctx peeks another context)
  ${C}senzu unset <k> / unsetg <k>$R  remove a context / global variable

$H CONTEXTS$R
  ${C}senzu ctx <ls|use|new|wipe|rename> [args]$R
  ${C}senzu ctx show [<name>]$R        context vars + aliases + globals (name = peek another context)
  ${C}senzu help$R

${D}Variables load into `$env:<key> (active context overlays global), so alias bodies and
spawned programs (VBoxManage, ssh, ...) can reference them.$R
"@
}

# ---- dispatcher ----------------------------------------------------------
function senzu {
  [CmdletBinding()]
  param([Parameter(ValueFromRemainingArguments = $true)][string[]]$ArgList)
  _senzu_init_dirs
  _senzu_colors
  if (-not $ArgList -or $ArgList.Count -eq 0) { _senzu_help; return }
  $cmd = $ArgList[0]
  $rest = @()
  if ($ArgList.Count -gt 1) { $rest = @($ArgList[1..($ArgList.Count - 1)]) }
  switch ($cmd) {
    'help'   { _senzu_help }
    '-h'     { _senzu_help }
    '--help' { _senzu_help }
    'get'    { _senzu_get $rest }
    'set'    { _senzu_set $rest[0] (($rest | Select-Object -Skip 1) -join ' ') }
    'setg'   { _senzu_setg $rest[0] (($rest | Select-Object -Skip 1) -join ' ') }
    'unset'  { _senzu_unset $rest[0] }
    'unsetg' { _senzu_unsetg $rest[0] }
    'list'   { _senzu_list }
    'ctx'    { _senzu_ctx $rest[0] (@($rest | Select-Object -Skip 1)) }
    'add'    { _senzu_add $rest }
    'edit'   { _senzu_edit $rest }
    'remove' { _senzu_remove $rest }
    default  { _senzu_run $cmd $rest }
  }
}

# ---- tab completion ------------------------------------------------------
Register-ArgumentCompleter -CommandName 'senzu' -ScriptBlock {
  param($wordToComplete, $commandAst, $cursorPosition)
  $sh  = if ($env:SENZU_HOME) { $env:SENZU_HOME } else { Join-Path $env:APPDATA 'senzu' }
  $ctx = 'default'
  $af  = Join-Path $sh 'context\active'
  if (Test-Path $af) { $c = (Get-Content $af -Raw -ErrorAction SilentlyContinue).Trim(); if ($c) { $ctx = $c } }

  function _sz_ctx_names {
    $r = Join-Path $sh 'context'
    if (Test-Path $r) {
      Get-ChildItem $r -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -ne '_base' } | Select-Object -ExpandProperty Name
    }
  }
  function _sz_var_keys([string]$file) {
    if (Test-Path $file) {
      Get-Content $file -ErrorAction SilentlyContinue | ForEach-Object {
        $i = $_.IndexOf('='); if ($i -gt 0) { $_.Substring(0, $i) }
      }
    }
  }
  function _sz_alias_names {
    $seen = @{}
    foreach ($d in @((Join-Path $sh "context\$ctx\aliases"), (Join-Path $sh 'templates.d'))) {
      if (Test-Path $d) {
        Get-ChildItem $d -File -ErrorAction SilentlyContinue | ForEach-Object {
          if (-not $seen.ContainsKey($_.Name)) { $seen[$_.Name] = $true; $_.Name }
        }
      }
    }
  }

  $tokens    = $commandAst.CommandElements
  $pos       = $tokens.Count
  $firstArg  = if ($pos -ge 2) { [string]$tokens[1] } else { '' }
  $secondArg = if ($pos -ge 3) { [string]$tokens[2] } else { '' }

  $results = @()
  if ($pos -le 2) {
    $results = @('set','setg','get','unset','unsetg','ctx','add','edit','list','remove','help') + (_sz_alias_names)
  } elseif ($firstArg -eq 'ctx') {
    if ($pos -eq 3)                                { $results = @('ls','use','new','wipe','rename','show') }
    elseif ($secondArg -in @('use','wipe','rename')){ $results = _sz_ctx_names }
    elseif ($secondArg -eq 'show')                 { $results = @('--mask') + (_sz_ctx_names) }
  } elseif ($firstArg -eq 'get') {
    if ($pos -eq 3)           { $results = @('--ctx') + (_sz_var_keys (Join-Path $sh "context\$ctx\vars")) }
    elseif ($secondArg -eq '--ctx' -and $pos -eq 4) { $results = _sz_ctx_names }
    elseif ($secondArg -eq '--ctx' -and $pos -eq 5) {
      $peekCtx = if ($tokens.Count -ge 4) { [string]$tokens[3] } else { '' }
      if ($peekCtx) { $results = _sz_var_keys (Join-Path $sh "context\$peekCtx\vars") }
    }
  } elseif ($firstArg -in @('unset','set') -and $pos -eq 3) {
    $results = _sz_var_keys (Join-Path $sh "context\$ctx\vars")
  } elseif ($firstArg -in @('unsetg','setg') -and $pos -eq 3) {
    $results = _sz_var_keys (Join-Path $sh 'context\_base\vars')
  } elseif ($firstArg -in @('edit','remove') -and $pos -eq 3) {
    $results = _sz_alias_names
  } elseif ($firstArg -eq 'add' -and $pos -ge 3) {
    $results = @('--desc','--cmd','--ctx')
  }

  $results | Where-Object { $_ -like "$wordToComplete*" } | ForEach-Object {
    [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_)
  }
}

Register-ArgumentCompleter -CommandName 'use' -ScriptBlock {
  param($wordToComplete, $commandAst, $cursorPosition)
  $sh = if ($env:SENZU_HOME) { $env:SENZU_HOME } else { Join-Path $env:APPDATA 'senzu' }
  $r  = Join-Path $sh 'context'
  if (Test-Path $r) {
    Get-ChildItem $r -Directory -ErrorAction SilentlyContinue |
      Where-Object { $_.Name -ne '_base' -and $_.Name -like "$wordToComplete*" } |
      ForEach-Object {
        [System.Management.Automation.CompletionResult]::new($_.Name, $_.Name, 'ParameterValue', $_.Name)
      }
  }
}

Register-ArgumentCompleter -CommandName 'show' -ScriptBlock {
  param($wordToComplete, $commandAst, $cursorPosition)
  $sh = if ($env:SENZU_HOME) { $env:SENZU_HOME } else { Join-Path $env:APPDATA 'senzu' }
  $cands = @('--mask')
  $r = Join-Path $sh 'context'
  if (Test-Path $r) {
    $cands += Get-ChildItem $r -Directory -ErrorAction SilentlyContinue |
      Where-Object { $_.Name -ne '_base' } | Select-Object -ExpandProperty Name
  }
  $cands | Where-Object { $_ -like "$wordToComplete*" } | ForEach-Object {
    [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_)
  }
}

Register-ArgumentCompleter -CommandName 'note' -ScriptBlock {
  param($wordToComplete, $commandAst, $cursorPosition)
  $sh  = if ($env:SENZU_HOME) { $env:SENZU_HOME } else { Join-Path $env:APPDATA 'senzu' }
  $ctx = 'default'
  $af  = Join-Path $sh 'context\active'
  if (Test-Path $af) { $c = (Get-Content $af -Raw -ErrorAction SilentlyContinue).Trim(); if ($c) { $ctx = $c } }
  $notesdir = Join-Path $sh "context\$ctx\notes"

  $tokens = $commandAst.CommandElements
  $pos    = $tokens.Count   # 1 = just "note", 2 = "note <arg1>", etc.

  $firstTok = if ($pos -ge 2) { [string]$tokens[1] } else { '' }
  if ($firstTok -eq '--ctx') {
    if ($pos -eq 3) {
      # complete context name after --ctx
      $ctxRoot = Join-Path $sh 'context'
      if (Test-Path $ctxRoot) {
        Get-ChildItem $ctxRoot -Directory -ErrorAction SilentlyContinue |
          Where-Object { $_.Name -ne '_base' -and $_.Name -like "$wordToComplete*" } |
          ForEach-Object { [System.Management.Automation.CompletionResult]::new($_.Name, $_.Name, 'ParameterValue', $_.Name) }
      }
    } elseif ($pos -eq 4) {
      # complete sub-note names + read-only flags for the peeked context
      $peekCtx = [string]$tokens[2]
      $peekNotes = Join-Path $sh "context\$peekCtx\notes"
      $cands = @('-l', '-g')
      if (Test-Path $peekNotes) { $cands += Get-ChildItem $peekNotes -File -ErrorAction SilentlyContinue | ForEach-Object { $_.Name -replace '\.md$','' } }
      $cands | Where-Object { $_ -like "$wordToComplete*" } | ForEach-Object {
        [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_)
      }
    }
    return
  }
  if ($pos -le 2) {
    # completing first arg: sub-note names + top-level flags
    $candidates = @('-h', '-e', '-c', '-l', '-g', '-n', '--ctx')
    if (Test-Path $notesdir) {
      $candidates += Get-ChildItem $notesdir -File -ErrorAction SilentlyContinue |
                     ForEach-Object { $_.Name -replace '\.md$','' }
    }
    $candidates | Where-Object { $_ -like "$wordToComplete*" } | ForEach-Object {
      [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_)
    }
  } elseif ($pos -eq 3) {
    # completing second arg — if first arg is a sub-note, offer -e / -c
    $firstArg = [string]$tokens[1]
    $sp = Join-Path $notesdir $firstArg
    if (-not (Test-Path $sp)) { $sp = Join-Path $notesdir "$firstArg.md" }
    if (Test-Path $sp) {
      '-e', '-c', '-d', '-r' | Where-Object { $_ -like "$wordToComplete*" } | ForEach-Object {
        [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_)
      }
    }
  }
}

# ---- init at import ------------------------------------------------------
# emit UTF-8 so arrows / box-drawing / emoji in aliases render everywhere (guarded)
try { if ([Console]::OutputEncoding.CodePage -ne 65001) { [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false) } } catch {}
_senzu_init_dirs
_senzu_load
Export-ModuleMember -Function senzu

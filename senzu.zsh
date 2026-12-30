# senzu v2 — zsh-native shortcut & context engine. Source from .zshrc.
zmodload -F zsh/stat b:zstat 2>/dev/null
typeset -g _SENZU_MTIME=""
typeset -ga _SENZU_MANAGED
typeset -ga _SENZU_FUNCS

# ── color ─────────────────────────────────────────────────────────────────────
# Colors are ON only for an interactive terminal (stdout a TTY) without NO_COLOR.
# When output is piped, redirected, or captured by the test harness ($(...)),
# every color var is empty — so nothing leaks into non-TTY output. Errors use a
# separate check on stderr (fd 2). _senzu_colors runs at the top of every senzu call.
typeset -g C_RST C_HDR C_CMD C_ARG C_DIM C_OK C_WARN C_RED C_ERR
_senzu_colors() {
  if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
    C_RST=$'\e[0m'; C_HDR=$'\e[1;36m'; C_CMD=$'\e[32m'; C_ARG=$'\e[33m'
    C_DIM=$'\e[2m'; C_OK=$'\e[32m'; C_WARN=$'\e[33m'; C_RED=$'\e[31m'
  else
    C_RST='' C_HDR='' C_CMD='' C_ARG='' C_DIM='' C_OK='' C_WARN='' C_RED=''
  fi
  if [[ -t 2 && -z "${NO_COLOR:-}" ]]; then C_ERR=$'\e[31m'; else C_ERR=''; fi
}

_senzu_home() { print -r -- "${SENZU_HOME:-${XDG_CONFIG_HOME:-$HOME/.config}/senzu}"; }

_senzu_init_dirs() {
  local h; h="$(_senzu_home)"
  mkdir -p "$h/templates.d" "$h/context" "$h/armory"
  # secret store: lock the root to the owner (self-heals on every call), so
  # 0600 vars/creds inside stay unreachable to other local users even if a
  # context dir was created under a loose umask. Mirrors ~/.ssh.
  chmod 700 "$h" 2>/dev/null
}

_senzu_active() {
  local h f a; h="$(_senzu_home)"; f="$h/context/active"
  [[ -r "$f" ]] && { read -r a <"$f"; [[ -n "$a" ]] && { print -r -- "$a"; return; } }
  print -r -- default
}

_senzu_vars_file() {
  local h d; h="$(_senzu_home)"; d="$h/context/$(_senzu_active)"
  mkdir -p "$d"; print -r -- "$d/vars"
}

_senzu_base_file() {
  local d; d="$(_senzu_home)/context/_base"
  mkdir -p "$d"; print -r -- "$d/vars"
}

_senzu_names() {  # category
  local h f line; h="$(_senzu_home)"
  case "$1" in
    templates)
      for f in "$h/templates.d/"*(N.); do print -r -- "$(_senzu_bare_name "${f:t}")"; done
      for f in "$h/armory/senzu_shortcuts/"*(N.); do print -r -- "$(_senzu_bare_name "${f:t}")"; done
      for f in "$h/context/$(_senzu_active)/aliases/"*(N.); do print -r -- "$(_senzu_bare_name "${f:t}")"; done ;;
    ctxkeys)
      f="$(_senzu_vars_file)"; [[ -f "$f" ]] || return 0
      while IFS= read -r line || [[ -n "$line" ]]; do
        [[ -z "$line" || "$line" != *=* ]] && continue
        print -r -- "${line%%=*}"
      done <"$f" ;;
    basekeys)
      f="$(_senzu_base_file)"; [[ -f "$f" ]] || return 0
      while IFS= read -r line || [[ -n "$line" ]]; do
        [[ -z "$line" || "$line" != *=* ]] && continue
        print -r -- "${line%%=*}"
      done <"$f" ;;
    ctxnames)
      local d
      for d in "$h/context"/*(N/); do
        [[ "${d:t}" == "_base" ]] && continue
        print -r -- "${d:t}"
      done ;;
  esac
}

_senzu_comp() {
  local first="${words[2]:-}" second="${words[3]:-}"
  case "$first" in
    ctx)
      case "$second" in
        "")        compadd -- ls use new wipe rename show; return ;;
        use|wipe)  compadd -- $(_senzu_names ctxnames); return ;;
        rename)    compadd -- $(_senzu_names ctxnames); return ;;
        new)
          if [[ "${words[$CURRENT-1]:-}" == "--from" ]]; then
            compadd -- $(_senzu_armory_names); return
          fi
          compadd -- --from; return ;;
        show)      compadd -- --mask -a --all $(_senzu_names ctxnames); return ;;
      esac ;;
    set)    [[ $CURRENT -eq 3 ]] && { compadd -- $(_senzu_names ctxkeys);  return; } ;;
    setg)   [[ $CURRENT -eq 3 ]] && { compadd -- $(_senzu_names basekeys); return; } ;;
    get)
      if [[ "$second" == --ctx ]]; then
        [[ $CURRENT -eq 4 ]] && { compadd -- $(_senzu_names ctxnames); return; }
        [[ $CURRENT -eq 5 ]] && { compadd -- $(_senzu_names ctxkeys); return; }
      else
        [[ $CURRENT -eq 3 ]] && { compadd -- -a --all --ctx $(_senzu_names ctxkeys); return; }
      fi ;;
    list)
      if [[ "$second" == --ctx ]]; then
        [[ $CURRENT -eq 4 ]] && { compadd -- $(_senzu_names ctxnames); return; }
        [[ $CURRENT -ge 5 ]] && { compadd -- -a --all; return; }
      else
        [[ $CURRENT -eq 3 ]] && { compadd -- -a --all --ctx; return; }
      fi ;;
    global) [[ $CURRENT -eq 3 ]] && { compadd -- --mask; return; } ;;
    armory)
      if [[ $CURRENT -eq 3 ]]; then
        compadd -- add rm load unload $(_senzu_armory_names)
        return
      fi
      case "$second" in
        add) ;; # free text
        rm)  [[ $CURRENT -eq 4 ]] && { compadd -- $(_senzu_armory_names); return; }
             [[ $CURRENT -eq 5 ]] && { local d="$(_senzu_home)/armory/$words[4]"; [[ -d "$d" ]] && compadd -- ${(@f)$(for f in "$d"/*(N.); do print -- "${f:t}"; done)}; return; } ;;
        load|apply) [[ $CURRENT -eq 4 ]] && { compadd -- $(_senzu_armory_names); return; }
               [[ $CURRENT -eq 5 ]] && { compadd -- --ctx; return; }
               [[ $CURRENT -eq 6 && "$words[5]" == --ctx ]] && { compadd -- $(_senzu_names ctxnames); return; } ;;
        unload) [[ $CURRENT -eq 4 ]] && { compadd -- $(_senzu_armory_names); return; }
               [[ $CURRENT -eq 5 ]] && { compadd -- --ctx; return; }
               [[ $CURRENT -eq 6 && "$words[5]" == --ctx ]] && { compadd -- $(_senzu_names ctxnames); return; } ;;
        *)
          local packdir="$(_senzu_home)/armory/$second"
          if [[ -d "$packdir" && $CURRENT -eq 4 ]]; then
            compadd -- ${(@f)$(for f in "$packdir"/*(N.); do print -- "${f:t}"; done)}
            return
          fi ;;
      esac ;;
    unset)   compadd -- $(_senzu_names ctxkeys);  return ;;
    unsetg)      compadd -- $(_senzu_names basekeys); return ;;
    edit|remove) compadd -- $(_senzu_names templates); return ;;
    add)    compadd -- --desc --cmd --ctx; return ;;
  esac
  local -a cands
  cands=("${(@f)$(print -rl -- set setg get unset unsetg ctx add edit list global armory remove help; _senzu_names templates)}")
  compadd -- $cands
}

_senzu_ctx_comp() {
  compadd -- $(_senzu_names ctxnames)
}

_senzu_show_comp() {
  compadd -- --mask -a --all $(_senzu_names ctxnames)
}

_senzu_valid_key() { [[ "$1" =~ '^[A-Za-z_][A-Za-z0-9_]*$' ]] }

_senzu_valid_ctx() { [[ "$1" =~ '^[A-Za-z0-9][A-Za-z0-9_.@-]*$' && "$1" != active && "$1" != _base ]] }

_senzu_valid_tpl_name() { [[ "$1" =~ '^[A-Za-z0-9][A-Za-z0-9_.-]*$' ]] }

_senzu_is_reserved_word() { [[ "$(whence -w -- "$1" 2>/dev/null)" == *': reserved' ]] }

# extension-aware helpers for multi-language dispatch
_senzu_known_ext() { # filename -> prints extension if it's a known non-zsh language, else empty
  case "${1:e}" in
    py|rb|pl|rc|lua|js) print -r -- "${1:e}" ;;
  esac
}
_senzu_bare_name() { # filename -> name with known extension stripped
  local ext; ext="$(_senzu_known_ext "$1")"
  if [[ -n "$ext" ]]; then print -r -- "${1%.$ext}"; else print -r -- "$1"; fi
}

_senzu_denied_key() { local d; for d in PATH LD_PRELOAD LD_LIBRARY_PATH LD_AUDIT DYLD_INSERT_LIBRARIES IFS HOME PS1 PS2 PS3 PS4 PROMPT SHELL ENV BASH_ENV ZDOTDIR FPATH CDPATH GLOBIGNORE EDITOR VISUAL TMPDIR HISTFILE SENZU_HOME SENZU_NO_FUNCS PYTHONPATH NODE_PATH RUBYLIB PERL5LIB; do [[ "$1" == "$d" ]] && return 0; done; return 1 }

# ── value escaping ──────────────────────────────────────────────────────────
# A vars file is one physical line per key, so a value's newlines are stored as
# the two chars '\n'. To make that lossless, a literal backslash is first doubled
# on the way in; decoding then needs a single left-to-right pass, because chained
# ${//} substitutions can't tell an encoded newline ('\n') from the 'n' after a
# literal backslash ('\\n'). Encode order matters: backslash first, then newline.
_senzu_encode() {  # value -> sets _SE_OUT
  local s="$1"
  s="${s//\\/\\\\}"       # every backslash -> two backslashes
  s="${s//$'\n'/\\n}"     # every newline   -> backslash + n
  _SE_OUT="$s"
}
_senzu_decode() {  # stored-value -> sets _SD_OUT  (single pass, lossless)
  local s="$1" out="" c nx; local -i i=1 n=${#s}
  while (( i <= n )); do
    c="${s[i]}"
    if [[ "$c" == '\' && i -lt n ]]; then
      nx="${s[i+1]}"
      case "$nx" in
        n)    out+=$'\n'; (( i += 2 )) ;;   # encoded newline
        '\')  out+='\';   (( i += 2 )) ;;   # escaped literal backslash
        *)    out+="$c";  (( i += 1 )) ;;   # lone backslash: keep it verbatim
      esac
    else
      out+="$c"; (( i += 1 ))
    fi
  done
  _SD_OUT="$out"
}

_senzu_load_vars_from_file() {  # file
  local f="$1" line k v
  [[ -f "$f" ]] || return 0
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ -z "$line" || "$line" != *=* ]] && continue
    k="${line%%=*}"; v="${line#*=}"
    _senzu_valid_key "$k" || continue
    _senzu_denied_key "$k" && continue
    _senzu_decode "$v"; export "$k=$_SD_OUT"
    _SENZU_MANAGED+="$k"
  done <"$f"
}

_senzu_load() {
  local old
  # unset keys we previously managed (they may have been removed on disk)
  for old in $_SENZU_MANAGED; do unset "$old"; done
  _SENZU_MANAGED=()
  # load base vars first, then active context vars (active wins on collision)
  _senzu_load_vars_from_file "$(_senzu_base_file)"
  _senzu_load_vars_from_file "$(_senzu_vars_file)"
  _senzu_register
}

_senzu_precmd() {
  local f mt a amt td tdmt sd sdmt
  f="$(_senzu_vars_file)"; [[ -f "$f" ]] && zstat -A mt +mtime -- "$f" || mt=0
  td="$(_senzu_home)/templates.d"; [[ -d "$td" ]] && zstat -A tdmt +mtime -- "$td" || tdmt=0
  a="$(_senzu_ctx_aliases_dir)"; [[ -d "$a" ]] && zstat -A amt +mtime -- "$a" || amt=0
  sd="$(_senzu_home)/armory/senzu_shortcuts"; [[ -d "$sd" ]] && zstat -A sdmt +mtime -- "$sd" || sdmt=0
  local sig="$(_senzu_active):$mt:$tdmt:$amt:$sdmt"
  [[ "$sig" == "$_SENZU_MTIME" ]] && return 0
  _SENZU_MTIME="$sig"
  _senzu_load
}

_senzu_set() {  # key [-e] value...
  local k="$1"; shift
  _senzu_valid_key "$k" || { print -r -- "senzu: invalid key '$k'" >&2; return 2; }
  _senzu_denied_key "$k" && { print -r -- "senzu: '$k' is a reserved shell variable and cannot be a senzu context key" >&2; return 2; }
  local v
  if [[ "${1:-}" == -e ]]; then
    local tmpf; tmpf="$(mktemp "${TMPDIR:-/tmp}/senzu-edit-XXXXXX")"
    trap "rm -f -- ${(q)tmpf}" EXIT INT TERM HUP
    local ef="$(_senzu_vars_file)" oline
    [[ -f "$ef" ]] && while IFS= read -r oline || [[ -n "$oline" ]]; do
      [[ "${oline%%=*}" == "$k" ]] && { _senzu_decode "${oline#*=}"; print -r -- "$_SD_OUT" >"$tmpf"; break; }
    done <"$ef"
    "${EDITOR:-vi}" "$tmpf"
    [[ -f "$tmpf" ]] || { trap - EXIT INT TERM HUP; print -r -- "senzu: editor aborted" >&2; return 1; }
    v="$(cat "$tmpf")"; rm -f -- "$tmpf"; trap - EXIT INT TERM HUP
  else
    v="$*"
  fi
  _senzu_encode "$v"; local stored="$_SE_OUT"
  local f tmp; f="$(_senzu_vars_file)"; tmp="$(mktemp)"
  [[ -f "$f" ]] && awk -F= -v k="$k" '$1 != k' "$f" >"$tmp"
  print -r -- "${k}=${stored}" >>"$tmp"
  mv "$tmp" "$f"
  if [[ "$k" == creds && "$v" == *:* ]]; then
    local _u="${v%%:*}" _p="${v#*:}"
    _senzu_set user "$_u"
    _senzu_set pass "$_p"
  fi
  _senzu_load
}

_senzu_get() {  # [-a|--all] [--ctx <name>] [key] — no key lists variables
  local target="" key="" getall=0
  while [[ "${1:-}" == -* ]]; do
    case "$1" in
      -a|--all) getall=1; shift ;;
      --ctx) target="${2:-}"; shift 2
        _senzu_valid_ctx "$target" || { print -r -- "senzu: invalid context '$target'" >&2; return 2; }
        [[ -d "$(_senzu_home)/context/$target" ]] || { print -r -- "senzu: no context '$target'" >&2; return 2; }
        ;;
      *) break ;;
    esac
  done
  key="${1:-}"
  local vf; vf="${target:+$(_senzu_home)/context/$target/vars}"
  [[ -z "$vf" ]] && vf="$(_senzu_vars_file)"
  if [[ -z "$key" ]]; then
    local getctx="${target:-$(_senzu_active)}"
    print -r -- "${C_HDR}${getctx}${C_RST}"
    if (( getall )); then
      _senzu_dump_vars "$vf" 0              | _senzu_tree -h "vars" -b "├── " -p "│   "
      printf '%s%sglobal%s\n' "└── " "$C_HDR" "$C_RST"
      _senzu_dump_vars "$(_senzu_base_file)" 0 | _senzu_tree -h "vars" -b "    └── " -p "        "
    else
      _senzu_dump_vars "$vf" 0              | _senzu_tree -h "vars" -b "└── " -p "    "
    fi
    return 0
  fi
  local f="$vf" line raw
  [[ -f "$f" ]] && {
    while IFS= read -r line || [[ -n "$line" ]]; do
      [[ "${line%%=*}" == "$key" ]] && { raw="${line#*=}"; _senzu_decode "$raw"; print -r -- "$_SD_OUT"; return 0; }
    done <"$f"
  }
  # fallback: check base file if not found in context vars
  local b="$(_senzu_base_file)"
  [[ -f "$b" ]] && {
    while IFS= read -r line || [[ -n "$line" ]]; do
      [[ "${line%%=*}" == "$key" ]] && { raw="${line#*=}"; _senzu_decode "$raw"; print -r -- "$_SD_OUT"; return 0; }
    done <"$b"
  }
}

_senzu_unset() {  # key — remove a variable from the ACTIVE context
  _senzu_valid_key "$1" || { print -r -- "senzu: invalid key '$1'" >&2; return 2; }
  local f="$(_senzu_vars_file)" tmp
  [[ -f "$f" ]] || return 0
  tmp="$(mktemp)"; awk -F= -v k="$1" '$1 != k' "$f" >"$tmp"; mv "$tmp" "$f"
  _senzu_load
}

_senzu_unsetg() {  # key — remove a GLOBAL (setg) variable from the base layer
  _senzu_valid_key "$1" || { print -r -- "senzu: invalid key '$1'" >&2; return 2; }
  local f="$(_senzu_base_file)" tmp
  [[ -f "$f" ]] || return 0
  tmp="$(mktemp)"; awk -F= -v k="$1" '$1 != k' "$f" >"$tmp"; mv "$tmp" "$f"
  _senzu_load
}

_senzu_setg() {  # key [-e] value...
  local k="$1"; shift
  _senzu_valid_key "$k" || { print -r -- "senzu: invalid key '$k'" >&2; return 2; }
  _senzu_denied_key "$k" && { print -r -- "senzu: '$k' is reserved" >&2; return 2; }
  local v
  if [[ "${1:-}" == -e ]]; then
    local tmpf; tmpf="$(mktemp "${TMPDIR:-/tmp}/senzu-edit-XXXXXX")"
    trap "rm -f -- ${(q)tmpf}" EXIT INT TERM HUP
    local ef="$(_senzu_base_file)" oline
    [[ -f "$ef" ]] && while IFS= read -r oline || [[ -n "$oline" ]]; do
      [[ "${oline%%=*}" == "$k" ]] && { _senzu_decode "${oline#*=}"; print -r -- "$_SD_OUT" >"$tmpf"; break; }
    done <"$ef"
    "${EDITOR:-vi}" "$tmpf"
    [[ -f "$tmpf" ]] || { trap - EXIT INT TERM HUP; print -r -- "senzu: editor aborted" >&2; return 1; }
    v="$(cat "$tmpf")"; rm -f -- "$tmpf"; trap - EXIT INT TERM HUP
  else
    v="$*"
  fi
  _senzu_encode "$v"; local stored="$_SE_OUT"
  local f tmp; f="$(_senzu_base_file)"; tmp="$(mktemp)"
  [[ -f "$f" ]] && awk -F= -v k="$k" '$1 != k' "$f" >"$tmp"
  print -r -- "${k}=${stored}" >>"$tmp"; mv "$tmp" "$f"
  _senzu_load
}

# ── rendering engine ──────────────────────────────────────────────────────────
_senzu_tree() {
  setopt local_options extended_glob
  local header="" branch="" pfx=""
  while (( $# )); do
    case "$1" in
      -h) [[ $# -ge 2 ]] || { print -r -- "senzu: _senzu_tree -h needs a value" >&2; return 2; }; header="$2"; shift 2 ;;
      -b) [[ $# -ge 2 ]] || { print -r -- "senzu: _senzu_tree -b needs a value" >&2; return 2; }; branch="$2"; shift 2 ;;
      -p) [[ $# -ge 2 ]] || { print -r -- "senzu: _senzu_tree -p needs a value" >&2; return 2; }; pfx="$2";    shift 2 ;;
      -*) print -r -- "senzu: _senzu_tree: unknown flag '$1'" >&2; return 2 ;;
      *)  shift ;;
    esac
  done
  [[ -n "$header" ]] && printf '%s%s%s%s\n' "$branch" "$C_DIM" "$header" "$C_RST"
  local -a rows; local line
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ -n "$line" ]] && rows+=("$line")
  done
  local total=${#rows} i=0
  for entry in "${rows[@]}"; do
    (( i++ ))
    local conn="├── "; (( i == total )) && conn="└── "
    local k="${entry%%$'\t'*}" v="${entry#*$'\t'}"
    v="${(S)v//$'\e'\[[0-9;]#[a-zA-Z]/}"
    if [[ "$v" == "$entry" ]]; then
      printf '%s%s%s%s%s\n' "$pfx" "$conn" "$C_CMD" "$k" "$C_RST"
    else
      printf '%s%s%s%-16s%s %s\n' "$pfx" "$conn" "$C_CMD" "$k" "$C_RST" "$v"
    fi
  done
}

_senzu_dump_vars() {  # file [mask:0|1] → key\tvalue lines on stdout
  local f="$1" mask="${2:-0}" line k v kl
  [[ -f "$f" ]] || return 0
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ -z "$line" || "$line" != *=* ]] && continue
    k="${line%%=*}"; v="${line#*=}"
    if [[ "$mask" == 1 ]]; then
      kl="${k:l}"
      # keep this broad set in step with creds' `sensitive` and senzu.psm1
      case "$kl" in
        *pass*|*pwd*|*secret*|*token*|*cred*|*key*|*hash*|*ntlm*|*bearer*|*cookie*|*session*|*private*|*auth*|*otc*|*pin*) v='••••••' ;;
      esac
    fi
    printf '%s\t%s\n' "$k" "${v//$'\t'/ }"
  done <"$f"
}

_senzu_dump_aliases() {  # dir → name\tdesc lines on stdout
  local dir="$1" af bare ext tag
  for af in "$dir"/*(N.); do
    bare="$(_senzu_bare_name "${af:t}")"
    ext="$(_senzu_known_ext "${af:t}")"
    [[ -n "$ext" ]] && tag=" [$ext]" || tag=""
    printf '%s%s\t%s\n' "$bare" "$tag" "$(_senzu_desc "$af")"
  done
}

_senzu_dump_notes() {  # ctxdir → name\tinfo lines on stdout
  local ctxdir="$1"
  local nf="$ctxdir/note.md" notesdir="$ctxdir/notes"
  if [[ -s "$nf" ]]; then
    printf '%s\t%s\n' "(default)" "$(wc -l < "$nf" | tr -d ' ') lines"
  elif [[ -f "$nf" ]]; then
    printf '%s\t%s\n' "(default)" "empty"
  fi
  [[ -d "$notesdir" ]] || return 0
  local sf
  for sf in "$notesdir"/*(N.); do
    printf '%s\t%s\n' "${${sf:t}%.md}" "$(wc -l < "$sf" | tr -d ' ') lines"
  done
}

_senzu_ctx() {
  local sub="${1:-ls}"; (( $# )) && shift
  local h; h="$(_senzu_home)"
  case "$sub" in
    ls|"")
      local active d name; active="$(_senzu_active)"
      for d in "$h/context"/*(N/); do
        name="${d:t}"
        [[ "$name" == _base ]] && continue
        [[ "$name" == "$active" ]] && print -r -- "${C_OK}* $name${C_RST}" || print -r -- "  ${C_DIM}$name${C_RST}"
      done ;;
    use)
      [[ -n "${1:-}" ]] || { print -r -- "senzu: ctx use <name>" >&2; return 2; }
      _senzu_valid_ctx "$1" || { print -r -- "senzu: invalid context name '$1'" >&2; return 2; }
      [[ -d "$h/context/$1" ]] || { print -r -- "senzu: no context '$1' — use 'senzu ctx new $1' to create it" >&2; return 2; }
      print -r -- "$1" >"$h/context/active"; _senzu_load ;;
    new)
      local ctxname="" frompack=""
      while (( $# )); do
        case "$1" in
          --from) frompack="${2:-}"; shift 2 ;;
          *) ctxname="$1"; shift ;;
        esac
      done
      [[ -n "$ctxname" ]] || { print -r -- "senzu: ctx new <name> [--from <pack>]" >&2; return 2; }
      _senzu_valid_ctx "$ctxname" || { print -r -- "senzu: invalid context name '$ctxname'" >&2; return 2; }
      [[ -d "$h/context/$ctxname" ]] && { print -r -- "senzu: context '$ctxname' already exists" >&2; return 2; }
      mkdir -p "$h/context/$ctxname/aliases"; : >>"$h/context/$ctxname/vars"
      if [[ -n "$frompack" ]]; then
        local packdir="$h/armory/$frompack"
        [[ -d "$packdir" ]] || { print -r -- "senzu: no armory pack '$frompack'" >&2; return 2; }
        local sf
        for sf in "$packdir"/*(N.); do
          [[ "${sf:t}" == _setup ]] && continue
          cp -- "$sf" "$h/context/$ctxname/aliases/${sf:t}"
        done
        print -r -- "$ctxname" >"$h/context/active"
        _senzu_load
        if [[ -f "$packdir/_setup" ]]; then
          local ctx="$ctxname"
          _senzu_parse "$packdir/_setup" || true
          [[ -n "$_SP_BODY" ]] && eval "$_SP_BODY"
        fi
        print -r -- "✔ context '${C_CMD}$ctxname${C_RST}' created + loaded pack '${C_HDR}$frompack${C_RST}'"
      else
        print -r -- "✔ context '${C_CMD}$ctxname${C_RST}' created"
      fi ;;
    wipe)
      local target="${1:-$(_senzu_active)}"
      _senzu_valid_ctx "$target" || { print -r -- "senzu: invalid context '$target'" >&2; return 2; }
      local wasactive; wasactive="$(_senzu_active)"
      rm -rf "$h/context/$target"                       # delete the whole context, not just its vars
      [[ "$target" == "$wasactive" ]] && print -r -- default >"$h/context/active"
      mkdir -p "$h/context/default"                     # default is the fallback — keep it present
      _senzu_load ;;
    show)
      local mask=0 target="" showall=0
      while (( $# )); do
        case "$1" in
          --mask) mask=1; shift ;;
          -a|--all) showall=1; shift ;;
          *)      target="$1"; shift ;;
        esac
      done
      if [[ -n "$target" ]]; then
        _senzu_valid_ctx "$target" || { print -r -- "senzu: invalid context '$target'" >&2; return 2; }
        [[ -d "$h/context/$target" ]] || { print -r -- "senzu: no context '$target'" >&2; return 2; }
      fi
      local showctx="${target:-$(_senzu_active)}"
      local ctxpath="$h/context/$showctx"
      local aliasdir="$(_senzu_ctx_aliases_dir "$showctx")"
      local has_notes=0
      { [[ -f "$ctxpath/note.md" ]] || { [[ -d "$ctxpath/notes" ]] && [[ -n "$(ls -A "$ctxpath/notes" 2>/dev/null)" ]] } } && has_notes=1

      print -r -- "${C_HDR}${showctx}${C_RST}"
      _senzu_dump_vars "$ctxpath/vars" "$mask" | _senzu_tree -h "vars"    -b "├── " -p "│   "
      local mid_b="├── " mid_p="│   " end_b="└── " end_p="    "
      local more_after_aliases=$(( has_notes || showall ))
      if (( more_after_aliases )); then
        _senzu_dump_aliases "$aliasdir" | _senzu_tree -h "aliases" -b "$mid_b" -p "$mid_p"
      else
        _senzu_dump_aliases "$aliasdir" | _senzu_tree -h "aliases" -b "$end_b" -p "$end_p"
      fi
      if (( has_notes )); then
        if (( showall )); then
          _senzu_dump_notes "$ctxpath" | _senzu_tree -h "notes" -b "$mid_b" -p "$mid_p"
        else
          _senzu_dump_notes "$ctxpath" | _senzu_tree -h "notes" -b "$end_b" -p "$end_p"
        fi
      fi
      if (( showall )); then
        _senzu_dump_aliases "$(_senzu_home)/armory/senzu_shortcuts" | _senzu_tree -h "shortcuts" -b "├── " -p "│   "
        printf '%s%sglobal%s\n' "└── " "$C_HDR" "$C_RST"
        _senzu_dump_vars "$(_senzu_base_file)" "$mask"  | _senzu_tree -h "vars"    -b "    ├── " -p "    │   "
        _senzu_dump_aliases "$(_senzu_home)/templates.d" | _senzu_tree -h "aliases" -b "    └── " -p "        "
      fi ;;
    rename)
      [[ -n "${1:-}" && -n "${2:-}" ]] || { print -r -- "senzu: ctx rename <old> <new>" >&2; return 2; }
      local old="$1" new="$2"
      _senzu_valid_ctx "$old" || { print -r -- "senzu: invalid context name '$old'" >&2; return 2; }
      _senzu_valid_ctx "$new" || { print -r -- "senzu: invalid context name '$new'" >&2; return 2; }
      [[ -d "$h/context/$old" ]] || { print -r -- "senzu: no context '$old'" >&2; return 2; }
      [[ ! -d "$h/context/$new" ]] || { print -r -- "senzu: context '$new' already exists" >&2; return 2; }
      mv -- "$h/context/$old" "$h/context/$new"
      [[ "$(_senzu_active)" == "$old" ]] && print -r -- "$new" >"$h/context/active"
      _senzu_load
      print -r -- "✔ renamed context '${C_CMD}$old${C_RST}' → '${C_CMD}$new${C_RST}'" ;;
    *) print -r -- "senzu: ctx <ls|use|new|wipe|rename|show>" >&2; return 2 ;;
  esac
}

# Template files come in two shapes and both are read; only the new one is written.
#   new     "# desc: …" header comment, then a raw script body of any length
#   legacy  flat "desc:" / "cmd:" records — the single-line format senzu started with
# A legacy file converts to the new shape the first time you edit it. Nothing migrates
# on its own, so an old engine and a new one can share the same config dir.
_senzu_parse() {  # file -> _SP_DESC, _SP_CMD (legacy one-liner), _SP_BODY
  setopt local_options extended_glob
  local line; local -i inhead=1; local -a body
  typeset -g _SP_DESC="" _SP_CMD="" _SP_BODY=""
  [[ -f "$1" ]] || return 1
  while IFS= read -r line || [[ -n "$line" ]]; do
    if (( inhead )); then
      [[ -z "$line" ]] && continue
      if [[ "$line" == '#'[[:space:]]#desc:* ]]; then
        [[ -z "$_SP_DESC" ]] && _SP_DESC="${${line#*desc:}##[[:space:]]#}"
        continue
      fi
      [[ "$line" == '#'* ]] && continue
      # legacy flat records. kind: is consumed and dropped — nothing reads it.
      if [[ "$line" == (desc|cmd|kind):* ]]; then
        case "$line" in
          desc:*) [[ -z "$_SP_DESC" ]] && _SP_DESC="${${line#desc:}##[[:space:]]#}" ;;
          cmd:*)  [[ -z "$_SP_CMD"  ]] && _SP_CMD="${${line#cmd:}##[[:space:]]#}" ;;
        esac
        continue
      fi
      inhead=0
    fi
    body+=("$line")
  done <"$1"
  _SP_BODY="${(F)body}"
  # strip trailing blank lines so an editor's final newline is not "a body"
  while [[ -n "$_SP_BODY" && "${_SP_BODY##*$'\n'}" == [[:space:]]# && "$_SP_BODY" == *$'\n'* ]]; do
    _SP_BODY="${_SP_BODY%$'\n'*}"
  done
  [[ "${_SP_BODY//[[:space:]]/}" == "" ]] && _SP_BODY=""
  return 0
}

_senzu_desc() {  # file -> description
  _senzu_parse "$1" && print -r -- "$_SP_DESC"
}

_senzu_cmd() {  # file -> the command body; rc 2 = unusable file, rc 1 = nothing to run
  _senzu_parse "$1" || return 1
  if [[ -n "$_SP_CMD" && -n "$_SP_BODY" ]]; then
    # Refusing beats running half of it: the old reader took the cmd: line and
    # silently dropped everything under it.
    print -r -- "senzu: '${1:t}' has both a legacy 'cmd:' line and a script body — delete one" >&2
    return 2
  fi
  [[ -n "$_SP_BODY" ]] && { print -r -- "$_SP_BODY"; return 0; }
  [[ -n "$_SP_CMD" ]]  && { print -r -- "$_SP_CMD";  return 0; }
  return 1
}

_senzu_write_tpl() {  # file desc body
  { print -r -- "# desc: $2"; print -r -- "$3"; } >"$1"
}

_senzu_lint() {  # body name — warn about constructs that kill the CURRENT shell
  local body="$1" n="$2" line h; local -i i=0; local -a hits
  for line in "${(@f)body}"; do
    (( i++ ))
    [[ "$line" == [[:space:]]#'#'* ]] && continue          # comments never run
    [[ "$line" =~ '(^|[[:space:];&|(){}])exit([[:space:];&|)]|$)' ]] && hits+=("$i  exit — closes your terminal; use 'return'")
    [[ "$line" =~ '(^|[[:space:];&|(){}])set[[:space:]]+-[a-zA-Z]*e' ]] && hits+=("$i  set -e — stays on in your shell after the alias ends")
    [[ "$line" =~ '\$\{[A-Za-z0-9_@*#]+:\?' ]] && hits+=("$i  \${...:?} — exits your shell when the variable is unset")
  done
  (( ${#hits} )) || return 0
  print -r -- "${C_WARN}senzu: '$n' runs in your current shell and contains:${C_RST}" >&2
  for h in $hits; do print -r -- "  line $h" >&2; done
  print -r -- "  ${C_DIM}guard args with: [[ -n \"\$1\" ]] || { print -r -- 'usage: …' >&2; return 2 }${C_RST}" >&2
}

_senzu_ctx_aliases_dir() {  # [ctxname] -> aliases dir (default: active context)
  local c="${1:-$(_senzu_active)}"
  print -r -- "$(_senzu_home)/context/$c/aliases"
}

# ── armory (template pack library) ───────────────────────────────────────────
_senzu_armory_names() {
  local d
  for d in "$(_senzu_home)/armory"/*(N/); do print -r -- "${d:t}"; done
}

_senzu_armory() {
  local sub="${1:-ls}"; (( $# )) && shift
  local h; h="$(_senzu_home)"
  local ad="$h/armory"
  case "$sub" in
    -h|--help|help)
      print -r -- "${C_HDR}armory${C_RST} — template pack library"
      print -r -- ""
      print -r -- "  ${C_CMD}armory${C_RST}                        list all packs"
      print -r -- "  ${C_CMD}armory add <pack> [<path>]${C_RST}    create empty pack, or import from directory"
      print -r -- "  ${C_CMD}armory rm <pack> [name]${C_RST}       remove pack or single script"
      print -r -- "  ${C_CMD}armory load <pack> [--ctx <name>]${C_RST}    copy scripts to context + run _setup"
      print -r -- "  ${C_CMD}armory unload <pack> [--ctx <name>]${C_RST}  remove pack's scripts from context"
      print -r -- "  ${C_CMD}armory <pack>${C_RST}                 list scripts in pack"
      print -r -- "  ${C_CMD}armory <pack> <name>${C_RST}          open script in \$EDITOR (creates if new)"
      print -r -- ""
      print -r -- "  ${C_DIM}packs live in $ad/<pack>/${C_RST}"
      print -r -- "  ${C_DIM}supports .py .rb .pl .rc .lua .js scripts${C_RST}"
      print -r -- "  ${C_DIM}_setup is a special script that runs once on load${C_RST}" ;;
    ls|list)
      local d pack
      local found=0
      for d in "$ad"/*(N/); do
        found=1
        pack="${d:t}"
        local -i cnt=0
        for f in "$d"/*(N.); do (( cnt++ )); done
        printf '%s%s%s  %s(%d scripts)%s\n' "$C_CMD" "$pack" "$C_RST" "$C_DIM" "$cnt" "$C_RST"
        _senzu_dump_aliases "$d" | _senzu_tree -b "  " -p "  "
      done
      (( found )) || print -r -- "no packs — create one: ${C_CMD}senzu armory add <name>${C_RST}" ;;
    add)
      [[ -n "${1:-}" ]] || { print -r -- "senzu: armory add <pack> [<path>]" >&2; return 2; }
      local pack="$1" srcpath="${2:-}"
      if [[ -z "$srcpath" ]]; then
        # no path — create empty pack
        _senzu_valid_tpl_name "$pack" || { print -r -- "senzu: invalid pack name '$pack'" >&2; return 2; }
        [[ -d "$ad/$pack" ]] && { print -r -- "senzu: pack '$pack' already exists" >&2; return 2; }
        mkdir -p "$ad/$pack"
        print -r -- "✔ pack '${C_CMD}$pack${C_RST}' created — add scripts: ${C_CMD}senzu armory $pack <name>${C_RST}"
      else
        # path given — import scripts from directory
        [[ -d "$srcpath" ]] || { print -r -- "senzu: '$srcpath' is not a directory" >&2; return 2; }
        local -a subdirs files
        subdirs=("$srcpath"/*(N/))
        files=("$srcpath"/*(N.))
        if (( ${#subdirs} && ${#files} )); then
          print -r -- "senzu: '$srcpath' has both files and subdirectories — sort it out first" >&2; return 2
        elif (( ${#subdirs} )); then
          # parent dir — each subdir becomes a pack
          local sd pname sf bname cnt_packs=0
          local -i collision
          local -a sfiles
          local -A barenames
          for sd in "${subdirs[@]}"; do
            pname="${sd:t}"
            _senzu_valid_tpl_name "$pname" || { print -r -- "senzu: skipping '$pname' — invalid pack name" >&2; continue; }
            [[ -d "$ad/$pname" ]] && { print -r -- "senzu: skipping '$pname' — pack already exists" >&2; continue; }
            sfiles=("$sd"/*(N.))
            (( ${#sfiles} )) || { print -r -- "senzu: skipping '$pname' — no scripts" >&2; continue; }
            barenames=(); collision=0
            for sf in "${sfiles[@]}"; do
              bname="$(_senzu_bare_name "${sf:t}")"
              if [[ -n "${barenames[$bname]:-}" ]]; then
                print -r -- "senzu: collision in '$pname' — '${sf:t}' and '${barenames[$bname]}' both resolve to '$bname'" >&2
                collision=1
              fi
              barenames[$bname]="${sf:t}"
            done
            (( collision )) && { print -r -- "senzu: skipping '$pname' — fix collisions first" >&2; continue; }
            mkdir -p "$ad/$pname"
            for sf in "${sfiles[@]}"; do cp -- "$sf" "$ad/$pname/${sf:t}"; done
            print -r -- "✔ pack '${C_CMD}$pname${C_RST}' imported (${#sfiles} scripts)"
            (( cnt_packs++ ))
          done
          (( cnt_packs )) || { print -r -- "senzu: nothing imported" >&2; return 2; }
        elif (( ${#files} )); then
          # leaf dir — files become a single pack
          _senzu_valid_tpl_name "$pack" || { print -r -- "senzu: invalid pack name '$pack'" >&2; return 2; }
          [[ -d "$ad/$pack" ]] && { print -r -- "senzu: pack '$pack' already exists" >&2; return 2; }
          local sf bname
          local -i collision=0
          local -A barenames
          barenames=()
          for sf in "${files[@]}"; do
            bname="$(_senzu_bare_name "${sf:t}")"
            if [[ -n "${barenames[$bname]:-}" ]]; then
              print -r -- "senzu: collision — '${sf:t}' and '${barenames[$bname]}' both resolve to '$bname'" >&2
              collision=1
            fi
            barenames[$bname]="${sf:t}"
          done
          (( collision )) && { print -r -- "senzu: fix collisions first" >&2; return 2; }
          mkdir -p "$ad/$pack"
          for sf in "${files[@]}"; do cp -- "$sf" "$ad/$pack/${sf:t}"; done
          print -r -- "✔ pack '${C_CMD}$pack${C_RST}' imported (${#files} scripts)"
        else
          print -r -- "senzu: '$srcpath' is empty" >&2; return 2
        fi
      fi ;;
    rm)
      [[ -n "${1:-}" ]] || { print -r -- "senzu: armory rm <pack> [name]" >&2; return 2; }
      local pack="$1" script="${2:-}"
      [[ -d "$ad/$pack" ]] || { print -r -- "senzu: no pack '$pack'" >&2; return 2; }
      if [[ -n "$script" ]]; then
        [[ -f "$ad/$pack/$script" ]] || { print -r -- "senzu: no script '$script' in pack '$pack'" >&2; return 2; }
        rm -- "$ad/$pack/$script"
        print -r -- "✔ removed '${C_CMD}$script${C_RST}' from pack '${C_HDR}$pack${C_RST}'"
      else
        local reply
        read -q "reply?remove pack '$pack' and all its scripts? [y/N] " || { print; return 1; }
        print
        rm -rf -- "$ad/$pack"
        print -r -- "✔ removed pack '${C_CMD}$pack${C_RST}'"
      fi ;;
    load|apply)
      local pack="" target_ctx=""
      while (( $# )); do
        case "$1" in
          --ctx) target_ctx="${2:-}"; shift 2 ;;
          *)     pack="$1"; shift ;;
        esac
      done
      [[ -n "$pack" ]] || { print -r -- "senzu: armory load <pack> [--ctx <name>]" >&2; return 2; }
      local packdir="$ad/$pack"
      [[ -d "$packdir" ]] || { print -r -- "senzu: no pack '$pack'" >&2; return 2; }
      local ctx="${target_ctx:-$(_senzu_active)}"
      if [[ -n "$target_ctx" ]]; then
        _senzu_valid_ctx "$target_ctx" || { print -r -- "senzu: invalid context name '$target_ctx'" >&2; return 2; }
        [[ -d "$h/context/$target_ctx" ]] || { print -r -- "senzu: no context '$target_ctx'" >&2; return 2; }
      fi
      local aliasdir="$h/context/$ctx/aliases"
      mkdir -p "$aliasdir"
      local sf cnt=0
      for sf in "$packdir"/*(N.); do
        [[ "${sf:t}" == _setup ]] && continue
        cp -- "$sf" "$aliasdir/${sf:t}"
        (( cnt++ ))
      done
      _senzu_register
      if [[ -f "$packdir/_setup" ]]; then
        _senzu_parse "$packdir/_setup" || true
        [[ -n "$_SP_BODY" ]] && eval "$_SP_BODY"
      fi
      print -r -- "✔ loaded pack '${C_CMD}$pack${C_RST}' into context '${C_HDR}$ctx${C_RST}' ($cnt scripts)" ;;
    unload)
      local pack="" target_ctx=""
      while (( $# )); do
        case "$1" in
          --ctx) target_ctx="${2:-}"; shift 2 ;;
          *)     pack="$1"; shift ;;
        esac
      done
      [[ -n "$pack" ]] || { print -r -- "senzu: armory unload <pack> [--ctx <name>]" >&2; return 2; }
      local packdir="$ad/$pack"
      [[ -d "$packdir" ]] || { print -r -- "senzu: no pack '$pack'" >&2; return 2; }
      local ctx="${target_ctx:-$(_senzu_active)}"
      if [[ -n "$target_ctx" ]]; then
        _senzu_valid_ctx "$target_ctx" || { print -r -- "senzu: invalid context name '$target_ctx'" >&2; return 2; }
        [[ -d "$h/context/$target_ctx" ]] || { print -r -- "senzu: no context '$target_ctx'" >&2; return 2; }
      fi
      local aliasdir="$h/context/$ctx/aliases"
      local sf cnt=0
      for sf in "$packdir"/*(N.); do
        [[ "${sf:t}" == _setup ]] && continue
        [[ -f "$aliasdir/${sf:t}" ]] && { rm -- "$aliasdir/${sf:t}"; (( cnt++ )); }
      done
      _senzu_register
      print -r -- "✔ unloaded pack '${C_CMD}$pack${C_RST}' from context '${C_HDR}$ctx${C_RST}' ($cnt scripts removed)" ;;
    *)
      local pack="$sub" script="${1:-}"
      [[ -d "$ad/$pack" ]] || { print -r -- "senzu: no pack '$pack' — create: ${C_CMD}senzu armory add $pack${C_RST}" >&2; return 2; }
      if [[ -z "$script" ]]; then
        printf '%s%s%s\n' "$C_HDR" "$pack" "$C_RST"
        _senzu_dump_aliases "$ad/$pack" | _senzu_tree -b "" -p ""
        [[ -f "$ad/$pack/_setup" ]] && printf '%s_setup%s  %s(setup recipe)%s\n' "$C_CMD" "$C_RST" "$C_DIM" "$C_RST"
      else
        _senzu_valid_tpl_name "$script" || { print -r -- "senzu: invalid script name '$script'" >&2; return 2; }
        _senzu_compose "$ad/$pack/$script" ""
        _senzu_register
      fi ;;
  esac
}

_senzu_alias_file() {  # name -> resolving file path (ctx > senzu_shortcuts > global), rc 1 if none
  local n="$1" p d
  # try exact match first, then glob for name.* (extension-stripped scripts)
  for d in "$(_senzu_ctx_aliases_dir)" "$(_senzu_home)/armory/senzu_shortcuts" "$(_senzu_home)/templates.d"; do
    p="$d/$n"
    [[ -f "$p" ]] && { print -r -- "$p"; return 0; }
    local -a matches; matches=("$d/$n".*(N.))
    (( ${#matches} )) && { print -r -- "${matches[1]}"; return 0; }
  done
  return 1
}

_senzu_register() {
  [[ -n "${SENZU_NO_FUNCS:-}" ]] && return 0
  local n f bare
  for n in $_SENZU_FUNCS; do
    [[ "${functions[$n]-}" == *'senzu -- '* ]] && unfunction "$n" 2>/dev/null
  done
  _SENZU_FUNCS=()
  local -A seen
  for f in "$(_senzu_ctx_aliases_dir)"/*(N.) "$(_senzu_home)/armory/senzu_shortcuts/"*(N.) "$(_senzu_home)/templates.d/"*(N.); do
    n="${f:t}"
    bare="$(_senzu_bare_name "$n")"
    [[ -n "${seen[$bare]:-}" ]] && continue
    seen[$bare]=1
    _senzu_valid_tpl_name "$bare" || continue
    [[ "$bare" == senzu ]] && continue
    _senzu_is_reserved_word "$bare" && continue
    functions[$bare]="senzu -- ${(q)n} \"\$@\""
    _SENZU_FUNCS+="$bare"
    [[ "$bare" == note ]] && (( ${+functions[compdef]} )) && compdef _senzu_note_comp note 2>/dev/null
    [[ "$bare" == use  ]] && (( ${+functions[compdef]} )) && compdef _senzu_ctx_comp  use  2>/dev/null
    [[ "$bare" == show ]] && (( ${+functions[compdef]} )) && compdef _senzu_show_comp show 2>/dev/null
  done
  return 0
}

_senzu_add() {  # name --desc D --cmd CMD [--ctx [ctxname]]  (name/flags in any order)
  local name="" desc="" cmd="" ctx=0 ctxtarget=""
  while (( $# )); do
    case "$1" in
      --desc) [[ $# -ge 2 ]] || { print -r -- "senzu: --desc needs a value" >&2; return 2; }; desc="$2"; shift 2 ;;
      --cmd)  [[ $# -ge 2 ]] || { print -r -- "senzu: --cmd needs a value" >&2; return 2; }; cmd="$2";  shift 2 ;;
      # --ctx optionally takes a context NAME; a following flag (or nothing) means the active context
      --ctx) ctx=1; if [[ -n "${2:-}" && "$2" != -* ]]; then ctxtarget="$2"; shift 2; else shift; fi ;;
      -*) print -r -- "senzu: unknown option '$1'" >&2; return 2 ;;
      *) name="$1"; shift ;;
    esac
  done
  [[ -n "$name" ]] || { print -r -- "senzu: add <name> --cmd '...'" >&2; return 2; }
  _senzu_valid_tpl_name "$name" || { print -r -- "senzu: invalid template name '$name'" >&2; return 2; }
  [[ -n "$ctxtarget" ]] && { _senzu_valid_ctx "$ctxtarget" || { print -r -- "senzu: invalid context '$ctxtarget'" >&2; return 2; } }
  # desc is a single header line; the body is free to be as long as you like
  [[ "$desc" == *$'\n'* ]] && { print -r -- "senzu: --desc must be single-line" >&2; return 2; }
  if command -v -- "$name" >/dev/null 2>&1 && [[ "${functions[$name]-}" != *'senzu -- '* ]]; then
    print -r -- "senzu: '$name' shadows an existing command — bare '$name' will run this alias; use 'command $name' for the original" >&2
  fi
  local f dir
  if (( ctx )); then dir="$(_senzu_ctx_aliases_dir "$ctxtarget")"; mkdir -p "$dir"; f="$dir/$name"
  else f="$(_senzu_home)/templates.d/$name"; fi
  if [[ -n "$cmd" ]]; then
    _senzu_write_tpl "$f" "$desc" "$cmd"
    _senzu_lint "$cmd" "$name"
  else
    _senzu_compose "$f" "$desc" || return $?
  fi
  _senzu_register
}

_senzu_compose() {  # file desc — author a body in $EDITOR, install it only if usable
  local f="$1" desc="$2" tmp
  tmp="$(mktemp "${TMPDIR:-/tmp}/senzu-${f:t}-XXXXXX.zsh")" || { print -r -- "senzu: cannot create a scratch buffer" >&2; return 1; }
  if [[ -f "$f" ]]; then
    cat -- "$f" >"$tmp"          # existing alias: edit what is there, never clobber it blind
  else
    {
      print -r -- "# desc: $desc"
      print -r -- "# Runs in your CURRENT shell — cd and variables persist after it ends."
      print -r -- "# Args arrive as \$1 \$2 … \"\$@\".  Use 'return', never 'exit'."
      print -r -- ""
    } >"$tmp"
  fi
  if ! "${EDITOR:-nvim}" "$tmp"; then
    rm -f -- "$tmp"; print -r -- "senzu: editor exited non-zero — nothing written" >&2; return 1
  fi
  _senzu_parse "$tmp"
  local body="$_SP_BODY"
  [[ -z "$body" ]] && body="$_SP_CMD"
  if [[ -z "$body" ]]; then
    rm -f -- "$tmp"; print -r -- "senzu: empty body — no alias created" >&2; return 1
  fi
  if [[ -n "$_SP_CMD" && -z "$_SP_BODY" ]]; then
    _senzu_write_tpl "$f" "$_SP_DESC" "$_SP_CMD"   # legacy buffer -> new format
  else
    cat -- "$tmp" >"$f"                            # verbatim: keeps your comments and layout
  fi
  rm -f -- "$tmp"
  _senzu_lint "$body" "${f:t}"
}

_senzu_list() {  # [-a|--all] [--ctx <name>]
  local listall=0 target=""
  while [[ "${1:-}" == -* ]]; do
    case "$1" in
      -a|--all) listall=1; shift ;;
      --ctx) target="${2:-}"; shift 2
        _senzu_valid_ctx "$target" || { print -r -- "senzu: invalid context '$target'" >&2; return 2; }
        [[ -d "$(_senzu_home)/context/$target" ]] || { print -r -- "senzu: no context '$target'" >&2; return 2; }
        ;;
      *) print -r -- "senzu list: unknown flag '$1'" >&2; return 2 ;;
    esac
  done
  local listctx="${target:-$(_senzu_active)}"
  local dir="$(_senzu_ctx_aliases_dir "$listctx")"
  local scdir="$(_senzu_home)/armory/senzu_shortcuts"
  local gtpldir="$(_senzu_home)/templates.d"
  local -A pinned; local f
  for f in "$dir"/*(N.); do pinned[${f:t}]=1; done

  local has_sc=0 has_global=0
  { local sf; for sf in "$scdir"/*(N.); do has_sc=1; break; done; }
  (( listall )) && { local gf; for gf in "$gtpldir"/*(N.); do has_global=1; break; done; }

  local sections=$(( (has_sc > 0) + (has_global > 0) ))
  print -r -- "${C_HDR}aliases${C_RST}"
  if (( sections > 0 )); then
    _senzu_dump_aliases "$dir" | _senzu_tree -h "[$listctx]" -b "├── " -p "│   "
    if (( has_sc && has_global )); then
      _senzu_dump_aliases "$scdir" | _senzu_tree -h "[shortcuts]" -b "├── " -p "│   "
      {
        local af aname adesc
        for af in "$gtpldir"/*(N.); do
          aname="${af:t}"; adesc="$(_senzu_desc "$af")"
          [[ -n "${pinned[$aname]:-}" ]] && adesc="${adesc} ${C_WARN}(shadowed)${C_RST}"
          printf '%s\t%s\n' "$aname" "$adesc"
        done
      } | _senzu_tree -h "[global]" -b "└── " -p "    "
    elif (( has_sc )); then
      _senzu_dump_aliases "$scdir" | _senzu_tree -h "[shortcuts]" -b "└── " -p "    "
    else
      {
        local af aname adesc
        for af in "$gtpldir"/*(N.); do
          aname="${af:t}"; adesc="$(_senzu_desc "$af")"
          [[ -n "${pinned[$aname]:-}" ]] && adesc="${adesc} ${C_WARN}(shadowed)${C_RST}"
          printf '%s\t%s\n' "$aname" "$adesc"
        done
      } | _senzu_tree -h "[global]" -b "└── " -p "    "
    fi
  else
    _senzu_dump_aliases "$dir" | _senzu_tree -h "[$listctx]" -b "└── " -p "    "
  fi
}

_senzu_pick_list() {
  local h f name desc; h="$(_senzu_home)"
  for f in "$(_senzu_ctx_aliases_dir)"/*(N.); do
    name="$(_senzu_bare_name "${f:t}")"; desc="$(_senzu_desc "$f")"
    printf '%s\t%s\n' "$name" "$desc"
  done
  for f in "$h/armory/senzu_shortcuts/"*(N.); do
    name="$(_senzu_bare_name "${f:t}")"; desc="$(_senzu_desc "$f")"
    printf '%s\t%s\n' "$name" "$desc"
  done
  for f in "$h/templates.d/"*(N.); do
    name="$(_senzu_bare_name "${f:t}")"; desc="$(_senzu_desc "$f")"
    printf '%s\t%s\n' "$name" "$desc"
  done
}

_senzu_pick() {
  local sel
  if [[ -n "${SENZU_PICK+x}" ]]; then
    sel="$SENZU_PICK"
  elif ! command -v fzf >/dev/null 2>&1; then
    _senzu_list
    print -r -- "senzu: install fzf for an interactive picker" >&2
    return 0
  else
    sel="$(_senzu_pick_list | fzf --delimiter=$'\t' --with-nth=1,2 --nth=1 | cut -f1)"
  fi
  [[ -n "$sel" ]] || return 0
  senzu "$sel"
}

_senzu_remove() {  # name [--ctx [ctxname]]
  local ctx=0 name="" ctxtarget=""
  while (( $# )); do case "$1" in
    --ctx) ctx=1; if [[ -n "${2:-}" && "$2" != -* ]]; then ctxtarget="$2"; shift 2; else shift; fi ;;
    *) name="$1"; shift ;;
  esac; done
  _senzu_valid_tpl_name "$name" || { print -r -- "senzu: invalid template name '$name'" >&2; return 2; }
  [[ -n "$ctxtarget" ]] && { _senzu_valid_ctx "$ctxtarget" || { print -r -- "senzu: invalid context '$ctxtarget'" >&2; return 2; } }
  local f; (( ctx )) && f="$(_senzu_ctx_aliases_dir "$ctxtarget")/$name" || f="$(_senzu_home)/templates.d/$name"
  if [[ ! -f "$f" ]]; then _senzu_scope_miss "$name" "$ctx"; return 2; fi
  rm -f -- "$f"                     # exact path, never a pattern → v1's regex-delete bug cannot recur
  _senzu_register
}

_senzu_scope_miss() {  # name ctx(0/1) — print a "not found" error that points to the other scope
  local name="$1" ctx="$2"
  if (( ctx )); then
    [[ -f "$(_senzu_home)/templates.d/$name" ]] \
      && print -r -- "senzu: no context alias '$name' — a global '$name' exists; drop --ctx to target it" >&2 \
      || print -r -- "senzu: no alias '$name'" >&2
  else
    [[ -f "$(_senzu_ctx_aliases_dir)/$name" ]] \
      && print -r -- "senzu: no global alias '$name' — a context-pinned '$name' exists; use --ctx to target it" >&2 \
      || print -r -- "senzu: no alias '$name'" >&2
  fi
}

_senzu_run() {  # name args...
  local __srun_name="$1"; shift
  local __srun_bare; __srun_bare="$(_senzu_bare_name "$__srun_name")"
  _senzu_valid_tpl_name "$__srun_bare" || { print -r -- "senzu: unknown command or template '$__srun_name'" >&2; return 2; }
  local __srun_file; __srun_file="$(_senzu_alias_file "$__srun_name")" || { print -r -- "senzu: unknown command or template '$__srun_name'" >&2; return 2; }
  local __srun_ext; __srun_ext="$(_senzu_known_ext "${__srun_file:t}")"
  if [[ -n "$__srun_ext" ]]; then
    # non-zsh script — dispatch via interpreter
    case "$__srun_ext" in
      py)  python3 "$__srun_file" "$@" ;;
      rb)  ruby "$__srun_file" "$@" ;;
      pl)  perl "$__srun_file" "$@" ;;
      rc)  msfconsole -r "$__srun_file" "$@" ;;
      lua) lua "$__srun_file" "$@" ;;
      js)  node "$__srun_file" "$@" ;;
    esac
  else
    # zsh script — eval in current shell
    local __srun_cmd
    __srun_cmd="$(_senzu_cmd "$__srun_file")" || { [[ $? == 2 ]] || print -r -- "senzu: alias '$__srun_name' has no command" >&2; return 2; }
    eval "$__srun_cmd"
  fi
}

_senzu_edit() {  # name [--ctx [ctxname]]
  local ctx=0 name="" ctxtarget=""
  while (( $# )); do case "$1" in
    --ctx) ctx=1; if [[ -n "${2:-}" && "$2" != -* ]]; then ctxtarget="$2"; shift 2; else shift; fi ;;
    *) name="$1"; shift ;;
  esac; done
  _senzu_valid_tpl_name "$name" || { print -r -- "senzu: invalid template name '$name'" >&2; return 2; }
  [[ -n "$ctxtarget" ]] && { _senzu_valid_ctx "$ctxtarget" || { print -r -- "senzu: invalid context '$ctxtarget'" >&2; return 2; } }
  local f; (( ctx )) && f="$(_senzu_ctx_aliases_dir "$ctxtarget")/$name" || f="$(_senzu_home)/templates.d/$name"
  if [[ ! -f "$f" ]]; then _senzu_scope_miss "$name" "$ctx"; return 2; fi
  "${EDITOR:-nvim}" "$f" || return $?
  local body
  body="$(_senzu_cmd "$f")" && _senzu_lint "$body" "$name"
  _senzu_register
}

_senzu_global() {  # [--mask]
  local mask=0
  [[ "${1:-}" == --mask ]] && mask=1
  print -r -- "${C_HDR}global${C_RST}"
  _senzu_dump_vars "$(_senzu_base_file)" "$mask"  | _senzu_tree -h "vars"    -b "├── " -p "│   "
  _senzu_dump_aliases "$(_senzu_home)/templates.d" | _senzu_tree -h "aliases" -b "└── " -p "    "
}

_senzu_hgroup() { print -r -- ""; print -r -- "${C_HDR}$1${C_RST}"; }
_senzu_hrow() {  # cmd desc — command padded/green, description dim
  printf '  %s%-52s%s %s%s%s\n' "$C_CMD" "$1" "$C_RST" "$C_DIM" "$2" "$C_RST"
}
_senzu_help() {
  print -r -- "${C_HDR}senzu${C_RST} — alias & context engine"
  _senzu_hgroup "ALIASES"
  _senzu_hrow "<name> [args]  ·  senzu <name>"          "run an alias (context-pinned overrides global)"
  _senzu_hrow "senzu"                                   "fzf picker over aliases"
  _senzu_hrow "senzu add <name> [--desc D] [--cmd 'C'] [--ctx [context]]" "add alias — GLOBAL by default; --ctx pins to active context, --ctx <name> to that one; no --cmd opens \$EDITOR"
  _senzu_hrow "senzu edit|remove <name> [--ctx [context]]" "edit in \$EDITOR / delete (--ctx targets the pinned copy)"
  _senzu_hrow "senzu list [-a|--all] [--ctx <name>]"    "this context's aliases (-a includes global; --ctx peeks another)"
  _senzu_hgroup "VARIABLES"
  _senzu_hrow "senzu set <k> <v|-e>"                     "set a variable (-e opens editor for multi-line)"
  _senzu_hrow "senzu setg <k> <v|-e>"                    "set a GLOBAL variable (-e opens editor)"
  _senzu_hrow "senzu get [-a|--all] [--ctx <name>] [k]"  "no key: list vars (-a includes global); with key: read one"
  _senzu_hrow "senzu unset <k>"                         "remove a variable from the active context"
  _senzu_hrow "senzu unsetg <k>"                        "remove a GLOBAL variable"
  _senzu_hgroup "CONTEXTS"
  _senzu_hrow "senzu ctx <ls|use|new|wipe|rename> [args]" "switch / manage / rename contexts"
  _senzu_hrow "senzu ctx new <name> --from <pack>"       "create context bootstrapped from a pack"
  _senzu_hrow "senzu ctx show [<name>] [--mask] [-a]"    "context vars + aliases + notes (-a includes global)"
  _senzu_hrow "senzu global [--mask]"                    "global vars + aliases"
  _senzu_hgroup "ARMORY (template packs)"
  _senzu_hrow "senzu armory"                             "list packs and their scripts"
  _senzu_hrow "senzu armory add <pack> [<path>]"         "create empty pack, or import from dir"
  _senzu_hrow "senzu armory <pack> <name>"               "open script in \$EDITOR (creates if new)"
  _senzu_hrow "senzu armory load <pack> [--ctx <name>]"   "copy scripts to context + run _setup"
  _senzu_hrow "senzu armory unload <pack> [--ctx <name>]" "remove pack's scripts from context"
  _senzu_hrow "senzu armory rm <pack> [name]"            "remove pack or script"
  _senzu_hrow "senzu help"                              "this help"
}

senzu() {
  _senzu_init_dirs
  _senzu_colors
  local __senzu_cmd="${1:-}"; (( $# )) && shift
  case "$__senzu_cmd" in
    --) local __n="${1:-}"; (( $# )) && shift; _senzu_run "$__n" "$@" ;;
    "")
      _senzu_pick ;;
    help|-h|--help)
      _senzu_help
      return 0 ;;
    set)   _senzu_set "$@" ;;
    setg)  _senzu_setg "$@" ;;
    get)   _senzu_get "$@" ;;
    unset) _senzu_unset "$@" ;;
    unsetg) _senzu_unsetg "$@" ;;
    ctx)    _senzu_ctx "$@" ;;
    add)    _senzu_add "$@" ;;
    list)    _senzu_list "$@" ;;
    global)  _senzu_global "$@" ;;
    armory)  _senzu_armory "$@" ;;
    remove)  _senzu_remove "$@" ;;
    edit)   _senzu_edit "$@" ;;
    *)
      _senzu_run "$__senzu_cmd" "$@" ;;
  esac
}

_senzu_note_comp() {
  local home="${SENZU_HOME:-${XDG_CONFIG_HOME:-$HOME/.config}/senzu}"
  local ctx=default
  [[ -r "$home/context/active" ]] && read -r ctx <"$home/context/active"
  local notesdir="$home/context/$ctx/notes"
  local -a subnotes; [[ -d "$notesdir" ]] && subnotes=("${(@f)$(ls -- "$notesdir" 2>/dev/null | sed 's/\.md$//')}")

  if [[ "$words[2]" == --ctx ]]; then
    if (( CURRENT == 3 )); then
      local -a ctxnames; ctxnames=("${(@f)$( for d in "$home/context"/*(N/); do [[ "${d:t}" != _base ]] && print -r -- "${d:t}"; done )}")
      compadd -- $ctxnames
    elif (( CURRENT == 4 )); then
      local peekctx="$words[3]"
      local peekdir="$home/context/$peekctx/notes"
      local -a peeksubs; [[ -d "$peekdir" ]] && peeksubs=("${(@f)$(ls -- "$peekdir" 2>/dev/null | sed 's/\.md$//')}")
      compadd -- $peeksubs -l -h -g
    fi
    return
  fi
  if (( CURRENT == 2 )); then
    _alternative \
      'subnotes:sub-note:(($subnotes))' \
      'flags:flag:((
        -h\:help
        -e\:edit\ default\ note
        -c\:clear\ default\ note
        -l\:list\ sub-notes
        -n\:create\ sub-note
        -g\:grep\ across\ all\ contexts
        --ctx\:peek\ another\ context
      ))'
  elif (( CURRENT == 3 )); then
    case "$words[2]" in
      -n|-g) ;;  # free-text arg, no completion
      *)
        { [[ -f "$notesdir/$words[2]" ]] || [[ -f "$notesdir/$words[2].md" ]] } && compadd -- -e -c -d -r
        ;;
    esac
  fi
}

autoload -Uz add-zsh-hook
add-zsh-hook precmd _senzu_precmd
_senzu_load        # populate the shell at source time

# Register zsh completion (guarded: only if compdef is available, i.e. compinit has run)
(( ${+functions[compdef]} )) && compdef _senzu_comp senzu 2>/dev/null
(( ${+functions[compdef]} )) && compdef _senzu_note_comp note 2>/dev/null

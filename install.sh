#!/usr/bin/env bash
# senzu installer — copies the engine into the XDG data dir and points ~/.zshrc
# at it. After this runs the source checkout is disposable: clone, install, rm.
#
#   git clone <repo> /tmp/senzu && /tmp/senzu/install.sh && rm -rf /tmp/senzu
#
# Ships the default aliases (show / list / use / note / copy). They are part of
# the tool, not your data, so every install refreshes them to this checkout's
# versions. Aliases YOU created (any other name) are never touched.
# --no-defaults skips the refresh.
#
# senzu is SOURCED, never executed — it defines shell functions and sets vars in
# your live shell — so it belongs in $XDG_DATA_HOME, not in a PATH bin dir.
set -euo pipefail

no_defaults=0
[[ "${1:-}" == --no-defaults ]] && no_defaults=1

readonly RC_FILE="$HOME/.zshrc"
readonly ENGINE="senzu.zsh"
# [SEC] literal, unexpanded — the rc stays valid across boxes with different
# $HOME / XDG settings instead of baking in one machine's absolute path
readonly RC_LINE='source "${XDG_DATA_HOME:-$HOME/.local/share}/senzu/senzu.zsh"'

src_dir="$(cd "$(dirname "$0")" && pwd)"
data_home="${XDG_DATA_HOME:-$HOME/.local/share}"
dest_dir="$data_home/senzu"
conf_dir="${XDG_CONFIG_HOME:-$HOME/.config}/senzu"

die() { printf 'senzu: %s\n' "$*" >&2; exit 1; }

# ── preflight ────────────────────────────────────────────────────────────────
[[ -f "$src_dir/$ENGINE" ]] || die "no $ENGINE next to install.sh (run it from the checkout)"
[[ "$src_dir" != "$dest_dir" ]] || die "already running from the install target ($dest_dir) — nothing to do"

# ── engine ───────────────────────────────────────────────────────────────────
mkdir -p "$dest_dir"
# [SEC] the installer touches config in two bounded ways only: it mkdir -p's the
# skeleton, and it refreshes the SHIPPED default aliases (tool files, listed in
# defaults/) to this checkout's versions. It never creates, edits, or deletes an
# alias you authored, a context, vars, or notes — an upgrade must not touch
# engagement data.
mkdir -p "$conf_dir/templates.d" "$conf_dir/context" "$conf_dir/armory"

cp "$src_dir/$ENGINE" "$dest_dir/$ENGINE"
# [SEC] 0644, no exec bit — a sourced file has no business being executable;
# an exec bit invites running it in a subshell where it silently does nothing
chmod 0644 "$dest_dir/$ENGINE"

# ── default aliases ──────────────────────────────────────────────────────────
# Convenience wrappers around `senzu ctx …`. These are shipped WITH the tool, so
# every install refreshes them to this checkout's versions — that is how a
# default that gained a feature (e.g. note's sub-notes) reaches an existing
# install. Only the names in defaults/ are refreshed; an alias you authored under
# any other name is never touched. Customise a default by copying it to a new
# name, not by editing it in place. `--no-defaults` skips the refresh.
install_defaults() {
  local src="$src_dir/defaults" f name n=0
  [[ -d "$src" ]] || return 0
  for f in "$src"/*; do
    [[ -f "$f" ]] || continue
    name="$(basename "$f")"
    cp "$f" "$conf_dir/templates.d/$name"
    chmod 0644 "$conf_dir/templates.d/$name"
    n=$((n + 1))
  done
  echo "senzu: default aliases -> $n refreshed to latest (aliases you authored are untouched)"
}

if (( no_defaults )); then
  echo "senzu: default aliases -> skipped (--no-defaults)"
else
  install_defaults
fi

# ── armory packs ────────────────────────────────────────────────────────────
# Same refresh policy as default aliases: shipped packs are updated to this
# checkout's versions. Only pack directories that exist in the checkout are
# touched; packs the user created by hand are never modified.
install_armory() {
  local armory_src="$src_dir/armory" pack packname f name n=0
  [[ -d "$armory_src" ]] || return 0
  for pack in "$armory_src"/*/; do
    [[ -d "$pack" ]] || continue
    packname="$(basename "$pack")"
    mkdir -p "$conf_dir/armory/$packname"
    for f in "$pack"*; do
      [[ -f "$f" ]] || continue
      name="$(basename "$f")"
      cp "$f" "$conf_dir/armory/$packname/$name"
      chmod 0644 "$conf_dir/armory/$packname/$name"
      n=$((n + 1))
    done
  done
  echo "senzu: armory packs -> $n scripts refreshed across $(ls -d "$armory_src"/*/ 2>/dev/null | wc -l | tr -d ' ') packs"
}

install_armory

# ── rc reconciliation ────────────────────────────────────────────────────────
install_rc_line() {
  if [[ -f "$RC_FILE" ]] && grep -qxF "$RC_LINE" "$RC_FILE"; then
    echo "senzu: $RC_FILE already correct"
    return 0
  fi

  if [[ ! -f "$RC_FILE" ]]; then
    printf '\n# senzu\n%s\n' "$RC_LINE" >> "$RC_FILE"
    echo "senzu: created $RC_FILE with source line"
    return 0
  fi

  # [SEC] timestamped backup BEFORE any write — ~/.zshrc executes on every
  # login shell; a botched rewrite is a broken shell, so keep a way back
  local backup="$RC_FILE.senzu.bak-$(date +%Y%m%d-%H%M%S)"
  cp "$RC_FILE" "$backup"

  local tmp
  tmp="$(mktemp "${TMPDIR:-/tmp}/senzu-zshrc.XXXXXX")"
  # [SEC] never sed -i in place — build the new rc in a temp file, validate it,
  # and only then move it over; a mid-write failure can't truncate the original
  SENZU_RC_LINE="$RC_LINE" awk '
    # an active source line for senzu: rewrite the first, drop any duplicates
    /senzu\.zsh/ && /^[[:space:]]*(source|\.)[[:space:]]/ {
      if (!seen++) print ENVIRON["SENZU_RC_LINE"]
      next
    }
    { print }
    END { if (!seen) printf "\n# senzu\n%s\n", ENVIRON["SENZU_RC_LINE"] }
  ' "$RC_FILE" > "$tmp"

  # ── validate before committing ─────────────────────────────────────────────
  [[ -s "$tmp" ]] || { rm -f "$tmp"; die "rewrite produced an empty rc — original untouched, backup at $backup"; }
  grep -qxF "$RC_LINE" "$tmp" || { rm -f "$tmp"; die "rewrite lost the source line — original untouched, backup at $backup"; }
  if command -v zsh >/dev/null 2>&1; then
    # [SEC] syntax-check the result — this file runs at every shell start, so a
    # parse error here locks you out of a working prompt
    zsh -n "$tmp" 2>/dev/null || { rm -f "$tmp"; die "rewrite failed zsh syntax check — original untouched, backup at $backup"; }
  fi

  cat "$tmp" > "$RC_FILE"
  rm -f "$tmp"
  echo "senzu: updated source line in $RC_FILE (backup: $backup)"
}

install_rc_line

# ── p10k prompt segment ─────────────────────────────────────────────────────
# Adds the senzu context indicator to the p10k right prompt. Idempotent — if
# already present, skips. If .p10k.zsh doesn't exist, skips with a note.
install_p10k_segment() {
  local p10k_file="$HOME/.p10k.zsh"
  [[ -f "$p10k_file" ]] || { echo "senzu: p10k     -> skipped (no ~/.p10k.zsh)"; return 0; }

  if grep -q 'prompt_senzu' "$p10k_file"; then
    echo "senzu: p10k     -> segment already present"
    return 0
  fi

  local backup="$p10k_file.senzu.bak-$(date +%Y%m%d-%H%M%S)"
  cp "$p10k_file" "$backup"

  local tmp
  tmp="$(mktemp "${TMPDIR:-/tmp}/senzu-p10k.XXXXXX")"
  cp "$p10k_file" "$tmp"

  # write the segment block to a separate temp file (avoids escaping hell)
  local block
  block="$(mktemp "${TMPDIR:-/tmp}/senzu-block.XXXXXX")"
  cat > "$block" << 'SENZU_BLOCK'
  # ── senzu context segment ───────────────────────────────────────────────────
  typeset -g POWERLEVEL9K_SENZU_FOREGROUND=131
  typeset -g POWERLEVEL9K_SENZU_VISUAL_IDENTIFIER_EXPANSION='仙'
  function prompt_senzu() {
    local ctx
    ctx="$(<"${XDG_CONFIG_HOME:-$HOME/.config}/senzu/context/active" 2>/dev/null)" || return
    [[ -n "$ctx" ]] || return
    p10k segment -f 131 -i '仙' -t "$ctx"
  }
  function instant_prompt_senzu() {
    prompt_senzu
  }

SENZU_BLOCK

  # inject block before prompt_example
  sed -i "/^[[:space:]]*#.*Example of a user-defined prompt segment/e cat $block" "$tmp"
  rm -f "$block"

  # add senzu to right prompt elements after time
  if ! grep -q 'senzu.*# active senzu' "$tmp"; then
    sed -i '/^[[:space:]]*time[[:space:]]*#.*current time/a\    senzu                   # active senzu context' "$tmp"
  fi

  [[ -s "$tmp" ]] || { rm -f "$tmp"; echo "senzu: p10k     -> FAILED (empty output, backup: $backup)" >&2; return 1; }
  if command -v zsh >/dev/null 2>&1; then
    zsh -n "$tmp" 2>/dev/null || { rm -f "$tmp"; echo "senzu: p10k     -> FAILED syntax check (backup: $backup)" >&2; return 1; }
  fi

  cat "$tmp" > "$p10k_file"
  rm -f "$tmp"
  echo "senzu: p10k     -> 仙 segment added (backup: $backup)"
}

install_p10k_segment

cat <<EOF
senzu: engine  -> $dest_dir/$ENGINE
senzu: config  -> $conf_dir (nothing you wrote was changed)
senzu: this checkout ($src_dir) is now disposable — safe to delete.
senzu: run 'source $RC_FILE' or open a new terminal.
EOF

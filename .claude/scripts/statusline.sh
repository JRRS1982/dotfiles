#!/usr/bin/env bash
# Claude Code status line.
#   Line 1: 📁 project · branch · model · effort (when supported)
#   Line 2: context usage (% + tokens, colour-coded) · 5-hour + 7-day allowance left (%), each with its reset time
# Reads session JSON from stdin. Field reference:
#   https://code.claude.com/docs/en/statusline
set -o pipefail

input=$(cat)
jqr() { jq -r "$1" <<<"$input"; }

# --- colours ---------------------------------------------------------------
esc=$'\e'
RESET="${esc}[0m"; DIM="${esc}[2m"; BOLD="${esc}[1m"
CYAN="${esc}[36m"; MAGENTA="${esc}[35m"
GREEN="${esc}[32m"; YELLOW="${esc}[33m"; RED="${esc}[31m"
SEP="${DIM}·${RESET}"

# --- helpers ---------------------------------------------------------------
fmt_k() { # integer tokens -> "56k" / "1.0M"
  local n=${1:-0}
  if [ "$n" -ge 1000000 ]; then awk "BEGIN{printf \"%.1fM\", $n/1000000}"
  else awk "BEGIN{printf \"%dk\", $n/1000}"; fi
}

# --- line 1: project · branch · model --------------------------------------
project_dir=$(jqr '.workspace.project_dir // .cwd // ""')
project=${project_dir##*/}; project=${project:-?}
model=$(jqr '.model.display_name // "?"')

branch=$(git -C "$project_dir" rev-parse --abbrev-ref HEAD 2>/dev/null)
[ -z "$branch" ] && branch="—"

# effort.level is absent when the model doesn't support the reasoning param
effort=$(jqr '.effort.level // empty')
effort_seg=""
[ -n "$effort" ] && effort_seg=" $SEP ${DIM}effort:${RESET}${effort}"

printf '%s📁 %s %s %s⎇ %s%s %s %s%s%s%s\n' \
  "$DIM" "$BOLD$project$RESET" \
  "$SEP" "$CYAN" "$branch" "$RESET" \
  "$SEP" "$MAGENTA" "$model" "$RESET" "$effort_seg"

# --- line 2: context usage · allowance left + reset ------------------------
pct=$(jqr '.context_window.used_percentage // 0' | cut -d. -f1)
used=$(jqr '.context_window.total_input_tokens // 0')
size=$(jqr '.context_window.context_window_size // 200000')

if   [ "$pct" -ge 80 ]; then cc=$RED
elif [ "$pct" -ge 50 ]; then cc=$YELLOW
else cc=$GREEN
fi
ctx=$(printf '%sctx %s%s%s%% (%s/%s)%s' "$DIM" "$RESET" "$cc" "$pct" "$(fmt_k "$used")" "$(fmt_k "$size")" "$RESET")

left_colour() { # % left -> colour code
  if   [ "$1" -le 20 ]; then printf '%s' "$RED"
  elif [ "$1" -le 50 ]; then printf '%s' "$YELLOW"
  else printf '%s' "$GREEN"
  fi
}

fmt_epoch() { # epoch, date format -> local time (GNU date, BSD fallback)
  date -d "@$1" +"$2" 2>/dev/null || date -r "$1" +"$2" 2>/dev/null
}

allowance_seg() { # label, jq path to window, reset format -> " · label N% left (reset)" (empty if absent)
  local used left resets_at reset_seg=""
  used=$(jqr "$2.used_percentage // empty" | cut -d. -f1)
  [ -z "$used" ] && return
  left=$((100 - used))
  resets_at=$(jqr "$2.resets_at // empty")
  [ -n "$resets_at" ] && reset_seg=" ${DIM}↻ $(fmt_epoch "$resets_at" "$3")${RESET}"
  printf ' %s %s%s %s%s%s%% left%s%s' "$SEP" "$DIM" "$1" "$RESET" "$(left_colour "$left")" "$left" "$RESET" "$reset_seg"
}

seg_5h=$(allowance_seg "5h" '.rate_limits.five_hour' '%-l:%M%P')
seg_7d=$(allowance_seg "7d" '.rate_limits.seven_day' '%a %-l:%M%P')

printf '%s%s%s\n' "$ctx" "$seg_5h" "$seg_7d"

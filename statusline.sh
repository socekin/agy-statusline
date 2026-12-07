#!/bin/bash
# Minimal status line for Google Antigravity CLI (agy).
# Visual design inspired by nilbuild/claude-statusline.
# Data source: official agy statusLine JSON payload via stdin (+ local git fallback).
# Zero network calls, zero credential access, zero process inspection.

set -f

# ── Configuration (override via environment variables if desired) ──
THEME="${AGY_STATUSLINE_THEME:-dark}"          # dark | light
QUOTA_MODE="${AGY_STATUSLINE_MODE:-used}"      # used | remaining
BAR_WIDTH="${AGY_STATUSLINE_BAR_WIDTH:-10}"    # dot count per quota bar
GAP_LINE="${AGY_STATUSLINE_GAP_LINE:-0}"       # 0 = compact, 1 = blank line before quotas

input=$(cat)

if [ -z "$input" ]; then
    printf "Antigravity"
    exit 0
fi

if ! command -v jq >/dev/null 2>&1; then
    printf "Antigravity (install jq)"
    exit 0
fi

# ── Colors (24-bit Truecolor) ───────────────────────────
if [ "$THEME" = "light" ]; then
    blue=$'\033[38;2;0;102;204m'
    orange=$'\033[38;2;204;102;0m'
    green=$'\033[38;2;0;135;60m'
    cyan=$'\033[38;2;20;120;135m'
    red=$'\033[38;2;210;45;45m'
    yellow=$'\033[38;2;175;135;0m'
    white=$'\033[38;2;65;65;65m'
    magenta=$'\033[38;2;130;75;210m'
else
    blue=$'\033[38;2;0;153;255m'
    orange=$'\033[38;2;255;176;85m'
    green=$'\033[38;2;0;175;80m'
    cyan=$'\033[38;2;86;182;194m'
    red=$'\033[38;2;255;85;85m'
    yellow=$'\033[38;2;230;200;0m'
    white=$'\033[38;2;220;220;220m'
    magenta=$'\033[38;2;180;140;255m'
fi
dim=$'\033[2m'
reset=$'\033[0m'

sep=" ${dim}│${reset} "

# ── Helpers ─────────────────────────────────────────────
color_for_used_pct() {
    local pct=$1
    if [ "$pct" -ge 90 ]; then printf "%s" "$red"
    elif [ "$pct" -ge 80 ]; then printf "%s" "$orange"
    elif [ "$pct" -ge 50 ]; then printf "%s" "$yellow"
    else printf "%s" "$green"
    fi
}

build_bar() {
    local display_pct=$1
    local severity_pct=$2
    local width=$3

    [ "$display_pct" -lt 0 ] 2>/dev/null && display_pct=0
    [ "$display_pct" -gt 100 ] 2>/dev/null && display_pct=100

    local filled=$(( (display_pct * width + 50) / 100 ))
    [ "$filled" -lt 0 ] && filled=0
    [ "$filled" -gt "$width" ] && filled=$width
    local empty=$(( width - filled ))

    local bar_color
    bar_color=$(color_for_used_pct "$severity_pct")

    local filled_str="" empty_str="" i
    for ((i = 0; i < filled; i++)); do filled_str+="●"; done
    for ((i = 0; i < empty; i++)); do empty_str+="○"; done

    printf "%s" "${bar_color}${filled_str}${dim}${empty_str}${reset}"
}

iso_to_epoch() {
    local iso_str="$1"
    [ -z "$iso_str" ] && return 1

    # Strip fractional seconds and trailing timezone offset
    local stripped="${iso_str%%.*}"
    stripped="${stripped%%Z}"
    stripped="${stripped%%+*}"
    stripped="${stripped%%-[0-9][0-9]:[0-9][0-9]}"

    local epoch=""
    if [[ "$iso_str" == *"Z"* ]] || [[ "$iso_str" == *"+00:00"* ]] || [[ "$iso_str" == *"-00:00"* ]]; then
        epoch=$(LC_ALL=C TZ=UTC date -j -f "%Y-%m-%dT%H:%M:%S" "$stripped" +%s 2>/dev/null)
        [ -z "$epoch" ] && epoch=$(LC_ALL=C date -d "$iso_str" +%s 2>/dev/null)
    else
        epoch=$(LC_ALL=C date -d "$iso_str" +%s 2>/dev/null)
        [ -z "$epoch" ] && epoch=$(LC_ALL=C date -j -f "%Y-%m-%dT%H:%M:%S" "$stripped" +%s 2>/dev/null)
    fi

    [ -n "$epoch" ] && printf "%s" "$epoch" && return 0
    return 1
}

resolve_reset_epoch() {
    local reset_iso="$1"
    local reset_secs="$2"
    local epoch=""

    if [ -n "$reset_iso" ]; then
        epoch=$(iso_to_epoch "$reset_iso")
    fi
    if [ -z "$epoch" ] && [ -n "$reset_secs" ]; then
        local secs_int="${reset_secs%%.*}"
        if [ -n "$secs_int" ] && [ "$secs_int" -gt 0 ] 2>/dev/null; then
            epoch=$(( $(date +%s) + secs_int ))
        fi
    fi

    printf "%s" "$epoch"
}

format_epoch_time() {
    local epoch=$1
    local style=$2
    [ -z "$epoch" ] || [ "$epoch" = "0" ] && return

    local result=""
    case "$style" in
        time)
            result=$(LC_ALL=C date -j -r "$epoch" +"%l:%M%p" 2>/dev/null)
            [ -z "$result" ] && result=$(LC_ALL=C date -d "@$epoch" +"%l:%M%P" 2>/dev/null)
            result=$(printf "%s" "$result" | sed 's/^ *//; s/\.//g' | tr '[:upper:]' '[:lower:]')
            ;;
        datetime)
            result=$(LC_ALL=C date -j -r "$epoch" +"%b %-d, %l:%M%p" 2>/dev/null)
            [ -z "$result" ] && result=$(LC_ALL=C date -d "@$epoch" +"%b %-d, %l:%M%P" 2>/dev/null)
            result=$(printf "%s" "$result" | sed 's/  */ /g; s/^ *//; s/\.//g' | tr '[:upper:]' '[:lower:]')
            ;;
    esac
    printf "%s" "$result"
}

# ── Parse official stdin JSON in a single jq pass ───────
parsed=$(printf "%s" "$input" | jq -r '
  def clean: tostring | gsub("[\r\n]+"; " ");

  def active_quotas:
    (.quota // {})
    | to_entries
    | map(select(
        (.value | type == "object")
        and ((.value.disabled // false) != true)
        and (.value.remaining_fraction != null)
        and (.value.remaining_fraction | type == "number")
      ));

  def pick_first(pred):
    (map(select(pred)) | .[0]) // null;

  def family:
    ((.model.id // .model.display_name // "") | ascii_downcase) as $m
    | if ($m | test("argon")) then "argon"
      elif ($m | test("claude|opus|sonnet|haiku|gpt|\\bo[134]\\b")) then "3p"
      else "gemini"
      end;

  (.model.display_name // .model.id // "Antigravity") as $raw_model
  | (.model.effort // "") as $raw_effort
  | (
      if (.context_window.used_percentage != null) then
        (.context_window.used_percentage | tonumber)
      elif ((.context_window.context_window_size // 0) > 0) then
        (((.context_window.current_usage.input_tokens // 0)
          + (.context_window.current_usage.cache_creation_input_tokens // 0)
          + (.context_window.current_usage.cache_read_input_tokens // 0))
          * 100 / .context_window.context_window_size)
      else 0
      end
    ) as $ctx_pct
  | (.workspace.current_dir // .cwd // "") as $cwd
  | (.vcs.branch // "") as $vcs_branch
  | (if .vcs.dirty == true then "true" else "" end) as $vcs_dirty
  | active_quotas as $qs
  | family as $fam
  | (
      if $fam == "argon" then
        ($qs | pick_first(.key | ascii_downcase | test("argon") and test("5h|hour|short")))
      elif $fam == "3p" then
        ($qs | pick_first(.key == "3p-5h"))
        // ($qs | pick_first(.key | ascii_downcase | test("(3p|claude|gpt|anthropic|openai).*(5h|hour|short)")))
      else
        ($qs | pick_first(.key == "gemini-5h"))
        // ($qs | pick_first(.key | ascii_downcase | test("gemini.*(5h|hour|short)") and (test("argon") | not)))
      end
    ) as $fam_5h
  | (
      if $fam == "argon" then
        ($qs | pick_first(.key | ascii_downcase | test("argon") and test("week|7d")))
        // ($qs | pick_first(.key | ascii_downcase | test("argon")))
      elif $fam == "3p" then
        ($qs | pick_first(.key == "3p-weekly"))
        // ($qs | pick_first(.key | ascii_downcase | test("(3p|claude|gpt|anthropic|openai).*(week|7d)")))
      else
        ($qs | pick_first(.key == "gemini-weekly"))
        // ($qs | pick_first(.key | ascii_downcase | test("gemini.*(week|7d)") and (test("argon") | not)))
      end
    ) as $fam_wk
  | (
      if ($fam_5h != null or $fam_wk != null) then
        { cur: $fam_5h, wk: $fam_wk }
      else
        {
          cur: ($qs | pick_first(.key | ascii_downcase | test("5h|hour|current|daily|session"))),
          wk:  ($qs | pick_first(.key | ascii_downcase | test("week|7d")))
        }
      end
    ) as $picked
  | (
      if ($picked.cur == null and $picked.wk == null and ($qs | length) > 0) then
        { cur: $qs[0], wk: ($qs[1] // null) }
      else
        $picked
      end
    ) as $final
  | [
      ($raw_model | clean),
      ($raw_effort | ascii_downcase | clean),
      ($ctx_pct | tostring),
      ($cwd | clean),
      ($vcs_branch | clean),
      $vcs_dirty,
      (if $final.cur != null then ($final.cur.value.remaining_fraction | tostring) else "" end),
      (if $final.cur != null then (($final.cur.value.reset_time // "") | clean) else "" end),
      (if $final.cur != null then (($final.cur.value.reset_in_seconds // "") | tostring) else "" end),
      (if $final.wk != null then ($final.wk.value.remaining_fraction | tostring) else "" end),
      (if $final.wk != null then (($final.wk.value.reset_time // "") | clean) else "" end),
      (if $final.wk != null then (($final.wk.value.reset_in_seconds // "") | tostring) else "" end)
    ]
  | .[]
' 2>/dev/null)

if [ -z "$parsed" ]; then
    printf "Antigravity"
    exit 0
fi

{
    IFS= read -r model_name
    IFS= read -r effort
    IFS= read -r raw_ctx_pct
    IFS= read -r cwd
    IFS= read -r git_branch
    IFS= read -r vcs_dirty
    IFS= read -r cur_rem_frac
    IFS= read -r cur_reset_iso
    IFS= read -r cur_reset_secs
    IFS= read -r wk_rem_frac
    IFS= read -r wk_reset_iso
    IFS= read -r wk_reset_secs
} <<EOF
$parsed
EOF

# ── Normalize Model & Effort (avoid duplicating "(XHigh)" in model name) ──
case "$model_name" in
    *" (Low)"|*" (low)")
        model_name="${model_name% (*)}"
        [ -z "$effort" ] && effort="low"
        ;;
    *" (Medium)"|*" (medium)")
        model_name="${model_name% (*)}"
        [ -z "$effort" ] && effort="medium"
        ;;
    *" (High)"|*" (high)")
        model_name="${model_name% (*)}"
        [ -z "$effort" ] && effort="high"
        ;;
    *" (XHigh)"|*" (xhigh)")
        model_name="${model_name% (*)}"
        [ -z "$effort" ] && effort="xhigh"
        ;;
    *" (Max)"|*" (max)")
        model_name="${model_name% (*)}"
        [ -z "$effort" ] && effort="max"
        ;;
esac

# ── Context % ───────────────────────────────────────────
ctx_pct=$(LC_ALL=C awk -v v="${raw_ctx_pct:-0}" 'BEGIN { printf "%.0f", v + 0 }')
[ "$ctx_pct" -lt 0 ] 2>/dev/null && ctx_pct=0
[ "$ctx_pct" -gt 100 ] 2>/dev/null && ctx_pct=100
ctx_color=$(color_for_used_pct "$ctx_pct")

# ── Directory & Git Status ──────────────────────────────
[ -z "$cwd" ] && cwd=$(pwd)
dirname=$(basename "$cwd")
[ -z "$dirname" ] && dirname="/"

git_dirty=""
if [ "$vcs_dirty" = "true" ]; then
    git_dirty="*"
fi

if [ -z "$git_branch" ] && [ -d "$cwd" ] && command -v git >/dev/null 2>&1; then
    if git -C "$cwd" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        git_branch=$(git -C "$cwd" symbolic-ref --short HEAD 2>/dev/null \
            || git -C "$cwd" rev-parse --short HEAD 2>/dev/null)
        if [ -n "$(git -C "$cwd" --no-optional-locks status --porcelain 2>/dev/null)" ]; then
            git_dirty="*"
        fi
    fi
fi

# ── LINE 1: Model │ Context % │ Directory (branch*) │ Effort ──
line1="${blue}${model_name}${reset}"
line1+="${sep}✍️ ${ctx_color}${ctx_pct}%${reset}"
line1+="${sep}${cyan}${dirname}${reset}"
if [ -n "$git_branch" ]; then
    line1+=" ${green}(${git_branch}${red}${git_dirty}${green})${reset}"
fi
if [ -n "$effort" ]; then
    line1+="${sep}"
    case "$effort" in
        max|xhigh|high) line1+="${magenta}● ${effort}${reset}" ;;
        medium)         line1+="${dim}◑ ${effort}${reset}" ;;
        low)            line1+="${dim}◔ ${effort}${reset}" ;;
        *)              line1+="${dim}◑ ${effort}${reset}" ;;
    esac
fi

# ── Quota Lines (purely from official stdin .quota) ─────
render_quota_row() {
    local label="$1"
    local rem_frac="$2"
    local reset_iso="$3"
    local reset_secs="$4"
    local default_style="$5"

    local rem_pct used_pct display_pct
    rem_pct=$(LC_ALL=C awk -v f="$rem_frac" 'BEGIN {
        v = f * 100;
        if (v < 0) v = 0;
        if (v > 100) v = 100;
        printf "%.0f", v
    }')
    used_pct=$(( 100 - rem_pct ))

    if [ "$QUOTA_MODE" = "remaining" ]; then
        display_pct="$rem_pct"
    else
        display_pct="$used_pct"
    fi

    local bar pct_color pct_fmt reset_epoch reset_str style now_epoch
    bar=$(build_bar "$display_pct" "$used_pct" "$BAR_WIDTH")
    pct_color=$(color_for_used_pct "$used_pct")
    pct_fmt=$(printf "%3d" "$display_pct")

    reset_epoch=$(resolve_reset_epoch "$reset_iso" "$reset_secs")
    reset_str=""
    if [ -n "$reset_epoch" ]; then
        style="$default_style"
        now_epoch=$(date +%s)
        if [ "$style" = "time" ] && [ $(( reset_epoch - now_epoch )) -ge 86400 ]; then
            style="datetime"
        fi
        reset_str=$(format_epoch_time "$reset_epoch" "$style")
    fi

    local padded_label
    padded_label=$(printf "%-8s" "$label")

    local row="${white}${padded_label}${reset} ${bar} ${pct_color}${pct_fmt}%${reset}"
    [ -n "$reset_str" ] && row+="  ${dim}⟳${reset} ${white}${reset_str}${reset}"
    printf "%s" "$row"
}

rate_lines=""
if [ -n "$cur_rem_frac" ]; then
    rate_lines=$(render_quota_row "current" "$cur_rem_frac" "$cur_reset_iso" "$cur_reset_secs" "time")
fi

if [ -n "$wk_rem_frac" ]; then
    wk_row=$(render_quota_row "weekly" "$wk_rem_frac" "$wk_reset_iso" "$wk_reset_secs" "datetime")
    if [ -n "$rate_lines" ]; then
        rate_lines+=$'\n'"${wk_row}"
    else
        rate_lines="${wk_row}"
    fi
fi

# ── Output ──────────────────────────────────────────────
printf "%s" "$line1"
if [ -n "$rate_lines" ]; then
    if [ "$GAP_LINE" = "1" ]; then
        printf "\n\n%s" "$rate_lines"
    else
        printf "\n%s" "$rate_lines"
    fi
fi

exit 0

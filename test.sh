#!/bin/bash
# Automated tests for statusline.sh and install.sh.

set -euo pipefail

ROOT_DIR=$(cd "$(dirname "$0")" && pwd)
SCRIPT="${ROOT_DIR}/statusline.sh"
INSTALLER="${ROOT_DIR}/install.sh"

PASS=0
FAIL=0

strip_ansi() {
    sed $'s/\033\\[[0-9;]*m//g'
}

assert_contains() {
    local name="$1"
    local haystack="$2"
    local needle="$3"
    if [[ "$haystack" == *"$needle"* ]]; then
        PASS=$((PASS + 1))
    else
        echo "FAIL [$name]: expected to contain: $needle" >&2
        echo "  actual: $haystack" >&2
        FAIL=$((FAIL + 1))
    fi
}

assert_not_contains() {
    local name="$1"
    local haystack="$2"
    local needle="$3"
    if [[ "$haystack" != *"$needle"* ]]; then
        PASS=$((PASS + 1))
    else
        echo "FAIL [$name]: expected NOT to contain: $needle" >&2
        echo "  actual: $haystack" >&2
        FAIL=$((FAIL + 1))
    fi
}

assert_eq() {
    local name="$1"
    local actual="$2"
    local expected="$3"
    if [ "$actual" = "$expected" ]; then
        PASS=$((PASS + 1))
    else
        echo "FAIL [$name]:" >&2
        echo "  expected: $expected" >&2
        echo "  actual:   $actual" >&2
        FAIL=$((FAIL + 1))
    fi
}

# ── 1. Gemini 4 Neon (XHigh) — deduplicated effort, Gemini buckets, locale-safe ──
out=$(printf '%s' '{
  "cwd": "/tmp/my-app",
  "model": { "id": "Gemini 4 Neon (XHigh)", "display_name": "Gemini 4 Neon (XHigh)", "effort": "xhigh" },
  "context_window": { "used_percentage": 76.2 },
  "vcs": { "type": "git", "branch": "main", "dirty": true },
  "quota": {
    "gemini-5h": { "remaining_fraction": 0.72, "reset_time": "2026-12-07T19:00:00Z" },
    "gemini-weekly": { "remaining_fraction": 0.21, "reset_time": "2026-12-10T02:00:00Z" },
    "3p-5h": { "remaining_fraction": 0.99, "reset_time": "2026-12-07T20:00:00Z" }
  }
}' | LC_ALL=C TZ=UTC "$SCRIPT")
plain=$(printf "%s" "$out" | strip_ansi)

assert_contains "gemini-header" "$plain" "Gemini 4 Neon │ ✍️ 76% │ my-app (main*) │ ● xhigh"
assert_not_contains "gemini-no-dup-effort" "$plain" "(XHigh)"
assert_contains "gemini-5h" "$plain" "current  ●●●○○○○○○○  28%  ⟳ 19:00"
assert_contains "gemini-weekly" "$plain" "weekly   ●●●●●●●●○○  79%  ⟳ dec 10, 02:00"
assert_not_contains "no-ampm" "$plain" "pm"

# ── 2. Argon model — routes to Argon weekly bucket, handles spaces in cwd ──
out=$(printf '%s' '{
  "cwd": "/tmp/My Cool Project",
  "model": { "id": "Gemini 4 Argon (Medium)", "display_name": "Gemini 4 Argon (Medium)", "effort": "medium" },
  "context_window": { "used_percentage": 14.24 },
  "vcs": { "type": "git", "branch": "feat/ui", "dirty": false },
  "quota": {
    "gemini-5h": { "remaining_fraction": 0.98, "reset_in_seconds": 17000 },
    "gemini-argon-wtu-weekly": { "remaining_fraction": 0.9378, "reset_time": "2026-12-14T15:50:32Z" }
  }
}' | TZ=UTC "$SCRIPT")
plain=$(printf "%s" "$out" | strip_ansi)

assert_contains "argon-header" "$plain" "Gemini 4 Argon │ ✍️ 14% │ My Cool Project (feat/ui) │ ◑ medium"
assert_not_contains "argon-no-5h" "$plain" "current"
assert_contains "argon-weekly" "$plain" "weekly   ●○○○○○○○○○   6%  ⟳ dec 14, 15:50"

# ── 3. Third-party model (Claude) — routes to 3p buckets, extracts effort from name ──
out=$(printf '%s' '{
  "cwd": "/tmp/repo",
  "model": { "id": "Claude Opus 4.6", "display_name": "Claude Opus 4.6 (High)" },
  "context_window": { "used_percentage": 92.4 },
  "vcs": { "type": "git", "branch": "dev", "dirty": true },
  "quota": {
    "gemini-5h": { "remaining_fraction": 0.99, "reset_in_seconds": 18000 },
    "3p-5h": { "remaining_fraction": 0.06, "reset_in_seconds": 3600 },
    "3p-weekly": { "remaining_fraction": 0.14, "reset_in_seconds": 200000 }
  }
}' | "$SCRIPT")
plain=$(printf "%s" "$out" | strip_ansi)

assert_contains "3p-header" "$plain" "Claude Opus 4.6 │ ✍️ 92% │ repo (dev*) │ ● high"
assert_contains "3p-5h" "$plain" "current  ●●●●●●●●●○  94%"
assert_contains "3p-weekly" "$plain" "weekly   ●●●●●●●●●○  86%"

# ── 4. Remaining mode & light theme & gap line ──
out=$(printf '%s' '{
  "cwd": "/tmp/app",
  "model": { "display_name": "Gemini 4 Neon", "effort": "high" },
  "context_window": { "used_percentage": 22 },
  "quota": {
    "gemini-5h": { "remaining_fraction": 0.72, "reset_in_seconds": 7200 },
    "gemini-weekly": { "remaining_fraction": 0.21, "reset_in_seconds": 259200 }
  }
}' | AGY_STATUSLINE_MODE=remaining AGY_STATUSLINE_THEME=light AGY_STATUSLINE_GAP_LINE=1 "$SCRIPT")
plain=$(printf "%s" "$out" | strip_ansi)

assert_contains "remaining-5h" "$plain" "current  ●●●●●●●○○○  72%"
assert_contains "remaining-weekly" "$plain" "weekly   ●●○○○○○○○○  21%"
assert_contains "light-theme-rgb" "$out" $'\033[38;2;0;102;204m'
assert_contains "gap-line" "$plain" $'\n\ncurrent'

# ── 5. Model without effort & no quota yet ──
out=$(printf '%s' '{
  "cwd": "/tmp/solo",
  "model": { "display_name": "Gemini 3 Flash" },
  "context_window": { "used_percentage": null, "context_window_size": 1048576, "current_usage": null }
}' | "$SCRIPT")
plain=$(printf "%s" "$out" | strip_ansi)

assert_eq "flash-single-line" "$plain" "Gemini 3 Flash │ ✍️ 0% │ solo"

# ── 6. Disabled bucket ignored & unknown future bucket fallback ──
out=$(printf '%s' '{
  "cwd": "/tmp/next",
  "model": { "display_name": "Gemini 5 Next", "effort": "low" },
  "context_window": { "used_percentage": 55 },
  "quota": {
    "disabled-bucket": { "remaining_fraction": 0.1, "disabled": true },
    "nextgen-session-5h": { "remaining_fraction": 0.5, "reset_in_seconds": 5400 }
  }
}' | "$SCRIPT")
plain=$(printf "%s" "$out" | strip_ansi)

assert_contains "future-header" "$plain" "Gemini 5 Next │ ✍️ 55% │ next │ ◔ low"
assert_contains "future-bucket" "$plain" "current  ●●●●●○○○○○  50%"

# ── 7. Empty and malformed stdin fallbacks ──
assert_eq "empty-stdin" "$(printf '' | "$SCRIPT")" "Antigravity"
assert_eq "bad-json" "$(printf '{bad json' | "$SCRIPT")" "Antigravity"

# ── 8. Installer & Uninstaller in isolated temp config dir ──
tmp_cfg=$(mktemp -d)
trap 'rm -rf "$tmp_cfg"' EXIT

printf '{"colorScheme":"tokyo night","statusLine":{"type":"command","command":"/custom/old.sh"}}\n' > "${tmp_cfg}/settings.json"

AGY_CONFIG_DIR="$tmp_cfg" "$INSTALLER" --theme light --mode remaining >/dev/null
assert_eq "install-script-exists" "$([ -x "${tmp_cfg}/statusline.sh" ] && echo yes || echo no)" "yes"
assert_eq "install-preserves-other-keys" "$(jq -r '.colorScheme' "${tmp_cfg}/settings.json")" "tokyo night"
assert_contains "install-sets-command" "$(jq -r '.statusLine.command' "${tmp_cfg}/settings.json")" "AGY_STATUSLINE_THEME=light AGY_STATUSLINE_MODE=remaining"

AGY_CONFIG_DIR="$tmp_cfg" "$INSTALLER" --uninstall >/dev/null
assert_eq "uninstall-removes-script" "$([ ! -e "${tmp_cfg}/statusline.sh" ] && echo yes || echo no)" "yes"
assert_eq "uninstall-restores-prev" "$(jq -r '.statusLine.command' "${tmp_cfg}/settings.json")" "/custom/old.sh"
assert_eq "uninstall-preserves-other-keys" "$(jq -r '.colorScheme' "${tmp_cfg}/settings.json")" "tokyo night"

echo "Passed: ${PASS}, Failed: ${FAIL}"
[ "$FAIL" -eq 0 ]

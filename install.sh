#!/bin/bash
# Installer and uninstaller for agy-statusline.
# Supports both local checkout (`./install.sh`) and remote curl install:
#   curl -fsSL https://raw.githubusercontent.com/socekin/agy-statusline/main/install.sh | bash

set -euo pipefail

REPO_RAW_BASE="${AGY_STATUSLINE_REPO_RAW:-https://raw.githubusercontent.com/socekin/agy-statusline/main}"
CONFIG_DIR="${AGY_CONFIG_DIR:-$HOME/.gemini/antigravity-cli}"
INSTALL_PATH="${CONFIG_DIR}/statusline.sh"
SETTINGS_PATH="${CONFIG_DIR}/settings.json"
PREV_STATUSLINE_PATH="${CONFIG_DIR}/.agy-statusline-prev.json"

UNINSTALL=0
NO_CONFIG=0
THEME=""
MODE=""
GAP_LINE=""

usage() {
    cat <<'EOF'
Usage: install.sh [OPTIONS]

Options:
  --uninstall          Remove agy-statusline and restore previous statusLine setting
  --no-config          Install script only without modifying settings.json
  --theme <dark|light> Set AGY_STATUSLINE_THEME in the configured command
  --mode <used|remaining>
                       Set AGY_STATUSLINE_MODE in the configured command
  --gap                Add a blank line between line 1 and quota rows
  -h, --help           Show this help message
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --uninstall)
            UNINSTALL=1
            shift
            ;;
        --no-config)
            NO_CONFIG=1
            shift
            ;;
        --theme)
            [ $# -ge 2 ] || { echo "Error: --theme requires a value (dark or light)" >&2; exit 1; }
            case "$2" in
                dark|light) THEME="$2" ;;
                *) echo "Error: invalid theme '$2' (expected dark or light)" >&2; exit 1 ;;
            esac
            shift 2
            ;;
        --mode)
            [ $# -ge 2 ] || { echo "Error: --mode requires a value (used or remaining)" >&2; exit 1; }
            case "$2" in
                used|remaining) MODE="$2" ;;
                *) echo "Error: invalid mode '$2' (expected used or remaining)" >&2; exit 1 ;;
            esac
            shift 2
            ;;
        --gap)
            GAP_LINE="1"
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Error: unknown option '$1'" >&2
            usage >&2
            exit 1
            ;;
    esac
done

require_jq() {
    if ! command -v jq >/dev/null 2>&1; then
        echo "Error: jq is required but not installed." >&2
        echo "  macOS:  brew install jq" >&2
        echo "  Ubuntu: sudo apt install jq" >&2
        exit 1
    fi
}

update_settings_json() {
    local jq_filter="$1"
    shift

    mkdir -p "$CONFIG_DIR"
    local tmp_file
    tmp_file=$(mktemp "${CONFIG_DIR}/.settings.json.XXXXXX")

    if [ -f "$SETTINGS_PATH" ]; then
        if ! jq -e 'type == "object"' "$SETTINGS_PATH" >/dev/null 2>&1; then
            rm -f "$tmp_file"
            echo "Error: $SETTINGS_PATH is not a valid JSON object; skipping automatic config." >&2
            return 1
        fi
        jq "$@" "$jq_filter" "$SETTINGS_PATH" > "$tmp_file"
    else
        printf '{}' | jq "$@" "$jq_filter" > "$tmp_file"
    fi

    mv "$tmp_file" "$SETTINGS_PATH"
}

do_uninstall() {
    if [ -f "$INSTALL_PATH" ]; then
        rm -f "$INSTALL_PATH"
        echo "Removed $INSTALL_PATH"
    fi

    if [ "$NO_CONFIG" -eq 0 ] && [ -f "$SETTINGS_PATH" ]; then
        require_jq
        if [ -f "$PREV_STATUSLINE_PATH" ]; then
            local prev_json
            prev_json=$(cat "$PREV_STATUSLINE_PATH")
            # shellcheck disable=SC2016
            update_settings_json '.statusLine = $prev' --argjson prev "$prev_json"
            rm -f "$PREV_STATUSLINE_PATH"
            echo "Restored previous statusLine configuration in $SETTINGS_PATH"
        else
            update_settings_json 'del(.statusLine)'
            echo "Removed statusLine configuration from $SETTINGS_PATH"
        fi
    else
        rm -f "$PREV_STATUSLINE_PATH"
    fi

    echo "Done. Restart agy (or run /statusline delete) to apply."
}

do_install() {
    require_jq
    mkdir -p "$CONFIG_DIR"

    local script_src=""
    if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
        local self_dir
        self_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
        if [ -f "${self_dir}/statusline.sh" ]; then
            script_src="${self_dir}/statusline.sh"
        fi
    fi

    local tmp_script
    tmp_script=$(mktemp "${CONFIG_DIR}/.statusline.sh.XXXXXX")
    if [ -n "$script_src" ]; then
        cp "$script_src" "$tmp_script"
    else
        if ! command -v curl >/dev/null 2>&1; then
            rm -f "$tmp_script"
            echo "Error: curl is required for remote installation." >&2
            exit 1
        fi
        curl -fsSL "${REPO_RAW_BASE}/statusline.sh" -o "$tmp_script"
    fi

    chmod +x "$tmp_script"
    mv "$tmp_script" "$INSTALL_PATH"
    echo "Installed statusline script to $INSTALL_PATH"

    local cmd_prefix=""
    [ -n "$THEME" ] && cmd_prefix+="AGY_STATUSLINE_THEME=${THEME} "
    [ -n "$MODE" ] && cmd_prefix+="AGY_STATUSLINE_MODE=${MODE} "
    [ -n "$GAP_LINE" ] && cmd_prefix+="AGY_STATUSLINE_GAP_LINE=${GAP_LINE} "
    # Literal leading ~ is expanded by agy itself so settings.json stays portable
    # shellcheck disable=SC2088
    local display_path="~/.gemini/antigravity-cli/statusline.sh"
    if [ "$CONFIG_DIR" != "$HOME/.gemini/antigravity-cli" ]; then
        display_path="$INSTALL_PATH"
    fi
    local configured_cmd="${cmd_prefix}${display_path}"

    if [ "$NO_CONFIG" -eq 1 ]; then
        echo ""
        echo "Skipped settings.json (--no-config). Enable inside agy with:"
        echo "  /statusline ${configured_cmd}"
        return 0
    fi

    # Save any pre-existing third-party statusLine block once for clean uninstall
    if [ -f "$SETTINGS_PATH" ] && [ ! -f "$PREV_STATUSLINE_PATH" ]; then
        if jq -e 'has("statusLine") and (.statusLine.command // "" | contains("antigravity-cli/statusline.sh") | not)' "$SETTINGS_PATH" >/dev/null 2>&1; then
            jq '.statusLine' "$SETTINGS_PATH" > "$PREV_STATUSLINE_PATH"
        fi
    fi

    # shellcheck disable=SC2016
    if update_settings_json '.statusLine = {"type": "command", "command": $cmd, "enabled": true}' --arg cmd "$configured_cmd"; then
        echo "Configured statusLine in $SETTINGS_PATH"
        echo ""
        echo "Done! Restart agy to see your new status line."
        echo "Tip: toggle anytime inside agy with /statusline on | off | delete"
    else
        echo ""
        echo "Enable manually inside agy with:"
        echo "  /statusline ${configured_cmd}"
    fi
}

if [ "$UNINSTALL" -eq 1 ]; then
    do_uninstall
else
    do_install
fi

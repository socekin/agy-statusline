# agy-statusline

[![CI](https://github.com/socekin/agy-statusline/actions/workflows/ci.yml/badge.svg)](https://github.com/socekin/agy-statusline/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

A minimal, truecolor status line for the **Google Antigravity CLI (`agy`)**, inspired by [nilbuild/claude-statusline](https://github.com/nilbuild/claude-statusline).

![agy-statusline preview](./.github/demo.png)

## Why agy-statusline

- **100% official data flow**: Reads only the official `agy` `statusLine` JSON payload piped via `stdin` (with local `git` as a fallback when `vcs.branch` is omitted).
- **Zero network, zero risk**: Makes no HTTP calls, touches no credentials or OAuth tokens, and never inspects local processes or undocumented language-server endpoints.
- **Minimal visual hierarchy**: 24-bit Truecolor palette, color-inherited dot gauges (`●` / `○`), aligned reset timestamps, and deduplicated model/effort labels.
- **Model-aware quota routing**: Automatically maps official `.quota` buckets for Gemini (`gemini-5h` / `gemini-weekly`), Argon (`*argon*weekly*`), and third-party models (`3p-5h` / `3p-weekly`), with graceful fallback for future bucket names.
- **Fast & portable**: Single-pass `jq` parsing (~40 ms), compatible with macOS default Bash 3.2+ and Linux Bash.

## Requirements

- [Antigravity CLI (`agy`)](https://antigravity.google/docs/cli/statusline) `v1.0.8+` (for native `quota` fields in `stdin`)
- [`jq`](https://jqlang.github.io/jq/) — JSON parsing (`brew install jq` on macOS, `sudo apt install jq` on Ubuntu/Debian)
- `git` — optional, for branch and dirty-tree fallback
- A 24-bit Truecolor terminal (Ghostty, iTerm2, Warp, Kitty, WezTerm, etc.)

## Quick Install

Install on macOS or Linux with a single command:

```bash
curl -fsSL https://raw.githubusercontent.com/socekin/agy-statusline/main/install.sh | bash
```

This installs `statusline.sh` to `~/.gemini/antigravity-cli/statusline.sh`, backs up any existing custom `statusLine` block, and configures `~/.gemini/antigravity-cli/settings.json`. Restart `agy` to see it.

### Install with Options

Pass installer flags after `bash -s --`:

```bash
# Light terminal theme
curl -fsSL https://raw.githubusercontent.com/socekin/agy-statusline/main/install.sh | bash -s -- --theme light

# Show remaining % (matching /usage) instead of used %
curl -fsSL https://raw.githubusercontent.com/socekin/agy-statusline/main/install.sh | bash -s -- --mode remaining

# Install script only without editing settings.json
curl -fsSL https://raw.githubusercontent.com/socekin/agy-statusline/main/install.sh | bash -s -- --no-config
```

### Manual / Native `/statusline` Setup

If you cloned the repository locally, point `agy` directly at it from inside a session:

```text
/statusline /path/to/agy-statusline/statusline.sh
```

Or run `./install.sh` inside the cloned directory.

## Uninstall

```bash
curl -fsSL https://raw.githubusercontent.com/socekin/agy-statusline/main/install.sh | bash -s -- --uninstall
```

This removes `~/.gemini/antigravity-cli/statusline.sh` and cleanly restores your previous `statusLine` setting (or removes it) without touching any other settings in `settings.json`. You can also run `/statusline delete` inside `agy`.

## Customization

Configure via environment variables in your `statusLine.command` (or by editing the defaults at the top of `statusline.sh`):

| Variable | Default | Options |
| --- | --- | --- |
| `AGY_STATUSLINE_THEME` | `dark` | `dark`, `light` |
| `AGY_STATUSLINE_MODE` | `used` | `used` (fills up as quota is consumed), `remaining` (matches `/usage` remaining %) |
| `AGY_STATUSLINE_BAR_WIDTH` | `10` | Number of dots (`●` / `○`) per quota bar |
| `AGY_STATUSLINE_GAP_LINE` | `0` | `0` (compact 3 lines), `1` (blank line between header and quota rows) |

Example inside `agy`:

```text
/statusline AGY_STATUSLINE_THEME=light AGY_STATUSLINE_MODE=remaining ~/.gemini/antigravity-cli/statusline.sh
```

## Verification & Tests

Run the automated test suite locally:

```bash
./test.sh
```

Or preview the rendered ANSI output directly in your terminal:

```bash
printf '%s' '{
  "cwd": "/path/to/my-app",
  "model": { "display_name": "Gemini 4 Neon (XHigh)", "effort": "xhigh" },
  "context_window": { "used_percentage": 76 },
  "vcs": { "type": "git", "branch": "main", "dirty": true },
  "quota": {
    "gemini-5h": { "remaining_fraction": 0.72, "reset_in_seconds": 14400 },
    "gemini-weekly": { "remaining_fraction": 0.21, "reset_in_seconds": 259200 }
  }
}' | ./statusline.sh && echo
```

## Credits

Visual design inspired by [nilbuild/claude-statusline](https://github.com/nilbuild/claude-statusline).

## License

[MIT](LICENSE)

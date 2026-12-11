---
name: claude-code-nudger
description: Keep Claude Code running through API outages. Installs claude-nudge, a tmux wrapper that types "continue" when Claude Code shows "No response from API · Retrying in 9m", and re-nudges every few minutes after a turn fails on an API error, so work resumes soon after the API is back instead of when you return. Use when the user asks to auto-retry, auto-resume or auto-nudge Claude Code, or is tired of babysitting API errors and retry waits.
---

# claude-code-nudger

Claude Code waits minutes between retries when the API stops answering, and stops for good when a turn fails on an API error. Sending a message wakes it up straight away. This skill installs `claude-nudge`, which runs Claude Code inside tmux and sends that message for the user:

- **Retry banner on screen:** nudges straight away, then every 30 s five times, then every 5 min while the banner stays up.
- **Turn failed on an API error:** a hook records it, and `continue` is re-sent every 5 min (every 15 min after a usage-limit error) until a turn succeeds.
- Gives up after 12 hours of one outage. No cron jobs; one background loop that exits with Claude Code.

Files in this skill:

| File | What it does |
|---|---|
| `scripts/claude-nudge` | The wrapper and watcher (bash). Reads the tmux pane, types with `tmux send-keys`. |
| `scripts/claude-nudge-hook.sh` | Hook for `StopFailure`, `UserPromptSubmit`, `Stop`. Writes or deletes a state file. Outside claude-nudge, on `StopFailure` it can resume the session headlessly with `claude -p --resume`. |
| `scripts/install.sh` | Copies the two scripts to `~/.claude-nudger` and adds three hook entries to `~/.claude/settings.json` (backup first). `--status`, `--uninstall`. |
| `test/run.sh`, `test/fake-claude` | End-to-end tests against a fake Claude Code in real tmux sessions. |

Nothing is sent over the network by these scripts. The only network use is Claude Code itself (the nudges are ordinary messages, and the headless fallback calls `claude -p`).

## Workflow

Follow these steps in order. Do not install anything or edit settings until the user has said yes in step 5.

### 1. Check the setup fits

Run and report:

```bash
uname -s; echo "$SHELL"; command -v tmux jq claude; claude --version 2>/dev/null
```

- It needs macOS or Linux, `tmux`, `jq`, and the `claude` CLI. Offer to install missing `tmux`/`jq` with the user's package manager.
- **It only works when Claude Code runs in a terminal.** The desktop app, IDE extensions and claude.ai cannot be driven through tmux. If that is how the user works, say so plainly and stop unless they want to switch to the CLI for long runs.

### 2. Audit the scripts with the user

Read all files in `scripts/` and summarise for the user: what runs, what gets typed into their terminal (`continue` + Enter, only when the banner is visible or a turn has failed), which files are written (`~/.claude-nudger/`, `~/.claude/settings.json` + a timestamped backup, `$TMPDIR/claude-nudge*.log|.failed`, `$TMPDIR/claude-autoresume-*.lock`), and confirm nothing else leaves the machine. Point out anything that looks risky for their setup.

### 3. Run the tests

```bash
bash test/run.sh
```

All checks should pass. If any fail, investigate before going further (common causes: tmux missing, `jq` missing, unusual `$TMPDIR`).

### 4. Fit it to their system

- Read their `~/.claude/settings.json`. Note existing hooks: the installer appends its own entries and keeps others, but if they already have `Stop`/`UserPromptSubmit` hooks, tell them both will run.
- The banner pattern is `No response from API|Retrying in [0-9]+ ?[smh]`. If the user has seen different wording in their Claude Code version, set `CLAUDE_NUDGE_PATTERN` (e.g. in the alias) rather than editing the script.
- Suggest timings if they ask (`CLAUDE_NUDGE_RETRY`, `CLAUDE_NUDGE_RATE_RETRY`, `CLAUDE_NUDGE_GIVE_UP`; all seconds). Defaults suit most people.
- If something in their setup needs a code change (different shell, unusual tmux config), propose the edit, make it in the skill's copy, re-run the tests, and show the diff.

### 5. Install, with the user's OK

Tell the user exactly what step 5 will do (copy two scripts to `~/.claude-nudger`, back up and edit `~/.claude/settings.json` to add three hook entries) and wait for a clear yes. Then:

```bash
bash scripts/install.sh
bash scripts/install.sh --status
```

Offer to add an alias to their shell rc file (ask first):

```bash
alias claude-nudge="$HOME/.claude-nudger/claude-nudge"
```

### 6. Explain how to use it

- Start Claude Code with `claude-nudge` instead of `claude`; arguments pass through (`claude-nudge --resume`). Outside tmux it opens a tmux session; inside tmux it uses the current pane.
- The hook only takes effect for Claude Code sessions started after install.
- Log: `$TMPDIR/claude-nudge.log` shows every nudge and why.
- Caveats: a nudge typed while the user is mid-draft is appended to the draft; each nudge is a real `continue` message in the conversation.

### Uninstall

```bash
bash scripts/install.sh --uninstall
```

Removes only its own hook entries (backup first) and `~/.claude-nudger`. Remove the alias if one was added.

Source and issues: https://github.com/Vinayakj009/claude-code-nudger (MIT).

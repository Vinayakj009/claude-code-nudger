# claude-code-nudger

Auto-nudge [Claude Code](https://code.claude.com) past this:

```
No response from API · Retrying in 9m · check your network
```

When that banner shows up, sending any message wakes Claude Code up straight away instead of waiting out the 9 minutes. Claude Code has no hook that fires during this wait, so `claude-nudge` runs Claude Code inside tmux, checks the screen every few seconds, and types `continue` + Enter for you when the banner appears.

There's also an optional [StopFailure hook](#optional-auto-resume-after-a-failed-turn) for the other case: the turn already gave up with an API error. It waits until the API answers again and then resumes the session.

## Install

Needs macOS or Linux, `tmux`, and the Claude Code CLI (`claude`) on your PATH.

```bash
brew install tmux            # or: apt install tmux
git clone https://github.com/Vinayakj009/claude-code-nudger.git
ln -s "$PWD/claude-code-nudger/claude-nudge" /usr/local/bin/claude-nudge
```

## Use

Start Claude Code through it instead of running `claude`. Any arguments are passed on to `claude`:

```bash
claude-nudge
claude-nudge --resume
claude-nudge --model opus
```

If you're not already in tmux, this opens a new tmux session. Inside tmux, it runs in the current pane. The nudger stops when Claude Code exits.

If Claude Code is already running in a tmux pane, attach a nudger to it from another pane:

```bash
claude-nudge --watch %3      # pane id from: tmux list-panes -a -F '#{pane_id} #{pane_current_command}'
```

What it did is logged to `$TMPDIR/claude-nudge.log`.

## Settings

All optional, set as environment variables:

| Variable | Default | Meaning |
|---|---|---|
| `CLAUDE_NUDGE_TEXT` | `continue` | What it types |
| `CLAUDE_NUDGE_PATTERN` | `No response from API\|Retrying in [0-9]+ ?[smh]` | Extended regex for the banner |
| `CLAUDE_NUDGE_INTERVAL` | `5` | Seconds between screen checks |
| `CLAUDE_NUDGE_COOLDOWN` | `30` | Seconds between nudges while the banner stays up |
| `CLAUDE_NUDGE_MAX` | `5` | Nudges per episode; resets once the banner disappears |
| `CLAUDE_NUDGE_LINES` | `15` | Only the bottom N non-blank lines of the screen are checked |
| `CLAUDE_NUDGE_CLAUDE` | `claude` | Command to run |
| `CLAUDE_NUDGE_LOG` | `$TMPDIR/claude-nudge.log` | Log file |

## Caveats

- **Terminal only.** It reads and types into a tmux pane, so it doesn't work with the desktop app, the IDE extensions or the web app.
- **It types into your input box.** If you're halfway through writing a prompt when the banner appears, `continue` is added to your draft and sent with it.
- **Each nudge is a real message.** `continue` goes into the conversation. It's harmless, but it's there.
- **Matching is screen-scraping.** If Claude Code changes the wording, set `CLAUDE_NUDGE_PATTERN`. If the banner text stays on screen after Claude recovers, `CLAUDE_NUDGE_MAX` stops it after 5 nudges.

## Optional: auto-resume after a failed turn

`claude-nudge` handles the wait inside a turn. If the turn ends with an API error instead, Claude Code fires a `StopFailure` hook. [`hooks/on-api-failure.sh`](hooks/on-api-failure.sh) handles that case. It starts a background watcher that pings Claude with a tiny Haiku prompt: every 2 minutes for server errors, or every 15 minutes if you hit your usage limit. Once a ping gets through, it runs `claude -p --resume <session>` in the original project folder to carry on.

Needs `jq`. Add this to `~/.claude/settings.json`:

```json
{
  "hooks": {
    "StopFailure": [
      {
        "matcher": "rate_limit|server_error|unknown",
        "hooks": [
          { "type": "command", "command": "/path/to/claude-code-nudger/hooks/on-api-failure.sh" }
        ]
      }
    ]
  }
}
```

Things to know:

- The resume runs headless, so it follows your permission settings. Pre-allow the tools the task needs, or it will stop at the first permission prompt.
- Use it for sessions you've left. If the session is still open in a terminal, the resume and the open session both write to the same conversation.
- A lock file allows one watcher per session. An environment flag stops the hook's own pings from setting off the hook again.
- It gives up after 1 hour for server errors and 6 hours for rate limits.

## Tests

```bash
bash test/run.sh
```

Runs both scripts end to end against a fake `claude` ([`test/fake-claude`](test/fake-claude)). The fake shows the retry banner twice, and the tests check that the nudger answers both and then stops. They also check that the hook pings, resumes exactly once, and cleans up its lock.

The tests don't cover a real API outage. The banner regex was written from the message as it appears on screen, so if your Claude Code words it differently, set `CLAUDE_NUDGE_PATTERN`.

## License

MIT

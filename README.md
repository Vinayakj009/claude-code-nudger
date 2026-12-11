# claude-code-nudger

Keep [Claude Code](https://code.claude.com) going through API outages, without having to sit there sending "continue" yourself.

```
No response from API · Retrying in 9m · check your network
```

When that banner shows up, sending any message wakes Claude Code up straight away. And when Claude Code gives up on a turn with an API error, it just sits there until you come back. If the API recovers in 30 minutes but you're back in 4 hours, you've lost 3.5 hours.

`claude-nudge` runs Claude Code inside tmux and types `continue` + Enter for you:

| Situation | What it does |
|---|---|
| Retry banner on screen | Nudges straight away, then every 30 s (5 times), then every 5 min for as long as the banner stays up |
| Turn failed on an API error | Nudges every 5 min (every 15 min after a usage-limit error) until a turn gets through |
| Things are working | Nothing |

So Claude Code resumes within about 5 minutes of the API coming back, whether or not you're there. It stops after 12 hours of one outage. No cron jobs are involved: it's one background loop tied to the Claude Code process, and it exits when Claude Code does.

## Install

**Easiest: as a Claude Code skill.** [`skill/SKILL.md`](skill/SKILL.md) walks your own Claude Code through checking that it fits your setup, auditing the scripts, running the tests, and installing it, with your OK before it changes anything. Build the zip with `bash skill/build.sh`. Or install by hand:

Needs macOS or Linux, `tmux`, `jq`, and the Claude Code CLI (`claude`) on your PATH.

```bash
brew install tmux jq            # or: apt install tmux jq
git clone https://github.com/Vinayakj009/claude-code-nudger.git
ln -s "$PWD/claude-code-nudger/claude-nudge" /usr/local/bin/claude-nudge
```

Then register the hook, which tells the nudger when a turn has failed. Add this to `~/.claude/settings.json`, using the path where you cloned the repo:

```json
{
  "hooks": {
    "StopFailure":      [{ "hooks": [{ "type": "command", "command": "/path/to/claude-code-nudger/hooks/claude-nudge-hook.sh" }] }],
    "UserPromptSubmit": [{ "hooks": [{ "type": "command", "command": "/path/to/claude-code-nudger/hooks/claude-nudge-hook.sh" }] }],
    "Stop":             [{ "hooks": [{ "type": "command", "command": "/path/to/claude-code-nudger/hooks/claude-nudge-hook.sh" }] }]
  }
}
```

Without the hook, the retry banner is still handled, but failed turns aren't retried.

## Use

Start Claude Code through it instead of running `claude`. Any arguments are passed on to `claude`:

```bash
claude-nudge
claude-nudge --resume
claude-nudge --model opus
```

If you're not already in tmux, this opens a new tmux session. Inside tmux, it runs in the current pane.

If Claude Code is already running in a tmux pane, you can attach a nudger to it from another pane. This only handles the banner, because the failed-turn signal comes from a process that `claude-nudge` started:

```bash
claude-nudge --watch %3      # pane id from: tmux list-panes -a -F '#{pane_id} #{pane_current_command}'
```

What it did is logged to `$TMPDIR/claude-nudge.log`.

## How it works

- **Banner:** every 5 s it reads the bottom of the tmux pane (`tmux capture-pane`) and looks for the retry text.
- **Failed turns:** `claude-nudge` sets `CLAUDE_NUDGE_STATE` (a file path) before starting Claude Code, and Claude Code passes it on to its hooks. On `StopFailure` the hook writes the error type and time into that file. On `UserPromptSubmit` or `Stop` it deletes the file. While the file exists, the nudger sends `continue` once every retry interval. If that turn fails too, the hook writes the file again and the cycle repeats. When a turn gets through, the file is gone and the nudger goes quiet.
- **Typing** is `tmux send-keys`, the same as you typing into the pane. Because the session resumes in the same window, you come back to a normal conversation.

## Settings

All optional, set as environment variables:

| Variable | Default | Meaning |
|---|---|---|
| `CLAUDE_NUDGE_TEXT` | `continue` | What it types |
| `CLAUDE_NUDGE_RETRY` | `300` | Seconds between nudges after a failed turn, and once quick nudges are used up |
| `CLAUDE_NUDGE_RATE_RETRY` | `900` | Seconds between nudges after a `rate_limit` failure |
| `CLAUDE_NUDGE_COOLDOWN` | `30` | Seconds between the first quick nudges at a banner |
| `CLAUDE_NUDGE_QUICK` | `5` | Quick nudges per outage before slowing to `CLAUDE_NUDGE_RETRY` |
| `CLAUDE_NUDGE_GIVE_UP` | `43200` | Stop after one outage lasts this many seconds (12 h) |
| `CLAUDE_NUDGE_PATTERN` | `No response from API\|Retrying in [0-9]+ ?[smh]` | Extended regex for the banner |
| `CLAUDE_NUDGE_INTERVAL` | `5` | Seconds between checks |
| `CLAUDE_NUDGE_LINES` | `15` | Only the bottom N non-blank lines of the screen are checked |
| `CLAUDE_NUDGE_CLAUDE` | `claude` | Command to run |
| `CLAUDE_NUDGE_LOG` | `$TMPDIR/claude-nudge.log` | Log file |

## Caveats

- **Terminal only.** It types into a tmux pane, so it doesn't work with the desktop app, the IDE extensions or the web app.
- **It types into your input box.** If you're halfway through writing a prompt when it nudges, `continue` is added to your draft and sent with it.
- **Each nudge is a real message.** `continue` goes into the conversation. A nudge sent while the API is still down just fails again, and failed requests don't count against your usage.
- **Usage limits:** if you've hit your 5-hour or weekly limit, it retries every 15 minutes and picks up again shortly after the limit resets.
- **Matching the banner is screen-scraping.** If Claude Code changes the wording, set `CLAUDE_NUDGE_PATTERN`. Failed turns are detected by the hook, not by reading the screen.

## Without tmux: headless resume

If Claude Code wasn't started through `claude-nudge`, the same hook falls back to a headless resume on `StopFailure`. It starts a background watcher that pings Claude with a tiny Haiku prompt every 5 minutes (every 15 after a usage-limit error). Once a ping gets through, it runs `claude -p --resume <session>` in the original project folder. Things to know:

- The resume runs headless, so it follows your permission settings. Pre-allow the tools the task needs, or it will stop at the first permission prompt.
- If the session is still open in another window, the resume and the open session both write to the same conversation. Use this for sessions you've left.
- A lock file allows one watcher per session. It gives up after 12 hours (6 for usage limits).

## Tests

```bash
bash test/run.sh
```

Runs everything end to end against a fake `claude` ([`test/fake-claude`](test/fake-claude)) in real tmux sessions, using the real hook:

- a banner that clears when nudged: both nudged, then quiet
- a banner that never clears: quick nudges, then slower ones, and it never stops
- a failed turn whose first resume also fails: it waits the retry interval, nudges again, recovers, then goes quiet
- the headless fallback: one ping, one resume, lock cleaned up

The tests don't cover a real API outage. The banner regex was written from the message as it appears on screen, and the hook relies on Claude Code passing its environment on to hooks.

## License

MIT

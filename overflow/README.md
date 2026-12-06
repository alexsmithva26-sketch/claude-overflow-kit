# claude-overflow

Hit a usage limit in Claude Code mid-task? Type `/exit` and the **same
conversation** reopens on your next Claude account, and finally on a
pay-as-you-go API key if you've added one.

```
claude-overflow run   # start Claude as usual
                      # ...usage limit -> /exit -> same conversation, next account
```

Tip: `alias cc='claude-overflow run'` so it's your everyday way to start Claude.

## How it works

- **Conversations are local files** (`~/.claude/projects/`), not tied to an
  account, so `claude --resume <id>` reopens them under any login.
- **Each extra account gets its own config folder** (`CLAUDE_CONFIG_DIR`) with
  its own login. Your conversations, `settings.json`, skills, agents, commands,
  plugins and `CLAUDE.md` are symlinked from your main `~/.claude`, so every
  account sees the same history and setup. Logins are never copied or swapped.
- **A `StopFailure` hook** (matcher `rate_limit`) records which conversation hit
  the limit and pops a notification. When you `/exit`, `claude-overflow run`
  resumes that exact session on the next login:
  `main -> added accounts (alphabetical) -> API key (if stored)`.
- Claude Code can't swap credentials inside a running session, which is why the
  `/exit` is needed.

## Install

```
git clone https://github.com/alexsmithva26-sketch/claude-overflow-kit.git
cd claude-overflow-kit/overflow && ./install.sh
claude-overflow account add b     # sign in your second account in the browser
claude-overflow account list
```

The installer copies the CLI to `~/.local/bin`, adds a `switch-billing` skill,
and registers the `StopFailure` hook in `~/.claude/settings.json` (backing the
file up first).

### Optional: API key as the last fallback

1. Create a key at <https://console.anthropic.com/settings/keys>.
2. Buy a small amount of prepaid credit and **leave auto-reload off** - that is
   your spending cap. API usage has no session limits; it bills per token.
3. `claude-overflow setup` and paste the key (hidden input, stored in Keychain).

## Commands

| Command | What it does |
|---|---|
| `claude-overflow run [args]` | Start Claude on the main account; auto-continue on the next login after a limit + `/exit` |
| `claude-overflow account add <name>` | Sign in another Claude account |
| `claude-overflow account list` | Accounts, sign-in state, API key |
| `claude-overflow account remove <name>` | Sign out and remove it (your files are untouched) |
| `claude-overflow use <main\|name\|api>` | Reopen the latest conversation here on that login |
| `claude-overflow setup` / `remove` | Store / delete the API key |
| `claude-overflow status` | Accounts + last login used |

Extra arguments pass through to `claude`, e.g. `claude-overflow use b --resume <id>`.

## Notes

- The first message after a switch re-sends the whole conversation without
  cache, so it counts heavily against the new account's usage.
- User-scope MCP servers are copied into a new account when you add it; add
  later ones to each account (or re-run `account add`).
- On the API key, Claude Code asks once whether to use it - say Yes (or toggle
  "Use custom API key" in `/config`).
- Use only accounts that belong to you. Sharing a subscription with another
  person breaks Anthropic's terms; check them before stacking several of your own.

## License

MIT

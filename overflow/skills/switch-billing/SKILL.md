---
name: switch-billing
description: Move the current Claude Code conversation to the user's next Claude account or an API key using the claude-overflow CLI. Use when the user hits a usage or session limit, says "switch accounts", "switch to the API", "switch back", "/switch-billing", or asks how to keep working after a limit.
---

# Switch account (claude-overflow)

Claude Code cannot change its login while running, so you guide the user to
relaunch; the conversation carries over because transcripts are local files.

## Steps

1. Check setup: `command -v claude-overflow && claude-overflow account list`
   - Not installed: point them to the repo's `install.sh`.
   - Only `main` listed: they can add one with `claude-overflow account add <name>`
     (run in a normal terminal; it opens a browser sign-in).
   - API key is optional; `claude-overflow setup` stores it. Never ask them to
     paste a key into this chat.

2. Tell them what to type:
   - Started with `claude-overflow run` (or an alias like `cc`) and hit a limit:
     just `/exit` - the same conversation reopens on the next account.
   - Started with plain `claude`: `/exit`, then `claude-overflow use <name>`
     (or `use api`). Suggest `alias cc='claude-overflow run'` for next time.
   - Back to the main account after the limit resets: `claude-overflow use main`.

3. Brief reminders: the first message after a switch re-sends the whole
   conversation (heavy usage on the new account); `/status` shows the active login.

Never read, print, or store credentials yourself.

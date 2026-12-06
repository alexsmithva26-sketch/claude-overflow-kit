# claude-overflow-kit

Two small tools for anyone who runs Claude Code on more than one Claude plan:

- **[overflow/](overflow/)**: `claude-overflow`. Hit a usage limit? Type `/exit` and the
  **same conversation** reopens on your next Claude account (and, if you add one, a
  pay-as-you-go API key).
- **[touchbar/](touchbar/)**: Touchbar Claude. A Claude mascot on your MacBook Touch Bar
  showing what Claude Code is doing, your 5-hour and weekly usage, and, next to them,
  **which account you're on and which one is next**:

  ![Touch Bar: SWITCHES AT LIMIT, MAIN to PRO, next to the 5-hour and weekly usage](touchbar-account-chip.png)

  **SWITCHES AT LIMIT** with a badge for the account you're on and an arrow to the next one.
  At 85% of either limit it reads **SWITCH SOON · 92%** and the badge turns amber, red at 95%.
  It only appears once you've added a second account.

Each half works on its own; together they cover "keep working past the limit" and "see it coming".

## Install

```bash
git clone https://github.com/alexsmithva26-sketch/claude-overflow-kit.git
cd claude-overflow-kit
./install.sh            # both (Touch Bar app needs macOS)
./install.sh --login    # both, and start the Touch Bar app at every login
./install.sh overflow   # only claude-overflow
```

Then sign in your second Claude account and start Claude through the switcher:

```bash
claude-overflow account add pro     # opens a browser sign-in
claude-overflow run                 # use this instead of `claude`
```

Tip: `alias claude='claude-overflow run'` in `~/.zshrc` keeps you typing `claude`.

See [overflow/README.md](overflow/README.md) and [touchbar/README.md](touchbar/README.md)
for how each one works, every command, and uninstalling.

## Use your own accounts

Only switch between accounts that belong to you. Sharing a subscription with someone else
breaks Anthropic's terms. If you need seats for several people, look at a Team plan.

## Credits and license

- Touchbar Claude is based on the original [Touchbar Claude](https://github.com/nokzon/touchbar-claude)
  by [Janelle Tan](https://github.com/nokzon), under the MIT License. Its notice is kept in
  [touchbar/LICENSE](touchbar/LICENSE).
- claude-overflow and the account chip are by [alexsmithva26-sketch](https://github.com/alexsmithva26-sketch).

Everything here is MIT licensed; see [LICENSE](LICENSE) and each folder's own LICENSE.

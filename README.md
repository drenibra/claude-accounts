# claude-accounts

A Claude Code skill that builds a "Claude Accounts" picker for the Claude desktop app on macOS.

Open the picker, choose an account, and Claude opens signed in to it. Each account has its own
data folder, so you sign in once per account and can keep several open at the same time.

```
┌──────── Claude ────────┐
│ Open Claude as:        │
│   work                 │
│   personal             │
│   client acme          │
│        [Cancel] [Open] │
└────────────────────────┘
```

## Install

```bash
git clone https://github.com/drenibra/claude-accounts.git ~/.claude/skills/claude-accounts
```

Start a new Claude Code session and say "set up claude accounts". Claude asks for a short name
per account and builds the picker.

## Use it without Claude

```bash
cd ~/.claude/skills/claude-accounts
./claude-accounts.sh add "work" --main     # the account you are already signed in to
./claude-accounts.sh add "personal"
./claude-accounts.sh build
```

Then open "Claude Accounts" from Spotlight or `~/Applications`. A new account shows Claude's
sign-in screen the first time. Run `./claude-accounts.sh help` for the other commands.

## How it works

The picker is a small AppleScript app. It starts Claude with
`--user-data-dir=~/Library/Application Support/Claude-<name>`, so each account keeps its own
sign-in, chats and app settings. Claude Code's own folder (`~/.claude`) is shared by all of them.

## Good to know

- macOS only. It uses only tools that ship with macOS.
- It never deletes a data folder. Removing an account from the list keeps its sign-in on disk.
- The list of accounts holds names only: no logins, tokens or email addresses.
- This is an unofficial helper, not made or supported by Anthropic. `--user-data-dir` is not a
  documented Claude feature and could stop working after an app update.

## License

MIT. See [LICENSE](LICENSE).

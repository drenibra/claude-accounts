---
name: claude-accounts
description: Set up and maintain a "Claude Accounts" picker for the Claude desktop app on macOS - a small app that asks "Open Claude as:" and opens Claude signed in to the chosen account, each account in its own data folder so several can be open at once. Use when the user wants to use more than one Claude account in the desktop app, says "set up claude accounts", "add a claude account", "account picker", "switch claude account", "open claude as another account", "run two claude accounts at once", or wants to add, remove, rename or change the default account in an existing picker.
---

# claude-accounts - one Claude app, several accounts

The Claude desktop app keeps its sign-in in its data folder
(`~/Library/Application Support/Claude`). Started with `--user-data-dir=<another folder>` it
uses that folder instead, with its own sign-in. This skill gives every account its own folder
and builds two kinds of small apps that start Claude that way:

- `~/Applications/Claude Accounts.app` - the picker. It shows a list ("Open Claude as:") and
  opens the chosen account.
- `~/Applications/Claude Accounts/Claude – <label>.app` - one launcher per account, for
  Spotlight or the Dock.

The list of accounts is `~/Applications/Claude Accounts/accounts.tsv` (label, tab, folder name).
It holds names only: no logins, tokens or email addresses.

macOS only. The tool is `claude-accounts.sh` in this skill's directory and needs nothing beyond
what macOS ships. `$CA` below means `bash "<this skill's directory>/claude-accounts.sh"`.

## What is separate and what is shared

- Separate per account: the sign-in, chats, the Code tab's session list, and the app's own
  settings and extensions. They all live in the account's data folder.
- Shared by all accounts: `~/.claude` (Claude Code's skills, settings, `CLAUDE.md`, memory and
  transcripts) and every project folder on disk.
- Accounts open side by side: each one is its own Claude window with its own Dock icon.

## What to do when invoked

1. **Look** (read-only): `$CA list`. It prints the accounts, their folders, whether the picker
   is installed, and `BUILD: up to date | needed`.
2. **Ask** what the user wants if they have not said: a short label per account (`work`,
   `personal`, `client acme`), and for a first setup which label is the account **already
   signed in** to the normal Claude app. Labels are what the picker shows; never put an email
   address or anything secret in one.
3. **Change the list**:
   - `$CA add "<label>" --main` for the account already signed in (uses the normal `Claude`
     folder, so nothing has to be signed in again). At most one account is `--main`.
   - `$CA add "<label>"` for every other account (folder `Claude-<label>`).
   - `$CA default "<label>"` to choose the one preselected in the picker.
   - `$CA remove "<label>"` to take one off the list.
4. **Build**: `$CA build`. It rebuilds the picker and every launcher and removes launchers of
   accounts no longer on the list. Run it once after all list changes.
5. **Tell the user** how to use it: open "Claude Accounts" from Spotlight or `~/Applications`
   (they can keep it in the Dock), pick an account, press Open. An account whose folder is new
   shows Claude's sign-in screen the first time: sign in there with that account. After that it
   stays signed in.
6. **Report** what `list` shows now.

## Rules

- **Never delete a data folder**, and never offer to. `remove` keeps it, so adding the account
  again later brings its sign-in back. Deleting one is the user's own decision and action; it
  erases that account's sign-in and local app data on this Mac.
- Never read, copy or print anything inside a data folder (it holds cookies and tokens).
- Renaming: `remove` the old label, then `add "<new label>" --dir <the old folder>` so the
  sign-in is kept. `list` shows each account's folder.
- `add` says whether the folder already exists. If it does, whatever account was signed in
  there is reused: tell the user, so the label matches the account.
- `build` refuses to replace an app it did not build and changes nothing in that case. Relay
  the message; the user decides what to do with that app. The one exception: an older
  hand-made picker or launcher of the same kind (an AppleScript app that starts Claude with
  `--user-data-dir`) at the same path is taken over and rebuilt.
- Change the list with `add` / `remove` / `default`, not by editing `accounts.tsv`. If someone
  did edit it, `build` checks every line first and stops with the line number when one is bad.
- Don't sign an account out with Claude's "Log out" just to switch. Open the other account from
  the picker instead; each one stays signed in.
- `$CA open "<label>"` opens an account directly. It only starts another Claude window; it does
  not close this one.

## If something is off

- **A browser sign-in comes back to the wrong Claude window**: quit the other Claude windows,
  sign in again in the new one, then reopen the others.
- **The launchers show a plain script icon**: Claude was not found in `/Applications` when they
  were built. Install Claude (or pass `CLAUDE_APP=/path/to/Claude.app`) and run `build` again.
- **Uninstall**: the user deletes `~/Applications/Claude Accounts.app` and the
  `~/Applications/Claude Accounts` folder. The data folders stay, and the normal Claude app
  keeps working as before.

## Testing

`CLAUDE_ACCOUNTS_ROOT` moves where the apps and the list go (default `~/Applications`) and
`CLAUDE_ACCOUNTS_SUPPORT` where `list` and `open` look for data folders. Set
`CLAUDE_ACCOUNTS_ROOT` to a scratch folder to try changes without touching the real picker.
The built apps always use the real `~/Library/Application Support`.

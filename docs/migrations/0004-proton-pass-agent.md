# 0004: Agents read secrets from the Proton Pass vault "AI"

Written 2026-11-27 on night (Linux). Run this once on every Mac that uses
these dotfiles.

## What changed

- New skill `.claude/skills/proton-pass` with the wrapper `pass-agent`: agents
  log in to Proton Pass as a Proton Pass *agent* (a token that sees only the
  vault "AI" and logs every read with a reason), never as your account.
- `settings.json` sets `PROTON_PASS_SESSION_DIR` for Claude Code, so agents
  never use a `pass-cli` session you logged in yourself.
- `CLAUDE.md` tells agents to get credentials there instead of asking.

## Steps

1. Link the new skill folder (stow only links folders that already existed):

   ```bash
   cd ~/dotfiles && stow .
   ls -l ~/.claude/skills/proton-pass
   ```

2. Create this Mac's agent token, logged in to `pass-cli` with your own
   account (one agent per machine, so each can be revoked alone):

   ```bash
   pass-cli agent create claude-$(scutil --get LocalHostName) --expiration 1y --vault AI
   ```

   Copy the token from the JSON (shown only once) and store it in the
   Keychain; the command prompts for it:

   ```bash
   security add-generic-password -s pass-agent-token -a "$USER" -w
   ```

3. Test: `~/.claude/skills/proton-pass/pass-agent vault list` shows only
   "AI".

4. Mark done:

   ```bash
   ~/dotfiles/.claude/hooks/pending-migrations.sh done 0004-proton-pass-agent
   ```

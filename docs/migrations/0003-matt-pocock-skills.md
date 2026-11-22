# 0003: Matt Pocock skills replace superpowers

Written 2026-11-22 on night (Linux). Run this once on every Mac that uses
these dotfiles.

## What changed

- `settings.json` enables the `mattpocock-skills` plugin and disables
  `superpowers`, whose brainstorming/TDD/debugging/review workflows compete
  with Matt's for the same triggers.
- A PreToolUse hook (`.claude/hooks/block-dangerous-git.sh`) blocks
  `reset --hard`, `clean -f`, `branch -D`, `checkout .` and `restore .`, and
  every push except a plain push from a feature branch (no main/master, no
  force, delete or `--all`). It matches substrings, so it also blocks harmless
  commands that merely contain those words.
- `CLAUDE.md` has a "Matt Pocock skills" section with the house rules for
  his skills (mockup before building, commits, tests, review, tracker).

## Steps

1. Install the plugin (an enabled flag alone may not download it):

   ```bash
   claude plugin install mattpocock-skills@claude-plugins-official
   ```

2. Optional: remove superpowers entirely instead of just disabling it:

   ```bash
   claude plugin uninstall superpowers@claude-plugins-official
   ```

3. If old hand-copied Matt skills exist, trash them so each skill exists once
   (keep `find-skills`, it is not Matt's):

   ```bash
   for s in ask-matt code-review codebase-design implement improve-codebase-architecture research; do
     [ -e ~/.claude/skills/$s ] && trash ~/.claude/skills/$s
     [ -e ~/.agents/skills/$s ] && trash ~/.agents/skills/$s
   done
   ```

4. Check that `jq` is installed (`brew "jq"` is in the Brewfile); the hook
   needs it.

5. Mark done:

   ```bash
   ~/dotfiles/.claude/hooks/pending-migrations.sh done 0003-matt-pocock-skills
   ```

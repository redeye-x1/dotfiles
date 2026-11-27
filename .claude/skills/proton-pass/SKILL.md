---
name: proton-pass
description: Get passwords, API keys and other secrets from the user's Proton Pass vault "AI" instead of asking the user for them. Use whenever a task needs a credential (login, API key, token, database password, .env value), or the user says a secret is in Proton Pass.
---

# Secrets from Proton Pass

The user puts what agents may use into the Proton Pass vault **AI**. You reach it as a
Proton Pass *agent* (a token scoped to that vault, with every read logged with a reason), not
as the user's account. Never ask the user to paste a secret that could live in that vault.

## Always go through `pass-agent`

```sh
~/.claude/skills/proton-pass/pass-agent <pass-cli arguments>
```

It logs in as the agent when the session has expired (agent sessions last 2 hours) and then
runs `pass-cli`. Never call `pass-cli login` yourself, never use the user's own `pass-cli`
session, and never read the stored token.

Every call that reads an item needs a reason (at most 300 characters); the user reviews them
in the audit log. Set it on every call, also for `run` and `inject`:

```sh
export PROTON_PASS_AGENT_REASON="<ticket or task>: <what the secret is for>"
```

## Prefer references over values

Keep secret values out of your context, files and output. Write references, not values:
`pass://AI/<item title>/<field>` (field e.g. `password`, `username`, or a custom field name).

- Run a command with secrets in its environment: put the references in `.env`
  (`DB_PASSWORD=pass://AI/Coolify DB/password`) or export them, then
  `pass-agent run --env-file .env -- bun dev`. Output is masked; never pass `--no-masking`.
- Fill a config file: `pass-agent inject` with `{{ pass://AI/… }}` placeholders, writing
  to a gitignored file, never to stdout.
- Find what exists: `pass-agent item list --vault-name AI --output json` (titles only).
- `pass-agent item view … --field <field>` prints the value. Use it only when a value must be
  typed somewhere (a browser login form); never echo it into chat, logs, commits or files.

## When it doesn't work

- "no agent token stored": the machine isn't set up. Tell the user (Blocked) and point to
  "Setup" below; do not ask for the secret instead.
- The item is missing: ask the user to add it to the vault **AI** and name the item title
  you expect. Do not look in other vaults; the agent cannot see them.
- Anything else failing twice: stop and report the error output.

## Setup (done by the user, once per machine)

1. Proton Pass: create the vault **AI**. On a Mac logged in with `pass-cli login` (own
   account): `pass-cli agent create claude-<machine> --expiration 1y --vault AI`. The
   JSON shows the token once. Audit log: `pass-cli agent monitor claude-<machine>`.
2. Store the token: macOS `security add-generic-password -s pass-agent-token -a "$USER" -w`
   (prompts for it); Linux (night): `~/.config/pass-agent/token`, mode 600. An agent may
   store it there when the user hands it over through T3's secret prompt.
3. Tokens expire after at most a year: `pass-cli agent renew claude-<machine> --expiration 1y`.

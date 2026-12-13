# Using this repository with an AI coding agent

This project was built with an AI coding agent as a pair programmer, and its documentation is
written so your agent can get full context quickly. Much of an enterprise rollout is adaptation
work (scope tables, rollout dates, announcements, measuring noise), and an agent is good at it.
This page explains how to do that safely.

## What your agent should read

| File | Why |
|---|---|
| [AGENTS.md](../AGENTS.md) | Commands, layout, conventions and the invariants that must never break. `CLAUDE.md` points here too. |
| [docs/dev/STATUS.md](dev/STATUS.md) | Current state, decisions and their reasons, gotchas |
| [docs/design.md](design.md) | How every component works, and what's built versus designed |
| [docs/scan-tuning.md](scan-tuning.md) | Why the shared settings are what they are, with measurements |
| [llms.txt](../llms.txt) | Index of every document, for tools that look for it |

Most agents (Claude Code, GitHub Copilot, OpenAI Codex, Cursor) read `AGENTS.md` or `CLAUDE.md`
automatically when you open the repository.

## Ground rules for agents

- **Let the agent read, test and edit freely. Don't let it run the installers on your machine.**
  They change your global git configuration. The end-to-end tests sandbox everything; ask for those.
- **Never paste secret values, scan output with values, tokens or keys into a chat.** `scan-repo`
  reports type, file and line, which is all an agent needs.
- **Scope and organization data are yours to share or not.** Repository counts and organization
  names may be confidential; give the agent placeholders if in doubt.
- Ask the agent to run `python3 scripts/check.py` before it proposes a change. It needs no network
  or credentials.

## Prompts that work well

Understand it:

> Read AGENTS.md, docs/design.md and docs/scan-tuning.md. Explain what happens on an engineer's
> machine from `git commit` to the scan result, and what the shared settings change compared with
> plain detect-secrets.

Adapt the playbook:

> Our in-scope organizations are listed below with repository counts. Our policy text is below.
> Update docs/requirements.md and docs/rollout-plan.md for us: replace the example names, fill in
> the scope table, and propose waves from smallest to largest organization. Keep every
> "Verify" item.

> Draft the six announcements in docs/communications/announcements.md for our Slack, with these
> dates and this help channel. Keep each under 120 words.

Measure noise:

> Here is the output of `scan.py summary` for five of our repositories (counts only). Group the
> findings by likely cause, say which could be reduced by a line rule like the ones in
> scan-settings.txt, and which must be audited. Don't propose whole-folder exclusions for tests.

Extend it:

> Add an `exclude-lines` rule for the checksum lines of a lock format we use (sample lines below).
> Follow AGENTS.md: add unit tests for what it skips and what it must still scan, document the
> measurement in docs/scan-tuning.md, and run scripts/check.py.

> Build the pull request scan workflow designed in docs/design.md, "Scan workflow". Install from
> dev-setup/requirements.lock, apply the shared settings, pin every action by SHA, never print
> values. Start with a design note in docs/dev/STATUS.md.

Review it:

> Act as a security reviewer. Read dev-setup/. Look for ways a secret value could reach output or
> disk, ways a scanned repository could make the hook run its code, and ways an install could run
> unpinned code. Cite file and line for each finding.

## How the docs are structured for agents

- **One source of truth per topic.** Commands live in AGENTS.md; decisions in STATUS.md; noise
  measurements in scan-tuning.md. Other files link to them instead of repeating them.
- **Invariants are explicit and enforced.** Each rule in AGENTS.md that matters for security is
  backed by `scripts/check.py`, a unit test or an end-to-end check, so an agent's mistake fails fast.
- **Decisions include their reasons,** so an agent doesn't "simplify" away something deliberate,
  for example disabling detect-secrets' lock-file filter, or running Windows commands through
  `python.exe -m`.
- **Built versus designed is always marked,** so an agent doesn't assume a workflow exists that
  doesn't.

# Requirements

What an enterprise secret-scanning rollout must deliver, why, and what is out of scope. This is a
template drawn from a real GHEC rollout: replace the example organization names (`acme`,
`acme-labs`, `acme-archive`) and fill in your own policy references and counts. Decisions on *how*
are in [design.md](design.md); the order of rollout is in [rollout-plan.md](rollout-plan.md).

## Why

A typical driver: a security policy requires that, with every build, all code is scanned for
secrets and credentials accidentally included in it, using an approved tool. Often it comes from a
compliance framework, an acquisition integration, or a customer audit. Record yours here, with its
exact wording and reference, because the wording decides how strict enforcement must be (see
[scan-tuning.md](scan-tuning.md), "Reading the policy").

Most guidance for detect-secrets describes two steps:

1. **On developer machines:** each repository has an audited `.secrets.baseline` file, and each
   developer runs detect-secrets as a pre-commit hook.
2. **In the pipeline:** after the clone step, detect-secrets scans the code, and the build fails on
   new unaudited, live, or audited-as-real secrets.

That guidance is usually written for one team setting up its own repositories by hand. This
project applies the same controls centrally, across an enterprise, on GitHub Enterprise Cloud.

## Goals

1. Every pull request in scope is scanned. A finding fails a check and, once enforcement is on,
   blocks the merge.
2. The engineer who opened the pull request sees a failed check and a pull request comment that says
   what was found (never the secret value) and how to fix it.
3. Engineers can scan before they push: a setup package for Linux, macOS and Windows installs the
   tool and a pre-commit hook with as little effort as possible. *(Delivered: [dev-setup/](../dev-setup/).)*
4. Repositories get their baseline file through an automated pull request. Findings in it are left
   **unaudited**: the automation never marks a finding as a false positive.
5. Two levels of allowlisting:
   - **Engineer level:** engineers audit findings in their own repository's baseline.
   - **Security level:** a separate allowlist that only the security team can change, for
     confirmed real secrets that must stay blocked until cleared.
6. Evaluation before enforcement: findings are reported without blocking, then blocking starts on an
   announced date.
7. A security lead can pause and resume enforcement quickly, without a code change.
8. Every change to repository or organization settings supports a dry run, defaults to it, and has a
   documented way to undo it.
9. The tool stays current through an automated, reviewed update process.
10. **Follow-up phase:** scheduled full scans feed a dashboard of prioritized findings. Chat alerts
    may follow later.

## Scope

Decide scope by organization and repository type, and write down the counts and the date you took
them. A table like this works (example numbers):

| Organization | Private and internal | Public (of which forks) | Total |
|---|---|---|---|
| `acme` | 380 | 90 (12) | 470 |
| `acme-labs` | 25 | 20 (4) | 45 |
| **Total** | **405** | **110 (16)** | **515** |

Count them with the GitHub CLI (non-archived repositories only):

```sh
for org in acme acme-labs; do
  gh repo list "$org" --no-archived --limit 5000 --json visibility,isFork \
    --jq "group_by(.visibility)[] | \"$org \(.[0].visibility): \(length) (forks: \([.[] | select(.isFork)] | length))\""
done
```

Questions to settle early:

- **Public repositories:** in or out? Their baselines become public (hashes, file names and line
  numbers, no values), and outside contributors' pull requests run with read-only tokens. See
  [design.md](design.md), "Public repositories".
- **Forks of upstream projects:** they carry upstream test fixtures and produce many false
  positives. Usually in scope, with more findings to audit.
- **Organizations nobody should touch,** for example an archive organization or one managed by a
  separate team (`acme-archive` in these docs). List them in
  [skip-origins.txt](../dev-setup/skip-origins.txt) so developer hooks skip them too.
- **Empty organizations** due to be deleted: no setup; one may serve as the test sandbox.

**Out of scope (typical):**

- **Archived repositories.** They can't receive pull requests.
- **GitHub Secret Protection** (GitHub Advanced Security), when policy names another tool or there
  is no license for it. If you do have it, push protection complements this project well.
- **Remediating existing secrets** (revoking and removing them). That stays with the owning teams
  and the security team's remediation process. This project detects, reports and blocks.

## Constraints

- **Authentication:** the GitHub CLI for administrator work; GitHub Apps where automation needs a
  token (pattern: [github-app-ci-auth](https://github.com/gsutay/github-app-ci-auth)). No personal
  access tokens.
- **Building blocks:** GitHub Actions, rulesets, runners, variables and secrets.
- **No pre-receive hooks on GHEC.** A push can't be rejected server-side by detect-secrets, so
  enforcement happens at merge time, and direct pushes to default branches are closed off by
  requiring pull requests.
- **No engineer impact without notice.** Every phase that affects engineers is announced before it
  starts, with dates ([announcement templates](communications/announcements.md)).
- **Secrets never appear in logs, comments, artifacts or dashboards.** Baselines store only a hash of
  each secret; reports show type, file and line.

## Known existing secrets

List secrets already reported by other sources (security tooling, incident response, external
reports) with repository, count and status, and whether each repository is in scope. These shape the
security-level allowlist and the order of baseline pull requests: in a public repository, revoke a
known real secret before its baseline pull request points at its location.

| Repository | Open findings | Reported by | In scope |
|---|---|---|---|
| `acme/example-service` | 3 | Security tooling | Yes |
| `acme-archive/legacy-tool` | 2 | External report | No (organization out of scope) |

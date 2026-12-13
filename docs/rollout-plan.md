# Rollout plan

The order in which secret scanning reaches engineers, what each phase changes, how to undo it, and
what must be announced first. Set dates when the plan is approved. Example names: `acme-sandbox`
(test organization), `acme` (the largest organization), `acme-archive` (out of scope).

## Principles

- Nothing that affects engineers starts before it's announced, with its date.
- Every phase can be undone with a documented command; settings changes default to a dry run.
- Enforcement controls (the ruleset switch) are built and tested **before** any phase that affects
  engineers.
- Scan noise is measured and reduced **before** any phase that affects engineers
  ([scan-tuning.md](scan-tuning.md)).
- Organizations are rolled out in waves: small organizations first, the largest last.
- Out-of-scope organizations are never touched.
- Public repositories with known real secrets get their baseline pull request only after those
  credentials are revoked.

## Phases

| # | Phase | Engineer impact | Announce first | Undo |
|---|---|---|---|---|
| 0 | Build, measure and validate in a sandbox | None | No | Delete sandbox test repositories and rulesets |
| 1 | Developer setup package released (opt-in) | None unless they install it | Yes | Engineers run the uninstaller |
| 2 | Scan in Evaluate mode | A scan runs on each pull request; never blocks | Yes | Set scan ruleset to Disabled |
| 3 | Baseline pull requests | One pull request per repository to review and audit | Yes | Close or revert the pull requests |
| 4 | Require pull requests on default branches | Direct pushes to default branches rejected | Yes | Set pull request ruleset to Evaluate or Disabled |
| 5 | Enforcement on | Merges blocked when a pull request adds a finding | Yes, with the cut-over date | Set scan ruleset to Evaluate or Disabled |
| 6 | Scheduled scans and dashboard (follow-up) | None | No | Disable the scheduled workflow |

### Phase 0: build, measure and validate

Measure noise on a sample of your own repositories with `scan-repo` and the shared settings
([scan-tuning.md](scan-tuning.md), "Measure your own repositories"). Then build and prove everything
in the sandbox organization `acme-sandbox`; create test repositories there and delete them
afterwards.

To verify (from [design.md](design.md)):

- [ ] An organization ruleset can require a workflow stored in a central repository (another organization, if that's your layout).
- [ ] In Evaluate mode, the required workflow runs and its result is recorded without blocking.
- [ ] Switching Disabled, Evaluate and Active works by script and takes effect on open pull requests.
- [ ] A custom organization role lets a security lead change ruleset state without being an owner.
- [ ] A push ruleset can restrict `.secrets-allowlist.json` to the security team and the bootstrap app.
- [ ] Rulesets target all in-scope repositories, including public ones and forks.
- [ ] The scan on a pull request from an outside fork fails or passes correctly without comment permission.
- [ ] Security allowlist protection works on public repositories, or the central alternative works.
- [ ] The scan comments on the pull request, never prints secret values, and fails or passes on the
      right conditions (new unaudited, audited real, live, security-tracked).
- [ ] The baseline bootstrap opens a correct pull request.

**Exit:** all boxes checked; noise measured and the shared settings agreed; sandbox cleaned up;
runbook tested.

### Phase 1: developer setup package

Publish your packages ([QUICK_START.md](../QUICK_START.md), step 4). Optional until announced
otherwise. This gives engineers a way to fix findings locally before anything blocks them.

### Phase 2: scan in Evaluate mode

Create the scan ruleset in Evaluate mode in each in-scope organization, in waves. Findings appear on
pull requests and in rule insights; nothing is blocked. This measures how many pull requests would be
blocked, and how many findings are false positives, before the cut-over date is set.

**Exit:** scan runs reliably across all in-scope organizations; false-positive rate understood.

### Phase 3: baseline pull requests

The bootstrap app opens one pull request per repository, in batches. Each adds `.secrets.baseline`
with every finding unaudited. Teams merge it and audit their findings against a target date.

**Exit:** baselines merged in most repositories; teams with known real secrets know what's expected.

### Phase 4: require pull requests on default branches

Create a ruleset requiring a pull request to change the default branch, Evaluate first, then Active.
Without it, a direct push would skip the scan. Review existing branch protection and rulesets so the
two don't conflict, and find automations that push directly to default branches before the date.

### Phase 5: enforcement on

On the announced date, set the scan ruleset to Active, organization by organization. A security lead
can return any organization to Evaluate or Disabled at once if needed
([runbooks/enforcement-toggle.md](runbooks/enforcement-toggle.md)).

### Phase 6: scheduled scans and dashboard (follow-up)

Scheduled full scans of in-scope repositories, ignoring engineer audits; summary numbers and trends
for the security team. Chat alerts afterwards.

## Communications

Templates live in [communications/announcements.md](communications/announcements.md). One
announcement before each of Phases 1 to 5, plus a reminder a few days before Phase 5. Each says what
changes, when, why, what engineers need to do, and where to get help.

## Open items before dates can be set

Track them in your copy of [dev/STATUS.md](dev/STATUS.md): sandbox validation results, the
noise measurement, and decisions on the proposals in [scan-tuning.md](scan-tuning.md).

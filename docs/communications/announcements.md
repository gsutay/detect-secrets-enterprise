# Announcements (templates)

Engineer-facing announcements, one per rollout phase, for Slack, Teams or email. Fill in `[DATE]`,
`[CHANNEL]`, `[ORGANIZATIONS]`, `[POLICY]` and links when dates are approved. See
[../rollout-plan.md](../rollout-plan.md) for what each phase changes.

**Audience:** engineers in the in-scope organizations. Keep each one short: what changes, when, why,
what to do, where to get help. Say "secret scanning on pull requests", not "push protection": push
protection is a different GitHub feature, and mixing the terms confuses people.

---

## 1. Developer setup package (Phase 1)

> :lock: **Catch secrets before you push: detect-secrets setup for your laptop**
>
> [POLICY] requires every build to be scanned for secrets. Starting [DATE], pull requests in our
> GitHub repositories will be scanned automatically. You can catch the same findings on your laptop
> before you push.
>
> **What to do:** run the installer from [LINK] (Linux, macOS, Windows). It takes about 5 minutes,
> works in every repository, and your existing git hooks keep working. `--dry-run` shows what it
> would change first.
> **Help:** [CHANNEL]

## 2. Scanning starts in evaluation mode (Phase 2)

> :mag: **Secret scanning starts on pull requests on [DATE] (evaluation only, nothing is blocked)**
>
> From [DATE], a **detect-secrets** check runs on every pull request in [ORGANIZATIONS]. During
> evaluation it reports findings but **does not block merges**. Blocking starts later, on a date
> we'll announce at least [N] weeks ahead.
>
> **What to do:** if the check flags something on your pull request, follow the steps in its comment.
> Real secret: remove it and revoke it. False positive: mark it with `detect-secrets audit`.
> **Help:** [CHANNEL]

## 3. Baseline pull requests (Phase 3)

> :inbox_tray: **Expect an "Add secrets baseline" pull request in your repositories from [DATE]**
>
> To start secret scanning in each repository, we're opening one pull request that adds a
> `.secrets.baseline` file. It lists what detect-secrets found in your code today, by type, file and
> line. **Nothing is marked as safe automatically.**
>
> **What to do:** merge the pull request, then audit the findings by [AUDIT DATE]: remove and revoke
> real secrets, mark false positives. Existing findings won't block your merges; new ones will once
> enforcement starts.
> **Help:** [CHANNEL]

## 4. Pull requests required on default branches (Phase 4)

> :construction: **From [DATE], changes to default branches need a pull request**
>
> Direct pushes to the default branch (`main` or similar) skip the secret scan, so from [DATE] they'll
> be rejected in [ORGANIZATIONS]. Branches other than the default aren't affected.
>
> **What to do:** push to a branch and open a pull request. If an automation pushes directly to a
> default branch, tell us in [CHANNEL] before [DATE] so we can plan for it.

## 5. Enforcement reminder (a few days before Phase 5)

> :alarm_clock: **Reminder: secret scanning starts blocking merges on [DATE]**
>
> On [DATE], pull requests that add a secret can no longer be merged. Check the detect-secrets check
> on your latest pull request to see where you stand.
>
> **What to do now:** audit your repository's findings, and install the laptop setup package [LINK]
> to catch new ones before you push.

## 6. Enforcement on (Phase 5)

> :white_check_mark: **Secret scanning now blocks merges**
>
> As announced, from today pull requests that add a secret can't be merged in [ORGANIZATIONS]. This
> meets [POLICY].
>
> **Blocked?** The check's comment says what was found and how to fix it. For a finding only the
> security team can clear, ask in [CHANNEL].

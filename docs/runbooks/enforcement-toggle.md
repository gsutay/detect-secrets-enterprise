# Runbook: pause or resume secret scanning enforcement

**Status: draft.** The `gh api` calls below use GitHub's documented
[organization rulesets API](https://docs.github.com/en/rest/orgs/rules), but this procedure hasn't
been exercised in a sandbox yet (Phase 0 of [../rollout-plan.md](../rollout-plan.md)). The planned
toggle script wraps the same calls with a dry run by default. Example names: organizations `acme`
and `acme-labs`, ruleset `secret-scan`.

## When to use it

- **Pause (Active → Disabled or Evaluate):** the scan is blocking merges wrongly at scale, GitHub
  Actions has an outage, or an urgent fix must merge and can't wait.
- **Resume (→ Active):** the cause is fixed.
- **Phase change:** moving from Evaluate to Active on the announced date.

## Who can do it

Organization owners, and security leads with a custom organization role that includes
"Manage organization rulesets". Their GitHub CLI login needs the `admin:org` scope
(`gh auth refresh -h github.com -s admin:org`).

## Procedure

1. **Look first (read-only):** the scan ruleset's current state in each in-scope organization.

   ```sh
   for org in acme acme-labs; do
     gh api "orgs/$org/rulesets" --paginate \
       --jq ".[] | select(.name == \"secret-scan\") | \"$org  id=\(.id)  enforcement=\(.enforcement)\""
   done
   ```

   Write down each organization's ruleset id and current state: that's your undo.

2. **Change one organization** (`disabled`, `evaluate` or `active`):

   ```sh
   gh api --method PUT "orgs/acme/rulesets/<id>" -f enforcement=disabled \
     --jq '"\(.name): \(.enforcement)"'
   ```

   Repeat per organization, or loop over the list from step 1. `evaluate` is available for
   organization rulesets on GitHub Enterprise Cloud.

3. **Confirm:** run step 1 again, then open or update a test pull request in a sandbox repository
   and check that the scan blocks (Active) or doesn't (Evaluate, Disabled).

4. **Tell people:** post in the security channel what was changed, why, when it will be reviewed,
   and the undo.

## Undo

Run step 2 with the state recorded in step 1.

## Audit trail

Every ruleset change is recorded in the organization audit log with the actor and time:

```sh
gh api "orgs/acme/audit-log?phrase=action:repository_ruleset.update" --jq '.[] | "\(.created_at) \(.actor) \(.action)"'
```

The audit log API needs GitHub Enterprise Cloud and the `read:audit_log` scope.

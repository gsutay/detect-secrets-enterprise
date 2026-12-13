# Security policy

## Report a vulnerability in this project

Please **don't open a public issue**. Use GitHub's private reporting instead:
**[Report a vulnerability](https://github.com/gsutay/detect-secrets-enterprise/security/advisories/new)**
(repository **Security** tab → **Report a vulnerability**).

Include what you found, how to reproduce it, and the impact you expect. You'll get an
acknowledgement within a few days. Fixes are released as a new version, with a GitHub security
advisory when users need to act.

In scope: the developer setup package (installers, uninstallers, `scan.py`, the git hook, the
shared settings and the dependency lock), the build and release workflow, and the guidance in this
repository's documentation. For example: a way the hook or a report could reveal a secret value,
an install path that runs unpinned code, or a way a scanned repository could run code through the
hook.

Detection gaps in detect-secrets itself belong upstream:
[Yelp/detect-secrets](https://github.com/Yelp/detect-secrets).

## Supported versions

Only the latest release is supported. Verify downloads with
`gh attestation verify <package> --repo gsutay/detect-secrets-enterprise`.

## If a scan found a real secret

That's an incident in your organization, not a vulnerability in this project:

1. **Revoke or rotate the credential now,** with whoever issued it. Removing it from the code
   isn't enough: assume anything that reached a commit, a push or a pull request has been seen.
2. **Report it** through your organization's security incident process.
3. Remove it from the current code. Rewriting git history is rarely worth it once the credential
   is revoked (see [docs/design.md](docs/design.md), "Existing secrets and git history").

Never put secret values, tokens, keys, private source or unredacted scan output in an issue, pull
request or chat. Type, file and line are enough.

# Security policy

## Supported versions

One major at a time: the current one. The previous major receives fixes until the first minor of the new one.
Callers pin an exact release (`version = "X.Y.Z"`, never a range); releases are immutable, so a version always means
the same code.

## Reporting a vulnerability

Use **Report a vulnerability** in this repository's Security tab (GitHub Private Vulnerability Reporting). Do not open a public issue for vulnerabilities.

- Acknowledgement within 3 business days.
- Initial severity assessment (CVSS) within 7 days.
- Fix or documented mitigation for high/critical severity within 30 days.
- Credit to the reporter in the advisory, if desired.

## Scope

The module (`*.tf` at the root and under `modules/`) and `scripts/`: the service control policies and what they deny
and exempt, the organization trail and the policy of its bucket, the centralized root access, the account baseline
(encryption, public access blocks, IMDSv2, the access analyzer) and how the module handles the values it is given. A
way for a member account to undo or escape the baseline is in scope. The AWS provider is covered by
[hashicorp/terraform-provider-aws](https://github.com/hashicorp/terraform-provider-aws/security/policy); the Aedis
Platform reusable workflows this repository calls by
[aedis-build/aedis-platform](https://github.com/aedis-build/aedis-platform/security/policy).

## Practices of this repository

- No credentials in the module: the caller's provider reads them from its environment.
- CI runs with no AWS credentials: `terraform test` mocks the provider; nothing is ever applied by this repository.
- Every action pinned by commit SHA; `permissions: {}` by default.
- Dependencies updated by Dependabot; OpenSSF Scorecard published; releases immutable and attested by GitHub.

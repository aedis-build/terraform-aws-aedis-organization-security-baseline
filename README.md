# Aedis AWS organization security baseline

Terraform module (provider `hashicorp/aws` v6) that gives an AWS organization, and every account in it, the security
points of the Well-Architected Framework that cost nothing extra. It is applied once, from the management account, and
a new account gets the whole baseline by adding one entry. The paid services the framework also recommends (GuardDuty,
Security Hub, Config, Inspector, Macie) are options, off by default.

> **Status: design.** This README is the specification. The module code arrives in the next pull requests; until the
> first release there is nothing to apply. The open points are listed in [Open points](#open-points).

## Usage

```hcl
module "baseline" {
  source  = "aedis-build/aedis-organization-security-baseline/aws"
  version = "1.0.0" # an exact release; releases are immutable

  allowed_regions  = ["us-east-1"]
  security_contact = { name = "Security", title = "Security", email = "security@example.com", phone = "+1 555 0100" }
  budget           = { monthly_usd = 200, alert_emails = ["finance@example.com"] }

  accounts = {
    aedis = {
      email = "cloud+aws-aedis@example.com"
      tags  = { product-line = "aedis", purpose = "workloads", owner = "technology" }
    }
  }
}
```

Run it with credentials of the management account (IAM Identity Center). The module reaches each member account
through `OrganizationAccountAccessRole`; it declares no backend and holds no credentials.

## What it builds

```mermaid
flowchart TB
  subgraph ORG["AWS organization"]
    direction TB
    SCP{{"SCPs on the organization root:<br/>baseline-protection, region-allowlist, deny-root-user"}}

    subgraph MGMT["Management account: no workloads, SCPs do not apply"]
      direction TB
      ROOTACCESS["Centralized root access"]
      TRAIL["Organization trail, all regions"]
      LOGS[("Trail bucket, objects expire at 90 days")]
      BUDGET["Monthly budget with e-mail alerts"]
      STATE[("Terraform state bucket, owned by the caller")]
      MBASE["Account baseline"]
      TRAIL --> LOGS
    end

    subgraph MEMBERS["Member accounts: one per product line, no root credentials"]
      direction LR
      subgraph A1["aedis"]
        B1["Account baseline"]
      end
      subgraph A2["next account"]
        B2["Account baseline"]
      end
    end

    SCP --> MEMBERS
    ROOTACCESS -. "root tasks, short sessions" .-> MEMBERS
    MEMBERS -. "management events" .-> TRAIL
    BUDGET -. "spend of every account" .-> MEMBERS
  end
```

"Account baseline" is the same set in every account, the management account included; see
[In every account](#in-every-account). IAM Identity Center, which gives people access to the accounts, is not managed
by this module.

### In the organization

| Point | How | Why |
|---|---|---|
| Member accounts have no root password | centralized root access (credentials management and root sessions) | no root password to leak, no MFA device to lose; the account e-mail stops being a way in |
| Root cannot act in a member account | SCP `deny-root-user` | a second lock if a root credential ever comes back |
| One audit trail | organization trail, all regions, management events, log file validation | a member account cannot stop it or reach its logs |
| Trail bucket | in the management account, TLS only, written only by the trail, objects expire at `logs_retention_days` (90) | the only cost of the baseline: cents a month |
| The baseline cannot be undone from inside | SCP `baseline-protection` | see the list below |
| Only the regions you allow | SCP `region-allowlist`, from `allowed_regions`; global services are exempt | nothing runs where nobody is looking |
| Spend alert | one monthly budget for the whole organization, e-mail at 50, 80 and 100% actual and 100% forecast | AWS has no spending cap; this is the warning |
| Accounts | each entry of `accounts` is created in the organization with its tags | a new account is born with everything above |

`baseline-protection` denies: leaving the organization; creating, changing, stopping or deleting a trail; turning off
EBS encryption or the snapshot block; deleting the access analyzer; enabling an opt-in region; launching an instance
without IMDSv2; creating an IAM user, access key or console password.

### In every account

The management account included.

| Point | How |
|---|---|
| EBS encryption by default | on, in each allowed region |
| Public snapshots | sharing blocked, in each allowed region |
| Instance metadata | IMDSv2 required by default, in each allowed region |
| External access | IAM Access Analyzer `external-access`, in each allowed region |
| S3 | account-level Block Public Access, all four settings |
| Security contact | alternate contact from `security_contact` |
| Default VPC | removed in every region, by `scripts/remove-default-vpcs.sh`, once per account |

Terraform deletes a default VPC only when the resource is destroyed, so that one point is a script: it skips any VPC
with a network interface in use.

## Paid options

Recommended by the Well-Architected Framework, charged by AWS, **off by default**. Each is one variable; turning one on
enables the service for the whole organization, administered from the management account.

| Variable | Service | What it adds | Charged by |
|---|---|---|---|
| `guardduty` | Amazon GuardDuty | threat detection over CloudTrail, DNS and network logs | volume of events and logs analysed |
| `security_hub` | AWS Security Hub | one view of findings and the AWS Foundational Security Best Practices checks | checks run and findings ingested |
| `config` | AWS Config | history of every resource configuration; Security Hub checks need it | configuration items recorded |
| `inspector` | Amazon Inspector | vulnerability scan of instances, container images and functions | resources scanned |
| `macie` | Amazon Macie | discovery of personal and sensitive data in S3 | buckets and bytes inspected |
| `unused_access_analyzer` | IAM Access Analyzer, unused access | roles, keys and permissions nobody uses | IAM roles and users analysed |
| `cloudtrail_data_events` | CloudTrail data events | object-level S3 and function-level Lambda calls in the trail | events recorded |
| `cloudtrail_insights` | CloudTrail Insights | unusual API call and error rates | events analysed |

Prices change and depend on volume: read the pricing page of each service before turning it on, and expect the first
bill to be the real measure.

## Limits

- SCPs do not apply to the management account. Keep workloads out of it.
- The region allowlist does not bind the management account either.
- The budget warns; it stops nothing. Cost data is 8 to 24 hours late.
- An account that joined with a root password keeps it until it is removed once, in a root session started from the
  management account. Accounts created by this module never have one.

## State

The caller keeps the state in the management account:

```hcl
terraform {
  backend "s3" {
    bucket       = "<account-id>-aedis-baseline"
    key          = "terraform/organization.tfstate"
    region       = "us-east-1"
    use_lockfile = true
  }
}
```

Create that bucket once, by hand, before the first `terraform init`: versioned, encrypted, Block Public Access on.
A backend cannot create its own bucket.

## Adopting an existing organization

Resources that already exist must be imported, or the first apply fails on duplicates. `examples/import` will list the
`import` blocks for an organization set up by hand with this same baseline.

## Out of the module

| What | Who owns it |
|---|---|
| IAM Identity Center, its users, groups and permission sets | the access process of the organization |
| Networks | [`terraform-aws-aedis-vpc`](https://github.com/aedis-build/terraform-aws-aedis-vpc) |
| Workloads and their own controls | the caller |
| Stopping workloads when the budget is reached | the caller (for example a function that scales services to zero) |

## Open points

To settle before the code:

- Whether `deny-root-user` leaves the centralized root sessions working; if it does not, the SCP is dropped and the
  centralized root access stays as the only guarantee.
- How the module reaches each member account in each allowed region without one provider block per pair.
- The exact list of global services exempt from `region-allowlist`.

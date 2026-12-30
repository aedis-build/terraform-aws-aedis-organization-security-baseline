# Aedis AWS organization security baseline

Terraform module (provider `hashicorp/aws` v6) that gives an AWS organization, and every account in it, the security
points of the Well-Architected Framework that cost nothing extra. It is applied once, from the management account, and
a new account gets the whole baseline by adding one entry and one module block. The paid services the framework also recommends (GuardDuty,
Security Hub, Config, Inspector, Macie) are options, off by default.

> **Status: no release yet.** The no-cost baseline is implemented. The [paid options](#paid-options) are designed
> and not yet in the module.

## Usage

```hcl
provider "aws" {
  region = "us-east-1" # the management account
}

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

# One provider and one block per member account.
provider "aws" {
  alias  = "aedis"
  region = "us-east-1"

  assume_role {
    role_arn = "arn:aws:iam::${module.baseline.account_ids["aedis"]}:role/OrganizationAccountAccessRole"
  }
}

module "aedis" {
  source  = "aedis-build/aedis-organization-security-baseline/aws//modules/account"
  version = "1.0.0"

  providers        = { aws = aws.aedis }
  regions          = ["us-east-1"]
  security_contact = { name = "Security", title = "Security", email = "security@example.com", phone = "+1 555 0100" }
}
```

Run it with credentials of the management account (IAM Identity Center); the module declares no backend and holds no
credentials. The root module covers the organization and the management account. Each member account takes the
`modules/account` submodule through a provider that assumes `OrganizationAccountAccessRole` in it: Terraform cannot
create one provider per entry of a map, so that part is one block per account.

A new account takes two applies: first its entry in `accounts`, then its provider and module block, because the
provider needs the account ID. Its default VPCs are removed with the [script](#in-every-account).

Reference of every option: [`examples/complete`](examples/complete/main.tf). `terraform test` plans the module with
the provider mocked, with no credentials.

### Before the first apply

The module reads the organization and refuses to plan until these exist; it does not turn them on itself, because the
only way Terraform has to do it would also turn off every other service integration of the organization.

```bash
aws organizations enable-policy-type --root-id <root id> --policy-type SERVICE_CONTROL_POLICY
```

```bash
aws organizations enable-aws-service-access --service-principal iam.amazonaws.com
```

```bash
aws organizations enable-aws-service-access --service-principal cloudtrail.amazonaws.com
```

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
| Root cannot act in a member account | SCP `deny-root-user`; root sessions started from the management account still work | a second lock if a root credential ever comes back |
| One audit trail | organization trail, all regions, management events, log file validation | a member account cannot stop it or reach its logs |
| Trail bucket | `cloudtrail-logs-org-<account-id>` in the management account, TLS only, versioned, written only by the trail, objects expire at `logs_retention_days` (90) | the only cost of the baseline: cents a month |
| The baseline cannot be undone from inside | SCP `baseline-protection` | see the list below |
| Only the regions you allow | SCP `region-allowlist`, from `allowed_regions`; global services are exempt, with the few regional ones the AWS example policy also exempts (KMS, ACM, Config, WAF), plus the account and billing consoles | nothing runs where nobody is looking |
| Spend alert | one monthly budget for the whole organization, e-mail at 50, 80 and 100% actual and 100% forecast | AWS has no spending cap; this is the warning |
| Accounts | each entry of `accounts` is created in the organization with its tags | a new account is born with everything above |

`baseline-protection` denies, in every member account:

- leaving the organization;
- creating, changing, stopping or deleting a trail;
- turning off EBS encryption or the snapshot block, deleting the access analyzer or archiving its findings,
  enabling an opt-in region, creating a default VPC again;
- launching an instance without IMDSv2, moving an instance back to IMDSv1, and using credentials an instance got
  through IMDSv1;
- creating an IAM user, access key, console password or service-specific credential;
- changing S3 Block Public Access, the snapshot block, the IMDS default or the security contact, unless the caller
  is `OrganizationAccountAccessRole`, the role this module applies the account baseline with;
- deleting that role, or changing its trust or permissions, from inside the account.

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

Terraform deletes a default VPC only when the resource is destroyed, so that one point is a script. Run it with
credentials of the account. Without arguments it only lists; `--delete` removes. It keeps any VPC with a network
interface in use, and reports and skips a region the account cannot reach. In a member account the region allowlist
denies the other regions, so their default VPCs stay, out of reach.

## Paid options

Recommended by the Well-Architected Framework, charged by AWS, **off by default**. **Not implemented yet**: this is
the design. Each will be one variable; turning one on enables the service for the whole organization, administered
from the management account.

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

## Well-Architected references

Each point comes from a best practice of the AWS Well-Architected Framework. The links go to the practice in the
[Security Pillar](https://docs.aws.amazon.com/wellarchitected/latest/security-pillar/welcome.html) or the
[Cost Optimization Pillar](https://docs.aws.amazon.com/wellarchitected/latest/cost-optimization-pillar/welcome.html).

| Point of the baseline | Best practice |
|---|---|
| One account per product line, no workloads in the management account | [SEC01-BP01 Separate workloads using accounts](https://docs.aws.amazon.com/wellarchitected/latest/security-pillar/sec_securely_operate_multi_accounts.html) |
| No root credentials in member accounts, `deny-root-user`, security contact | [SEC01-BP02 Secure account root user and properties](https://docs.aws.amazon.com/wellarchitected/latest/security-pillar/sec_securely_operate_aws_account.html) |
| No IAM users, access keys or console passwords | [SEC02-BP02 Use temporary credentials](https://docs.aws.amazon.com/wellarchitected/latest/security-pillar/sec_identities_unique.html) |
| SCPs `baseline-protection` and `region-allowlist` | [SEC03-BP05 Define permission guardrails for your organization](https://docs.aws.amazon.com/wellarchitected/latest/security-pillar/sec_permissions_define_guardrails.html) |
| Access analyzer `external-access`, S3 Block Public Access, snapshot sharing blocked | [SEC03-BP07 Analyze public and cross-account access](https://docs.aws.amazon.com/wellarchitected/latest/security-pillar/sec_permissions_analyze_cross_account.html) |
| Organization trail | [SEC04-BP01 Configure service and application logging](https://docs.aws.amazon.com/wellarchitected/latest/security-pillar/sec_detect_investigate_events_app_service_logging.html) |
| Trail bucket in one account, out of reach of the members | [SEC04-BP02 Capture logs, findings, and metrics in standardized locations](https://docs.aws.amazon.com/wellarchitected/latest/security-pillar/sec_detect_investigate_events_logs.html) |
| EBS encryption by default | [SEC08-BP02 Enforce encryption at rest](https://docs.aws.amazon.com/wellarchitected/latest/security-pillar/sec_protect_data_rest_encrypt.html), [SEC08-BP03 Automate data at rest protection](https://docs.aws.amazon.com/wellarchitected/latest/security-pillar/sec_protect_data_rest_automate_protection.html) |
| Budget with alerts | [COST02-BP05 Implement cost controls](https://docs.aws.amazon.com/wellarchitected/latest/cost-optimization-pillar/cost_govern_usage_controls.html), [COST03-BP05 Configure billing and cost management tools](https://docs.aws.amazon.com/wellarchitected/latest/cost-optimization-pillar/cost_monitor_usage_config_tools.html) |

Two points have no numbered practice of their own: IMDSv2 required and the removal of the default VPCs. They come from
the service guidance of Amazon EC2 and Amazon VPC, and from the AWS Foundational Security Best Practices standard.

The paid options:

| Option | Best practice |
|---|---|
| `guardduty`, `cloudtrail_data_events`, `cloudtrail_insights` | [SEC04-BP01 Configure service and application logging](https://docs.aws.amazon.com/wellarchitected/latest/security-pillar/sec_detect_investigate_events_app_service_logging.html) |
| `security_hub` | [SEC04-BP03 Correlate and enrich security alerts](https://docs.aws.amazon.com/wellarchitected/latest/security-pillar/sec_detect_investigate_events_security_alerts.html) |
| `config` | [SEC04-BP04 Initiate remediation for non-compliant resources](https://docs.aws.amazon.com/wellarchitected/latest/security-pillar/sec_detect_investigate_events_noncompliant_resources.html) |
| `inspector` | [SEC06-BP01 Perform vulnerability management](https://docs.aws.amazon.com/wellarchitected/latest/security-pillar/sec_protect_compute_vulnerability_management.html) |
| `macie` | [SEC07-BP03 Automate identification and classification](https://docs.aws.amazon.com/wellarchitected/latest/security-pillar/sec_data_classification_auto_classification.html) |
| `unused_access_analyzer` | [SEC03-BP04 Reduce permissions continuously](https://docs.aws.amazon.com/wellarchitected/latest/security-pillar/sec_permissions_continuous_reduction.html) |

The framework is revised by AWS from time to time and the numbers can move; the links are the reference.

## Limits

- SCPs do not apply to the management account. Keep workloads out of it.
- The region allowlist does not bind the management account either.
- The account baseline of a member account can only be applied through `OrganizationAccountAccessRole`; any other
  principal, an administrator included, is denied.
- Removing a region from `allowed_regions` makes the next apply try to turn off EBS encryption and delete the access
  analyzer there, which `baseline-protection` denies. Remove those resources from the state instead.
- Removing or renaming an entry of `accounts` is refused (`prevent_destroy`): it would take the account out of the
  organization. To let an account go on purpose, remove it from the state first.
- An Auto Scaling group whose launch template does not require IMDSv2 can still launch instances: service-linked
  roles are outside SCPs. The credentials of those instances are refused when they come through IMDSv1.
- The billing and operations alternate contacts of a member account are also changed only through
  `OrganizationAccountAccessRole`.
- `deny-root-user` and the IAM user ban have no exceptions, other than a root session started from the management
  account. A service that needs an IAM user or the root user in a member account will be denied.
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

Before the first apply in an organization that already runs workloads:

- Instances still using IMDSv1 lose every AWS call the moment `baseline-protection` is attached, the SSM agent
  included. Check the `MetadataNoToken` metric of EC2 in CloudWatch first.
- An account that joined by invitation may not have `OrganizationAccountAccessRole`. Create it, with its
  administrator permissions and a trust of the management account only, before the policies are attached:
  afterwards nobody in the account can create it or give it permissions.

Resources that already exist must be imported, or the first apply fails on duplicates.
[`examples/import`](examples/import/imports.tf) lists the `import` blocks for an organization set up by hand with this
same baseline.

## Out of the module

| What | Who owns it |
|---|---|
| IAM Identity Center, its users, groups and permission sets | the access process of the organization |
| Networks | [`terraform-aws-aedis-vpc`](https://github.com/aedis-build/terraform-aws-aedis-vpc) |
| Workloads and their own controls | the caller |
| Stopping workloads when the budget is reached | the caller (for example a function that scales services to zero) |

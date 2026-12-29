#!/usr/bin/env bash
# Removes the default VPC of every region of ONE account: the account of the credentials in the environment.
# Terraform deletes a default VPC only when the resource is destroyed, so this point of the baseline is a script,
# run once per account.
#
#   scripts/remove-default-vpcs.sh            # lists what would be removed; changes nothing
#   scripts/remove-default-vpcs.sh --delete   # removes
#
# A default VPC with any network interface is in use and is left alone. A region the account cannot reach (denied
# by the region allowlist, or not enabled) is reported and skipped.
set -euo pipefail

delete=false
case "${1:-}" in
  "") ;;
  --delete) delete=true ;;
  *) echo "usage: $0 [--delete]" >&2; exit 2 ;;
esac

account="$(aws sts get-caller-identity --query Account --output text)"
echo "account $account"

remove() { # region vpc; errexit does not act inside an if, so every step returns its own failure
  local region="$1" vpc="$2" igw subnet igws subnets
  igws="$(aws ec2 describe-internet-gateways --region "$region" --filters "Name=attachment.vpc-id,Values=$vpc" \
    --query 'InternetGateways[].InternetGatewayId' --output text)" || return 1
  for igw in $igws; do
    aws ec2 detach-internet-gateway --region "$region" --internet-gateway-id "$igw" --vpc-id "$vpc" || return 1
    aws ec2 delete-internet-gateway --region "$region" --internet-gateway-id "$igw" || return 1
  done
  subnets="$(aws ec2 describe-subnets --region "$region" --filters "Name=vpc-id,Values=$vpc" \
    --query 'Subnets[].SubnetId' --output text)" || return 1
  for subnet in $subnets; do
    aws ec2 delete-subnet --region "$region" --subnet-id "$subnet" || return 1
  done
  aws ec2 delete-vpc --region "$region" --vpc-id "$vpc"
}

failed=0
for region in $(aws ec2 describe-regions --query 'Regions[].RegionName' --output text); do
  if ! vpc="$(aws ec2 describe-vpcs --region "$region" --filters Name=is-default,Values=true \
    --query 'Vpcs[0].VpcId' --output text 2>/dev/null)"; then
    echo "$region: skipped (no access)"
    continue
  fi
  if [ "$vpc" = "None" ] || [ -z "$vpc" ]; then
    echo "$region: no default VPC"
    continue
  fi

  in_use="$(aws ec2 describe-network-interfaces --region "$region" --filters "Name=vpc-id,Values=$vpc" \
    --query 'length(NetworkInterfaces)' --output text)"
  if [ "$in_use" != "0" ]; then
    echo "$region: $vpc kept ($in_use network interfaces in use)"
    continue
  fi
  if [ "$delete" = false ]; then
    echo "$region: $vpc would be removed"
    continue
  fi

  if remove "$region" "$vpc"; then
    echo "$region: $vpc removed"
  else
    echo "$region: $vpc NOT removed (see the error above)"
    failed=1
  fi
done

exit "$failed"

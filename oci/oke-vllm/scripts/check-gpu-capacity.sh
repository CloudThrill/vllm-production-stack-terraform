#!/usr/bin/env bash
#
# check-gpu-capacity.sh - survey GPU shape availability across every AD of a region.
#
# Answers the two questions Terraform cannot: does this shape exist in this region,
# and are there free hosts right now? Both are independent of your service limits,
# so this works with GPU quota still at 0.
#
#   ./check-gpu-capacity.sh                          # default shapes, region from ~/.oci/config
#   ./check-gpu-capacity.sh us-phoenix-1             # default shapes, named region
#   ./check-gpu-capacity.sh us-ashburn-1 VM.GPU.A10.1 VM.GPU.L40S.1
#
# Env: OCI_PROFILE (default DEFAULT)
#
# Statuses:
#   AVAILABLE              shape is stocked here and has free hosts
#   OUT_OF_HOST_CAPACITY   stocked here, but full right now -> try another AD or region
#   HARDWARE_NOT_SUPPORTED not stocked in this AD at all    -> different shape or region
#   INVALID-SHAPE-NAME     OCI does not recognise the name  -> you mistyped it
#
set -uo pipefail

PROFILE="${OCI_PROFILE:-DEFAULT}"
OCI_CONFIG="${OCI_CLI_CONFIG_FILE:-$HOME/.oci/config}"

command -v oci >/dev/null 2>&1 || { echo "error: the 'oci' CLI is not on PATH" >&2; exit 1; }
[ -r "$OCI_CONFIG" ] || { echo "error: cannot read $OCI_CONFIG" >&2; exit 1; }

# Pull values out of the named profile. gsub(/\r/) matters: a config copied from
# Windows or WSL carries CRLF, and a trailing \r makes OCIDs fail as "Invalid parameter".
cfg() {
  awk -v p="[$PROFILE]" -v k="$2" '
    { gsub(/\r/,"") }
    $0==p {f=1; next}
    /^\[/ {f=0}
    f && index($0, k"=")==1 { sub("^"k"=",""); print; exit }
  ' "$1"
}

TENANCY="$(cfg "$OCI_CONFIG" tenancy)"
[ -n "$TENANCY" ] || { echo "error: no 'tenancy' in profile [$PROFILE] of $OCI_CONFIG" >&2; exit 1; }

REGION="${1:-}"
if [ -n "$REGION" ]; then shift; else REGION="$(cfg "$OCI_CONFIG" region)"; fi
[ -n "$REGION" ] || { echo "error: no region given and none in profile [$PROFILE]" >&2; exit 1; }

if [ "$#" -gt 0 ]; then
  SHAPES=("$@")
else
  SHAPES=(VM.GPU.A10.1 VM.GPU.A10.2 VM.GPU.L40S.1 VM.GPU.H100.1 VM.GPU3.1)
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "Region:  $REGION"
echo "Profile: $PROFILE"
echo

ADS="$(oci iam availability-domain list --compartment-id "$TENANCY" --profile "$PROFILE" \
        --region "$REGION" --query 'data[].name' --raw-output 2>/dev/null \
        | tr -d '[]", ' | grep -v '^$')"
if [ -z "$ADS" ]; then
  echo "error: could not list availability domains in $REGION (check the profile and that you are subscribed)" >&2
  exit 1
fi

printf '%-22s %-26s %s\n' "SHAPE" "AVAILABILITY DOMAIN" "STATUS"
printf '%-22s %-26s %s\n' "----------------------" "--------------------------" "----------------------"

# One shape per call on purpose: an unrecognised shape name makes the whole
# capacity-report request fail with 404, which would hide the valid shapes.
for shape in "${SHAPES[@]}"; do
  printf '[{"instanceShape":"%s"}]' "$shape" > "$TMP/one.json"
  for ad in $ADS; do
    out="$(oci compute compute-capacity-report create \
            --compartment-id "$TENANCY" --profile "$PROFILE" --region "$REGION" \
            --availability-domain "$ad" --shape-availabilities "file://$TMP/one.json" \
            --query 'data."shape-availabilities"[0]."availability-status"' \
            --raw-output 2>&1)"
    case "$out" in
      *NotAuthorizedOrNotFound*) status="INVALID-SHAPE-NAME" ;;
      *ServiceError*|*Error*|*Usage:*) status="QUERY-FAILED" ;;
      "") status="NO-DATA" ;;
      *) status="$out" ;;
    esac
    printf '%-22s %-26s %s\n' "$shape" "${ad##*:}" "$status"
    # An invalid name is invalid region-wide; no point repeating it per AD.
    [ "$status" = "INVALID-SHAPE-NAME" ] && break
  done
done

cat <<'EOT'

AVAILABLE              -> request the service limit for THIS region (limits are per region)
OUT_OF_HOST_CAPACITY   -> shape exists here but is full; try another AD or region
HARDWARE_NOT_SUPPORTED -> shape is not stocked in this AD; pick another shape or region
INVALID-SHAPE-NAME     -> OCI does not know that shape name
EOT

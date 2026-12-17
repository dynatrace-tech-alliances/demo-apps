#!/usr/bin/env bash
# Builds security-ops-triage.zip for upload to the Dynatrace Knowledge Base.
# The skill's links need the tenant URL (Assist opens relative links inside its own frame, where they break),
# so this fills in __DT_TENANT_URL__ in a temporary copy. The files in this repo keep the placeholder.
#
# Usage: ./build-zip.sh https://<environment-id>.apps.dynatrace.com
#        ./build-zip.sh            (uses the environment of the current dtctl context)
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
TENANT_URL="${1:-}"
if [[ -z "$TENANT_URL" ]]; then
  ctx="$(dtctl config current-context --no-agent)"
  TENANT_URL="$(dtctl config describe-context "$ctx" --plain --no-agent | awk '/[Ee]nvironment|URL/ && /https:\/\// {for (i=1;i<=NF;i++) if ($i ~ /^https:\/\//) {print $i; exit}}')"
fi
TENANT_URL="${TENANT_URL%/}"
[[ "$TENANT_URL" =~ ^https://[^/]+$ ]] || { echo "need a tenant URL like https://abc12345.apps.dynatrace.com (got '${TENANT_URL}')" >&2; exit 1; }

STAGE="$(mktemp -d)"; trap 'rm -rf "$STAGE"' EXIT
cp -R "${SCRIPT_DIR}/security-ops-triage/SKILL.md" "${SCRIPT_DIR}/security-ops-triage/references" "$STAGE/"
find "$STAGE" -name '*.md' -exec sed -i.bak "s#__DT_TENANT_URL__#${TENANT_URL}#g" {} \;
find "$STAGE" -name '*.bak' -delete
if grep -rq "__DT_TENANT_URL__" "$STAGE"; then echo "placeholder left in the build" >&2; exit 1; fi

rm -f "${SCRIPT_DIR}/security-ops-triage.zip"
(cd "$STAGE" && zip -q -r -X "${SCRIPT_DIR}/security-ops-triage.zip" SKILL.md references -x '*.DS_Store')
echo "built ${SCRIPT_DIR}/security-ops-triage.zip for ${TENANT_URL}"
unzip -l "${SCRIPT_DIR}/security-ops-triage.zip"

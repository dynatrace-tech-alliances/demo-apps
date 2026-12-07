#!/usr/bin/env bash
# Sourced by create-aks-cluster.sh and verify-aks.sh (not run directly).
# Loads ./.env and checks that it exists and that every required variable is set
# to a real value, not empty and not an unedited placeholder from env.template.
#
# Usage: source ./check-env.sh VAR1 VAR2 ...
# Set ENV_FILE to load a different file (default ./.env), e.g. ENV_FILE=.env source ../check-env.sh ...

_envfile="${ENV_FILE:-.env}"
if [ ! -f "$_envfile" ]; then
  echo "ERROR: $_envfile not found in $(pwd). Run: cp env.template $_envfile, then edit the values." >&2
  return 1 2>/dev/null || exit 1
fi

set -a
# shellcheck disable=SC1091
source "$_envfile"
set +a

_env_errors=0
for _var in "$@"; do
  eval "_val=\"\${$_var:-}\""   # portable indirect lookup (works in bash and zsh)
  if [ -z "$_val" ]; then
    echo "ERROR: $_var is not set in $_envfile" >&2
    _env_errors=$((_env_errors + 1))
  elif [[ "$_val" == *SAMPLE* || "$_val" == *"{your-env-id}"* || "$_val" == 00000000-0000-0000-0000-* || "$_val" == 203.0.113.* || "$_val" == my-astroshop* ]]; then
    echo "ERROR: $_var still has the env.template placeholder value ($_val)" >&2
    _env_errors=$((_env_errors + 1))
  fi
done

if [ "$_env_errors" -ne 0 ]; then
  echo "Fix the $_env_errors value(s) above in .env and re-run." >&2
  return 1 2>/dev/null || exit 1
fi
echo "OK: $_envfile found and all required values are set (${*})"

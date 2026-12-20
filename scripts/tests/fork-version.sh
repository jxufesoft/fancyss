#!/bin/sh
# Verify the monotonic +10000 fork version namespace used by fork auto-update.
set -eu

repo=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
script="$repo/scripts/update_fork_version.sh"
fail() {
	printf 'FAIL: %s\n' "$1" >&2
	exit 1
}

[ "$(sh "$script" 3.6.11 3.6.11)" = "3.6.10011" ] || fail "initial fork version"
[ "$(sh "$script" 3.6.11 3.6.10011)" = "3.6.10012" ] || fail "same upstream version must bump fork sequence"
[ "$(sh "$script" 3.6.12 3.6.10011)" = "3.6.10012" ] || fail "upstream patch increment"
[ "$(sh "$script" 3.7.0 3.6.10099)" = "3.7.10000" ] || fail "upstream minor increment"
[ "$(sh "$script" 3.6.11 3.7.2)" = "3.7.3" ] || fail "current fork branch newer than upstream base"

if sh "$script" 3.6 invalid >/dev/null 2>&1; then
	fail "invalid version should be rejected"
fi

echo "PASS: fork-version (initial, sequence, patch, minor, invalid)"

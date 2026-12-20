#!/bin/sh
# Print the next monotonic fork release version. The +10000 namespace keeps
# fork packages newer than the matching upstream package on the same minor.
set -eu

if [ "$#" -ne 2 ]; then
	printf 'usage: %s upstream-version current-fork-version\n' "$0" >&2
	exit 2
fi

awk -v upstream="$1" -v current="$2" '
	function valid(value, parts) {
		if (split(value, parts, ".") != 3) return 0
		for (i = 1; i <= 3; i++)
			if (parts[i] !~ /^[0-9]+$/ || length(parts[i]) > 9) return 0
		return 1
	}
	BEGIN {
		if (!valid(upstream, u) || !valid(current, c)) exit 2
		base_major = u[1] + 0
		base_minor = u[2] + 0
		base_patch = u[3] + 10000
		current_major = c[1] + 0
		current_minor = c[2] + 0
		current_patch = c[3] + 0

		current_newer = current_major > base_major ||
			(current_major == base_major && current_minor > base_minor) ||
			(current_major == base_major && current_minor == base_minor && current_patch >= base_patch)
		if (current_newer) {
			printf "%d.%d.%d\n", current_major, current_minor, current_patch + 1
		} else {
			printf "%d.%d.%d\n", base_major, base_minor, base_patch
		}
	}
'

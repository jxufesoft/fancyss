#!/bin/sh
# The router must auto-update from the fork packages that contain the custom
# DNS policy. Also validate the controlled upstream-sync release workflow.
set -eu

repo=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
update="$repo/fancyss/scripts/ss_update.sh"
rules="$repo/fancyss/scripts/ss_rule_update.sh"
web="$repo/fancyss/webs/Module_shadowsocks.asp"
workflow="$repo/.github/workflows/sync-upstream-release.yml"
tmp_compare=$(mktemp)
trap 'rm -f "$tmp_compare"' EXIT

fail() {
	printf 'FAIL: %s\n' "$1" >&2
	exit 1
}

grep -Fq 'main_url="https://raw.githubusercontent.com/jxufesoft/fancyss/3.0/packages"' "$update" ||
	fail "plugin updater is not pinned to fork packages"
grep -Fq 'raw.githubusercontent.com/hq450/fancyss/3.0/packages' "$update" &&
	fail "plugin updater still contains upstream package URL"
grep -Fq 'URL_MAIN="https://raw.githubusercontent.com/jxufesoft/fancyss/3.0/rules_ng2"' "$rules" ||
	fail "rule updater is not pinned to fork rules"
grep -Fq 'raw.githubusercontent.com/hq450/fancyss/3.0/rules_ng2' "$rules" &&
	fail "rule updater still contains upstream URL"
grep -Fq "url: 'https://raw.githubusercontent.com/jxufesoft/fancyss/3.0/packages/version.json.js'" "$web" ||
	fail "UI version check is not pinned to fork"
grep -Fq "url: 'https://raw.githubusercontent.com/hq450/fancyss/3.0/packages/version.json.js'" "$web" &&
	fail "UI version check still contains upstream URL"

version=$(tr -d '\r\n' < "$repo/fancyss/ss/version")
awk -v version="$version" 'BEGIN {
	n = split(version, p, ".")
	if (n != 3 || p[3] < 10000) exit 1
}' || fail "installed fork version does not use the fork namespace: $version"

sed -n '/^update_compare() {/,/^}/p' "$repo/fancyss/scripts/ss_update_common.sh" > "$tmp_compare"
. "$tmp_compare"
[ "$(update_compare 3.6.11 "$version")" = "-1" ] ||
	fail "official same-minor release is not recognized as older than fork"
[ "$(update_compare "$version" 3.6.11)" = "1" ] ||
	fail "fork release is not recognized as newer than official"

python3 - "$workflow" <<'PY'
import sys, yaml
path=sys.argv[1]
text=open(path,encoding='utf-8').read()
data=yaml.load(text, Loader=yaml.BaseLoader)
assert data['permissions']['contents']=='write'
assert data['concurrency']['group']=='fancyss-rules-auto-update'
triggers = data.get('on', data.get(True))
assert 'schedule' in triggers and 'workflow_dispatch' in triggers
assert data['jobs']['sync-release']['steps'][0]['with']['submodules']=='recursive'
assert 'git merge --no-commit --no-ff upstream/3.0' in text
assert 'refusing to publish' in text
assert text.index('Test merged source') < text.index('Bump fork version and rebuild all packages')
assert text.index('Bump fork version and rebuild all packages') < text.index('Push tested merge or fork release')
assert './build.sh' in text
PY

echo "PASS: fork-update-channel (plugin/rules/UI fork URLs, version ordering, controlled workflow)"

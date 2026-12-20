#!/bin/sh
# Regression coverage for the SmartDNS policy that promotes every preset
# classified as policy=proxy into the gfw group, including more-specific
# domains from live rule files. ChinaDNS-NG must remain outside this feature.
set -eu

repo=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

fail() {
	printf 'FAIL: %s\n' "$1" >&2
	exit 1
}

. "$repo/fancyss/scripts/ss_common_util.sh"

cat > "$tmp/presets.json" <<'EOF'
[
  {"id":"google","policy":"proxy","site":["google"]},
  {"id":"apple","policy":"proxy","site":["apple"]},
  {"id":"social","policy":"proxy","site":["social-media"]},
  {"id":"future","policy":"proxy","site":["missing-provider"]},
  {"id":"google-cn","policy":"direct","site":["google-cn"]},
  {"id":"check","policy":"neutral","site":["connectivity-check"]}
]
EOF
printf 'geosite-test\n' > "$tmp/geosite.dat"
cat > "$tmp/geotool" <<EOF
#!/bin/sh
set -eu
category=""
while [ "\$#" -gt 0 ]; do
	case "\$1" in
	-c) shift; category="\$1" ;;
	esac
	shift
done
printf '%s\n' "\$category" >> "$tmp/categories.log"
case "\$category" in
google) printf 'google.com\nDL.google.com\nyoutube.com\n' ;;
apple) printf 'apple.com\napps.apple.com\nicloud.com\n' ;;
social-media) printf 'facebook.com\ninstagram.com\nwhatsapp.net\nfacebook.com\n' ;;
missing-provider) exit 1 ;;
*) exit 2 ;;
esac
EOF
chmod +x "$tmp/geotool"
echo_date() { printf '%s\n' "$*" >> "$tmp/echo.log"; }

fss_collect_foreign_proxy_domains "$tmp/base.txt" \
	"$tmp/presets.json" "$tmp/geosite.dat" "$tmp/geotool" ||
	fail "foreign proxy base collection failed"

cat > "$tmp/base.expected" <<'EOF'
google.com
dl.google.com
youtube.com
apple.com
apps.apple.com
icloud.com
facebook.com
instagram.com
whatsapp.net
EOF
diff -u "$tmp/base.expected" "$tmp/base.txt" || fail "foreign proxy base list differs"
grep -Fxq google-cn "$tmp/categories.log" && fail "direct category was exported"
grep -Fxq connectivity-check "$tmp/categories.log" && fail "neutral category was exported"
grep -Fq 'missing-provider' "$tmp/categories.log" || fail "new proxy category was not attempted"
grep -Fq '已跳过 1 个' "$tmp/echo.log" || fail "missing category warning was not logged"

printf 'support.apple.com\nwww.facebook.com\nwww.example.cn\n' > "$tmp/chnlist.txt"
printf 'maps.apple.com\n' > "$tmp/white_list.txt"
printf 'developer.apple.com\n' > "$tmp/ss_node_domains.txt"
printf 'idmsa.apple.com\n' > "$tmp/ss_node_domains_airport_1.txt"
printf 'www.google.com\n' > "$tmp/ss_shunt_proxy.txt"
printf 'translate.google.com\n' > "$tmp/black_list.txt"
printf 'www.youtube.com\n' > "$tmp/gfwlist.txt"
printf 'android.google.com\n' > "$tmp/rotlist.txt"

fss_expand_foreign_proxy_domains "$tmp/base.txt" "$tmp/effective.txt" \
	"$tmp/chnlist.txt" "$tmp/gfwlist.txt" "$tmp/rotlist.txt" \
	"$tmp/white_list.txt" "$tmp/black_list.txt" "$tmp/ss_node_domains.txt" \
	$tmp/ss_node_domains_airport_*.txt "$tmp/ss_shunt_proxy.txt" "$tmp/missing-file" ||
	fail "foreign policy expansion failed"

for domain in support.apple.com www.facebook.com maps.apple.com \
	developer.apple.com idmsa.apple.com www.google.com translate.google.com \
	www.youtube.com android.google.com
do
	grep -Fqx "$domain" "$tmp/effective.txt" ||
		fail "more-specific provider domain was not promoted: $domain"
done
grep -Fqx 'www.example.cn' "$tmp/effective.txt" &&
	fail "unrelated China domain entered the foreign provider policy"

# Runtime generation and SmartDNS config integration.
runtime="$tmp/runtime"
mkdir -p "$runtime"
sed -n '/^runtime_base_rules_stamp() {/,/^}/p; /^ensure_runtime_base_rules() {/,/^}/p' \
	"$repo/fancyss/ss/ssconfig.sh" |
	sed \
		-e "s|/tmp/|$runtime/|g" \
		-e "s|/koolshare/bin/geotool|$tmp/geotool|g" \
		-e "s|/koolshare/ss/rules_ng2/dat/geosite.dat|$tmp/geosite.dat|g" \
		-e "s|/koolshare/ss/rules_ng2/dat/geoip.dat|$tmp/geoip.dat|g" \
		-e "s|/koolshare/ss/rules_ng2/meta/presets.json|$tmp/presets.json|g" > "$tmp/ensure.sh"
. "$tmp/ensure.sh"

# The integration geotool handles both the base batch plan and category export.
cat > "$tmp/geotool" <<EOF
#!/bin/sh
set -eu
if [ "\${1:-}" = batch-export ]; then
	plan=""
	while [ "\$#" -gt 0 ]; do
		[ "\$1" = --plan ] && { shift; plan="\$1"; }
		shift
	done
	while IFS='|' read -r family kind category output; do
		case "\$category" in
		cn) printf 'support.apple.com\nwww.example.cn\n' > "\$output" ;;
		gfw) printf 'www.google.com\n' > "\$output" ;;
		rotlist) printf 'android.google.com\n' > "\$output" ;;
		block-list) printf 'blocked.example\n' > "\$output" ;;
		esac
	done < "\$plan"
	exit 0
fi
category=""
while [ "\$#" -gt 0 ]; do
	[ "\$1" = -c ] && { shift; category="\$1"; }
	shift
done
case "\$category" in
google) printf 'google.com\ndl.google.com\n' ;;
apple) printf 'apple.com\nsupport.apple.com\n' ;;
social-media) printf 'facebook.com\ninstagram.com\n' ;;
*) exit 1 ;;
esac
EOF
chmod +x "$tmp/geotool"
printf 'geosite-test\n' > "$tmp/geosite.dat"
printf 'geoip-test\n' > "$tmp/geoip.dat"
: > "$tmp/categories.log"
FSS_RUNTIME_BASE_RULES_READY=0
ss_basic_dns_plan=2
ensure_runtime_base_rules || fail "SmartDNS base rule integration failed"
grep -Fqx facebook.com "$runtime/fss_smartdns_vendor_base.txt" ||
	fail "runtime vendor base is missing a preset provider"

# ChinaDNS selection must not require or generate the SmartDNS-only policy.
rm -f "$runtime/fss_smartdns_vendor_base.txt"
FSS_RUNTIME_BASE_RULES_READY=0
ss_basic_dns_plan=1
ensure_runtime_base_rules || fail "ChinaDNS base rule path regressed"
[ ! -e "$runtime/fss_smartdns_vendor_base.txt" ] ||
	fail "ChinaDNS path generated SmartDNS vendor policy"

dns_dir="$tmp/dns"
mkdir -p "$dns_dir"
printf 'support.apple.com\nwww.example.cn\n' > "$dns_dir/chnlist.txt"
printf 'www.google.com\n' > "$dns_dir/gfwlist.txt"
printf 'android.google.com\n' > "$dns_dir/rotlist.txt"
printf 'apple.com\nmaps.apple.com\n' > "$dns_dir/white_list.txt"
printf 'translate.google.com\n' > "$dns_dir/black_list.txt"
printf 'developer.apple.com\n' > "$dns_dir/ss_node_domains.txt"
printf 'idmsa.apple.com\n' > "$dns_dir/ss_node_domains_airport_1.txt"
printf 'www.youtube.com\n' > "$dns_dir/ss_shunt_proxy.txt"
cp "$tmp/base.txt" "$dns_dir/fss_smartdns_vendor_base.txt"

. "$repo/fancyss/scripts/ss_dns_smartdns.sh"
sed -n '/^smartdns_generate_runtime_conf() {/,/^}/p' "$repo/fancyss/scripts/ss_dns_smartdns.sh" |
	sed "s|/tmp/|$dns_dir/|g" > "$tmp/smartdns-gen.sh"
. "$tmp/smartdns-gen.sh"

FSS_DNS_TMP_DIR="$dns_dir"
AIRPORT_DNS_ACTIVE=0
ss_basic_dns_serverx=0
ss_basic_block_resov=0
curr_node_hash="test"
SMRT_CACHE_ENABLE=1
SMRT_CACHE_SIZE=4096
SMRT_CACHE_PREFETCH=0
SMRT_CACHE_SERVE_EXPIRED=0
SMRT_CACHE_SERVE_EXPIRED_TTL=0
SMRT_CACHE_SERVE_EXPIRED_REPLY_TTL=0
SMRT_CACHE_PERSIST=1
SMRT_CACHE_CHECKPOINT=86400
SMRT_CACHE_TTL_MIN=0
SMRT_CACHE_TTL_MAX=0
SMRT_CACHE_TTL_REPLY_MAX=0
get_runtime_proxy_mode() { printf '4\n'; }
generate_runtime_hosts_file() { :; }
generate_smartdns_whitelist_file() { :; }
fss_airport_special_iter_active_tsv() { :; }
fss_airport_runtime_iter_targets_tsv() { :; }
smartdns_write_chnlist_noipset_domains() { : > "$dns_dir/smartdns_chnlist_noipset.txt"; }
smartdns_write_nocache_domains() { : > "$1"; }
smartdns_load_cache_cfg() { :; }
smartdns_append_ipv6_policy() { :; }
smartdns_append_group_servers() { :; }

for mode in 1 2 3; do
	smartdns_generate_runtime_conf "$dns_dir/mode${mode}.conf" "$mode" "" ||
		fail "SmartDNS mode $mode generation failed"
	grep -Fqx "domain-set -name vendor_foreign -file $dns_dir/fss_smartdns_vendor_foreign.txt" \
		"$dns_dir/mode${mode}.conf" || fail "mode $mode missing vendor_foreign set"
	grep -Fqx 'domain-rules /domain-set:vendor_foreign/ -p #4:gfwlist,#6:gfwlist6 -c none -n gfw' \
		"$dns_dir/mode${mode}.conf" || fail "mode $mode missing forced gfw rule"
done
for domain in support.apple.com maps.apple.com developer.apple.com \
	idmsa.apple.com translate.google.com www.youtube.com android.google.com
do
	grep -Fqx "$domain" "$dns_dir/fss_smartdns_vendor_foreign.txt" ||
		fail "effective SmartDNS policy missing $domain"
done

vendor_line=$(grep -n '^domain-rules /domain-set:vendor_foreign/' "$dns_dir/mode2.conf" | cut -d: -f1)
chn_line=$(grep -n '^domain-rules /domain-set:chnlist/' "$dns_dir/mode2.conf" | cut -d: -f1)
gfw_line=$(grep -n '^domain-rules /domain-set:gfwlist/' "$dns_dir/mode2.conf" | cut -d: -f1)
[ "$vendor_line" -gt "$chn_line" ] && [ "$vendor_line" -gt "$gfw_line" ] ||
	fail "vendor rule is not after generic CHN/GFW rules"

vendor_cache=$(awk '$1 == "cache-file" {print $2; exit}' "$dns_dir/mode2.conf")
rm -f "$dns_dir/fss_smartdns_vendor_base.txt"
smartdns_generate_runtime_conf "$dns_dir/no-vendor.conf" 2 "" ||
	fail "SmartDNS generation without vendor policy failed"
plain_cache=$(awk '$1 == "cache-file" {print $2; exit}' "$dns_dir/no-vendor.conf")
[ "$vendor_cache" != "$plain_cache" ] || fail "vendor policy did not isolate cache"
grep -q '^domain-rules /domain-set:vendor_foreign/' "$dns_dir/no-vendor.conf" &&
	fail "stale vendor rule remained after base removal"
[ ! -e "$dns_dir/fss_smartdns_vendor_foreign.txt" ] ||
	fail "stale effective vendor policy remained after base removal"

git -C "$repo" diff --quiet -- fancyss/scripts/ss_dns_chinadns.sh ||
	fail "ChinaDNS-NG implementation was modified"

echo "PASS: smartdns-foreign-policy (dynamic presets, overrides, modes, cache, scope)"

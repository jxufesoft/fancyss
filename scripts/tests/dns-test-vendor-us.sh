#!/bin/sh
# Regression test for the Apple US / Google US DNS diagnostic buttons and
# backend result files. Existing China tests must keep their original lists.
set -eu

repo=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

fail() {
	printf 'FAIL: %s\n' "$1" >&2
	exit 1
}

mkdir -p "$tmp/upload"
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
printf '%s\n' "\$category" >> "$tmp/geotool-categories.log"
case "\$category" in
apple) printf 'apple.com\nwww.apple.com\nAPPLE.COM\ndeveloper.apple.com\n' ;;
google) printf 'google.com\nwww.google.com\nGOOGLE.COM\ndl.google.com\n' ;;
apple-cn) printf 'apps.apple.com\nsupport.apple.com\n' ;;
google-cn) printf 'dl.google.com\nfonts.googleapis.com\n' ;;
*) exit 1 ;;
esac
EOF
chmod +x "$tmp/geotool"

sed -n '/^resolv_test(){/,/^}/p' "$repo/fancyss/scripts/ss_dns_test.sh" |
	sed \
		-e "s|/koolshare/bin/geotool|$tmp/geotool|g" \
		-e "s|/koolshare/ss/rules_ng2/dat/geosite.dat|$tmp/geosite.dat|g" \
		-e "s|/tmp/upload/|$tmp/upload/|g" > "$tmp/resolv-test.sh"
. "$tmp/resolv-test.sh"

http_response() { printf '%s\n' "$1"; }
usleep() { :; }
shuf() { cat; }
test() { echo DOMAINS ${LISTS_FILE}; }

resolv_test 7 >/dev/null
grep -Fq 'DOMAINS apple.com www.apple.com developer.apple.com' \
	"$tmp/upload/dns_cdn_apple_us.txt" ||
	fail "Apple US test did not use the deduplicated apple category"
grep -Fq 'XU6J03M6' "$tmp/upload/dns_cdn_apple_us.txt" ||
	fail "Apple US result is missing the completion marker"

resolv_test 8 >/dev/null
grep -Fq 'DOMAINS google.com www.google.com dl.google.com' \
	"$tmp/upload/dns_cdn_google_us.txt" ||
	fail "Google US test did not use the deduplicated google category"
grep -Fq 'XU6J03M6' "$tmp/upload/dns_cdn_google_us.txt" ||
	fail "Google US result is missing the completion marker"

resolv_test 2 >/dev/null
grep -Fq 'DOMAINS apps.apple.com support.apple.com' "$tmp/upload/dns_cdn_apple.txt" ||
	fail "Apple China test list changed"
resolv_test 3 >/dev/null
grep -Fq 'DOMAINS dl.google.com fonts.googleapis.com' "$tmp/upload/dns_cdn_google.txt" ||
	fail "Google China test list changed"

cat > "$tmp/categories.expected" <<'EOF'
apple
google
apple-cn
google-cn
EOF
diff -u "$tmp/categories.expected" "$tmp/geotool-categories.log" ||
	fail "backend category mapping changed"

web="$repo/fancyss/webs/Module_shadowsocks.asp"
grep -Fq 'onclick="dns_test(7)">测试apple us</a>' "$web" ||
	fail "Apple US button is missing"
grep -Fq 'onclick="dns_test(8)">测试google us</a>' "$web" ||
	fail "Google US button is missing"
grep -Fq 'dns_log["ss_basic_logname"] = "dns_cdn_apple_us"' "$web" ||
	fail "Apple US log name mapping is missing"
grep -Fq 'dns_log["ss_basic_logname"] = "dns_cdn_google_us"' "$web" ||
	fail "Google US log name mapping is missing"
grep -Fq "var file = '/_temp/dns_cdn_apple_us.txt'" "$web" ||
	fail "Apple US result file mapping is missing"
grep -Fq "var file = '/_temp/dns_cdn_google_us.txt'" "$web" ||
	fail "Google US result file mapping is missing"

echo "PASS: dns-test-vendor-us (buttons, UI mappings, backend categories, China regressions)"

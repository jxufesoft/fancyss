#!/bin/sh
# Zero-side-effect shared utility library for fancyss scripts.
# No DBus reads/writes, no file I/O, no forks at source time.

[ "${FSS_COMMON_UTIL_LOADED:-0}" = "1" ] && return 0
FSS_COMMON_UTIL_LOADED=1

run() {
	env -i PATH=${PATH} "$@"
}

run_bg() {
	env -i PATH=${PATH} "$@" >/dev/null 2>&1 &
}

__timeout_run() {
	# Usage: __timeout_run <seconds> <cmd...>
	# Always uses bundled /koolshare/bin/timeout-zig (GNU semantics, returns 124 on timeout).
	local _t="$1"
	local _rc=0
	shift

	[ -z "${1}" ] && return 127

	env -i PATH="${PATH}" ${TZ:+TZ="${TZ}"} /koolshare/bin/timeout-zig -k 2 "${_t}" "$@"
	_rc=$?
	[ "${_rc}" = "137" ] && return 124
	return "${_rc}"
}

run5() {
	__timeout_run 5 "$@"
}

get_type_name() {
	case "$1" in
	0) echo "SS" ;;
	1) echo "SSR" ;;
	3) echo "V2Ray" ;;
	4) echo "Xray" ;;
	5) echo "Trojan" ;;
	6) echo "NaïveProxy" ;;
	7) echo "TUIC" ;;
	8) echo "Hysteria2" ;;
	9) echo "AnyTLS" ;;
	10) echo "Chain" ;;
	*) echo "未知协议" ;;
	esac
}

# Pure-shell IPv4 validation (0 forks).
fss_valid_ip4() {
	local raw="$1" o1="" o2="" o3="" o4="" extra=""
	case "${raw}" in
	*.*.*.*)
		case "${raw}" in
		*[!0-9.]*|.*|*.|*..*) return 1 ;;
		esac
		IFS='.' read -r o1 o2 o3 o4 extra <<-EOF
		${raw}
		EOF
		[ -z "${extra}" ] && [ -n "${o1}" ] && [ -n "${o2}" ] && [ -n "${o3}" ] && [ -n "${o4}" ] &&
		[ "${o1}" -le 255 ] 2>/dev/null && [ "${o2}" -le 255 ] 2>/dev/null &&
		[ "${o3}" -le 255 ] 2>/dev/null && [ "${o4}" -le 255 ] 2>/dev/null
		return $?
		;;
	esac
	return 1
}

# Pure-shell IPv4 validation (0 forks) + POSIX-safe IPv6 validation (no PCRE \d/\s).
# Returns: 0 = IPv4, 1 = IPv6, 2 = invalid.
fss_valid_ip46() {
	local raw="$1"
	[ -n "${raw}" ] || return 2
	fss_valid_ip4 "${raw}" && return 0
	case "${raw}" in
	*:*)
		local addr="${raw%%\%*}"
		printf '%s\n' "${addr}" | awk '
			function v4(s, a, i) {
				if (split(s, a, ".") != 4) return 0
				for (i = 1; i <= 4; i++) if (a[i] !~ /^[0-9]+$/ || length(a[i]) > 3 || a[i]+0 > 255) return 0
				return 1
			}
			{
				s = $0
				if (s ~ /[^0-9A-Fa-f:.]/ || s ~ /:::/ || s ~ /::.*::/ || s ~ /^:[^:]/ || s ~ /[^:]:$/) exit 1
				shortened = (s ~ /::/)
				if (!shortened && (s ~ /^:/ || s ~ /:$/)) exit 1
				has_v4 = (index(s, ".") > 0)
				if (has_v4) {
					n = split(s, p, ":")
					if (!v4(p[n])) exit 1
					sub(/:[^:]+$/, "", s)
					if (s == "") exit 1
					s = s ":0:0"
				}
				n = split(s, a, ":")
				for (i = 1; i <= n; i++) if (a[i] != "" && (length(a[i]) > 4 || a[i] !~ /^[0-9A-Fa-f]+$/)) exit 1
				gsub(/::/, " ", s); gsub(/:/, " ", s)
				cnt = split(s, b, " ")
				if (shortened ? (cnt < 8) : (cnt == 8)) exit 0
				exit 1
			}
		' && return 1
		;;
	esac
	return 2
}

set_skin() {
	local UI_TYPE="ASUSWRT"
	local SC_SKIN=$(nvram get sc_skin)
	if [ -r /www/css/difference.css ] && grep -q "2ED9C3" /www/css/difference.css 2>/dev/null; then
		UI_TYPE="TS"
	elif [ -r /www/form_style.css ]; then
		UI_TYPE=$(awk '
			/\.tab_NW:hover\{/ { want = 2; next }
			want > 0 {
				want--
				if (/background/) {
					line = $0
					gsub(/,/, "", line)
					if (index(line, "2071044")) { ui = "ROG"; exit }
					if (index(line, "D0982C")) { ui = "TUF"; exit }
					if (index(line, "4F5B5F")) { ui = "ASUSWRT"; exit }
				}
			}
			END { print (ui != "" ? ui : "ASUSWRT") }
		' /www/form_style.css 2>/dev/null)
		[ -n "${UI_TYPE}" ] || UI_TYPE="ASUSWRT"
	fi
	if [ -z "${SC_SKIN}" -o "${SC_SKIN}" != "${UI_TYPE}" ]; then
		nvram set sc_skin="${UI_TYPE}"
		nvram commit
	fi
}

fss_dbus_set_if_diff() {
	local key="$1" val="$2" cur=""
	eval "cur=\${${key}:-}"
	if [ "${cur}" != "${val}" ]; then
		eval "${key}=\$val"
		dbus set "${key}=${val}"
	fi
}

# Lightweight fingerprint for SmartDNS chnlist_noipset derived list.
# Reuses .fss_base_rules.stamp (geosite/geoip md5) when available to avoid re-hashing
# 1.5MB+ of chnlist/gfwlist/rotlist on every restart or shunt hot-reload.
smartdns_chnlist_noipset_sig() {
	local shunt_proxy_file="${1:-}"
	local dns_dir="${FSS_DNS_TMP_DIR:-/tmp}"
	local base_stamp="" out="" sum="" path="" sig=""
	if [ -s "${dns_dir}/.fss_base_rules.stamp" ] && [ -s "${dns_dir}/chnlist.txt" ] && [ -s "${dns_dir}/gfwlist.txt" ] && [ -s "${dns_dir}/rotlist.txt" ]; then
		read -r base_stamp < "${dns_dir}/.fss_base_rules.stamp" 2>/dev/null || base_stamp=""
	fi
	if [ -n "${base_stamp}" ]; then
		out="$(md5sum "${dns_dir}/black_list.txt" "${dns_dir}/white_list.txt" ${shunt_proxy_file:+"${shunt_proxy_file}"} 2>/dev/null || true)"
		sig="v2:${base_stamp}"
	else
		out="$(md5sum "${dns_dir}/chnlist.txt" "${dns_dir}/gfwlist.txt" "${dns_dir}/black_list.txt" "${dns_dir}/rotlist.txt" "${dns_dir}/white_list.txt" ${shunt_proxy_file:+"${shunt_proxy_file}"} 2>/dev/null || true)"
		sig="v2:raw"
	fi
	while read -r sum path; do
		[ -n "${sum}" ] && sig="${sig}|${path##*/}=${sum}"
	done <<-EOF
	${out}
	EOF
	printf '%s\n' "${sig}"
}

# Collect every geosite category that the current rules classify as a proxy
# service collection. Presets are the project's own policy manifest, so new
# overseas providers added by rule updates are picked up without a second list.
fss_collect_foreign_proxy_domains() {
	local outfile="$1"
	local presets_file="$2"
	local geosite_file="$3"
	local geotool_bin="$4"
	local rawfile="${outfile}.raw.$$"
	local category_file="${outfile}.category.$$"
	local categories="" category=""
	local skipped=0

	[ -n "${outfile}" ] && [ -r "${presets_file}" ] && [ -s "${geosite_file}" ] &&
		[ -x "${geotool_bin}" ] || return 1
	categories="$(jq -r '
		.[] | select((.policy // "") == "proxy") | .site[]?
	' "${presets_file}" 2>/dev/null | awk '
		/^[a-z0-9][a-z0-9-]*$/ && !seen[$0]++ { print }
	')"
	if [ -z "${categories}" ]; then
		echo_date "presets 中没有可用的 proxy 域名分类。"
		return 1
	fi
	: > "${rawfile}" || return 1
	for category in ${categories}; do
		if "${geotool_bin}" export -i "${geosite_file}" -c "${category}" -f domain > "${category_file}" 2>/dev/null &&
			[ -s "${category_file}" ]; then
			cat "${category_file}" >> "${rawfile}"
		else
			skipped=$((skipped + 1))
		fi
	done
	rm -f "${category_file}"
	if [ "${skipped}" -gt 0 ]; then
		echo_date "SmartDNS 海外策略：已跳过 ${skipped} 个当前 geosite 中不存在的 proxy 分类。"
	fi
	if [ ! -s "${rawfile}" ] ||
		! fss_write_foreign_proxy_domains "${outfile}" "${rawfile}"; then
		rm -f "${rawfile}"
		return 1
	fi
	rm -f "${rawfile}"
}

# Normalize a foreign-provider domain set and optionally include more-specific
# domains from other SmartDNS rule files when covered by one of its suffixes.
# The effective list is rendered by the last same-domain rule, so domestic
# exceptions cannot override a provider's forced gfw policy.
fss_write_foreign_proxy_domains() {
	local outfile="$1"
	local vendor_raw="$2"
	local tmpfile="${outfile}.$$"

	[ -n "${outfile}" ] && [ -r "${vendor_raw}" ] || return 1
	shift 2
	awk '
		BEGIN {
			for (i = 2; i < ARGC; i++) {
				probe = ""
				result = (getline probe < ARGV[i])
				close(ARGV[i])
				if (result < 0) ARGV[i] = ""
			}
		}
		function normalize(value) {
			sub(/\r$/, "", value)
			sub(/#.*/, "", value)
			gsub(/^[ \t]+|[ \t]+$/, "", value)
			sub(/^\*\./, "", value)
			sub(/^\./, "", value)
			sub(/\.$/, "", value)
			return tolower(value)
		}
		function valid_domain(value) {
			return value ~ /^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$/
		}
		function covered_by_vendor(value, parent) {
			parent = value
			while (index(parent, ".") > 0) {
				if (parent in vendor) return 1
				parent = substr(parent, index(parent, ".") + 1)
			}
			return (parent in vendor)
		}
		FILENAME == ARGV[1] {
			d = normalize($0)
			if (valid_domain(d)) {
				vendor[d] = 1
				if (!(d in emitted)) {
					emitted[d] = 1
					print d
				}
			}
			next
		}
		{
			d = normalize($0)
			if (valid_domain(d) && !(d in emitted) && covered_by_vendor(d)) {
				emitted[d] = 1
				print d
			}
		}
	' "${vendor_raw}" "$@" > "${tmpfile}" || {
		rm -f "${tmpfile}"
		return 1
	}
	mv -f "${tmpfile}" "${outfile}" 2>/dev/null || {
		rm -f "${tmpfile}"
		return 1
	}
}

fss_expand_foreign_proxy_domains() {
	local base_file="$1"
	local outfile="$2"
	shift 2

	[ -r "${base_file}" ] || return 1
	fss_write_foreign_proxy_domains "${outfile}" "${base_file}" "$@"
}

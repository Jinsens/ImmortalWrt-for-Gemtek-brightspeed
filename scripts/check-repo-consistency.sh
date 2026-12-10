#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
#
# Repository consistency checks for the Nokia XG-040G-MD tree.
#
# The repository was pruned down to a single device.  Pruning leaves a specific
# class of rot behind: references to files that no longer exist, a config seed
# that selects a device the image Makefile does not define, a DTS whose
# compatible string no longer matches its device name, and check scripts that
# nothing ever invokes.  All of it is invisible until a build fails hours in,
# or -- worse -- until a guard silently stops running.
#
# Every check is static: no feeds, no toolchain, no network, no build.
# Run it from anywhere:   bash scripts/check-repo-consistency.sh
#
# Exit status: 0 when consistent, 1 with one `file:line` finding per problem.

set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$root"

image_mk=target/linux/airoha/image/an7581.mk
config_seed=040.config
dts_dir=target/linux/airoha/dts
gro_patch=target/linux/airoha/patches-6.18/980-revert-fraglist-gro-by-default.patch

failures=0
tmpd=$(mktemp -d)
trap 'rm -rf "$tmpd"' 0

fail() {
	printf 'FAIL: %s\n' "$*" >&2
	failures=$((failures + 1))
}

# Print "file:line: ..." for every grep hit recorded in a file.
# $1 = file holding grep -n output, $2 = message suffix, $3 = offending name
report_hits() {
	while IFS= read -r hit; do
		[ -n "$hit" ] || continue
		loc=${hit%%:*}
		rest=${hit#*:}
		line=${rest%%:*}
		fail "${loc#./}:$line: $2 '$3'"
	done < "$1"
}

# ---------------------------------------------------------------------------
# 1. Dangling references to artifacts removed by the prune.
#
# CHANGELOG.md and docs/ are excluded on purpose: both legitimately describe the
# files that were deleted, and a historical mention is not a dangling reference.
# This script excludes itself because it necessarily names every artifact.
# ---------------------------------------------------------------------------
removed_artifacts='
1710.config
2010.config
040-tf.config
gemtek-ubi.sh
check-gemtek-profile-isolation.sh
check-xg2010g-network.sh
18-xr1710g-firewall-defaults
airoha-an7581-mt7996-board
'

dangling=0
for artifact in $removed_artifacts; do
	grep -rnF \
		--exclude-dir=.git \
		--exclude-dir=docs \
		--exclude=CHANGELOG.md \
		--exclude=README.md \
		--exclude=README.en.md \
		--exclude=check-repo-consistency.sh \
		-- "$artifact" . > "$tmpd/hits" 2>/dev/null || :
	before=$failures
	report_hits "$tmpd/hits" "dangling reference to removed artifact" "$artifact"
	[ "$failures" -eq "$before" ] || dangling=1
done
[ "$dangling" -eq 0 ] &&
	echo "PASS: no dangling references to pruned artifacts"

# ---------------------------------------------------------------------------
# 2. The config seed selects devices that the image Makefile defines.
# ---------------------------------------------------------------------------
board=$(sed -n 's/^CONFIG_TARGET_BOARD="\(.*\)"$/\1/p' "$config_seed" | head -n 1)
subtarget=$(sed -n 's/^CONFIG_TARGET_SUBTARGET="\(.*\)"$/\1/p' "$config_seed" | head -n 1)

if [ -z "$board" ] || [ -z "$subtarget" ]; then
	fail "$config_seed:1: cannot read CONFIG_TARGET_BOARD/CONFIG_TARGET_SUBTARGET"
elif [ ! -f "target/linux/$board/image/$subtarget.mk" ]; then
	fail "$config_seed:1: selects target $board/$subtarget but target/linux/$board/image/$subtarget.mk does not exist"
elif [ "target/linux/$board/image/$subtarget.mk" != "$image_mk" ]; then
	fail "$config_seed:1: selects target $board/$subtarget which is not the tree this repository supports ($image_mk)"
fi

sed -n 's/^TARGET_DEVICES[[:space:]]*+=[[:space:]]*\(.*\)$/\1/p' "$image_mk" |
	tr ' ' '\n' | grep -v '^$' > "$tmpd/mk_devices" || :

[ -s "$tmpd/mk_devices" ] ||
	fail "$image_mk:1: defines no TARGET_DEVICES entry"

grep -n -e '^CONFIG_TARGET_PROFILE="DEVICE_' \
	-e '^CONFIG_TARGET_[A-Za-z0-9_]*_DEVICE_[A-Za-z0-9_+-]*=y$' \
	"$config_seed" > "$tmpd/selected" 2>/dev/null || :

while IFS= read -r hit; do
	[ -n "$hit" ] || continue
	line=${hit%%:*}
	text=${hit#*:}
	device=
	case "$text" in
	CONFIG_TARGET_PROFILE=\"DEVICE_*)
		device=${text#CONFIG_TARGET_PROFILE=\"DEVICE_}
		device=${device%\"}
		;;
	*)
		device=$(printf '%s' "$text" |
			sed -n 's/^CONFIG_TARGET_[A-Za-z0-9_]*_DEVICE_\([A-Za-z0-9_+-]*\)=y$/\1/p')
		;;
	esac
	[ -n "$device" ] || continue
	if ! grep -qxF -- "$device" "$tmpd/mk_devices"; then
		fail "$config_seed:$line: selects device '$device' which $image_mk does not define"
	fi
done < "$tmpd/selected"
echo "PASS: $config_seed selects only devices defined by $image_mk"

# ---------------------------------------------------------------------------
# 3. Each device's DTS compatible string matches its DEVICE_ name.
#
# OpenWrt derives board_name from the DTS compatible and matches it against
# SUPPORTED_DEVICES, which defaults to the DEVICE_ name.  A mismatch makes the
# device unbootable-to-userspace in the subtle way: board.d scripts pick the
# wrong network/led profile.
# ---------------------------------------------------------------------------
awk '
/^define Device\// {
	name = $2
	sub(/^Device\//, "", name)
	dts = ""
	supported = ""
	next
}
/^endef/ {
	if (name != "")
		print name "\t" dts "\t" supported
	name = ""
	next
}
/^[ \t]*DEVICE_DTS[ \t]*:?=/ {
	v = $0
	sub(/^[^=]*=[ \t]*/, "", v)
	dts = v
	next
}
/^[ \t]*SUPPORTED_DEVICES[ \t]*:?=/ {
	v = $0
	sub(/^[^=]*=[ \t]*/, "", v)
	supported = v
	next
}
' "$image_mk" > "$tmpd/dts_map"

dts_bad=0
while IFS='	' read -r device dts supported; do
	[ -n "$device" ] || continue
	# Shared "common" blocks carry no DTS of their own.
	[ -n "$dts" ] || continue
	file="$dts_dir/$dts.dts"
	if [ ! -f "$file" ]; then
		fail "$image_mk:1: device '$device' points at missing $file"
		dts_bad=1
		continue
	fi
	compatible=$(sed -n 's/.*compatible[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' "$file" |
		head -n 1)
	if [ -z "$compatible" ]; then
		fail "$file:1: no compatible string; board_name cannot be derived"
		dts_bad=1
		continue
	fi
	expected=$(printf '%s' "$compatible" | tr ',' '_')
	if [ -n "$supported" ]; then
		# shellcheck disable=SC2086 # word splitting is the point: a list
		if ! printf '%s\n' $supported | grep -qxF -- "$expected"; then
			fail "$file:1: compatible '$compatible' is not in SUPPORTED_DEVICES ($supported)"
			dts_bad=1
		fi
	elif [ "$expected" != "$device" ]; then
		fail "$file:1: compatible '$compatible' does not match DEVICE_ name '$device'"
		dts_bad=1
	fi
done < "$tmpd/dts_map"
[ "$dts_bad" -eq 0 ] &&
	echo "PASS: every device DTS compatible string matches its DEVICE_ name"

# ---------------------------------------------------------------------------
# 4. fraglist GRO stays disabled by default.
#
# Upstream OpenWrt enables NETIF_F_GRO_FRAGLIST by default ("kernel: improve GRO
# performance").  With it on, the IPv4 multicast router drops merged GSO skbs in
# ipmr_prepare_xmit() and routed IPTV multicast loses most packets while unicast
# is unaffected -- a silent failure.  Patch 980 is what keeps fraglist GRO
# opt-in, so it must never be dropped from the tree.
# ---------------------------------------------------------------------------
if [ ! -f "$gro_patch" ]; then
	fail "$gro_patch:1: missing; fraglist GRO is enabled by default again and routed IPTV multicast silently drops packets"
elif ! grep -q '^+#define NETIF_F_SOFT_FEATURES_OFF.*NETIF_F_GRO_FRAGLIST' "$gro_patch"; then
	fail "$gro_patch:1: no longer moves NETIF_F_GRO_FRAGLIST into NETIF_F_SOFT_FEATURES_OFF"
else
	echo "PASS: $gro_patch still disables fraglist GRO by default"
fi

# ---------------------------------------------------------------------------
# 5. No workflow hardcodes the wrong default branch.
#
# The repository's default branch is `master`.  sync-upstream.yml used to run
# `git checkout -B main origin/main` under `set -euo pipefail`, so it failed with
# exit 128 on every scheduled run and upstream never synced.  Catch any
# reintroduction of a hardcoded `main` branch reference.
# ---------------------------------------------------------------------------
grep -rn -e 'origin/main' -e 'HEAD:main' -e 'refs/heads/main' \
	.github/workflows > "$tmpd/branches" 2>/dev/null || :
branch_bad=0
while IFS= read -r hit; do
	[ -n "$hit" ] || continue
	loc=${hit%%:*}
	rest=${hit#*:}
	line=${rest%%:*}
	code=${rest#*:}
	# A comment cannot execute; only flag real commands. This keeps the note in
	# sync-upstream.yml that explains the historical `origin/main` bug.
	trimmed=$(printf '%s' "$code" | sed 's/^[[:space:]]*//')
	case "$trimmed" in
	'#'*) continue ;;
	esac
	fail "${loc#./}:$line: hardcodes branch 'main', but the default branch is master"
	branch_bad=1
done < "$tmpd/branches"
[ "$branch_bad" -eq 0 ] &&
	echo "PASS: no workflow hardcodes a 'main' branch"

# ---------------------------------------------------------------------------
# 6. No check script is orphaned.
#
# scripts/check-*.sh must be reachable: either invoked by a workflow, or -- for
# build-time hooks like check-toolchain-clean.sh, which the top-level Makefile
# calls from toolchain_rebuild_check -- invoked by the build system.  A check
# nobody runs is worse than no check, because it looks like coverage.
# ---------------------------------------------------------------------------
orphans=0
for script in scripts/check-*.sh; do
	[ -f "$script" ] || continue
	base=${script##*/}
	if grep -qF -- "$base" .github/workflows/*.yml 2>/dev/null; then
		continue
	fi
	if grep -qF -- "$base" Makefile 2>/dev/null; then
		continue
	fi
	fail "$script:1: not invoked by any workflow or by the top-level Makefile"
	orphans=1
done
[ "$orphans" -eq 0 ] &&
	echo "PASS: every scripts/check-*.sh is invoked by a workflow or the Makefile"

# ---------------------------------------------------------------------------
# 7. DTS label references resolve.
#
# Every `&label` in the airoha devicetree must have a matching `label:` on some
# node, and the definition may live in a different file than the reference
# (a board .dts references labels defined in an7581.dtsi).  A dangling
# reference is not caught by anything until dtc runs during a build, which is
# hours in -- and it is exactly what deleting a node leaves behind, so pruning
# has to keep this honest.
#
# Not a label reference, and deliberately not matched: `&{/path/to/node}`,
# which names a node by path.  The regex below only accepts an identifier
# after '&', so '&{' never matches.
#
# Comments are blanked out first (keeping column positions, so line numbers
# stay correct) -- prose in a comment may legitimately mention a label.
# ---------------------------------------------------------------------------
dts_dir=target/linux/airoha/dts
if [ -d "$dts_dir" ]; then
	strip_dts_comments() {
		awk '
		BEGIN { inblock = 0 }
		{
			line = $0
			out = ""
			i = 1
			while (i <= length(line)) {
				if (inblock) {
					if (substr(line, i, 2) == "*/") {
						inblock = 0
						i += 2
						out = out "  "
					} else {
						i++
					}
				} else if (substr(line, i, 2) == "/*") {
					inblock = 1
					i += 2
					out = out "  "
				} else if (substr(line, i, 2) == "//") {
					break
				} else {
					out = out substr(line, i, 1)
					i++
				}
			}
			print out
		}
		' "$1"
	}

	# Definitions are global across the directory: a board .dts may reference
	# a label declared in an7581.dtsi, so collect them all before checking.
	: > "$tmpd/dts_labels"
	for f in "$dts_dir"/*.dts "$dts_dir"/*.dtsi; do
		[ -f "$f" ] || continue
		strip_dts_comments "$f" |
			grep -oE '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*:' |
			sed 's/^[[:space:]]*//; s/:$//'
	done | sort -u > "$tmpd/dts_labels"

	if [ ! -s "$tmpd/dts_labels" ]; then
		fail "$dts_dir:1: no node labels found; the devicetree parser is broken"
	else
		dts_dangling=0
		for f in "$dts_dir"/*.dts "$dts_dir"/*.dtsi; do
			[ -f "$f" ] || continue
			strip_dts_comments "$f" |
				grep -noE '&[A-Za-z_][A-Za-z0-9_]*' > "$tmpd/dts_refs" || :
			while IFS= read -r hit; do
				[ -n "$hit" ] || continue
				line=${hit%%:*}
				label=${hit#*:}
				label=${label#&}
				if ! grep -qxF -- "$label" "$tmpd/dts_labels"; then
					fail "$f:$line: reference to undefined devicetree label '&$label'"
					dts_dangling=1
				fi
			done < "$tmpd/dts_refs"
		done
		[ "$dts_dangling" -eq 0 ] &&
			echo "PASS: every devicetree label reference resolves"
	fi
fi

# ---------------------------------------------------------------------------
if [ "$failures" -ne 0 ]; then
	printf '\n%d consistency problem(s) found.\n' "$failures" >&2
	exit 1
fi
printf 'Repository consistency checks passed.\n'

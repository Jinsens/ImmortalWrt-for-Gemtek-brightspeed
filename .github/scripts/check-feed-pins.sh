#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
#
# Validate the airoha feed pins in feeds.conf.default.
#
# Why this exists: the three airoha-specific feeds are pinned to exact commits
# so a released image can be reproduced from the tree alone (see the "Pinning
# policy" comment in feeds.conf.default). A pin is only worth anything if it is
# (a) actually a commit, (b) syntactically a full 40-hex sha, and (c) present
# in the repository it claims to come from. A typo'd or force-pushed-away pin
# otherwise fails much later, during `./scripts/feeds update`, or -- worse --
# silently resolves to something else.
#
# It also enforces the other half of the policy: the immortalwrt/openwrt feed
# mirrors must NOT be pinned, because .github/workflows/sync-upstream.yml
# merges upstream into this tree on a schedule and a frozen package set would
# make that merge meaningless.
#
# Usage:
#   bash .github/scripts/check-feed-pins.sh [feeds.conf.default]
#
# Exit status: 0 when every pin is valid and resolvable, 1 otherwise, with the
# offending feed name and the reason on stderr.
#
# macOS and Linux behave the same: only POSIX sh, grep, awk, git and mktemp are
# used, no GNU-only flags.

set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$script_dir/../.." && pwd)
feeds_conf=${1:-$root/feeds.conf.default}

# Feeds that must be pinned to a commit, and the branch they are expected to
# have been taken from (documentation only, not enforced -- a pin may
# legitimately sit on a commit that is not the branch tip).
pinned_feeds='app_airoha pon_drivers onu_config'

# Feeds that must keep tracking a branch. These are upstream mirrors that
# sync-upstream.yml merges against.
unpinned_feeds='packages luci routing telephony argon easytier helloworld pushbot ac_agent'

failures=0

fail() {
	printf 'FAIL: %s\n' "$*" >&2
	failures=$((failures + 1))
}

ok() {
	printf 'PASS: %s\n' "$*"
}

if [ ! -f "$feeds_conf" ]; then
	printf 'FAIL: %s: file not found\n' "$feeds_conf" >&2
	exit 1
fi

# Print the source spec (the field after the feed name) for a src-git line.
# Handles optional flags between src-git and the name, e.g.
#   src-git --directory=luci-theme-argon argon https://...
feed_spec() {
	awk -v want="$1" '
		/^[[:space:]]*#/ { next }
		$1 == "src-git" || $1 == "src-git-full" {
			for (i = 2; i <= NF; i++)
				if ($i == want) { print $(i + 1); exit }
		}
	' "$feeds_conf"
}

tmpd=$(mktemp -d)
trap 'rm -rf "$tmpd"' 0

# Resolve a commit in a remote. `git ls-remote` only lists ref tips, so a pin
# that is an ancestor of the branch (the normal case after a bump) is not in
# that listing even though the object exists. Fall back to fetching just that
# commit into a throwaway repository.
remote_has_commit() {
	url=$1
	sha=$2

	if git ls-remote --quiet -- "$url" 2>/dev/null | awk '{print $1}' |
		grep -qx -- "$sha"; then
		return 0
	fi

	# Not a ref tip: ask the server for the object directly.
	repo="$tmpd/probe"
	rm -rf "$repo"
	if git init -q --bare "$repo" 2>/dev/null &&
		git -C "$repo" fetch --quiet --depth=1 -- "$url" "$sha" 2>/dev/null; then
		git -C "$repo" cat-file -e "$sha^{commit}" 2>/dev/null && return 0
	fi

	return 1
}

echo "== checking pins in $feeds_conf =="

for feed in $pinned_feeds; do
	spec=$(feed_spec "$feed")
	if [ -z "$spec" ]; then
		fail "$feed: no src-git line in feeds.conf.default"
		continue
	fi

	case "$spec" in
	*\^*)
		url=${spec%%\^*}
		pin=${spec#*\^}
		;;
	*)
		fail "$feed: not pinned to a commit ($spec); expected URL^<40-hex-sha>"
		continue
		;;
	esac

	# A sha that is not exactly 40 lowercase hex is either a typo or a branch
	# name, and scripts/feeds would treat a ';name' spec as a branch.
	case "$pin" in
	*[!0-9a-f]*)
		fail "$feed: pin '$pin' is not lowercase hex"
		continue
		;;
	esac
	if [ "${#pin}" -ne 40 ]; then
		fail "$feed: pin '$pin' is ${#pin} characters, expected 40"
		continue
	fi

	case "$url" in
	http://* | https://* | git://* | ssh://* | */*) : ;;
	*)
		fail "$feed: '$url' is not a usable repository URL"
		continue
		;;
	esac

	if ! remote_has_commit "$url" "$pin"; then
		fail "$feed: commit $pin not found in $url (force-pushed away, or the pin is wrong)"
		continue
	fi

	ok "$feed pinned to ${pin} (present in $url)"
done

for feed in $unpinned_feeds; do
	spec=$(feed_spec "$feed")
	[ -n "$spec" ] || continue
	case "$spec" in
	*\^*)
		fail "$feed: must track a branch, not a commit ($spec); sync-upstream.yml merges against this feed"
		;;
	esac
done
[ "$failures" -eq 0 ] &&
	ok "upstream feed mirrors are not pinned"

echo
if [ "$failures" -ne 0 ]; then
	printf '%d feed pin problem(s) found.\n' "$failures" >&2
	exit 1
fi
printf 'Feed pins OK.\n'

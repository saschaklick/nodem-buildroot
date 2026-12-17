#!/bin/bash
# Pin package/nodem-client/revs.inc to a new nodem-client commit.
#   scripts/update-client.sh [REF]      REF: a branch, tag or commit (default HEAD of the repository)
# CLIENT_URL overrides the repository (a local checkout, e.g. CLIENT_URL=$HOME/nodem-client, also sees commits
# that are not pushed yet). Only NODEM_CLIENT_REV changes: the nodem-rs and virtmach pins stay as they are,
# change those by hand when the client needs newer ones.
set -euo pipefail
URL="${CLIENT_URL:-https://github.com/saschaklick/nodem-client}"
REF="${1:-${CLIENT_REF:-HEAD}}"
INC="$(cd "$(dirname "$0")/.." && pwd)/package/nodem-client/revs.inc"

if [[ "$REF" =~ ^[0-9a-f]{40}$ ]]; then
	NEW="$REF"
else
	# a path or URL: ls-remote lists the refs of a local repository as well
	NEW=$(git ls-remote "$URL" "$REF" "refs/heads/$REF" "refs/tags/$REF" | awk 'NR==1{print $1}')
	[ -n "$NEW" ] || { echo "error: '$REF' not found in $URL" >&2; exit 1; }
fi
OLD=$(sed -n 's/^NODEM_CLIENT_REV *= *\([0-9a-f]\{40\}\).*/\1/p' "$INC")
if [ "$OLD" = "$NEW" ]; then
	echo "nodem-client is already at $NEW"
	exit 0
fi
sed -i "s/^\(NODEM_CLIENT_REV *= *\)[0-9a-f]\{40\}/\1$NEW/" "$INC"
echo "nodem-client: ${OLD:0:7} -> ${NEW:0:7}  ($URL, $REF)"
# what is new, if the repository is local
if [ -d "$URL/.git" ] || [ -d "$URL/objects" ]; then
	git -C "$URL" log --oneline "$OLD..$NEW" 2>/dev/null | sed 's/^/  /' || true
fi

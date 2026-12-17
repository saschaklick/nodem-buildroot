#!/bin/sh
# Create a DEVELOPMENT signing key/cert for update bundles in keys/.
# Do not ship products signed with this; use a real PKI/HSM for releases.
set -eu
DIR="$(dirname "$0")/../keys"
mkdir -p "${DIR}"
[ -f "${DIR}/dev.key.pem" ] && { echo "keys exist"; exit 0; }
openssl req -x509 -newkey rsa:4096 -nodes -days 3650 \
	-subj "/O=NODEM/CN=NODEM development signing" \
	-keyout "${DIR}/dev.key.pem" -out "${DIR}/dev.cert.pem"
chmod 600 "${DIR}/dev.key.pem"

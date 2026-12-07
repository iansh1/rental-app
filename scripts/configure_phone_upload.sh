#!/bin/sh
# Generates a new device key, sets it on the deployed Worker, and builds it into the app.
# Usage: scripts/configure_phone_upload.sh https://<worker address>
# The key is never printed. Rebuild the app afterwards; builds with the old key stop working.
set -eu
address="${1:?usage: $0 https://<worker address>}"
case "$address" in https://*) ;; *) echo "The address must start with https://" >&2; exit 1 ;; esac
address="${address%/}"
root="$(cd "$(dirname "$0")/.." && pwd)"
key="$(openssl rand -base64 32 | tr '+/' '-_' | tr -d '=\n')"
(cd "$root/cloud" && printf '%s' "$key" | npx wrangler secret put DEVICE_KEY >/dev/null)
out="$root/RentalGuide/PhoneUploadSecrets.swift"
umask 077
cat > "$out" <<SWIFT
// Not in git. Written by scripts/configure_phone_upload.sh; empty values turn phone photos off.
enum PhoneUploadSecrets {
    static let address = "$address"
    static let deviceKey = "$key"
}
SWIFT
echo "Device key set on the Worker and written to RentalGuide/PhoneUploadSecrets.swift"

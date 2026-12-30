#!/bin/bash
# Puts the signing certificate from the SIGNING_KEY secret where build.sh finds it. Without the secret the app still builds, but macOS asks for every permission again after each update.
[ -n "$SIGNING_KEY" ] || { echo "No SIGNING_KEY secret, so this build isn't signed with the certificate"; exit 0; }
set -e
box="$RUNNER_TEMP/signing.keychain-db" key="$RUNNER_TEMP/key.p12" pass=$(uuidgen)
echo "$SIGNING_KEY" | base64 -D > "$key"
security create-keychain -p "$pass" "$box"
security set-keychain-settings "$box"
security unlock-keychain -p "$pass" "$box"
security import "$key" -k "$box" -P ridgeline -T /usr/bin/codesign
rm "$key"
security set-key-partition-list -S apple-tool:,apple: -s -k "$pass" "$box" > /dev/null
security list-keychains -d user -s "$box" login.keychain-db
security find-identity -p codesigning "$box"

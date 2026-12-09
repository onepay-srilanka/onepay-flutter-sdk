#!/usr/bin/env bash
# Creates the example app's release keystore and android/key.properties.
# Run it yourself: it asks for the password, which stays on this machine.
set -euo pipefail

android_dir="$(cd "$(dirname "$0")" && pwd)"
keystore="${KEYSTORE_PATH:-$HOME/keystores/onepay_ipg_example.jks}"
properties="${KEY_PROPERTIES:-$android_dir/key.properties}"
alias="upload"

keytool="keytool"
studio_keytool="/Applications/Android Studio.app/Contents/jbr/Contents/Home/bin/keytool"
if ! keytool -help >/dev/null 2>&1; then keytool="$studio_keytool"; fi

# Never replace a key: an app signed with it can't be updated with another one.
for file in "$keystore" "$properties"; do
  if [[ -e "$file" ]]; then
    echo "$file already exists; not touching it." >&2
    exit 1
  fi
done

IFS= read -r -s -p "New keystore password (6+ characters): " password; echo
IFS= read -r -s -p "Repeat it: " repeated; echo
[[ "$password" == "$repeated" ]] || { echo "Passwords differ." >&2; exit 1; }
[[ ${#password} -ge 6 ]] || { echo "Too short." >&2; exit 1; }
# key.properties is read as Latin-1 and trims leading spaces.
if printf '%s' "$password" | LC_ALL=C grep -q '[^!-~]'; then
  echo "Use letters, digits and symbols only (no spaces)." >&2
  exit 1
fi

umask 077
mkdir -p "$(dirname "$keystore")"
STORE_PASSWORD="$password" "$keytool" -genkeypair \
  -keystore "$keystore" -storetype PKCS12 -alias "$alias" \
  -keyalg RSA -keysize 2048 -validity 10000 \
  -dname "CN=Onepay IPG Example, O=Onepay, C=LK" \
  -storepass:env STORE_PASSWORD -keypass:env STORE_PASSWORD

escaped="${password//\\/\\\\}"
printf 'storeFile=%s\nstorePassword=%s\nkeyAlias=%s\nkeyPassword=%s\n' \
  "$keystore" "$escaped" "$alias" "$escaped" >"$properties"

echo
echo "Keystore:   $keystore"
echo "Properties: $properties"
echo "Back up the keystore and its password. Fingerprints for Google:"
STORE_PASSWORD="$password" "$keytool" -list -v -keystore "$keystore" \
  -alias "$alias" -storepass:env STORE_PASSWORD | grep -E 'SHA1:|SHA256:'

#!/usr/bin/env bash
# Creates the Google Play upload key and android/key.properties. Run it once,
# yourself: the password is typed here and never shown.
set -euo pipefail
cd "$(dirname "$0")/.."

key="${1:-$HOME/clearsms-upload.jks}"
props=android/key.properties
for file in "$key" "$props"; do
  if [ -e "$file" ]; then
    echo "$file already exists. Nothing was changed." >&2
    exit 1
  fi
done

keytool=keytool
if [ -n "${JAVA_HOME:-}" ]; then
  keytool="$JAVA_HOME/bin/keytool"
elif ! command -v keytool >/dev/null; then
  keytool=/snap/android-studio/current/jbr/bin/keytool
fi
command -v "$keytool" >/dev/null || { echo "keytool not found. Set JAVA_HOME." >&2; exit 1; }

read -rsp "New password (letters and digits, at least 8): " KEY_PASSWORD; echo
read -rsp "Same password again: " again; echo
[ "$KEY_PASSWORD" = "$again" ] || { echo "The passwords differ." >&2; exit 1; }
# Other characters can be read differently in key.properties.
[[ "$KEY_PASSWORD" =~ ^[A-Za-z0-9]{8,}$ ]] || {
  echo "Use only letters and digits, at least 8." >&2; exit 1; }
export KEY_PASSWORD

umask 077
"$keytool" -genkeypair -keystore "$key" -storetype PKCS12 -alias upload \
  -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Dhiva Labs" \
  -storepass:env KEY_PASSWORD
printf 'storeFile=%s\nstorePassword=%s\nkeyAlias=upload\nkeyPassword=%s\n' \
  "$(realpath "$key")" "$KEY_PASSWORD" "$KEY_PASSWORD" > "$props"

echo "Created $key and $props."
echo "Back up the key file and its password somewhere safe. Never commit them."

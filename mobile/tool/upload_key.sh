#!/usr/bin/env bash
# Makes the upload key of an app: <android folder>/upload.jks and key.properties, both kept
# out of git. Run it once; an app in the store can only be updated with the same key.
set -euo pipefail
cd "${1:?usage: upload_key.sh <app>/android}"
if [[ -e upload.jks || -e key.properties ]]; then
  echo "there is a key already; it stays" >&2
  exit 1
fi
umask 077
password="$(openssl rand -hex 24)"
PASSWORD="$password" keytool -genkeypair -keystore upload.jks -storetype PKCS12 -alias upload \
  -keyalg RSA -keysize 4096 -validity 10000 -dname "CN=snailog" \
  -storepass:env PASSWORD -keypass:env PASSWORD
cat > key.properties <<PROPERTIES
storeFile=upload.jks
storePassword=$password
keyAlias=upload
keyPassword=$password
PROPERTIES
echo "✓ $PWD/upload.jks and key.properties"
echo "  Keep a copy of both somewhere safe (a password manager), not only on this computer."

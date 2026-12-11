#!/bin/sh
set -eu
umask 077
signing_dir="$HOME/Library/Application Support/比例截图/Signing"
if [ -f "$signing_dir/identity" ]; then
  printf '%s\n' "已配置比例截图专用签名。"
  exit 0
fi
mkdir -p "$(dirname "$signing_dir")"
stage=$(mktemp -d "$(dirname "$signing_dir")/.signing.XXXXXX")
cleanup() {
  for name in key.pem certificate.pem identity.p12 certificate.cnf password identity signing.keychain-db; do
    if [ -f "$stage/$name" ]; then unlink "$stage/$name"; fi
  done
  if [ -d "$stage" ]; then rmdir "$stage"; fi
}
trap cleanup EXIT
password=$(openssl rand -hex 32)
export RATIO_KEYCHAIN_PASSWORD="$password"
printf '%s\n' "$password" > "$stage/password"
cat > "$stage/certificate.cnf" <<'CONF'
[req]
prompt = no
distinguished_name = name
x509_extensions = code_signing
[name]
CN = Ratio Screenshot Local Signing
[code_signing]
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature
extendedKeyUsage = codeSigning
CONF
openssl req -x509 -newkey rsa:3072 -nodes -days 3650 -config "$stage/certificate.cnf" \
  -out "$stage/certificate.pem" -keyout "$stage/key.pem" 2>/dev/null
openssl pkcs12 -export -inkey "$stage/key.pem" -in "$stage/certificate.pem" \
  -out "$stage/identity.p12" -passout env:RATIO_KEYCHAIN_PASSWORD \
  -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1
security create-keychain -p "$password" "$stage/signing.keychain-db"
security unlock-keychain -p "$password" "$stage/signing.keychain-db"
security import "$stage/identity.p12" -k "$stage/signing.keychain-db" -P "$password" \
  -x -T /usr/bin/codesign
security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$stage/signing.keychain-db" >/dev/null
security lock-keychain "$stage/signing.keychain-db"
openssl x509 -in "$stage/certificate.pem" -noout -fingerprint -sha1 | cut -d= -f2 | tr -d : > "$stage/identity"
for name in key.pem certificate.pem identity.p12 certificate.cnf; do unlink "$stage/$name"; done
if [ -e "$signing_dir" ]; then
  printf '%s\n' "签名目录已存在，请检查后重试。" >&2
  exit 1
fi
mv "$stage" "$signing_dir"
printf '%s\n' "已创建比例截图专用本机签名。"

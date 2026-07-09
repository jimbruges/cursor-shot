#!/bin/bash
set -euo pipefail

CERT_NAME="CursorShot Dev"

# Check if certificate already exists
if security find-certificate -c "$CERT_NAME" -Z ~/Library/Keychains/login.keychain-db &>/dev/null; then
    echo "Certificate '$CERT_NAME' already exists."
    exit 0
fi

echo "Creating self-signed certificate '$CERT_NAME'..."

TMPDIR=$(mktemp -d)
trap "rm -rf $TMPDIR" EXIT

# Create config with code signing extensions
cat > "$TMPDIR/openssl.cnf" <<EOF
[req]
default_bits = 2048
distinguished_name = req_distinguished_name
x509_extensions = v3_ca
prompt = no

[req_distinguished_name]
CN = $CERT_NAME
O = CursorShot

[v3_ca]
basicConstraints = CA:FALSE
keyUsage = digitalSignature
extendedKeyUsage = codeSigning
EOF

# Generate key and certificate
openssl req -new -x509 -newkey rsa:2048 -nodes \
    -keyout "$TMPDIR/key.pem" \
    -out "$TMPDIR/cert.pem" \
    -days 3650 \
    -config "$TMPDIR/openssl.cnf"

# Create PKCS12
openssl pkcs12 -export \
    -in "$TMPDIR/cert.pem" \
    -inkey "$TMPDIR/key.pem" \
    -out "$TMPDIR/cert.p12" \
    -legacy \
    -passout pass:changeit

# Import into login keychain
security import "$TMPDIR/cert.p12" \
    -k ~/Library/Keychains/login.keychain-db \
    -P "changeit" \
    -T /usr/bin/codesign \
    -T /usr/bin/security

# Trust for code signing
security add-trusted-cert -d -r trustRoot \
    -k ~/Library/Keychains/login.keychain-db \
    "$TMPDIR/cert.pem"

echo "Certificate '$CERT_NAME' created and trusted for code signing."

#!/usr/bin/env bash
# Create a self-signed code-signing identity for stable cdHash across rebuilds.
#
# Why this exists:
#   Ad-hoc signing (codesign -s -) produces a different cdHash for every
#   build. macOS TCC keys trust by (bundleID + signature), so each rebuild
#   forces re-grant of Accessibility/AppleEvents permissions.
#   A stable self-signed cert keeps the same identity across rebuilds, so
#   permissions persist.
#
# Idempotent: re-running is safe — it only creates the cert if missing.

set -euo pipefail

CERT_NAME="Timedrift Dev"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

if security find-identity -v -p codesigning "$KEYCHAIN" | grep -q "$CERT_NAME"; then
  echo "→ Identity '$CERT_NAME' already exists. Nothing to do."
  exit 0
fi

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

cat > "$WORK_DIR/codesign.cnf" <<EOF
[req]
distinguished_name = req_distinguished_name
prompt = no
x509_extensions = v3_req

[req_distinguished_name]
CN = $CERT_NAME

[v3_req]
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
basicConstraints = critical, CA:FALSE
EOF

echo "→ Generating self-signed code-signing cert"
openssl req -x509 -newkey rsa:2048 \
  -keyout "$WORK_DIR/key.pem" \
  -out "$WORK_DIR/cert.pem" \
  -days 3650 -nodes \
  -config "$WORK_DIR/codesign.cnf" \
  -extensions v3_req 2>/dev/null

echo "→ Packaging into PKCS#12 bundle"
# -legacy uses the older PKCS12 MAC algorithm that macOS's security tool accepts.
# A passphrase is required (empty string fails MAC verification on macOS).
P12_PASS="timedrift-dev"
openssl pkcs12 -export -legacy \
  -inkey "$WORK_DIR/key.pem" \
  -in "$WORK_DIR/cert.pem" \
  -out "$WORK_DIR/cert.p12" \
  -name "$CERT_NAME" \
  -passout pass:"$P12_PASS"

echo "→ Importing into login keychain (you may be prompted for your password)"
security import "$WORK_DIR/cert.p12" \
  -k "$KEYCHAIN" \
  -P "$P12_PASS" \
  -T /usr/bin/codesign \
  -T /usr/bin/security

echo "→ Granting codesign access without partition-list prompts"
# Allow codesign to use the private key without a password prompt every build.
security set-key-partition-list \
  -S apple-tool:,apple:,codesign: \
  -s -k "" "$KEYCHAIN" >/dev/null 2>&1 || \
  echo "  (set-key-partition-list returned non-zero — you may see a 'codesign wants to access' prompt on first build. Click 'Always Allow'.)"

echo ""
echo "✓ Identity '$CERT_NAME' is ready."
security find-identity -v -p codesigning "$KEYCHAIN" | grep "$CERT_NAME" || true

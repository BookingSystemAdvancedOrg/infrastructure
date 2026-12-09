#!/usr/bin/env bash
# Installs Booqy's BankID RP certificate (ordered from SEB, created with
# BankID Keygen) into the catering signing-provider secret, so the catering
# Lambdas sign through BankID directly (application shared/bankid.py).
#
# Usage:
#   scripts/bankid-install-cert.sh --env prod --profile booqy-prod --p12 booqy.p12
#   scripts/bankid-install-cert.sh --env prod --profile booqy-prod \
#       --key booqy.key --cert booqy.crt
#
# Passwords are prompted for (never arguments, so they stay out of shell
# history and the process list). Nothing secret is printed: only the
# certificate's subject, issuer and expiry. The PEM files and the secret
# JSON live in a private temp directory that is removed on exit.
#
# --env dev: dev's value is managed by Terraform (BankID test mode with the
# bundled public test certificate); the next infrastructure apply resets it.

set -euo pipefail

usage() {
  cat >&2 <<'USAGE'
Usage: bankid-install-cert.sh --env prod|dev --profile <aws profile>
                              (--p12 <file.p12> | --key <file.key> --cert <file.crt|.cer|.pem>)
USAGE
  exit 2
}

die() {
  echo "error: $*" >&2
  exit 1
}

env_name=""
profile=""
p12=""
key_in=""
cert_in=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --env) env_name="${2:-}"; shift 2 ;;
    --profile) profile="${2:-}"; shift 2 ;;
    --p12) p12="${2:-}"; shift 2 ;;
    --key) key_in="${2:-}"; shift 2 ;;
    --cert) cert_in="${2:-}"; shift 2 ;;
    -h | --help) usage ;;
    *) echo "unknown argument: $1" >&2; usage ;;
  esac
done

[[ -n "$profile" ]] || usage
case "$env_name" in
  prod)
    secret_id="catering/signing-provider"
    bankid_env="prod"
    account_id="343695380960"
    ;;
  dev)
    secret_id="dev-catering/signing-provider"
    bankid_env="test"
    account_id="877653167825"
    ;;
  *) usage ;;
esac

if [[ -n "$p12" ]]; then
  [[ -z "$key_in" && -z "$cert_in" ]] || die "use either --p12 or --key with --cert, not both"
  [[ -f "$p12" ]] || die "no such file: $p12"
else
  [[ -n "$key_in" && -n "$cert_in" ]] || usage
  [[ -f "$key_in" ]] || die "no such file: $key_in"
  [[ -f "$cert_in" ]] || die "no such file: $cert_in"
fi

for tool in openssl aws python3; do
  command -v "$tool" >/dev/null 2>&1 || die "$tool is required"
done

region="eu-north-1"

if [[ "$env_name" == "dev" ]]; then
  echo "warning: dev's signing-provider value is managed by Terraform (BankID test mode)." >&2
  echo "         The next infrastructure apply resets what this script writes." >&2
fi

umask 077
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

prompt_secret() {
  local label="$1" value=""
  read -rs -p "$label: " value </dev/tty
  echo >&2
  printf '%s' "$value"
}

cert_pem="$work/cert.pem"
key_pem="$work/key.pem"

if [[ -n "$p12" ]]; then
  BANKID_P12_PASS="$(prompt_secret "Password for $(basename "$p12")")"
  export BANKID_P12_PASS
  # Older Keygen files use legacy (RC2/3DES) encryption, which OpenSSL 3
  # only reads with -legacy.
  legacy=""
  if ! openssl pkcs12 -in "$p12" -passin env:BANKID_P12_PASS -noout 2>/dev/null; then
    legacy="-legacy"
    openssl pkcs12 -legacy -in "$p12" -passin env:BANKID_P12_PASS -noout 2>/dev/null ||
      die "could not open $(basename "$p12") (wrong password or not a PKCS#12 file)"
  fi
  read_p12() {
    if [[ -n "$legacy" ]]; then
      openssl pkcs12 -legacy -in "$p12" -passin env:BANKID_P12_PASS "$@" 2>/dev/null
    else
      openssl pkcs12 -in "$p12" -passin env:BANKID_P12_PASS "$@" 2>/dev/null
    fi
  }
  read_p12 -clcerts -nokeys | openssl x509 -out "$cert_pem" 2>/dev/null ||
    die "no certificate in $(basename "$p12")"
  read_p12 -nocerts -nodes | openssl pkey -out "$key_pem" 2>/dev/null ||
    die "no private key in $(basename "$p12")"
  unset BANKID_P12_PASS
else
  openssl x509 -in "$cert_in" -out "$cert_pem" 2>/dev/null ||
    openssl x509 -inform DER -in "$cert_in" -out "$cert_pem" 2>/dev/null ||
    die "could not read the certificate $(basename "$cert_in") (PEM or DER expected)"
  if grep -q "ENCRYPTED" "$key_in"; then
    BANKID_KEY_PASS="$(prompt_secret "Password for $(basename "$key_in")")"
  else
    BANKID_KEY_PASS=""
  fi
  export BANKID_KEY_PASS
  openssl pkey -in "$key_in" -passin env:BANKID_KEY_PASS -out "$key_pem" 2>/dev/null ||
    die "could not read the private key $(basename "$key_in") (wrong password?)"
  unset BANKID_KEY_PASS
fi

# The certificate must belong to the key: compare public key hashes.
cert_pub="$(openssl x509 -in "$cert_pem" -noout -pubkey | openssl pkey -pubin -outform DER | openssl dgst -sha256 -r)"
key_pub="$(openssl pkey -in "$key_pem" -pubout -outform DER | openssl dgst -sha256 -r)"
[[ "$cert_pub" == "$key_pub" ]] || die "the certificate and the private key do not match"

openssl x509 -in "$cert_pem" -checkend 0 >/dev/null || die "the certificate has already expired"

if [[ "$env_name" == "prod" ]] && openssl x509 -in "$cert_pem" -noout -issuer -subject | grep -qi test; then
  die "that is a BankID test certificate, not for prod"
fi

echo "Certificate:"
openssl x509 -in "$cert_pem" -noout -subject -issuer -enddate | sed 's/^/  /'

caller_account="$(aws sts get-caller-identity --profile "$profile" --query Account --output text)" ||
  die "could not call AWS with profile $profile (run: aws sso login --profile $profile)"
[[ "$caller_account" == "$account_id" ]] ||
  die "profile $profile is account $caller_account, but --env $env_name is account $account_id"

read -r -p "Write it to $secret_id in $env_name ($account_id)? [y/N] " answer </dev/tty
[[ "$answer" == "y" || "$answer" == "Y" ]] || die "cancelled, nothing written"

python3 -c '
import json, sys
cert_path, key_path, environment, out_path = sys.argv[1:5]
with open(cert_path) as f:
    cert = f.read()
with open(key_path) as f:
    key = f.read()
with open(out_path, "w") as f:
    json.dump({"provider": "bankid_direct", "environment": environment, "certPem": cert, "keyPem": key}, f)
' "$cert_pem" "$key_pem" "$bankid_env" "$work/secret.json"

version_id="$(aws secretsmanager put-secret-value \
  --profile "$profile" \
  --region "$region" \
  --secret-id "$secret_id" \
  --secret-string "file://$work/secret.json" \
  --query VersionId --output text)"

echo "Installed in $secret_id (version $version_id). The catering Lambdas use it from their next cold start."

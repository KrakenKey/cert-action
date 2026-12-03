#!/usr/bin/env bash
# Tests for the arguments execute_issue passes to the CLI, using a fake
# krakenkey binary that records them.
set -euo pipefail

# shellcheck source=entrypoint.sh
source "$(dirname "$0")/../entrypoint.sh"

failures=0
ok()   { echo "ok   - $1"; }
fail() { echo "FAIL - $1"; failures=$((failures + 1)); }

tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
mkdir -p "${tmp}/bin"
cat > "${tmp}/bin/krakenkey" <<'FAKE'
#!/usr/bin/env bash
if [[ " $* " == *" --help "* ]]; then
  # FAKE_KEY_TYPES is the key type list in the help, like the CLI's
  echo "      --key-type string   Key type: ${FAKE_KEY_TYPES:-rsa-2048, rsa-4096, ecdsa-p256, ecdsa-p384}" >&2
  exit 0
fi
printf '%s\n' "$@" > "${FAKE_ARGS}"
echo '{"id":42,"status":"issued"}'
FAKE
chmod +x "${tmp}/bin/krakenkey"

run_issue() {
  (
    export PATH="${tmp}/bin:${PATH}" FAKE_ARGS="${tmp}/args"
    INPUT_API_KEY=kk_test INPUT_API_URL=https://api.example.test INPUT_DOMAIN=example.com
    INPUT_KEY_TYPE="${KEY_TYPE:-ecdsa-p384}" INPUT_POLL_INTERVAL=1s INPUT_POLL_TIMEOUT=1m INPUT_WAIT=true
    INPUT_KEY_PATH=./key.pem INPUT_CSR_PATH=./csr.pem INPUT_CERT_PATH=./cert.pem
    INPUT_CHAIN_PATH=./chain.pem INPUT_FULLCHAIN_PATH=./fullchain.pem
    INPUT_SAN='' INPUT_SUBJECT_ORG='' INPUT_SUBJECT_OU='' INPUT_SUBJECT_COUNTRY=''
    INPUT_AUTO_RENEW="$1"
    execute_issue >/dev/null
  )
}

for case in "true:--auto-renew=true" "false:--auto-renew=false" "False:--auto-renew=false" "TRUE:--auto-renew=true"; do
  input=${case%%:*}; want=${case#*:}
  run_issue "${input}"
  if grep -qx -- "${want}" "${tmp}/args"; then ok "auto-renew '${input}' passes ${want}"; else fail "auto-renew '${input}': $(grep auto-renew "${tmp}/args" || echo 'no flag')"; fi
  if [[ $(grep -c -- '--auto-renew' "${tmp}/args") -eq 1 ]]; then ok "auto-renew '${input}' passes the flag once"; else fail "auto-renew '${input}' flag count"; fi
done

# key-type defaults to ecdsa-p384 in action.yml and is passed through.
default_key_type=$(awk '/^  key-type:/ {found=1} found && /default:/ {print; exit}' "$(dirname "$0")/../action.yml")
if [[ "${default_key_type}" == *"'ecdsa-p384'"* ]]; then ok "key-type defaults to ecdsa-p384"; else fail "key-type default: ${default_key_type}"; fi

: > "${tmp}/args"
run_issue true
if grep -A1 -x -- '--key-type' "${tmp}/args" | grep -qx ecdsa-p384; then ok "key-type is passed to the CLI"; else fail "key-type not passed: $(cat "${tmp}/args")"; fi

KEY_TYPE=ecdsa-p256 run_issue true
if grep -A1 -x -- '--key-type' "${tmp}/args" | grep -qx ecdsa-p256; then ok "ecdsa-p256 can still be chosen"; else fail "ecdsa-p256 not passed"; fi

# rsa-3072 needs a CLI that lists it.
: > "${tmp}/args"
rc=0
err=$(KEY_TYPE=rsa-3072 run_issue true 2>&1) || rc=$?
if [[ "${rc}" -eq 1 && "${err}" == *"::error::key-type rsa-3072 needs a newer krakenkey-cli"* && ! -s "${tmp}/args" ]]; then
  ok "rsa-3072 with an old CLI fails before issuing"
else
  fail "rsa-3072 with an old CLI: exit ${rc}, ${err}"
fi
rc=0
FAKE_KEY_TYPES="ecdsa-p384, ecdsa-p256, rsa-2048, rsa-3072, rsa-4096" KEY_TYPE=rsa-3072 run_issue true || rc=$?
if [[ "${rc}" -eq 0 ]] && grep -A1 -x -- '--key-type' "${tmp}/args" | grep -qx rsa-3072; then ok "rsa-3072 is passed to a CLI that supports it"; else fail "rsa-3072: exit ${rc}"; fi

if [[ ${failures} -gt 0 ]]; then
  echo "${failures} failure(s)"
  exit 1
fi

#!/usr/bin/env bash
# Tests that failed downloads fail the step, using a fake krakenkey binary,
# and that the CLI is installed in a private directory, using a fake curl.
# Each case sets its own environment in a subshell, on purpose.
# shellcheck disable=SC2030,SC2031
set -euo pipefail

# shellcheck source=entrypoint.sh
source "$(dirname "$0")/../entrypoint.sh"

failures=0
ok()   { echo "ok   - $1"; }
fail() { echo "FAIL - $1"; failures=$((failures + 1)); }

tmp=$(mktemp -d)
trap 'rm -rf "${tmp:?}"' EXIT
mkdir -p "${tmp}/bin" "${tmp}/runner"
cat > "${tmp}/bin/krakenkey" <<'FAKE'
#!/usr/bin/env bash
case " $* " in
  *" cert download "*)
    format=cert; out=""; prev=""
    for a in "$@"; do
      [[ "${prev}" == "--format" ]] && format="${a}"
      [[ "${prev}" == "--out" ]] && out="${a}"
      prev="${a}"
    done
    if [[ "${format}" == "${FAKE_FAIL:-}" ]]; then
      echo "{\"error\":\"${FAKE_ERROR:-rate limited}\"}" >&2
      exit "${FAKE_CODE:-4}"
    fi
    echo "new ${format}" > "${out}" ;;
  *) echo '{"id":42,"status":"issued"}' ;;
esac
FAKE
chmod +x "${tmp}/bin/krakenkey"

# Runs the whole action for the command $1 with the fake CLI, in a workspace
# that holds an earlier certificate. Sets rc, out (what it printed) and got
# (the files afterwards).
run_action() {
  local f workspace="${tmp}/workspace"
  mkdir -p "${workspace}"
  for f in cert chain fullchain; do echo "old ${f}" > "${workspace}/${f}.pem"; done
  : > "${tmp}/output"
  rc=0
  out=$(
    # shellcheck disable=SC2329,SC2317 # called by main
    download_cli() { :; }
    cd "${workspace}"
    export PATH="${tmp}/bin:${PATH}" RUNNER_TEMP="${tmp}/runner" GITHUB_OUTPUT="${tmp}/output" GITHUB_STEP_SUMMARY="${tmp}/summary"
    export INPUT_API_KEY=kk_test INPUT_API_URL=https://api.example.test INPUT_CERT_ID=42 INPUT_COMMAND="$1"
    export INPUT_CLI_VERSION=latest INPUT_KEY_TYPE=ecdsa-p384 INPUT_POLL_INTERVAL=1s INPUT_POLL_TIMEOUT=1m
    export INPUT_CERT_PATH=./cert.pem INPUT_CHAIN_PATH=./chain.pem INPUT_FULLCHAIN_PATH=./fullchain.pem
    export INPUT_KEY_PATH=./key.pem INPUT_CSR_PATH=./csr.pem INPUT_WAIT="${WAIT:-true}"
    main 2>&1
  ) || rc=$?
  got=$(cat "${workspace}/cert.pem" "${workspace}/chain.pem" "${workspace}/fullchain.pem" | tr '\n' ',')
}

old="old cert,old chain,old fullchain,"
new="new cert,new chain,new fullchain,"

for command in download renew; do
  run_action "${command}"
  if [[ "${rc}" -eq 0 && "${got}" == "${new}" ]]; then ok "${command} saves all files"; else fail "${command}: exit ${rc}, files ${got}, ${out}"; fi
  if grep -qx 'status=issued' "${tmp}/output"; then ok "${command} sets status"; else fail "${command} output: $(cat "${tmp}/output")"; fi

  for format in cert chain fullchain; do
    export FAKE_FAIL="${format}"
    run_action "${command}"
    unset FAKE_FAIL
    if [[ "${rc}" -eq 4 ]]; then ok "${command} fails when the ${format} download fails"; else fail "${command}, ${format} download failed: exit ${rc}, want 4"; fi
    if [[ "${got}" == "${old}" ]]; then ok "${command} leaves the files alone (${format})"; else fail "${command} files after a failed ${format} download: ${got}"; fi
    if [[ "${out}" == *"rate limited"* && "${out}" == *"Rate limited by KrakenKey API"* ]]; then ok "${command} shows the reason (${format})"; else fail "${command} message: ${out}"; fi
  done
done

export FAKE_FAIL=cert WAIT=false
run_action renew
unset WAIT
if [[ "${rc}" -eq 4 && "${got}" == "${old}" ]]; then ok "renew without wait fails too"; else fail "renew without wait: exit ${rc}, ${got}"; fi

export FAKE_FAIL=chain FAKE_CODE=1 FAKE_ERROR="certificate 42 has no intermediate chain data"
run_action download
unset FAKE_FAIL FAKE_CODE FAKE_ERROR
if [[ "${rc}" -eq 0 && "${got}" == "new cert,old chain,new fullchain," && "${out}" == *"::warning::Certificate 42 has no intermediate chain"* ]]; then
  ok "a certificate without a chain is only a warning"
else
  fail "no chain: exit ${rc}, ${got}, ${out}"
fi
if [[ -z "$(ls -A "${tmp}/runner")" ]]; then ok "scratch directories removed"; else fail "left in RUNNER_TEMP: $(ls "${tmp}/runner")"; fi

# --- where the CLI is installed --------------------------------------------
mkdir -p "${tmp}/curl" "${tmp}/release"
echo '#!/bin/sh' > "${tmp}/release/krakenkey"
tar -czf "${tmp}/release.tar.gz" -C "${tmp}/release" krakenkey
cat > "${tmp}/curl/curl" <<'FAKE'
#!/usr/bin/env bash
url=""; out=""; prev=""
for a in "$@"; do
  [[ "${prev}" == "-o" ]] && out="${a}"
  [[ "${a}" == https://* ]] && url="${a}"
  prev="${a}"
done
if [[ "${url}" == */releases/latest ]]; then
  printf '%s' "${FAKE_LATEST}"
elif [[ "${url}" == */checksums.txt ]]; then
  sum=$(sha256sum < "${FAKE_RELEASE}" | cut -d' ' -f1)
  for name in linux_amd64 linux_arm64 darwin_amd64 darwin_arm64; do
    echo "${sum}  krakenkey_9.9.9_${name}.tar.gz"
  done > "${out}"
else
  cp "${FAKE_RELEASE}" "${out}"
fi
FAKE
chmod +x "${tmp}/curl/curl"
found=$(
  export PATH="${tmp}/curl:${PATH}" FAKE_RELEASE="${tmp}/release.tar.gz" RUNNER_TEMP="${tmp}/runner" INPUT_CLI_VERSION=v9.9.9
  download_cli >/dev/null
  echo "${PATH%%:*}|$(command -v krakenkey)"
)
dir=${found%%|*}
if [[ "${dir}" == "${tmp}/runner/"* && "${found#*|}" == "${dir}/krakenkey" ]]; then ok "the CLI is installed under RUNNER_TEMP"; else fail "CLI location: ${found}"; fi
if [[ "$(ls -A "${dir}")" == "krakenkey" ]]; then ok "only the CLI is added to PATH"; else fail "in PATH: $(ls -A "${dir}")"; fi
if [[ "$(find "${dir%/bin}" -maxdepth 0 -perm 700)" ]]; then ok "its directory is private"; else fail "its directory is not private"; fi

# --- cli-version: latest ---------------------------------------------------
install_latest() {
  (
    export PATH="${tmp}/curl:${PATH}" FAKE_RELEASE="${tmp}/release.tar.gz" RUNNER_TEMP="${tmp}/runner"
    export FAKE_LATEST="$1" INPUT_CLI_VERSION=latest
    download_cli
  ) 2>&1
}
if log=$(install_latest https://github.com/KrakenKey/cli/releases/tag/v9.9.9) && [[ "${log}" == *"krakenkey-cli v9.9.9"* ]]; then ok "latest is the newest release"; else fail "latest: ${log}"; fi
if log=$(install_latest ""); then fail "an unknown latest release was accepted"; elif [[ "${log}" == *"set cli-version"* ]]; then ok "an unknown latest release is explained"; else fail "message: ${log}"; fi

if [[ ${failures} -gt 0 ]]; then
  echo "${failures} failure(s)"
  exit 1
fi

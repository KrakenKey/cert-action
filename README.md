# KrakenKey Cert Action

[![Test](https://github.com/krakenkey/cert-action/actions/workflows/test.yaml/badge.svg)](https://github.com/krakenkey/cert-action/actions/workflows/test.yaml)
[![GitHub Release](https://img.shields.io/github/v/release/krakenkey/cert-action)](https://github.com/krakenkey/cert-action/releases)
[![License: AGPL-3.0](https://img.shields.io/badge/license-AGPL--3.0-blue.svg)](LICENSE)

Issue, renew, or download TLS certificates from [KrakenKey](https://krakenkey.io) directly in your GitHub Actions workflows. As certificate lifetimes shrink to 200 days (March 2026), 100 days (March 2027), and 47 days (March 2029) under CA/B Forum SC-081, automated certificate management in CI/CD becomes essential. This action wraps the `krakenkey-cli` binary to make TLS certificate issuance a first-class CI/CD primitive.

## Quick Start

```yaml
- name: Issue TLS certificate
  id: cert
  uses: krakenkey/cert-action@v1
  with:
    api-key: ${{ secrets.KRAKENKEY_API_KEY }}
    domain: api.example.com
```

### Without a stored API key (GitHub OIDC)

Leave out `api-key` and let the job request a GitHub OIDC token instead. The action exchanges it for a KrakenKey key that lasts 15 minutes, so there is no long-lived secret to store or rotate.

1. In the KrakenKey dashboard, under **API Keys → GitHub Actions**, add a trust policy for the repository (`owner/name`). Optionally limit it to branches or tags (`refs/heads/main`, `refs/tags/v*`), a GitHub environment, scopes (for example **Certificate renewal**), and specific domains or certificates.
2. Copy the policy's id from the workflow the dashboard shows after you add it (**Show workflow** in the policy's menu shows it again). The id isn't a secret.
3. Give the job permission to request the token, and set `trust-id`:

```yaml
jobs:
  cert:
    runs-on: ubuntu-latest
    permissions:
      id-token: write
      contents: read
    steps:
      - uses: krakenkey/cert-action@v1
        with:
          trust-id: 3f1c2b9e-7a54-4c1d-9b0e-2d8f6a5c4e31 # your policy's id
          command: renew
          cert-id: '42'
          if-due: 'true'
```

Always set `trust-id`. Any KrakenKey account can add a policy for a repository, and without `trust-id` the policies of all accounts are considered: the job fails when more than one matches, and uses another account's policy when only that one does.

The repository's numeric id is pinned the first time a token is exchanged, so a repository deleted and re-created under the same name is refused. Pull requests from forks never receive an OIDC token.

## Inputs

| Input | Description | Required | Default |
|-------|-------------|----------|---------|
| `api-key` | KrakenKey API key (starts with `kk_`). Store as `KRAKENKEY_API_KEY` in repository secrets. Leave empty to use GitHub OIDC. | No | `""` |
| `oidc-audience` | Audience for the GitHub OIDC token when `api-key` is empty. Must match the KrakenKey API | No | `https://api.krakenkey.io` |
| `trust-id` | Id of your trust policy. Set it whenever `api-key` is empty; see [Without a stored API key](#without-a-stored-api-key-github-oidc) | With OIDC, recommended | `""` |
| `api-url` | KrakenKey API base URL | No | `https://api.krakenkey.io` |
| `command` | Action to perform: `issue`, `renew`, or `download` | No | `issue` |
| `domain` | Primary domain (CN) for the certificate | `issue` only | — |
| `san` | Additional Subject Alternative Names (comma-separated) | No | `""` |
| `key-type` | Key type for `issue`, and for `renew` with `new-key`: `ecdsa-p384`, `ecdsa-p256`, `rsa-2048`, `rsa-3072`, `rsa-4096`. `rsa-3072` needs krakenkey-cli v0.9.0 or later. See [Key types](#key-types) | No | `ecdsa-p384` |
| `subject-org` | Organization (O) subject field | No | `""` |
| `subject-ou` | Organizational Unit (OU) subject field | No | `""` |
| `subject-country` | Country (C, 2-letter ISO) subject field | No | `""` |
| `auto-renew` | Enable server-side auto-renewal | No | `true` |
| `cert-id` | Certificate ID for `renew` or `download` commands | `renew`/`download` | — |
| `wait` | Wait for issuance/renewal to complete | No | `true` |
| `if-due` | For `renew`: only renew when the certificate is inside your plan's renewal window; otherwise leave it and set `renewed` to `false`. Use this for scheduled workflows. Needs CLI v0.7.0 or later | No | `false` |
| `new-key` | For `renew`: renew with a newly generated private key (`key-type`) and save it to `key-path` with the renewed certificate. Needs `wait: true` and krakenkey-cli v0.9.0 or later. See [Renewing with a new key](#renewing-with-a-new-key) | No | `false` |
| `poll-interval` | Poll interval when waiting (Go duration, e.g., `15s`) | No | `15s` |
| `poll-timeout` | Maximum time to wait (Go duration, e.g., `10m`) | No | `10m` |
| `cert-path` | Path to save the leaf certificate PEM | No | `./cert.pem` |
| `chain-path` | Path to save the intermediate CA chain PEM | No | `./chain.pem` |
| `fullchain-path` | Path to save the full chain PEM (leaf + intermediates) | No | `./fullchain.pem` |
| `key-path` | Path to save the private key PEM (`issue`, and `renew` with `new-key`) | No | `./key.pem` |
| `csr-path` | Path to save the CSR PEM (`issue`, and `renew` with `new-key`) | No | `./csr.pem` |
| `cli-version` | `krakenkey-cli` version to use (e.g., `v0.1.0`, or `latest`) | No | `latest` |

## Outputs

| Output | Description |
|--------|-------------|
| `cert-id` | Certificate ID |
| `status` | Certificate status (`pending`, `issuing`, `issued`, `failed`) |
| `renewed` | For `renew`: `true` if a renewal ran, `false` if `if-due` found the certificate was not due yet |
| `domain` | Primary domain (CN) |
| `sans` | Subject Alternative Names (comma-separated) |
| `issuer` | Certificate issuer (e.g., `CN=R11,O=Let's Encrypt,C=US`) |
| `serial-number` | Certificate serial number |
| `expires` | Expiration date (ISO 8601) |
| `fingerprint` | SHA-256 fingerprint |
| `key-type` | Key type used (e.g., `ECDSA`) |
| `key-size` | Key size (e.g., `256`, `2048`) |
| `cert-path` | Absolute path to the saved leaf certificate PEM |
| `chain-path` | Absolute path to the saved intermediate chain PEM |
| `fullchain-path` | Absolute path to the saved full chain PEM (leaf + intermediates) |
| `key-path` | Absolute path to the saved private key PEM (`issue`, and `renew` with `new-key`) |
| `csr-path` | Absolute path to the saved CSR PEM (`issue`, and `renew` with `new-key`) |

## Commands

### `issue` (default)

Generates a CSR locally, submits it to the KrakenKey API, waits for issuance (~4 minutes), and saves the leaf certificate, private key, intermediate chain, and full chain to the runner filesystem.

**Required inputs:** `api-key`, `domain`

### `renew`

Triggers renewal of an existing certificate by ID, waits for completion, and downloads the new certificate and chain files.

Without `if-due`, every run renews the certificate. Renewals don't count toward your plan's monthly certificate limit, but each one places an order with the CA. For scheduled workflows set `if-due: true`: the certificate is renewed only once it is inside your plan's renewal window (10 days on Starter, 30 days on paid plans). On other runs nothing is renewed, the current certificate is still downloaded to the output paths, and the `renewed` output is `false`, so later steps can skip deploying. If a renewal is already running (started by KrakenKey, the dashboard or another workflow), krakenkey-cli v0.8.2 and later wait for it and download its result instead of skipping; older releases skip it with `renewed: false`.

If the renewal fails, the step fails and nothing is downloaded. When the current certificate is still valid, KrakenKey keeps it after a failed renewal: it stays `issued` with the old certificate, and KrakenKey records the reason. The action checks for this after waiting (it compares the certificate before and after the renewal), so it works with any `cli-version`:

```
Error: Renewal of certificate 42 failed: CAA record for example.com prevents issuance. The current certificate is still in place (expires 2026-11-20T10:00:00Z). Fix the cause, then run renew again or retry the certificate in KrakenKey.
```

With `wait: false` the action does not wait, so it can't tell; check the certificate later with `command: download` or in the dashboard.

**Required inputs:** `api-key`, `cert-id`

#### Renewing with a new key

A renewal normally reuses the certificate's stored CSR, so the private key stays the same. With `new-key: true` the action renews with a new private key of type `key-type` (default `ecdsa-p384`) instead, for example to move an existing certificate to P-384 without issuing a new one. The CSR has the same names as the current certificate. The step writes the new key to `key-path` (mode `0600`), the CSR to `csr-path`, and the renewed certificate, chain and full chain to their paths, and sets the `key-path` and `csr-path` outputs. Deploy the key together with the certificate files.

```yaml
      - name: Renew with a new P-384 key
        id: cert
        uses: krakenkey/cert-action@v1
        with:
          api-key: ${{ secrets.KRAKENKEY_API_KEY }}
          command: renew
          cert-id: '42'
          new-key: true
          key-type: ecdsa-p384

      - name: Deploy key and full chain
        run: |
          scp ${{ steps.cert.outputs.fullchain-path }} server:/etc/ssl/certs/api.pem
          scp ${{ steps.cert.outputs.key-path }} server:/etc/ssl/private/api.key
          ssh server 'systemctl reload nginx'
```

The krakenkey-cli does the rotation (`cert renew --new-key`): it keeps the new key in `<key-path>.pending` until the renewal succeeded and the certificate is checked to use it, then puts the key and certificate files in place together. If the renewal fails while the current certificate is still valid, or `if-due` finds the certificate not due, no key is written, and KrakenKey keeps the current certificate and its CSR. `new-key` needs `wait: true` (the default), and krakenkey-cli v0.9.0 or later; the action checks the installed CLI and fails with a clear message if it is too old.

If the step times out or the certificate ends `failed`, the CLI keeps the new key at `<key-path>.pending`, because KrakenKey may still finish the renewal with it, and the action prints a warning. On a GitHub-hosted runner that file is gone when the job ends. Run `renew` with `new-key: true` again: it makes another key and renews with it. Don't run `renew` without `new-key` in between, since KrakenKey may still hold the CSR of the lost key.

With `if-due: true`, a renewal that is already running (started by KrakenKey or another workflow) does not use a new key. The CLI then saves that renewal's certificate only if it uses the key already at `key-path`, and otherwise fails the step; run it again once that renewal has finished.

## Key types

`key-type` defaults to `ecdsa-p384`. Before, the default was `ecdsa-p256`. In December 2026 the NSA advised national security systems to speed up their move to post-quantum cryptography; its inventory checklist lists only P-384 and P-521 as curves to keep using for ECDSA, and names RSA 3072 or P-384 for roots. A joint ONCD, NSA and CISA statement says there is no immediate, widespread threat. P-384 is the default as a precaution until post-quantum certificates are available in the Web PKI. Let's Encrypt accepts P-384 and RSA 3072 keys.

| `key-type` | Key | Notes |
|------------|-----|-------|
| `ecdsa-p384` | ECDSA P-384 | Default. Works with every krakenkey-cli release |
| `ecdsa-p256` | ECDSA P-256 | The previous default; still supported |
| `rsa-2048` | RSA 2048 | |
| `rsa-3072` | RSA 3072 | Needs krakenkey-cli v0.9.0 or later |
| `rsa-4096` | RSA 4096 | |

Existing certificates keep their key: `renew` reuses the stored CSR. To move one to P-384, renew it once with `new-key: true` (see [Renewing with a new key](#renewing-with-a-new-key)), or issue a new certificate. Set `key-type: ecdsa-p256` to keep issuing P-256 keys.

### `download`

Downloads an already-issued certificate by ID. No issuance, no waiting. Downloads the leaf cert, intermediate chain, and full chain.

**Required inputs:** `api-key`, `cert-id`

## Certificate Chain Files

The `issue`, `renew`, and `download` commands all produce three certificate output files:

| File | Input | Default | Contents |
|------|-------|---------|----------|
| Leaf certificate | `cert-path` | `./cert.pem` | End-entity certificate only |
| Intermediate chain | `chain-path` | `./chain.pem` | Intermediate CA certificates |
| Full chain | `fullchain-path` | `./fullchain.pem` | Leaf + intermediates |

Most web servers (nginx, Apache, HAProxy, Caddy) expect the **full chain**. Use `fullchain-path` in your deploy steps. Use `cert-path` alone only if your server manages the chain separately.

The `cert-path`, `chain-path`, and `fullchain-path` outputs give absolute paths suitable for use in downstream `scp`, `kubectl`, or secrets manager upload steps.

### Why not the leaf alone?

If a server sends only the leaf, some clients fill in the missing intermediate themselves: Windows and macOS fetch it from the URL in the certificate's Authority Information Access (AIA) extension, and Firefox ships a preloaded set of intermediates. Many others do not, including OpenSSL and tools built on it such as `curl` on Linux, Go on Linux, and Java with default settings. That is why a leaf-only deploy can look fine in a browser and still fail with `unable to get local issuer certificate` (OpenSSL) or `x509: certificate signed by unknown authority` (Go). CA/Browser Forum ballot SC104 (passed 2026-09-03) makes the AIA extension optional in subscriber certificates, so that fallback will get less reliable over time.

Deploying `fullchain-path` avoids the problem. To check what a server actually sends, use a client that does not repair chains:

```bash
openssl s_client -connect api.example.com:443 -servername api.example.com -verify_return_error </dev/null
```

## Usage Examples

<details>
<summary>Basic: Issue a certificate on deploy</summary>

```yaml
name: Deploy
on:
  push:
    branches: [main]

jobs:
  deploy:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4

      - name: Issue TLS certificate
        id: cert
        uses: krakenkey/cert-action@v1
        with:
          api-key: ${{ secrets.KRAKENKEY_API_KEY }}
          domain: api.example.com
          key-type: ecdsa-p384

      - name: Deploy with certificate
        run: |
          scp ${{ steps.cert.outputs.fullchain-path }} server:/etc/ssl/certs/
          scp ${{ steps.cert.outputs.key-path }} server:/etc/ssl/private/
          ssh server 'systemctl reload nginx'
```

</details>

<details>
<summary>Deploy with full chain (nginx, HAProxy)</summary>

```yaml
      - name: Issue certificate
        id: cert
        uses: krakenkey/cert-action@v1
        with:
          api-key: ${{ secrets.KRAKENKEY_API_KEY }}
          domain: api.example.com

      - name: Deploy leaf + chain to nginx
        run: |
          scp ${{ steps.cert.outputs.fullchain-path }} server:/etc/ssl/certs/api.pem
          scp ${{ steps.cert.outputs.key-path }} server:/etc/ssl/private/api.key
          ssh server 'systemctl reload nginx'
```

</details>

<details>
<summary>Multi-domain certificate with SANs</summary>

```yaml
      - name: Issue multi-domain cert
        id: cert
        uses: krakenkey/cert-action@v1
        with:
          api-key: ${{ secrets.KRAKENKEY_API_KEY }}
          domain: example.com
          san: "www.example.com,api.example.com,cdn.example.com"
          key-type: rsa-4096
          subject-org: "Example Inc"
          subject-country: "US"
```

</details>

<details>
<summary>Renew an existing certificate</summary>

```yaml
      - name: Renew certificate
        id: cert
        uses: krakenkey/cert-action@v1
        with:
          api-key: ${{ secrets.KRAKENKEY_API_KEY }}
          command: renew
          cert-id: '42'
          cert-path: ./renewed-cert.pem
```

</details>

<details>
<summary>Download only (certificate already issued)</summary>

```yaml
      - name: Download certificate
        id: cert
        uses: krakenkey/cert-action@v1
        with:
          api-key: ${{ secrets.KRAKENKEY_API_KEY }}
          command: download
          cert-id: '42'
          cert-path: ./cert.pem
```

</details>

<details>
<summary>Scheduled renewal in CI</summary>

```yaml
name: Certificate Renewal
on:
  schedule:
    - cron: '0 6 * * *'  # Daily at 6 AM; if-due renews only when due

jobs:
  renew:
    runs-on: ubuntu-latest
    strategy:
      matrix:
        cert:
          - { id: 42, name: "api.example.com" }
          - { id: 43, name: "app.example.com" }
    steps:
      - name: Renew ${{ matrix.cert.name }}
        id: cert
        uses: krakenkey/cert-action@v1
        with:
          api-key: ${{ secrets.KRAKENKEY_API_KEY }}
          command: renew
          cert-id: ${{ matrix.cert.id }}
          if-due: true

      - name: Deploy renewed cert
        if: steps.cert.outputs.renewed == 'true'
        run: |
          echo "Renewed ${{ matrix.cert.name }} — expires ${{ steps.cert.outputs.expires }}"
```

</details>

<details>
<summary>Using outputs in downstream steps</summary>

```yaml
      - name: Issue cert
        id: cert
        uses: krakenkey/cert-action@v1
        with:
          api-key: ${{ secrets.KRAKENKEY_API_KEY }}
          domain: api.example.com

      - name: Verify and log
        run: |
          echo "Certificate #${{ steps.cert.outputs.cert-id }}"
          echo "Domain: ${{ steps.cert.outputs.domain }}"
          echo "Issuer: ${{ steps.cert.outputs.issuer }}"
          echo "Expires: ${{ steps.cert.outputs.expires }}"
          echo "Fingerprint: ${{ steps.cert.outputs.fingerprint }}"
          openssl x509 -in ${{ steps.cert.outputs.cert-path }} -noout -text
```

</details>

<details>
<summary>Non-waiting mode (fire and forget)</summary>

```yaml
      - name: Request cert (don't wait)
        id: cert
        uses: krakenkey/cert-action@v1
        with:
          api-key: ${{ secrets.KRAKENKEY_API_KEY }}
          domain: api.example.com
          wait: 'false'

      - name: Continue deployment
        run: echo "Certificate #${{ steps.cert.outputs.cert-id }} requested (status: ${{ steps.cert.outputs.status }})"
```

</details>

## Security

- **API key masking** — The API key is masked with `::add-mask::` as the very first operation, ensuring it is redacted from all log output. With GitHub OIDC, the OIDC token and the short-lived key are masked as soon as they are received.
- **GitHub OIDC** — With no `api-key`, nothing long-lived is stored: each run gets a key that expires after 15 minutes and is limited to what the repository's trust policy allows.
- **API key not in process list** — The CLI is invoked with the `KK_API_KEY` environment variable instead of a `--api-key` flag, so the key does not appear in `ps` output.
- **Private key permissions** — Private key files are written with `chmod 0600`. With `new-key`, the new key is written with `0600` from the start and only moved into place once the renewed certificate is ready. The action does NOT upload artifacts — deploying or storing the private key securely is the user's responsibility.
- **Checksum verification** — The CLI binary is verified against goreleaser SHA-256 checksums before execution, protecting against CDN/mirror compromise.
- **Pinned CLI version** — Use the `cli-version` input to pin a specific CLI release and avoid supply chain drift.

## Troubleshooting

| Error | Cause | Fix |
|-------|-------|-----|
| `Authentication failed` | Invalid or missing API key | Verify `KRAKENKEY_API_KEY` secret is set in repo settings |
| `Missing required input: domain` | `domain` not provided for `issue` command | Add `domain` input |
| `Missing required input: cert-id` | `cert-id` not provided for `renew`/`download` | Add `cert-id` input |
| `Certificate or resource not found` | Invalid `cert-id` | Check certificate ID in KrakenKey dashboard |
| `Rate limited` | Too many API requests | Wait and retry, or upgrade your KrakenKey plan |
| `Invalid api-key format` | API key doesn't start with `kk_` | Use the API key from your KrakenKey dashboard |
| `ACME challenge delegation missing` | No `_acme-challenge` CNAME for one of the names on the certificate | Create the CNAME named in the error (see [ACME challenge delegation](#acme-challenge-delegation)), then request the certificate again |
| `ACME challenge delegation mismatch` | The `_acme-challenge` CNAME points somewhere else | Change the CNAME to the target named in the error, then request the certificate again |
| `Renewal of certificate <id> failed: <reason>. The current certificate is still in place` | The renewal failed in KrakenKey, and KrakenKey kept the current, still valid certificate. Nothing was downloaded | Fix the cause named in the message, then run `renew` again, or retry the certificate in the dashboard and fetch it with `command: download`. Without a retry, KrakenKey tries again on its own after about a day |
| `new-key needs a newer krakenkey-cli than the one installed` | `new-key` (or `key-type: rsa-3072`) was set, but the installed krakenkey-cli doesn't support it | Use the latest CLI (`cli-version: latest`, the default) or pin v0.9.0 or later |
| `new-key needs wait: 'true'` | `new-key` with `wait: false` | Remove `wait: false`. The new key can only be saved once the renewed certificate is ready |
| `timed out after 10m0s waiting for certificate <id>` | The action stopped waiting after `poll-timeout` (default `10m`). KrakenKey keeps working on the request. Issuance usually takes 2 to 5 minutes, and each extra name in `san` adds DNS validation time | For `issue`: raise `poll-timeout` (for example `20m`) and run again. The timed-out request still counts against your plan limits, and its private key stayed on the runner, so it can't be reused. For `renew`: don't run `renew` again (the API only renews certificates in `issued` state). Wait until the certificate shows as issued, then fetch it with `command: download` and the same `cert-id` |

### ACME challenge delegation

KrakenKey answers the ACME DNS-01 challenge in its own DNS zone, so every name on the certificate (`domain` and each `san` entry) needs a one-time CNAME that delegates its `_acme-challenge` name to KrakenKey. This is separate from the TXT record that verifies domain ownership. The dashboard shows the exact target for each name.

| Name on the certificate | CNAME at | Target |
|-------------------------|----------|--------|
| `example.com` | `_acme-challenge.example.com` | `example-com.acme.krakenkey.io` |
| `api.example.com` | `_acme-challenge.api.example.com` | `api-example-com.acme.krakenkey.io` |
| `*.example.com` | `_acme-challenge.example.com` | `example-com.acme.krakenkey.io` |

The target is the name with dots replaced by dashes, under `acme.krakenkey.io`. A wildcard uses the same record as its base name. CNAME chains are followed, so you can delegate through an intermediate name.

KrakenKey checks these records before it asks Let's Encrypt for a certificate. A missing or wrong record fails the step within the first poll or two instead of running until `poll-timeout`, and KrakenKey does not retry it, because only a DNS change can fix it. After fixing DNS:

- `issue`: run the workflow again. If you only just created the record, allow a few minutes for DNS to update.
- `renew`: if the current certificate is still valid, KrakenKey keeps it (status `issued`, with the reason recorded), so you can run `renew` again once DNS is fixed. If it had already expired, the certificate is now in `failed` state, and `renew` only accepts `issued` certificates, so running `renew` again won't help. Retry it from the dashboard or with `krakenkey cert retry <id>`, then fetch it with `command: download`.

To check the records before running a workflow, use `krakenkey domain check example.com '*.example.com'` (CLI v0.5.0 or later) or `dig CNAME _acme-challenge.example.com +short`.

## Prerequisites

1. A [KrakenKey](https://krakenkey.io) account
2. A verified domain in your KrakenKey dashboard
3. An `_acme-challenge` CNAME for each name on the certificate, delegating ACME challenges to KrakenKey. See [ACME challenge delegation](#acme-challenge-delegation)
4. An API key (starts with `kk_`) stored as a GitHub Actions secret

## License

Copyright (C) 2026 KrakenKey LLC. Licensed under [AGPL-3.0](LICENSE).

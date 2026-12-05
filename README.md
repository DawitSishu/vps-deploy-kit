# vps-deploy-kit

[![CI](https://github.com/DawitSishu/vps-deploy-kit/actions/workflows/ci.yml/badge.svg)](https://github.com/DawitSishu/vps-deploy-kit/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

A reference implementation for running a Next.js app on a single VPS instead of a managed platform: Terraform for the server, Docker Compose with Nginx and Let's Encrypt for serving it over HTTPS, and a GitHub Actions workflow that builds, ships and rolls back releases.

It is a demo and a starting point, written from scratch around a deliberately tiny sample app. It is not a hosted service, it has no users, and it has not been run against a production workload.

## Architecture

```mermaid
flowchart LR
  dev([Developer]) -->|run workflow| build

  subgraph gha[GitHub Actions]
    build[Build image] --> sync[rsync deploy/ and run deploy.sh over SSH]
  end

  build -->|push image| ghcr[(GitHub Container Registry)]

  subgraph vps[VPS provisioned by Terraform]
    nginx[Nginx - TLS on 80 and 443] --> app[Next.js container - port 3000]
    certbot[certbot renewal loop] -.->|webroot challenge files| nginx
  end

  sync -->|SSH as deploy user| vps
  ghcr -->|docker pull| app
  browser([Browser]) -->|HTTPS| nginx
  certbot <-->|HTTP-01| le[(Let's Encrypt)]
```

Release flow on the server (`deploy/scripts/deploy.sh`):

```mermaid
sequenceDiagram
  participant CI as GitHub Actions
  participant S as deploy.sh on the VPS
  participant D as Docker
  CI->>S: rsync deploy/, ssh deploy.sh TAG
  S->>D: pull image, recreate only the app container
  loop until healthy or timeout
    S->>D: read the container health status
  end
  alt healthy
    S->>D: make sure nginx and certbot run, reload nginx, prune old images
  else unhealthy or timeout
    S->>D: show app logs, redeploy the previous tag
  end
```

## What is in the box

| Path | What it is |
|---|---|
| `app/` | Minimal Next.js app (standalone output, `/api/health`, Vitest tests) and a multi-stage, non-root Dockerfile with a `HEALTHCHECK`. |
| `deploy/compose.yaml` | Production stack: Nginx, the app, and a certbot renewal loop. |
| `deploy/nginx/templates/` | Nginx config template: HTTP to HTTPS redirect, ACME webroot, TLS 1.2/1.3, security headers, gzip, rate limit, WebSocket-capable proxy. |
| `deploy/scripts/` | `init-letsencrypt.sh` (first certificate), `deploy.sh` (health-gated deploy with automatic rollback), `rollback.sh`. |
| `infra/terraform/` | Hetzner Cloud server, SSH key and firewall, plus a cloud-init file that hardens the host and installs Docker. |
| `.github/workflows/ci.yml` | CI: Terraform fmt, validate and test; actionlint; shellcheck and script tests; app typecheck, test and build; Docker stack end-to-end test. |
| `.github/workflows/deploy.yml` | Manual deploy workflow template: build, push to GHCR, rsync, deploy over SSH, smoke test. |
| `docs/MIGRATION.md` | Checklist for what changes when you leave a managed Next.js platform. |

## Quickstart

You need a Hetzner Cloud account and API token (the Terraform is written for Hetzner, but the Compose stack and scripts work on any Ubuntu host with Docker), a domain you control, and a fork or copy of this repository.

1. **Provision the server.**
   ```bash
   cd infra/terraform
   cp terraform.tfvars.example terraform.tfvars   # set ssh_public_key and admin_cidrs
   export TF_VAR_hcloud_token=...                  # never commit this
   terraform init
   terraform apply
   ```
   Note the `ipv4_address` output.

2. **Point DNS** (A, and AAAA if you use IPv6) for your domain at that address.

3. **Prepare the server.** Copy the deploy files and create the two env files (they stay on the server and are never overwritten by deploys):
   ```bash
   rsync -az deploy/ deploy@<ip>:/opt/app/deploy/
   ssh deploy@<ip>
   cd /opt/app/deploy
   cp .env.example .env && cp app.env.example app.env   # set DOMAIN, LETSENCRYPT_EMAIL, IMAGE; leave LETSENCRYPT_STAGING=1 for a first trial
   ```

4. **Configure GitHub** (repository settings):
   - Variables: `DEPLOY_HOST`, `DEPLOY_USER` (`deploy`), `DEPLOY_DOMAIN`
   - Secrets: `DEPLOY_SSH_KEY` (private key matching the public key given to Terraform), `DEPLOY_KNOWN_HOSTS` (output of `ssh-keyscan -t ed25519 <ip>`)
   - An environment named `production` (add required reviewers if you want an approval gate)

5. **First deploy.** Run the *Deploy* workflow with *smoke_test* unticked. It builds the image, pushes it to GHCR and starts the app container. Nginx is not started yet because no certificate exists.

6. **Get the first certificate** (on the server):
   ```bash
   cd /opt/app/deploy && ./scripts/init-letsencrypt.sh
   ```
   Once it works with the staging CA, set `LETSENCRYPT_STAGING=0` in `.env` and re-run with `FORCE=1`.

7. **Deploy normally.** Every later run of the workflow builds, ships and health-checks a release, and rolls back on its own if the new container never becomes healthy. To roll back by hand: `./scripts/rollback.sh`.

## Tests and CI

| Check | What it covers | Run locally |
|---|---|---|
| Terraform `fmt`, `validate`, `test` | Formatting, schema, and offline tests with a mocked provider: SSH only from `admin_cidrs`, exactly SSH/HTTP/HTTPS/ICMP open, cloud-init renders to valid YAML with the hardening settings, input validation rejects bad keys, `root` and malformed CIDRs. | `cd infra/terraform && terraform init -backend=false && terraform test` |
| `actionlint` | Both workflow files. | `actionlint` |
| `shellcheck` and script tests | Static analysis of every script, plus checks of `deploy.sh`/`rollback.sh` against a fake `docker` binary (success, automatic rollback, no previous release, input validation, missing certificate). | `bash tests/deploy.test.sh` |
| Sample app | Typecheck, Vitest tests, production build. | `cd app && npm ci && npm run typecheck && npm test && npm run build` |
| Docker stack (CI only) | `docker compose config`, `nginx -t` on the rendered template, and an end-to-end run: build the image, start Nginx and the app with a self-signed certificate, then check the proxied health endpoint, HTTPS page, redirect, ACME webroot, security headers and non-root user. | `bash scripts/ci/e2e.sh` (needs Docker and free ports 80/443) |

## What this demonstrates

- Infrastructure as code with input validation and offline tests (mocked provider), not just `validate`.
- A hardened first boot: key-only SSH for an unprivileged user, root login disabled, fail2ban, unattended security upgrades, host firewall plus a cloud firewall with SSH restricted by a variable that has no default.
- A containerised Next.js runtime: standalone output, multi-stage build, non-root user, image health check, version baked in at build time.
- TLS end to end: Let's Encrypt HTTP-01 bootstrap, automatic renewal with reload, HSTS and other security headers.
- A release process with a safety net: health-gated deploys and automatic rollback, tested with a fake Docker so the failure paths are actually exercised.
- A CI pipeline that validates infrastructure, scripts, workflows, the app and the assembled stack together.

## What is not covered

- **Not run against a real server.** Terraform is validated and tested with a mocked provider (no `apply`), cloud-init and the live certbot/Let's Encrypt exchange are not executed in CI, and `deploy.yml` is only linted. The end-to-end CI test covers the Nginx, TLS and app wiring with a self-signed certificate.
- **Single server, brief gap on deploy.** The app container is replaced in place, so Nginx answers 502 for a few seconds during a release. True zero-downtime needs two app containers behind Nginx (blue/green); this kit does not do that.
- **No database, cache or storage.** The sample app is stateless. See `docs/MIGRATION.md` for what moves when an app uses ISR, image optimisation, cron jobs or middleware.
- **No CDN, WAF or monitoring stack.** Add an uptime check on `/healthz` and `/api/health`.
- **Docker group is root-equivalent.** The deploy user can run Docker, which is how the workflow deploys; protect the CI key accordingly.
- **Docker-published ports bypass ufw.** The Hetzner cloud firewall is the control that actually limits exposure, not the host firewall alone.
- **Hetzner server types change.** Check `hcloud server-type list` for the current names before applying.

## License

MIT. See [LICENSE](LICENSE).

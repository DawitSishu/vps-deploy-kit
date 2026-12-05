# Moving a Next.js app from a managed platform to a VPS

A checklist for the things that change when you stop deploying to a managed Next.js platform and run `next start` yourself. It is general guidance that goes with the kit in this repository, not a record of any particular project.

## 1. Inventory what the platform did for you

Before touching DNS, list every platform feature the app uses. The usual suspects:

| Platform feature | On a VPS |
|---|---|
| Build and deploy on `git push` | A GitHub Actions workflow (see `.github/workflows/deploy.yml`). Preview deployments per pull request are not included; they need a separate staging host or one container per PR. |
| Environment variables per environment | `deploy/app.env` on the server. `NEXT_PUBLIC_*` values are inlined at build time, so they must be passed as build arguments, not set at runtime. |
| Serverless functions and their timeouts | Route handlers run inside one long-lived Node.js process. There is no per-request timeout beyond what Nginx (`proxy_read_timeout`) and your code enforce. |
| Edge runtime and Middleware | Both run inside your own server process rather than on a global edge network. Code that depends on edge-only features, such as geolocation headers added by the platform, needs rework. |
| Image Optimization | Handled by `next start` using `sharp`. It uses CPU and disk on your server; check memory limits and consider a CDN in front. |
| ISR and the data cache | Stored on the container's filesystem by default. That is fine for one container, but it is lost on redeploy and not shared between instances. For several instances, configure a custom cache handler (Redis or similar). |
| Cron jobs | Replace platform cron with a host cron job or systemd timer that calls a protected route, or a small scheduled container. |
| CDN and DDoS protection | Not included. Put a CDN in front, or at least keep the Nginx rate limit in `deploy/nginx/templates/default.conf.template`. |
| Logs and analytics | `docker compose logs`, plus whatever log shipping you add. Platform analytics are not replaced. |

## 2. Make the app container-ready

- Set `output: "standalone"` in `next.config` (as in `app/next.config.mjs`). The runtime image then only needs `server.js` and the traced dependencies.
- Make the process listen on `0.0.0.0` and the port the proxy expects (`HOSTNAME` and `PORT`).
- Expose a cheap health endpoint and use it for the Docker `HEALTHCHECK`; the deploy script relies on it to decide whether a release is good.
- Bake the version into the image (`APP_VERSION` build argument) so you can tell what is running.
- Run as a non-root user and keep secrets out of the image.

## 3. Cutover plan

1. **Lower DNS TTL** to 60 to 300 seconds at least a day before the move.
2. **Provision** the server (`infra/terraform`) and deploy the app. Verify it with a `hosts` file entry or `curl --resolve` before DNS points at it:
   `curl --resolve example.com:443:<server-ip> https://example.com/api/health`
   This needs a certificate, so obtain one first (`scripts/init-letsencrypt.sh`). The HTTP-01 challenge needs DNS to reach the server, so for a zero-gap move either issue the certificate on a temporary name, or use the DNS-01 challenge instead of the webroot method used here.
3. **Copy data and secrets.** Databases and object storage are not part of this kit; plan their migration separately and keep both sides writable only through one primary at a time.
4. **Switch DNS** (A and AAAA records) to the new server. Keep the old deployment running until traffic has drained and the new one looks healthy.
5. **Watch** the Nginx and app logs, the health endpoint and error rates for a few hours.
6. **Decommission** the old deployment after an agreed grace period, not immediately.

## 4. Rollback

- Application rollback: `deploy/scripts/rollback.sh` redeploys the previous image tag (the deploy script also does this automatically when the new container does not become healthy).
- Platform rollback: because the old deployment is still running (step 3.4), pointing DNS back is the fastest rollback for infrastructure-level problems. A low TTL is what makes that quick.

## 5. After the move

- Turn on automatic OS security updates (done in the cloud-init file) and keep the Docker image base updated by rebuilding regularly.
- Back up anything stateful that now lives on the server, including `deploy/app.env` and `deploy/data/certbot` (certificates can be re-issued, but rate limits apply).
- Add monitoring: an external uptime check on `/healthz` (Nginx) and `/api/health` (app).

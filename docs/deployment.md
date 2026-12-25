# Deploying the backend

Files referenced here live in [backend/deploy/](../backend/deploy/); the workflow is [.github/workflows/deploy-backend.yml](../.github/workflows/deploy-backend.yml).

```
 push to main (backend/** changed)
   └─ CI: lint · tests · spec drift · production-image smoke test
       └─ build image from backend/ only ──► ghcr.io/<owner>/snailstamp-api:sha-<commit>
           └─ scp compose.yaml + Caddyfile + deploy.sh ──► server:/opt/snailstamp
               └─ ssh: ./deploy.sh deploy sha-<commit>   (pull → migrate → roll)
```

The server holds **no source code** and never builds anything. Its whole footprint:

```
/opt/snailstamp/
├── compose.yaml     api (N replicas) · worker · videos · beat · caddy (TLS) [· postgres · redis]
├── Caddyfile        HTTPS (automatic certificates) + load balancing over api replicas
├── deploy.sh        deploy / rollback / status / logs
├── .env             secrets + config (the only file you create by hand)
└── .release.env     currently deployed image tag (written by deploy.sh)
```

Changes that only touch `mobile/` never trigger a backend deploy.

## One-time server setup

Any Linux host with Docker Engine + the Compose plugin, ports 80/443 open, and a DNS
A/AAAA record for `API_DOMAIN` pointing at it.

```bash
sudo useradd -m -G docker deploy                      # user the CI logs in as
sudo install -d -o deploy -g deploy -m 750 /opt/snailstamp
# as deploy: create /opt/snailstamp/.env from backend/deploy/.env.example, then: chmod 600 .env
```

GitHub → Settings → Environments → **production**:

| Kind | Name | Value |
|---|---|---|
| secret | `DEPLOY_HOST` | server hostname/IP |
| secret | `DEPLOY_USER` | `deploy` |
| secret | `DEPLOY_SSH_KEY` | private key whose public half is in `~deploy/.ssh/authorized_keys` |
| secret | `DEPLOY_KNOWN_HOSTS` | output of `ssh-keyscan <host>` |
| var | `DEPLOY_PATH` | `/opt/snailstamp` (default) |

Add required reviewers on the environment if production deploys should need approval.
Registry access uses the job's short-lived `GITHUB_TOKEN`; nothing is stored on the server.

## Day-to-day

| Task | How |
|---|---|
| Deploy | merge to `main` |
| Roll back | Actions → *Deploy backend* → Run workflow with `image_tag=sha-…`, or on the server `./deploy.sh rollback` |
| Status / logs | `./deploy.sh status`, `./deploy.sh logs api` |
| Scale web | `API_REPLICAS=4` in `.env`, then `./deploy.sh deploy <current tag>` |

Deploys keep the API answering: Caddy holds requests for up to 30s while replicas restart
(measured locally: 0 failed requests during a rollout).

**Migrations must be backward compatible** (expand → deploy → contract): the old image keeps
serving during the rollout and after a rollback, and rollback never reverses migrations.

## Datastores

At scale use managed PostgreSQL/Redis (backups, failover, PITR) and set `DATABASE_URL` /
`REDIS_URL`. For a single small host, `COMPOSE_PROFILES=datastores` runs both here — then
backups (`pg_dump` to off-host storage) are your responsibility.

## Photos: Cloudflare R2

The app sends photos straight to the bucket and gets them straight from it; the server only
signs the addresses. (Exception: the `videos` worker fetches the few photos a video needs.)

1. R2 → *Create bucket*. Keep it **private**: no public access, no `r2.dev` address.
2. *Manage API tokens* → **Object Read & Write**, for this bucket only. Put the keys in `.env`
   (`MEDIA_S3_*`; the endpoint is `https://<account-id>.r2.cloudflarestorage.com`, region `auto`).
3. Bucket → Settings → **CORS policy**, needed by the web app only. The origin is `*` because a
   browser sends `null` after the API's redirect; the signature is what protects the files:

   ```json
   [{"AllowedOrigins": ["*"], "AllowedMethods": ["GET", "PUT"],
     "AllowedHeaders": ["content-type"], "MaxAgeSeconds": 3600}]
   ```
4. Bucket → Settings → **Object lifecycle rules**: delete objects with the prefix `incoming/`
   after 1 day. Those are uploads nobody finished.

## Beyond one server

The same image runs unchanged on Kubernetes, ECS, Cloud Run, Fly, etc.:
`gunicorn` web (`/healthz` liveness, `/readyz` readiness), `celery worker`, `celery worker -Q videos` (live videos, concurrency 1), exactly one
`celery beat`, and `python manage.py migrate` as a pre-deploy job.

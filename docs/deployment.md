# Deploying the backend

Everything here is in [backend/deploy/](../backend/deploy/).

The server keeps a checkout of this repo, builds the image itself with Docker and runs it with
Compose. Updating is done by hand: `git pull`, then `./deploy.sh build`.

```
backend/deploy/
├── compose.yaml     api (N replicas) · realtime · worker · videos · beat · caddy (TLS) [· postgres · redis]
├── Caddyfile        HTTPS (automatic certificates) + load balancing over api replicas
├── deploy.sh        init / build / rollback / check / backup / restore / status / logs
├── .env             secrets + config (made by `init`, never in git)
└── .release.env     currently deployed image tag (written by deploy.sh)
```

## First time

A Linux server (amd64 or arm64) with Docker Engine and the Compose plugin, ports 80 and 443 open,
and a DNS A record for the API's address (`api.snailog.com`) that points at it. In Cloudflare:
**DNS only** (grey cloud) until Caddy has its certificate.

Memory: the default sizes take about 2 GB when idle, plus 0.4 GB while a video is drawn. On a
2 GB server set `API_REPLICAS=1`, `WEB_CONCURRENCY=2` and `CELERY_CONCURRENCY=2`, and add swap.

```bash
git clone https://github.com/PUYUP/snailers.git && cd snailers/backend/deploy
./deploy.sh init api.snailog.com you@example.com   # writes .env with fresh secrets
nano .env                                          # email, R2 (below), who runs it
./deploy.sh build                                  # build, migrate, start
./deploy.sh check                                  # tries the database, R2, email, ... for real
./deploy.sh backup                                 # the first backup
docker compose --env-file .env --env-file .release.env exec api python manage.py createsuperuser
```

Keep a copy of `.env` in a password manager: without its `JWT_PRIVATE_KEY` everyone is signed
out, and without `DATABASE_URL`'s password the data can't be opened.

## Day-to-day

| Task | How (in `backend/deploy`) |
|---|---|
| Update | `git pull && ./deploy.sh build` |
| Roll back | `./deploy.sh rollback` |
| Is everything working? | `./deploy.sh check` |
| Status / logs | `./deploy.sh status`, `./deploy.sh logs api` |
| Changed `.env` | `./deploy.sh build` again |
| More web processes | `API_REPLICAS=4` in `.env`, then `./deploy.sh build` |

Deploys keep the API answering: Caddy holds requests for up to 30s while replicas restart
(measured locally: 0 failed requests during a rollout).

**Migrations must be backward compatible** (expand → deploy → contract): the old image keeps
serving during the rollout and after a rollback, and rollback never reverses migrations.

GitHub Actions can also build the image, push it to GHCR and roll it out over SSH:
[deploy-backend.yml](../.github/workflows/deploy-backend.yml), only when started by hand. It
needs `IMAGE=ghcr.io/<owner>/snailstamp-api` in `.env` and the secrets named at its top.

## Backups

Every six hours (02:07, 08:07, 14:07, 20:07 UTC) the worker sends a copy of the database to
`BACKUP_S3_BUCKET` (`apps/core/backups.py`). Photos aren't in it; they're in their own bucket.

| | |
|---|---|
| Make one now | `./deploy.sh backup` |
| List them | `./deploy.sh backups` |
| Put one back | `./deploy.sh restore <name>`: keeps a copy of now first, stops the app, restores all or nothing, starts again |

A copy from before a release goes back too: everything in the database makes room for it, tables
that are newer than the copy as well, and the migrations run again after it. Phones notice that
the server knows less than before and send their journals anew; what else was added since the copy
(items, purchases, creations, posts) is lost.

Try a restore after big changes, without touching the real database: into one beside it.

```bash
dc() { docker compose --env-file .env --env-file .release.env "$@"; }
dc exec -T postgres createdb -U snailstamp restore_try
url="$(sed -n 's/^DATABASE_URL=//p' .env)"
dc run --rm --no-deps -T -e DATABASE_URL="${url%/*}/restore_try" worker \
  sh -c 'python manage.py migrate -v 0 && python manage.py backup --restore <name> && python manage.py migrate -v 0'
dc exec -T postgres psql -U snailstamp -d restore_try -c 'select count(*) from users_user'
dc exec -T postgres dropdb -U snailstamp restore_try
```

`./deploy.sh check` warns when the last backup is older than 14 hours.

## Datastores

`init` sets `COMPOSE_PROFILES=datastores`: Postgres and Redis run on this server. At scale use
managed ones (failover, point-in-time recovery): remove that line and set `DATABASE_URL` /
`REDIS_URL`. The backups work with those too.

Something else in front of Caddy (Cloudflare "proxied", a load balancer) needs `DJANGO_PROXIES=2`:
the limits on wrong passwords go by the address of the person, and the last proxy is the only one
whose word counts. See [auth.md](auth.md).

## Photos: Cloudflare R2

The app sends photos straight to the bucket and gets them straight from it; the server only
signs the addresses. (Exception: the `videos` worker fetches the few photos a video needs.)

1. R2 → *Create bucket*. Keep it **private**: no public access, no `r2.dev` address.
2. *Manage API tokens* → **Object Read & Write**, for these buckets only. Put the keys in `.env`
   (`MEDIA_S3_*`; the endpoint is `https://<account-id>.r2.cloudflarestorage.com`, region `auto`).
3. Bucket → Settings → **CORS policy**, needed by the web app only. The origin is `*` because a
   browser sends `null` after the API's redirect; the signature is what protects the files:

   ```json
   [{"AllowedOrigins": ["*"], "AllowedMethods": ["GET", "PUT"],
     "AllowedHeaders": ["content-type"], "MaxAgeSeconds": 3600}]
   ```
4. Bucket → Settings → **Object lifecycle rules**: delete objects with the prefix `incoming/`
   after 1 day. Those are uploads nobody finished.
5. In the same place, for the recordings of PRO + Recording: two rules that move objects with the
   prefixes `sound/kept/` and `video/kept/` to *Infrequent Access* after 30 days. They are large and seldom played.
6. A second private bucket for the backups (`BACKUP_S3_BUCKET`), with a lifecycle rule that
   deletes objects after 30 days. Let the token of step 2 use both.

## The apps

- Copy `mobile/apps/journal/env/prod.example.json` to `prod.json` and fill in Firebase.
- `make upload-key` once: the key Google Play knows the app by. Keep a copy off this computer.
- `make release-android` makes the bundle for Google Play. Raise `version` in `pubspec.yaml` for
  every upload.
- `make release-web` makes the web app in `build/web`, for any static host. Put its address in
  `CORS_ALLOWED_ORIGINS`.

## snailog.com (landing page)

In [site/](../site/): plain HTML in the app's look, built into `site/public` and hosted on
Cloudflare Workers. Privacy and terms come from `backend/templates/legal/`, the same text the
server shows: change it there (and `UPDATED` in `apps/core/legal.py`), then deploy both.

1. Cloudflare → add the domain `snailog.com`.
2. **Email Routing**: forward `hello@snailog.com` to your own inbox. Every page names it.
3. `make site-deploy`. The first time a browser opens to sign in to Cloudflare; the domain is
   connected by itself (`site/wrangler.jsonc`). `www.snailog.com` sends people on to it
   (`site/www`).

`make site-preview` shows it on http://localhost:4100. Words are in `site/templates`, the email
address and the Google Play link (`PLAY_URL`, empty: "Coming soon") at the top of `site/build.py`.

The listing, its pictures and the answers for every form are in
[store/google-play/listing.md](../store/google-play/listing.md). The addresses it asks for:

| Play Console | Address |
|---|---|
| Privacy policy | `https://snailog.com/privacy/` |
| Delete account URL (Data safety) | `https://snailog.com/delete-account/` |
| Child safety standards | `https://snailog.com/child-safety/` |
| Website / support email | `https://snailog.com` / `hello@snailog.com` |

The page on deleting promises that backups are gone within 30 days: that is the lifecycle rule
of the backup bucket above.

## Beyond one server

The same image runs unchanged on Kubernetes, ECS, Cloud Run, Fly, etc.:
`gunicorn` web (`/healthz` liveness, `/readyz` readiness), `celery worker`, `celery worker -Q videos` (live videos, concurrency 1), exactly one
`celery beat`, and `python manage.py migrate` as a pre-deploy job.

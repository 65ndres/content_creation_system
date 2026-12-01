# Running everything in Docker

One container runs the whole pipeline, with [supervisord](http://supervisord.org) keeping these processes up:

| Process            | What                                   | Port |
|--------------------|----------------------------------------|------|
| `postgres`         | Postgres 16, data in the `data` volume | 5432 (inside only) |
| `redis`            | Redis, data in the `data` volume       | 6379 (inside only) |
| `content-web`      | content_creation_system (Ruby 3.4)     | 3000 |
| `content-worker`   | Sidekiq for content_creation_system    | –    |
| `video-editor-web` | video_editor (Ruby 3.2, ffmpeg)        | 3003 |

`video_editor` must sit next to this folder (`../video_editor`). Both are bind-mounted into the
container, so code edits apply without a rebuild, and rendered `story-{id}/` media still lands in
`../video_editor` on the host.

## Everyday commands

Run these from `content_creation_system/`:

```bash
docker compose up --build        # first run, or after changing docker/ or a Gemfile
docker compose up -d             # start in the background
docker compose logs -f           # all processes
docker compose down              # stop (data volume is kept)
```

Stop your local `rails s`, Homebrew Postgres or Redis first only if they hold ports 3000 or 3003.
Postgres and Redis inside the container aren't published, so they don't clash with Homebrew's.

Inside the container, `app-env ccs …` / `app-env ve …` runs a command with that app's Ruby, gems
and database:

```bash
docker compose exec app app-env ccs bin/rails console
docker compose exec app app-env ve  bin/rails console
docker compose exec app app-env ccs bin/rails db:migrate
docker compose exec app supervisorctl -c /etc/supervisor/stack.conf status
docker compose exec app supervisorctl -c /etc/supervisor/stack.conf restart content-worker
```

Sidekiq dashboard: http://localhost:3000/sidekiq. The Sidekiq log itself is written to
`log/sidekiq.log` (see `config/initializers/sidekiq.rb`), not to `docker compose logs`.

## Configuration

API keys come from `.env` and `../video_editor/.env`. The `environment:` block in
`docker-compose.yml` overrides the database and Redis settings in those files to point at the
in-container services. Database names default to `reel_generator_development` and
`video_editor_development` (`CCS_POSTGRES_DB` / `VE_POSTGRES_DB`).

## Moving your existing Homebrew data in

The container starts with empty databases. To bring the current ones over:

```bash
pg_dump -Fc reel_generator_development > /tmp/ccs.dump
pg_dump -Fc video_editor_development   > /tmp/ve.dump
docker compose cp /tmp/ccs.dump app:/tmp/ccs.dump
docker compose cp /tmp/ve.dump  app:/tmp/ve.dump
docker compose exec app pg_restore -U postgres --clean --if-exists --no-owner -d reel_generator_development /tmp/ccs.dump
docker compose exec app pg_restore -U postgres --clean --if-exists --no-owner -d video_editor_development   /tmp/ve.dump
```

Scenes and stories store absolute file paths. Records made on the host point at
`/Users/…/video_editor/story-…`, while the container sees the same files at
`/apps/video_editor/story-…`, so old videos won't stream from the container until those paths
are rewritten. New records are fine.

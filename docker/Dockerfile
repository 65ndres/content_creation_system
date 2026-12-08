# syntax=docker/dockerfile:1.7
#
# One container running the whole content pipeline:
#   postgres, redis, content_creation_system (puma + sidekiq), video_editor (puma)
#
# Build context is the PARENT folder (it holds both apps), so build through
# docker-compose.yml, or by hand from the parent folder:
#   docker build -f content_creation_system/docker/Dockerfile .
# What gets sent to the build is limited by docker/Dockerfile.dockerignore.

ARG RUBY_IMAGE=ruby:3.4.13-bookworm
FROM ${RUBY_IMAGE}

# video_editor runs on its own Ruby, installed next to the image's one.
ARG VE_RUBY_VERSION=3.3.14

ENV DEBIAN_FRONTEND=noninteractive \
    APPS_ROOT=/apps \
    VE_RUBY=/opt/ruby-${VE_RUBY_VERSION} \
    VE_GEM_HOME=/opt/video-editor-bundle \
    PG_BIN=/usr/lib/postgresql/16/bin \
    RAILS_ENV=development

# Postgres 16 (PGDG, matches Homebrew postgresql@16), Redis, ffmpeg, supervisor.
# The package's default cluster is skipped; the entrypoint makes one under /data.
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl gnupg postgresql-common \
 && sed -ri 's/^#?\s*create_main_cluster.*/create_main_cluster = false/' /etc/postgresql-common/createcluster.conf \
 && install -d /usr/share/postgresql-common/pgdg \
 && curl -fsSL https://www.postgresql.org/media/keys/ACCC4CF8.asc -o /usr/share/postgresql-common/pgdg/apt.postgresql.org.asc \
 && echo "deb [signed-by=/usr/share/postgresql-common/pgdg/apt.postgresql.org.asc] https://apt.postgresql.org/pub/repos/apt $(. /etc/os-release && echo "$VERSION_CODENAME")-pgdg main" \
      > /etc/apt/sources.list.d/pgdg.list \
 && apt-get update \
 && apt-get install -y --no-install-recommends \
      postgresql-16 libpq-dev redis-server ffmpeg supervisor libyaml-dev \
 && rm -rf /var/lib/apt/lists/*

# Second Ruby for video_editor. The ruby image's GEM_HOME/BUNDLE_APP_CONFIG
# belong to the 3.4 install, so keep them out of this build.
RUN git clone --depth 1 https://github.com/rbenv/ruby-build.git /tmp/ruby-build \
 && env -u GEM_HOME -u BUNDLE_APP_CONFIG RUBY_CONFIGURE_OPTS=--disable-install-doc \
      /tmp/ruby-build/bin/ruby-build "${VE_RUBY_VERSION}" "${VE_RUBY}" \
 && rm -rf /tmp/ruby-build

COPY --chmod=755 content_creation_system/docker/bin/ /usr/local/bin/
COPY content_creation_system/docker/supervisord.conf /etc/supervisor/stack.conf

# Gems first so source edits don't bust the bundle layer.
# Each app installs the bundler version its Gemfile.lock was written with.
COPY content_creation_system/Gemfile content_creation_system/Gemfile.lock ${APPS_ROOT}/content_creation_system/
RUN app-env ccs bash -c 'gem install bundler -v "$(tail -n1 Gemfile.lock | tr -d " ")" && bundle install --jobs 4'

COPY video_editor/Gemfile video_editor/Gemfile.lock ${APPS_ROOT}/video_editor/
RUN app-env ve bash -c 'gem install bundler -v "$(tail -n1 Gemfile.lock | tr -d " ")" && bundle install --jobs 4'

# Source code. docker-compose.yml bind-mounts both folders over these, so
# local edits show up without a rebuild; the copies make the image work alone.
COPY content_creation_system/ ${APPS_ROOT}/content_creation_system/
COPY video_editor/ ${APPS_ROOT}/video_editor/

VOLUME ["/data"]
EXPOSE 3000 3003

ENTRYPOINT ["docker-entrypoint"]
CMD ["supervisord", "-n", "-c", "/etc/supervisor/stack.conf"]

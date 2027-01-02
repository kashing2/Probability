# One image, two processes: `web` serves the interface and API, `worker` runs background jobs with a browser.
FROM node:22-bookworm-slim AS build
WORKDIR /app
ENV NEXT_TELEMETRY_DISABLED=1 PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1
COPY package.json package-lock.json ./
RUN npm ci
COPY . .
# The page security policy is written at build time, so an external map style has to be known here.
ARG MAP_STYLE_URL= MAP_EXTRA_ORIGINS=
RUN DATABASE_URL=postgres://build:build@localhost:5432/build npm run build

FROM node:22-bookworm-slim AS web
WORKDIR /app
ENV NODE_ENV=production NEXT_TELEMETRY_DISABLED=1 HOSTNAME=0.0.0.0 PORT=3000 STORAGE_DIR=/data
RUN mkdir -p /data && chown node:node /data
COPY --from=build --chown=node:node /app/.next/standalone ./
COPY --from=build --chown=node:node /app/.next/static ./.next/static
COPY --from=build --chown=node:node /app/public ./public
USER node
EXPOSE 3000
CMD ["node", "server.js"]

# The Playwright version here must match package.json, because each release drives its own Chromium build.
FROM mcr.microsoft.com/playwright:v1.63.0-noble AS worker
WORKDIR /app
# The same user id as in the web image, because both write to the shared /data volume.
ENV NODE_ENV=production STORAGE_DIR=/data HOME=/tmp
RUN mkdir -p /data && chown 1000:1000 /data
# pg_dump and pg_restore for scripts/backup.ts.
RUN apt-get update && apt-get install -y --no-install-recommends postgresql-client-16 && rm -rf /var/lib/apt/lists/*
COPY --from=build --chown=1000:1000 /app/node_modules ./node_modules
COPY --from=build --chown=1000:1000 /app/package.json /app/tsconfig.json ./
COPY --from=build --chown=1000:1000 /app/src ./src
COPY --from=build --chown=1000:1000 /app/scripts ./scripts
COPY --from=build --chown=1000:1000 /app/db ./db
COPY --from=build --chown=1000:1000 /app/public ./public
USER 1000:1000
CMD ["node", "--import", "tsx", "src/worker/main.ts"]

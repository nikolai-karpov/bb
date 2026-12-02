FROM node:24-bookworm-slim AS base

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates git procps \
    && rm -rf /var/lib/apt/lists/*

FROM base AS build

RUN apt-get update \
    && apt-get install -y --no-install-recommends g++ make python3 \
    && rm -rf /var/lib/apt/lists/* \
    && corepack enable

WORKDIR /src
COPY . .
RUN --mount=type=cache,target=/pnpm/store \
    ELECTRON_SKIP_BINARY_DOWNLOAD=1 pnpm install --frozen-lockfile --store-dir=/pnpm/store
RUN pnpm exec turbo run build --filter=bb-app --concurrency=2 --output-logs=errors-only
RUN cd packages/bb-app \
    && npm pack --pack-destination /tmp \
    && mv /tmp/bb-app-*.tgz /tmp/bb-app.tgz

WORKDIR /opt/bb
RUN --mount=type=cache,target=/root/.npm \
    npm install --omit=dev --no-audit --no-fund /tmp/bb-app.tgz

FROM base AS runtime

ENV NODE_ENV=production \
    BB_SERVER_BIND_HOST=0.0.0.0 \
    BB_SERVER_PORT=38886 \
    BB_TELEMETRY=false \
    HOME=/Users/nik \
    GIT_CONFIG_GLOBAL=/Users/nik/.bb/gitconfig \
    HTTP_PROXY=http://host.docker.internal:8118 \
    HTTPS_PROXY=http://host.docker.internal:8118 \
    ALL_PROXY=http://host.docker.internal:8118 \
    http_proxy=http://host.docker.internal:8118 \
    https_proxy=http://host.docker.internal:8118 \
    NO_PROXY=localhost,127.0.0.1,::1,host.docker.internal \
    no_proxy=localhost,127.0.0.1,::1,host.docker.internal \
    NODE_USE_ENV_PROXY=1

WORKDIR /Users/nik
COPY --from=build /opt/bb/node_modules /opt/bb/node_modules
RUN apt-get update \
    && apt-get install -y --no-install-recommends bubblewrap \
    && rm -rf /var/lib/apt/lists/*
RUN mkdir -p /Users/nik/.bb /Users/nik/.config/gh && chown -R node:node /Users/nik
RUN npm install -g --no-audit --no-fund @openai/codex
RUN npm install -g --no-audit --no-fund @qwen-code/qwen-code glm-acp-agent
RUN apt-get update \
    && apt-get install -y --no-install-recommends curl \
    && rm -rf /var/lib/apt/lists/* \
    && curl -fsSL https://github.com/cli/cli/releases/download/v2.86.0/gh_2.86.0_linux_amd64.tar.gz \
       | tar -xz -C /usr/local/bin --strip-components=2 gh_2.86.0_linux_amd64/bin/gh \
    && rm -rf /usr/local/share/.cache
USER node
EXPOSE 38886
HEALTHCHECK --interval=10s --timeout=3s --start-period=60s \
    CMD ["node", "-e", "fetch('http://127.0.0.1:' + process.env.BB_SERVER_PORT + '/health').then(r => { if (!r.ok) process.exit(1) }).catch(() => process.exit(1))"]
CMD ["node", "/opt/bb/node_modules/bb-app/dist/bb-app.js", "--bundled", "--no-in-app-updates"]

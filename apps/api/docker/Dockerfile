ARG ARCH=

# Create a base section that later steps will use.
# Node stays on 16.18. The package manager is pnpm 8, which still runs there.
FROM ${ARCH}node:16.18-alpine AS base

ENV COREPACK_ENABLE_DOWNLOAD_PROMPT=0
RUN corepack enable && corepack prepare pnpm@8.15.9 --activate

RUN apk add --no-cache git
RUN apk update

WORKDIR /app

# Prune the monorepo down to @kurabu/api and the packages it builds.
# turbo 1.5.5 cannot parse pnpm lockfileVersion 6.0, so this image uses
# turbo 1.13.4, which writes out/json and out/full for pnpm.
FROM base AS pruner

COPY . .
RUN pnpm dlx turbo@1.13.4 prune --scope=@kurabu/api --docker

# Install modules for the pruned workspace.
FROM base AS installer

COPY --from=pruner /app/out/json/ .

RUN pnpm install --frozen-lockfile

# Combine the layers into a functioning app.
FROM base AS builder

COPY --from=installer /app/ .
COPY --from=pruner /app/out/full/ .
COPY .gitignore .gitignore

RUN pnpm exec turbo run build --scope=@kurabu/api --include-dependencies --no-deps --no-daemon

ENTRYPOINT [ "pnpm", "exec", "turbo", "run", "start", "--scope=@kurabu/api", "--no-daemon" ]

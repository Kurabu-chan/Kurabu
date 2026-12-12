# Kurabu monorepo using turborepo

This is a monorepo containing all source for the kurabu project.

## Apps and Packages

-   `api`: an express api
-   `app`: a react-native/expo app
-   `config`: `eslint` configurations
-   `tsconfig`: `tsconfig.json`s used throughout the monorepo

## Requirements

- Node.js 18 (`.nvmrc` and `.node-version`). Expo 46 does not run on Node 19+. `engines.node` is `>=16.0.0 <19` so the Node 16 API image can still install; use Node 18 locally.
- pnpm 8.15.9 (`packageManager`). Enable Corepack (`corepack enable`) and it will use that pin. The production API image stays on Node 16 and activates the same pnpm via Corepack.
- Java 17 on `PATH` when building `@kurabu/api-sdk`. `openapitools.json` pins openapi-generator `5.4.0`, which the CLI downloads non-interactively.

## Root commands

The repo uses pnpm for package management. `.npmrc` sets `node-linker=hoisted` because Expo SDK 46's Metro 0.70 cannot follow pnpm's isolated symlink store.

-   `pnpm run build` used for building all apps (currently excluding app)
-   `pnpm run dev` used for running all apps in dev mode (currently excluding app)
-   `pnpm run lint` used for linting all projects (currently excluding app, config and tsconfig)
-   `pnpm run format` used for formatting all ts, tsx and md files
-   `pnpm run lint:fix` used for fixing lint in all projects (currently excluding app, config and tsconfig)

![Alt](https://repobeats.axiom.co/api/embed/9e476a2774c08f616ed2c8dea4d461eefa743403.svg "Repobeats analytics image")

# Azure public API origin (TagSprint App Store)

Bundle id stays `app.tagup.ios`; only the store title is TagSprint.

After the first successful `Deploy` workflow run for **prod**, set client origins to the Container App FQDN. The run summary prints it as `API origin`. With the Azure CLI:

```bash
az containerapp show -g rg-manhunt-prod -n ca-manhunt-prod \
  --query properties.configuration.ingress.fqdn -o tsv
```

Update these repo settings (one commit) before shipping a Release build to App Store review:

1. `ios/Manhunt.xcodeproj` — Release `MANHUNT_API_BASE_URL` = `https://<fqdn>` (no trailing slash).
2. Cloudflare Pages — `VITE_API_BASE_URL=https://<fqdn>` for the web client.

Do not point the public App Store build at a home Wi‑Fi tunnel. Keep `minReplicas = 1` on prod during the store listing window.

## Before a deploy

- The deploy identity has Contributor only on the resource group, so it cannot register resource providers. `Microsoft.App`, `Microsoft.DBforPostgreSQL`, `Microsoft.Insights`, `Microsoft.KeyVault`, `Microsoft.ManagedIdentity`, `Microsoft.Network`, and `Microsoft.OperationalInsights` must be registered on the subscription.
- The identity also needs permission to create one role assignment: Key Vault Secrets User for `id-manhunt-<env>`.
- Deleting the resource group leaves `kv-manhunt-<env>` soft-deleted, and the name stays reserved. Purge it (Key vaults > Manage deleted vaults) before recreating the group, especially in another region.
- Start a new run from **Run workflow** to pick up new commits. **Re-run jobs** reuses the old commit.

## How a deploy runs

1. Checks that the required secrets exist and have the shape the server and Azure Postgres accept.
2. Waits up to about 15 minutes for `/v1/readyz` to report no active games. A game or lobby with nobody connected stops counting after 10 idle minutes. If the app does not answer readyz six times in a row (~2 minutes), the workflow proceeds anyway so a hung replica cannot block a repair deploy.
3. Builds and pushes the image, then checks that it can be pulled.
4. Applies `infra/main.bicep`. The user-assigned identity gets Key Vault read access before the app is created. A failure to read secrets is retried for about 10 minutes while that access propagates.
5. Waits for `/v1/healthz`. On prod the newest revision must be the one serving.

## Known limits

- While games keep running continuously, the `/v1/readyz` gate will keep refusing deploys. Game state lives in one replica.
- Startup creates missing tables but does not run Alembic. A new column on an existing table needs a migration step before it is deployed.

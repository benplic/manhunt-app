# Azure public API origin (TagSprint App Store)

Bundle id stays `app.tagup.ios`; only the store title is TagSprint.

After the first successful `Deploy` workflow run for **prod**, set client origins to the Container App FQDN:

```bash
az containerapp show -g rg-manhunt-prod -n ca-manhunt-prod \
  --query properties.configuration.ingress.fqdn -o tsv
```

Update these repo settings (one commit) before shipping a Release build to App Store review:

1. `ios/Manhunt.xcodeproj` — Release `MANHUNT_API_BASE_URL` = `https://<fqdn>` (no trailing slash).
2. Cloudflare Pages — `VITE_API_BASE_URL=https://<fqdn>` for the web client.

Do not point the public App Store build at a home Wi‑Fi tunnel. Keep `minReplicas = 1` on prod during the store listing window.
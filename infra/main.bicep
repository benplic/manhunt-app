// Azure Container Apps consumption. Prod sets minReplicas 1 for the store window.
// Postgres Flexible B1ms stays always on.
// Images come from GHCR. Secrets land in Key Vault and are referenced, never copied.

targetScope = 'resourceGroup'

param location string = resourceGroup().location
param envName string
param postgresAdminLogin string
@secure()
param postgresAdminPassword string
param containerImage string
param minReplicas int = 0
param maxReplicas int = 1
@secure()
param sessionSigningKey string
@secure()
param qrSigningKey string
@secure()
param trailKey string
@secure()
param databaseUrl string = ''
@secure()
param ghcrPullToken string = ''
@secure()
param apnsKey string = ''
param apnsKeyId string = ''
param apnsTeamId string = ''
param appleAudience string = 'app.tagup.ios'
param corsOrigins string = 'https://manhunt-app.pages.dev'
param webOrigin string = 'https://manhunt-app.pages.dev'

var kvSecretsUserRoleId = '4633458b-17de-408a-b874-0445c86b69e6'
var composedDbUrl = 'postgresql+psycopg://${postgresAdminLogin}:${postgresAdminPassword}@${postgres.properties.fullyQualifiedDomainName}:5432/postgres?sslmode=require'
var effectiveDbUrl = empty(databaseUrl) ? composedDbUrl : databaseUrl
var useGhcrPull = !empty(ghcrPullToken)
// The Container App cannot read its own ingress FQDN while it is being declared.
var containerAppName = 'ca-manhunt-${envName}'

resource kv 'Microsoft.KeyVault/vaults@2023-07-01' = {
  name: 'kv-manhunt-${envName}'
  location: location
  properties: {
    sku: { family: 'A', name: 'standard' }
    tenantId: subscription().tenantId
    enableRbacAuthorization: true
  }
}

resource vnet 'Microsoft.Network/virtualNetworks@2023-11-01' = {
  name: 'vnet-manhunt-${envName}'
  location: location
  properties: {
    addressSpace: { addressPrefixes: ['10.20.0.0/16'] }
    subnets: [
      {
        name: 'snet-aca'
        properties: {
          addressPrefix: '10.20.0.0/23'
          delegations: [
            {
              name: 'aca'
              properties: { serviceName: 'Microsoft.App/environments' }
            }
          ]
        }
      }
      {
        name: 'snet-postgres'
        properties: {
          addressPrefix: '10.20.2.0/24'
          delegations: [
            {
              name: 'postgres'
              properties: { serviceName: 'Microsoft.DBforPostgreSQL/flexibleServers' }
            }
          ]
        }
      }
    ]
  }
}

resource postgresDns 'Microsoft.Network/privateDnsZones@2020-06-01' = {
  name: 'privatelink.postgres.database.azure.com'
  location: 'global'
}

resource postgresDnsLink 'Microsoft.Network/privateDnsZones/virtualNetworkLinks@2020-06-01' = {
  parent: postgresDns
  name: 'postgres-vnet'
  location: 'global'
  properties: {
    registrationEnabled: false
    virtualNetwork: { id: vnet.id }
  }
}

resource postgres 'Microsoft.DBforPostgreSQL/flexibleServers@2023-12-01-preview' = {
  name: 'psql-manhunt-${envName}'
  location: location
  sku: { name: 'Standard_B1ms', tier: 'Burstable' }
  properties: {
    version: '16'
    administratorLogin: postgresAdminLogin
    administratorLoginPassword: postgresAdminPassword
    storage: { storageSizeGB: 32 }
    backup: { backupRetentionDays: 7 }
    network: {
      delegatedSubnetResourceId: '${vnet.id}/subnets/snet-postgres'
      privateDnsZoneArmResourceId: postgresDns.id
      publicNetworkAccess: 'Disabled'
    }
  }
  dependsOn: [
    postgresDnsLink
  ]
}

resource log 'Microsoft.OperationalInsights/workspaces@2022-10-01' = {
  name: 'log-manhunt-${envName}'
  location: location
  properties: { sku: { name: 'PerGB2018' }, retentionInDays: 30, workspaceCapping: { dailyQuotaGb: 1 } }
}

resource insights 'Microsoft.Insights/components@2020-02-02' = {
  name: 'appi-manhunt-${envName}'
  location: location
  kind: 'web'
  properties: {
    Application_Type: 'web'
    WorkspaceResourceId: log.id
  }
}

resource dbSecret 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: kv
  name: 'database-url'
  properties: { value: effectiveDbUrl }
}

resource sessionSecret 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: kv
  name: 'session-signing-key'
  properties: { value: sessionSigningKey }
}

resource qrSecret 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: kv
  name: 'qr-signing-key'
  properties: { value: qrSigningKey }
}

resource trailSecret 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: kv
  name: 'trail-key'
  properties: { value: trailKey }
}

resource apnsSecret 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: kv
  name: 'apns-key'
  properties: { value: empty(apnsKey) ? 'unset' : apnsKey }
}

resource ghcrPullSecret 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: kv
  name: 'ghcr-pull-token'
  properties: { value: empty(ghcrPullToken) ? 'unset' : ghcrPullToken }
}

resource env 'Microsoft.App/managedEnvironments@2024-03-01' = {
  name: 'cae-manhunt-${envName}'
  location: location
  properties: {
    appLogsConfiguration: {
      destination: 'log-analytics'
      logAnalyticsConfiguration: {
        customerId: log.properties.customerId
        sharedKey: log.listKeys().primarySharedKey
      }
    }
    vnetConfiguration: {
      infrastructureSubnetId: '${vnet.id}/subnets/snet-aca'
    }
  }
}

resource app 'Microsoft.App/containerApps@2024-03-01' = {
  name: containerAppName
  location: location
  identity: { type: 'SystemAssigned' }
  properties: {
    managedEnvironmentId: env.id
    configuration: {
      ingress: { external: true, targetPort: 8000, transport: 'http' }
      registries: useGhcrPull ? [
        {
          server: 'ghcr.io'
          username: 'ghcr'
          passwordSecretRef: 'ghcr-pull'
        }
      ] : []
      secrets: concat(
        useGhcrPull
          ? [
              {
                name: 'ghcr-pull'
                keyVaultUrl: '${kv.properties.vaultUri}secrets/ghcr-pull-token'
                identity: 'system'
              }
            ]
          : [],
        [
          { name: 'db-url', keyVaultUrl: '${kv.properties.vaultUri}secrets/database-url', identity: 'system' }
          { name: 'session-key', keyVaultUrl: '${kv.properties.vaultUri}secrets/session-signing-key', identity: 'system' }
          { name: 'qr-key', keyVaultUrl: '${kv.properties.vaultUri}secrets/qr-signing-key', identity: 'system' }
          { name: 'trail-key', keyVaultUrl: '${kv.properties.vaultUri}secrets/trail-key', identity: 'system' }
          { name: 'apns-key', keyVaultUrl: '${kv.properties.vaultUri}secrets/apns-key', identity: 'system' }
        ]
      )
    }
    template: {
      containers: [
        {
          name: 'server'
          image: containerImage
          resources: { cpu: json('0.5'), memory: '1Gi' }
          env: [
            { name: 'MANHUNT_ENV', value: 'azure' }
            { name: 'MANHUNT_DEV_AUTH', value: 'false' }
            { name: 'MANHUNT_TICK_LOOP', value: 'true' }
            { name: 'MANHUNT_DATABASE_URL', secretRef: 'db-url' }
            { name: 'MANHUNT_SESSION_SIGNING_KEY', secretRef: 'session-key' }
            { name: 'MANHUNT_QR_SIGNING_KEY', secretRef: 'qr-key' }
            { name: 'MANHUNT_TRAIL_KEY', secretRef: 'trail-key' }
            { name: 'MANHUNT_APNS_KEY', secretRef: 'apns-key' }
            { name: 'MANHUNT_APNS_KEY_ID', value: apnsKeyId }
            { name: 'MANHUNT_APNS_TEAM_ID', value: apnsTeamId }
            { name: 'MANHUNT_APNS_BUNDLE_ID', value: appleAudience }
            { name: 'MANHUNT_APPLE_AUDIENCE', value: appleAudience }
            { name: 'MANHUNT_CORS_ORIGINS', value: corsOrigins }
            { name: 'MANHUNT_WEB_ORIGIN', value: webOrigin }
            { name: 'MANHUNT_NAME_SIGN_IN', value: 'false' }
            { name: 'MANHUNT_SELF_PING_URL', value: 'https://${containerAppName}.${env.properties.defaultDomain}/v1/healthz' }
            { name: 'APPLICATIONINSIGHTS_CONNECTION_STRING', value: insights.properties.ConnectionString }
          ]
        }
      ]
      scale: {
        minReplicas: minReplicas
        maxReplicas: maxReplicas
        rules: [
          {
            name: 'http'
            http: { metadata: { concurrentRequests: '10' } }
          }
        ]
      }
    }
  }
  dependsOn: [
    dbSecret
    sessionSecret
    qrSecret
    trailSecret
    apnsSecret
    ghcrPullSecret
  ]
}

resource kvAccess 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(kv.id, app.id, kvSecretsUserRoleId)
  scope: kv
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', kvSecretsUserRoleId)
    principalId: app.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

output fqdn string = app.properties.configuration.ingress.fqdn
output keyVaultName string = kv.name
output postgresName string = postgres.name
output appInsightsName string = insights.name

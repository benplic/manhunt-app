using '../main.bicep'

param envName = 'prod'
param postgresAdminLogin = 'manhunt'
param postgresAdminPassword = 'replace-in-pipeline'
param containerImage = 'ghcr.io/example/manhunt-server:prod'
param minReplicas = 1
param maxReplicas = 1
param sessionSigningKey = 'replace-in-pipeline'
param qrSigningKey = 'replace-in-pipeline'
param trailKey = 'replace-in-pipeline'
param apnsKeyId = ''
param apnsTeamId = ''
param ghcrUsername = 'benplic'
param appleWebAudience = 'app.tagup.web'

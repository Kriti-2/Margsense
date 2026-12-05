<#
.SYNOPSIS
  Deploy MargSense (Frontend + FastAPI Backend) to Azure Container Apps using prebuilt GHCR images.
  Bypasses ACR Tasks (disabled on Azure for Students) and VM SKU limits.
#>
param(
    [string]$ResourceGroup = "margsense-aca-rg",
    [string]$Location = "centralindia",
    [string]$EnvName = "margsense-env",
    [string]$ApiImage = "ghcr.io/kriti-2/margsense-api:latest",
    [string]$FrontendImage = "ghcr.io/kriti-2/margsense-frontend:latest",
    [string]$RegistryServer = "",
    [string]$RegistryUsername = "",
    [string]$RegistryPassword = "",
    [string]$ViolationsCsvUrl = "",
    [string]$GeminiApiKey = "",
    [string]$TomtomApiKey = "",
    [string]$WeatherApiKey = ""
)

$ErrorActionPreference = "Stop"

function New-RandomHex([int]$bytes = 32) {
    $buf = New-Object byte[] $bytes
    [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($buf)
    return ($buf | ForEach-Object { $_.ToString("x2") }) -join ""
}

$jwtSecret = New-RandomHex 32
$ingestApiKey = New-RandomHex 16
$officerPassword = "Ms-" + (New-RandomHex 6)
$ingestPassword = "Ing-" + (New-RandomHex 6)

Write-Host "==> Ensuring Azure providers are registered (Microsoft.App, OperationalInsights)..."
az provider register --namespace Microsoft.App --wait | Out-Null
az provider register --namespace Microsoft.OperationalInsights --wait | Out-Null

Write-Host "==> Ensuring containerapp CLI extension is installed..."
az extension add --name containerapp --upgrade --yes | Out-Null

Write-Host "==> Creating resource group: $ResourceGroup ($Location)"
az group create --name $ResourceGroup --location $Location --output none
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "==> Creating Container Apps Environment: $EnvName"
az containerapp env create --name $EnvName --resource-group $ResourceGroup --location $Location --output none
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

$regArgs = @()
if ($RegistryServer -and $RegistryUsername -and $RegistryPassword) {
    $regArgs = @(
        "--registry-server", $RegistryServer,
        "--registry-username", $RegistryUsername,
        "--registry-password", $RegistryPassword
    )
}

Write-Host "==> Deploying margsense-api (2 vCPU, 4 GiB RAM) from $ApiImage..."
$apiEnvVars = @(
    "APP_ENV=production",
    "DEBUG=false",
    "AUTH_ENABLED=true",
    "CELERY_ENABLED=false",
    "VIOLATIONS_CSV_PATH=data/violations.csv",
    "JWT_SECRET=secretref:jwt-secret",
    "INGEST_API_KEY=secretref:ingest-api-key",
    "OFFICER_USERNAME=officer",
    "OFFICER_PASSWORD=secretref:officer-password",
    "INGEST_USERNAME=btp-ingest",
    "INGEST_PASSWORD=secretref:ingest-password"
)
if ($ViolationsCsvUrl) { $apiEnvVars += "VIOLATIONS_CSV_URL=$ViolationsCsvUrl" }
if ($GeminiApiKey) { $apiEnvVars += "GEMINI_API_KEY=$GeminiApiKey" }
if ($TomtomApiKey) { $apiEnvVars += "TOMTOM_API_KEY=$TomtomApiKey" }
if ($WeatherApiKey) { $apiEnvVars += "WEATHER_API_KEY=$WeatherApiKey" }

az containerapp create `
    --name margsense-api `
    --resource-group $ResourceGroup `
    --environment $EnvName `
    --image $ApiImage `
    @regArgs `
    --target-port 8000 `
    --ingress external `
    --cpu 2.0 `
    --memory 4.0Gi `
    --min-replicas 1 `
    --max-replicas 1 `
    --secrets "jwt-secret=$jwtSecret" "ingest-api-key=$ingestApiKey" "officer-password=$officerPassword" "ingest-password=$ingestPassword" `
    --env-vars @apiEnvVars `
    --output none
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

$apiFqdn = az containerapp show --name margsense-api --resource-group $ResourceGroup --query properties.configuration.ingress.fqdn -o tsv

Write-Host "==> Deploying margsense-frontend (0.25 vCPU, 0.5 GiB RAM) from $FrontendImage..."
az containerapp create `
    --name margsense-frontend `
    --resource-group $ResourceGroup `
    --environment $EnvName `
    --image $FrontendImage `
    @regArgs `
    --target-port 80 `
    --ingress external `
    --cpu 0.25 `
    --memory 0.5Gi `
    --min-replicas 1 `
    --max-replicas 1 `
    --env-vars "API_HOST=$apiFqdn" `
    --output none
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

$frontendFqdn = az containerapp show --name margsense-frontend --resource-group $ResourceGroup --query properties.configuration.ingress.fqdn -o tsv

Write-Host "==> Updating API CORS_ORIGINS and FRONTEND_URL..."
az containerapp update `
    --name margsense-api `
    --resource-group $ResourceGroup `
    --set-env-vars "CORS_ORIGINS=https://$frontendFqdn" "FRONTEND_URL=https://$frontendFqdn" `
    --output none

Write-Host ""
Write-Host "============================================================"
Write-Host "MargSense deployed to Azure Container Apps!"
Write-Host "  Frontend URL     : https://$frontendFqdn"
Write-Host "  API Health       : https://$frontendFqdn/api/health"
Write-Host "  Officer Username : officer"
Write-Host "  Officer Password : $officerPassword"
Write-Host "  Ingest API Key   : $ingestApiKey"
Write-Host "============================================================"

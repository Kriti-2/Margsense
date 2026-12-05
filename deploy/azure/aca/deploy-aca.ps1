<#
.SYNOPSIS
  Build and deploy MargSense (Frontend + FastAPI Backend) to Azure Container Apps.
  Designed to run directly in Azure Cloud Shell (PowerShell) with zero local Docker required.
#>
param(
    [string]$ResourceGroup = "margsense-aca-rg",
    [string]$Location = "centralindia",
    [string]$EnvName = "margsense-env",
    [string]$AcrName = "",
    [string]$ViolationsCsvUrl = "",
    [string]$GeminiApiKey = "",
    [string]$TomtomApiKey = "",
    [string]$WeatherApiKey = "",
    [string]$MapmyIndiaKey = ""
)

$ErrorActionPreference = "Stop"

if (-not $AcrName) {
    $suffix = -join ((48..57) + (97..122) | Get-Random -Count 6 | ForEach-Object { [char]$_ })
    $AcrName = "margsenseacr$suffix"
}

function New-RandomHex([int]$bytes = 32) {
    $buf = New-Object byte[] $bytes
    [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($buf)
    return ($buf | ForEach-Object { $_.ToString("x2") }) -join ""
}

$jwtSecret = New-RandomHex 32
$ingestApiKey = New-RandomHex 16
$officerPassword = "Ms-" + (New-RandomHex 6)
$ingestPassword = "Ing-" + (New-RandomHex 6)

Write-Host "==> Ensuring Azure providers are registered (Microsoft.App, ContainerRegistry, OperationalInsights)..."
az provider register --namespace Microsoft.App --wait | Out-Null
az provider register --namespace Microsoft.ContainerRegistry --wait | Out-Null
az provider register --namespace Microsoft.OperationalInsights --wait | Out-Null

Write-Host "==> Ensuring containerapp CLI extension is installed..."
az extension add --name containerapp --upgrade --yes | Out-Null

Write-Host "==> Creating resource group: $ResourceGroup ($Location)"
az group create --name $ResourceGroup --location $Location --output none
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "==> Creating Azure Container Registry: $AcrName"
az acr create --resource-group $ResourceGroup --name $AcrName --sku Basic --admin-enabled true --output none
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

$acrLoginServer = az acr show --name $AcrName --query loginServer -o tsv
$acrUser = az acr credential show --name $AcrName --query username -o tsv
$acrPass = az acr credential show --name $AcrName --query "passwords[0].value" -o tsv

Write-Host "==> Building backend image in Azure Container Registry..."
az acr build --registry $AcrName --image margsense-api:latest ./backend
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "==> Building frontend image in Azure Container Registry..."
$buildArgs = @("--build-arg", "VITE_API_URL=/api")
if ($MapmyIndiaKey) {
    $buildArgs += @("--build-arg", "VITE_MAPMYINDIA_API_KEY=$MapmyIndiaKey")
}
az acr build --registry $AcrName --image margsense-frontend:latest --file ./frontend/Dockerfile.aca @buildArgs ./frontend
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "==> Creating Container Apps Environment: $EnvName"
az containerapp env create --name $EnvName --resource-group $ResourceGroup --location $Location --output none
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "==> Deploying margsense-api (2 vCPU, 4 GiB RAM)..."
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
    --image "$acrLoginServer/margsense-api:latest" `
    --registry-server $acrLoginServer `
    --registry-username $acrUser `
    --registry-password $acrPass `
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

Write-Host "==> Deploying margsense-frontend (0.25 vCPU, 0.5 GiB RAM)..."
az containerapp create `
    --name margsense-frontend `
    --resource-group $ResourceGroup `
    --environment $EnvName `
    --image "$acrLoginServer/margsense-frontend:latest" `
    --registry-server $acrLoginServer `
    --registry-username $acrUser `
    --registry-password $acrPass `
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


<#
.SYNOPSIS
  Provision an Azure Ubuntu VM sized for MargSense (Docker Compose + Prophet + Redis).
  Requires Azure CLI (`az login`) installed locally.
#>
param(
    [string]$ResourceGroup = "margsense-rg",
    [string]$Location = "centralindia",
    [string]$VmName = "margsense-vm",
    [string]$VmSize = "Standard_B2s",
    [string]$AdminUser = "azureuser",
    [string]$AutoShutdownTime = "2300"
)

$ErrorActionPreference = "Stop"

Write-Host "==> Creating resource group: $ResourceGroup ($Location)"
az group create --name $ResourceGroup --location $Location --output none
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "==> Creating Ubuntu 24.04 VM: $VmName ($VmSize)"
$vmJson = az vm create `
    --resource-group $ResourceGroup `
    --name $VmName `
    --image Ubuntu2404 `
    --size $VmSize `
    --admin-username $AdminUser `
    --generate-ssh-keys `
    --public-ip-sku Standard `
    --os-disk-size-gb 30 `
    --output json
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

$vmInfo = $vmJson | ConvertFrom-Json
$publicIp = $vmInfo.publicIpAddress

Write-Host "==> Opening HTTP (80) and HTTPS (443) in NSG"
az vm open-port --resource-group $ResourceGroup --name $VmName --port 80 --priority 1001 --output none
az vm open-port --resource-group $ResourceGroup --name $VmName --port 443 --priority 1002 --output none

Write-Host "==> Configuring daily auto-shutdown at $AutoShutdownTime to preserve free credits"
az vm auto-shutdown --resource-group $ResourceGroup --name $VmName --time $AutoShutdownTime --output none

Write-Host ""
Write-Host "============================================================"
Write-Host "Azure VM provisioned successfully!"
Write-Host "  Public IP : $publicIp"
Write-Host "  App URL   : http://$publicIp.nip.io"
Write-Host "  SSH       : ssh $AdminUser@$publicIp"
Write-Host "============================================================"


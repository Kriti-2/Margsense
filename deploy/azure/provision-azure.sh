#!/usr/bin/env bash
# Provision an Azure Ubuntu VM sized for MargSense (Docker Compose + Prophet + Redis).
# Run in Azure Cloud Shell (https://shell.azure.com) or locally with Azure CLI logged in (`az login`).

set -euo pipefail

RESOURCE_GROUP="${RESOURCE_GROUP:-margsense-rg}"
LOCATION="${LOCATION:-centralindia}"
VM_NAME="${VM_NAME:-margsense-vm}"
# Standard_B2s (2 vCPU, 4 GB RAM) is recommended for pandas + Prophet + Celery.
# If your subscription blocks B2s in centralindia, try LOCATION=southeastasia or VM_SIZE=Standard_B2als_v2.
VM_SIZE="${VM_SIZE:-Standard_B2s}"
ADMIN_USER="${ADMIN_USER:-azureuser}"
AUTO_SHUTDOWN_TIME="${AUTO_SHUTDOWN_TIME:-2300}" # 23:00 IST/UTC depending on timezone below

echo "==> Creating resource group: $RESOURCE_GROUP ($LOCATION)"
az group create \
  --name "$RESOURCE_GROUP" \
  --location "$LOCATION" \
  --output none

echo "==> Creating Ubuntu 24.04 VM: $VM_NAME ($VM_SIZE)"
VM_OUTPUT=$(az vm create \
  --resource-group "$RESOURCE_GROUP" \
  --name "$VM_NAME" \
  --image Ubuntu2404 \
  --size "$VM_SIZE" \
  --admin-username "$ADMIN_USER" \
  --generate-ssh-keys \
  --public-ip-sku Standard \
  --os-disk-size-gb 30 \
  --output json)

PUBLIC_IP=$(echo "$VM_OUTPUT" | python3 -c "import sys, json; print(json.load(sys.stdin)['publicIpAddress'])")

echo "==> Opening HTTP (80) and HTTPS (443) in NSG"
az vm open-port --resource-group "$RESOURCE_GROUP" --name "$VM_NAME" --port 80 --priority 1001 --output none
az vm open-port --resource-group "$RESOURCE_GROUP" --name "$VM_NAME" --port 443 --priority 1002 --output none

echo "==> Enabling daily auto-shutdown at $AUTO_SHUTDOWN_TIME UTC to preserve free credits"
az vm auto-shutdown \
  --resource-group "$RESOURCE_GROUP" \
  --name "$VM_NAME" \
  --time "$AUTO_SHUTDOWN_TIME" \
  --output none || echo "Warning: auto-shutdown skipped (you can enable it in the Azure Portal)."

echo ""
echo "============================================================"
echo "Azure VM provisioned successfully!"
echo "  Public IP : $PUBLIC_IP"
echo "  App URL   : http://$PUBLIC_IP.nip.io"
echo "  SSH       : ssh $ADMIN_USER@$PUBLIC_IP"
echo "============================================================"

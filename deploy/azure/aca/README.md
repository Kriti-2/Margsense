# Deploying MargSense to Azure Container Apps (No VM Quota Needed)

If your Azure Free Trial / Student subscription blocks VM creation (`NotAvailableForSubscription`), **Azure Container Apps** deploys `margsense-api` (FastAPI + Prophet) and `margsense-frontend` (React + Nginx) directly with built-in HTTPS and no VM SKU restrictions.

## Architecture

- **`margsense-api`** (`2 vCPU, 4 GiB RAM`): FastAPI + Prophet + APScheduler (`CELERY_ENABLED=false` so background cache warming & 30s live WebSocket ticks run in-process without needing a separate Redis/Celery cluster).
- **`margsense-frontend`** (`0.25 vCPU, 0.5 GiB RAM`): Nginx serving the Vite React build and reverse-proxying `/api/*` + WebSocket `/api/live/ws` to `margsense-api`.
- **GitHub Actions + GHCR (`ghcr.io`)**: Builds and publishes both Docker images for free via `.github/workflows/publish-images.yml`, avoiding ACR Tasks (`TasksOperationsNotAllowed` on Azure for Students).

---

## Step 1: Push Changes & Wait for GitHub Actions Image Build

In Windows PowerShell (`c:\Projects\parksense`):

```powershell
git add .github/workflows/publish-images.yml backend/app/config.py backend/app/data/loader.py frontend/Dockerfile.aca frontend/nginx.aca.conf.template deploy/azure/aca/
git commit -m "chore: build ACA images via GitHub Actions"
git push origin main
```

1. Open your GitHub repository → **Actions** tab → wait for **Build & Publish Container Images** to turn green (~3–5 minutes).
2. Make both GHCR packages public so Azure Container Apps can pull them without credentials:
   - Open your GitHub profile **Packages** tab (`https://github.com/Kriti-2?tab=packages`).
   - Open **`margsense-api`** → **Package settings** → **Change visibility** → **Public**.
   - Open **`margsense-frontend`** → **Package settings** → **Change visibility** → **Public**.

---

## Step 2: Deploy from Azure Cloud Shell (PowerShell)

Open [https://shell.azure.com](https://shell.azure.com) (stay in **PowerShell** mode `PS /home/...>`):

```powershell
cd ~/margsense
git pull
.\deploy\azure\aca\deploy-aca.ps1
```

*(If `centralindia` is unavailable for Container Apps on your account, pass `-Location southeastasia` or `-Location eastus2`.)*

The script will build both images in Azure, deploy both Container Apps with HTTPS, and print:
- Your live `https://<app>.azurecontainerapps.io` URL
- Your generated `officer` password and `INGEST_API_KEY`

---

## Step 3 (Optional): Load the Real 109.6 MB Dataset CSV

Without the CSV, the backend runs cleanly using seeded mock data. To load all 298K Bengaluru violation records:

1. In [Azure Portal](https://portal.azure.com), create a **Storage account** (Standard LRS) → open **Containers** → create a container (e.g. `dataset`) → **Upload** `jan to may police violation_anonymized791b166 (2).csv` from your PC.
2. Click the uploaded CSV → **Generate SAS** (Read permission, valid for e.g. 1 year) → copy the **Blob SAS URL**.
3. Attach it to `margsense-api` in Cloud Shell:
   ```powershell
   az containerapp update `
     --name margsense-api `
     --resource-group margsense-aca-rg `
     --set-env-vars "VIOLATIONS_CSV_URL=<PASTE_BLOB_SAS_URL>"
   ```
   The API restarts, downloads the CSV into `/app/data/violations.csv`, and loads the full dataset (~60–90s).

---

## Managing Credits

- Azure Container Apps includes a **free monthly grant** (180,000 vCPU-seconds and 360,000 GiB-seconds/month); extra usage is covered by your free credits.
- To pause billing when not demoing, scale down to 0 replicas:
  ```powershell
  az containerapp update --name margsense-api --resource-group margsense-aca-rg --min-replicas 0
  az containerapp update --name margsense-frontend --resource-group margsense-aca-rg --min-replicas 0
  ```
- To wake it back up, set `--min-replicas 1` (or open the URL if HTTP scaling triggers).


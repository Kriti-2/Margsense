# Deploying MargSense to an Azure VM (Free Credits Guide)

This setup deploys the full 5-service stack (`frontend` Nginx + `api` FastAPI + `celery-worker` + `celery-beat` + `redis`) onto a single Ubuntu Azure VM using [docker-compose.azure.yml](../../docker-compose.azure.yml).

## Why This Fits Azure Free Credits

| Resource | Recommended Spec | Approx. Cost | Why |
| :--- | :--- | :--- | :--- |
| **VM Size** | `Standard_B2s` (2 vCPU, 4 GB RAM) | ~\$30–35 / month | `pandas` + `prophet` + 298K violation rows + Celery workers need >2 GB RAM (`B1s` will OOM). |
| **OS Disk** | 30 GB Standard SSD | ~\$2–3 / month | Holds Ubuntu, Docker images, SQLite DB, and the 105 MB CSV. |
| **Public IP** | Standard Static IP | ~\$3–4 / month | Gives a stable `http://<VM_IP>.nip.io` endpoint. |

With **\$100 Azure for Students** or **\$200 Azure Free Trial** credits, this runs for **2.5–5+ months** continuously—or much longer if you stop/deallocate the VM when not demoing.

> **Important Note on Azure Free Tier vs Credits:** Azure's 12-month "free `B1s`" VM only has 1 GB RAM, which is not enough for Prophet + 298K records. Use your free credits on `Standard_B2s` (or `Standard_B2als_v2` if `B2s` is unavailable in your region).

---

## Step 1: Provision the Azure VM

Because `az` CLI is not required on your Windows laptop if you use **Azure Cloud Shell**, the fastest method is Cloud Shell:

1. Open [https://shell.azure.com](https://shell.azure.com) (Bash) and sign in to your Azure account.
2. Run the provisioning script (or copy-paste `deploy/azure/provision-azure.sh`):

```bash
curl -fsSLO https://raw.githubusercontent.com/Kriti-2/Margsense/main/deploy/azure/provision-azure.sh
bash provision-azure.sh
```

*(Alternatively, from Windows PowerShell after installing Azure CLI and running `az login`, run `.\deploy\azure\provision-azure.ps1`.)*

Note the **Public IP** printed at the end (e.g. `20.x.x.x`). Your app URL will be `http://<VM_PUBLIC_IP>.nip.io`.

> **Tip (Student / Free Trial Quota Errors):** If `centralindia` rejects `Standard_B2s`, retry with:
> `LOCATION=southeastasia VM_SIZE=Standard_B2als_v2 bash provision-azure.sh`

---

## Step 2: Clone the Repo & Upload the Dataset CSV

The 105 MB violation dataset (`jan to may police violation_anonymized791b166 (2).csv`) is excluded from Git (`.gitignore`), so upload it from your Windows machine via `scp`.

1. **SSH into the VM:**
   ```powershell
   ssh azureuser@<VM_PUBLIC_IP>
   ```
2. **Clone your repository on the VM:**
   ```bash
   git clone https://github.com/Kriti-2/Margsense.git margsense
   cd margsense
   ```
3. **Upload the CSV from a new Windows PowerShell terminal** (in `c:\Projects\parksense`):
   ```powershell
   scp "jan to may police violation_anonymized791b166 (2).csv" azureuser@<VM_PUBLIC_IP>:~/margsense/
   ```

---

## Step 3: Bootstrap the VM & Configure `.env.azure`

Back in your VM SSH session (`~/margsense`):

1. **Install Docker & add a 4 GB swapfile:**
   ```bash
   bash deploy/azure/setup-vm.sh
   ```
   Log out (`exit`) and SSH back in so your user picks up the `docker` group.

2. **Create and edit `.env.azure`:**
   ```bash
   cd ~/margsense
   cp deploy/azure/.env.azure.example .env.azure
   openssl rand -hex 32   # copy output into JWT_SECRET
   nano .env.azure
   ```
   Make sure to replace:
   - `<VM_PUBLIC_IP>` in `CORS_ORIGINS` and `FRONTEND_URL`
   - `JWT_SECRET`, `INGEST_API_KEY`, `OFFICER_PASSWORD`, `INGEST_PASSWORD` (remove all `CHANGE_ME` values)
   - Optional keys (`GEMINI_API_KEY`, `TOMTOM_API_KEY`, `WEATHER_API_KEY`, `VITE_MAPMYINDIA_API_KEY`)

---

## Step 4: Deploy & Verify

Run the deploy script on the VM:

```bash
cd ~/margsense
bash deploy/azure/deploy.sh
```

The first build takes ~3–5 minutes. Once healthy:
- **Dashboard:** `http://<VM_PUBLIC_IP>.nip.io/`
- **API Health (proxied via Nginx):** `http://<VM_PUBLIC_IP>.nip.io/api/health`

### Updating Later
When you push new changes to GitHub:
```bash
ssh azureuser@<VM_PUBLIC_IP>
cd ~/margsense && git pull && bash deploy/azure/deploy.sh
```

---

## Step 5: Stretch Your Free Credits

- **Auto-shutdown** is enabled by default in `provision-azure.sh` (daily at `23:00` UTC). Adjust it in **Azure Portal → Virtual Machine → Auto-shutdown** to match your IST schedule (e.g. `01:00` India Standard Time = `19:30` UTC).
- **Stop (Deallocate) when idle:** Stopping the VM from the Azure Portal stops compute billing (~90% of the cost), leaving only ~\$5–7/month for the disk + IP.
- **When you start the VM again**, Docker's `restart: unless-stopped` automatically brings all 5 containers back up.

### Optional: Add Free HTTPS (TLS)
If you attach a custom domain pointing to `<VM_PUBLIC_IP>` (or use `<VM_PUBLIC_IP>.nip.io`), you can put **Caddy** on the VM host or update Nginx with Certbot:
```bash
sudo apt-get install -y certbot python3-certbot-nginx
```
(When using HTTPS, update `CORS_ORIGINS` and `FRONTEND_URL` in `.env.azure` to `https://...` and re-run `bash deploy/azure/deploy.sh`.)


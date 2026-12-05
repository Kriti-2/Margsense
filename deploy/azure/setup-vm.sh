#!/usr/bin/env bash
# Bootstrap an Ubuntu Azure VM with 4 GB swap + Docker Engine + Docker Compose plugin.
# Run once on the VM: bash deploy/azure/setup-vm.sh

set -euo pipefail

echo "==> Checking swapfile (prevents OOM during Docker build & Prophet model loading)"
if ! swapon --show | grep -q '/swapfile'; then
  sudo fallocate -l 4G /swapfile
  sudo chmod 600 /swapfile
  sudo mkswap /swapfile
  sudo swapon /swapfile
  if ! grep -q '^/swapfile ' /etc/fstab; then
    echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab >/dev/null
  fi
  echo "    4 GB swapfile enabled."
else
  echo "    Swapfile already active."
fi

echo "==> Installing Docker Engine & Compose plugin (if missing)"
if ! command -v docker >/dev/null 2>&1; then
  sudo apt-get update
  sudo apt-get install -y ca-certificates curl gnupg
  sudo install -m 0755 -d /etc/apt/keyrings
  curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg
  sudo chmod a+r /etc/apt/keyrings/docker.gpg

  # shellcheck disable=SC1091
  . /etc/os-release
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu $VERSION_CODENAME stable" \
    | sudo tee /etc/apt/sources.list.d/docker.list >/dev/null

  sudo apt-get update
  sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
  sudo usermod -aG docker "$USER"
  echo "    Docker installed. Added $USER to the docker group."
else
  echo "    Docker already installed: $(docker --version)"
fi

echo "==> Setup complete. If Docker was just installed, log out and SSH back in before running deploy.sh."


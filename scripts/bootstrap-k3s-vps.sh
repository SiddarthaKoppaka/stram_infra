#!/usr/bin/env bash
# Idempotent K3s bootstrap for a single 16 GB+ OVHCloud VPS (Ubuntu 24.04 / Debian 12).
# Installs K3s (with built-in Traefik ingress + local-path NVMe storage), cert-manager, and rclone for Cloudflare R2.
#
# Usage (run on the VPS as a sudo-capable user):
#   DOMAIN=stram.invalid LETSENCRYPT_EMAIL=ops@stram.invalid ./scripts/bootstrap-k3s-vps.sh
set -euo pipefail

DOMAIN="${DOMAIN:-stram.invalid}"
LETSENCRYPT_EMAIL="${LETSENCRYPT_EMAIL:-ops@stram.invalid}"
K3S_VERSION="${K3S_VERSION:-v1.31.4+k3s1}"
CERT_MANAGER_VERSION="${CERT_MANAGER_VERSION:-v1.16.2}"

echo "==> [1/5] Host prerequisites (swap, sysctl, packages)"
sudo apt-get update -qq
sudo apt-get install -y -qq curl ca-certificates gnupg jq rclone ufw

# Basic firewall: SSH + HTTP/HTTPS only. Keep K8s API (6443) restricted or reachable via Tailscale/VPN.
sudo ufw allow 22/tcp
sudo ufw allow 80/tcp
sudo ufw allow 443/tcp
sudo ufw --force enable

echo "==> [2/5] Installing K3s ${K3S_VERSION}"
if ! command -v k3s >/dev/null 2>&1; then
  curl -sfL https://get.k3s.io | INSTALL_K3S_VERSION="${K3S_VERSION}" sh -s - server \
    --write-kubeconfig-mode 0640 \
    --disable metrics-server=false \
    --kube-apiserver-arg=default-not-ready-toleration-seconds=30 \
    --kube-apiserver-arg=default-unreachable-toleration-seconds=30
else
  echo "    K3s already installed, skipping."
fi

export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
mkdir -p "${HOME}/.kube"
sudo cp /etc/rancher/k3s/k3s.yaml "${HOME}/.kube/config"
sudo chown "$(id -u):$(id -g)" "${HOME}/.kube/config"
chmod 600 "${HOME}/.kube/config"
export KUBECONFIG="${HOME}/.kube/config"

echo "==> [3/5] Waiting for K3s node to be Ready"
kubectl wait --for=condition=Ready node --all --timeout=120s

echo "==> [4/5] Installing cert-manager ${CERT_MANAGER_VERSION} (Let's Encrypt TLS)"
kubectl apply -f "https://github.com/cert-manager/cert-manager/releases/download/${CERT_MANAGER_VERSION}/cert-manager.yaml"
kubectl -n cert-manager rollout status deploy/cert-manager-webhook --timeout=180s

echo "==> [5/5] Next steps"
cat <<EOF

K3s is ready on this VPS!
Next:
  1. Point Cloudflare DNS A record for ${DOMAIN} (and www.${DOMAIN}) to this VPS's public IP.
  2. Export your secrets (never commit them) and run:
       ./scripts/create-secrets.sh
  3. Apply the pre-seed K3s overlay:
       kubectl apply -k overlays/k3s-vps
  4. Verify rollout:
       kubectl get pods -A
       curl -fsS https://${DOMAIN}/api/health
EOF

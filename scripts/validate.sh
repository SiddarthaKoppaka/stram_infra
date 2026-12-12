#!/usr/bin/env bash
# Validates Kustomize builds for both k3s-vps and cloud overlays (no cluster required).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if command -v kustomize >/dev/null 2>&1; then
  BUILD=(kustomize build)
elif command -v kubectl >/dev/null 2>&1; then
  BUILD=(kubectl kustomize)
else
  echo "ERROR: Neither 'kustomize' nor 'kubectl' found on PATH." >&2
  exit 1
fi

for overlay in k3s-vps cloud rehearsal; do
  echo "==> Building overlays/${overlay}"
  out="$("${BUILD[@]}" "${ROOT}/overlays/${overlay}")"
  count="$(printf '%s\n' "${out}" | grep -c '^kind:' || true)"
  echo "    OK (${count} Kubernetes resources rendered)"
done

echo "==> All overlays valid."

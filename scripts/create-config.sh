#!/usr/bin/env bash
# The API and worker settings file, kept in the private STRAM repo and put in the cluster here.
# Usage: ./scripts/create-config.sh /path/to/config.toml
set -euo pipefail
file="${1:?usage: create-config.sh /path/to/config.toml}"
kubectl apply -f "$(dirname "${BASH_SOURCE[0]}")/../base/namespaces.yaml"
kubectl -n stram-core create configmap stram-app-config --from-file=config.toml="$file" \
  --dry-run=client -o yaml | kubectl apply -f -

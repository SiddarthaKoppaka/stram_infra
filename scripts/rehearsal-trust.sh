#!/usr/bin/env bash
# Puts the rehearsal CA, added to the public roots, where the services that need it can read it.
set -euo pipefail
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
kubectl -n cert-manager wait certificate/rehearsal-ca --for=condition=Ready --timeout=120s
{ cat /etc/ssl/certs/ca-certificates.crt
  kubectl -n cert-manager get secret rehearsal-ca -o jsonpath='{.data.ca\.crt}' | base64 -d
} > "$work/ca.crt"
for ns in stram-mcp stram-data; do
  kubectl -n "$ns" create configmap rehearsal-trust --from-file=ca.crt="$work/ca.crt" \
    --dry-run=client -o yaml | kubectl apply -f -
done
kubectl -n kube-system rollout restart deployment/coredns

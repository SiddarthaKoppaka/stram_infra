#!/usr/bin/env bash
# Creates Kubernetes Secrets in stram-core, stram-data, and stram-mcp from environment variables.
# Never writes secrets to disk or Git. Export variables in your shell (or source a 0600 local .env file) first.
set -euo pipefail

require() {
  local name="$1"
  if [[ -z "${!name:-}" ]]; then
    echo "ERROR: Required environment variable ${name} is not set." >&2
    exit 1
  fi
}

echo "==> Validating required secrets"
for var in \
  POSTGRES_PASSWORD \
  NEO4J_PASSWORD \
  OPENROUTER_API_KEY \
  LOGTO_CLIENT_ID \
  LOGTO_CLIENT_SECRET \
  SESSION_SECRET \
  STRAM_QUANT_MCP_CLIENT_SECRET \
  STRAM_QUAL_MCP_CLIENT_SECRET \
  LOGTO_DB_PASSWORD \
  QUANT_AUDIT_KEY \
  QUAL_AUDIT_KEY \
  QUANT_DATA_CLIENT_SECRET \
  R2_ACCESS_KEY_ID \
  R2_SECRET_ACCESS_KEY \
  R2_ENDPOINT; do
  require "${var}"
done

# Ensure namespaces exist first
kubectl apply -f base/namespaces.yaml

PG_HOST="postgres.stram-data.svc.cluster.local:5432"
STRAM_DB_URL="postgresql://stram:${POSTGRES_PASSWORD}@${PG_HOST}/stram"
STOCK_DB_URL="postgresql://stram:${POSTGRES_PASSWORD}@${PG_HOST}/stock_data"

echo "==> Applying stram-data secrets"
kubectl -n stram-data create secret generic stram-db-secrets \
  --from-literal=POSTGRES_PASSWORD="${POSTGRES_PASSWORD}" \
  --from-literal=NEO4J_AUTH="neo4j/${NEO4J_PASSWORD}" \
  --from-literal=STRAM_DATABASE_URL="${STRAM_DB_URL}" \
  --from-literal=STOCK_DATABASE_URL="${STOCK_DB_URL}" \
  --from-literal=POSTGRES_DSN="${STOCK_DB_URL}" \
  --from-literal=GRAPH_PG_DSN="${STOCK_DB_URL}" \
  --from-literal=EXTRACTION_PG_DSN="${STOCK_DB_URL}" \
  --from-literal=STRAM_BARS_DSN="${STOCK_DB_URL}" \
  --from-literal=STRAM_FUNDAMENTALS_DSN="${STOCK_DB_URL}" \
  --from-literal=STRAM_REALTIME_DSN="${STOCK_DB_URL}" \
  --from-literal=NEO4J_PASSWORD="${NEO4J_PASSWORD}" \
  --dry-run=client -o yaml | kubectl apply -f -

echo "==> Applying identity provider secrets"
kubectl -n stram-data create secret generic stram-logto-db-secrets \
  --from-literal=POSTGRES_PASSWORD="${LOGTO_DB_PASSWORD}" \
  --dry-run=client -o yaml | kubectl apply -f -
kubectl -n stram-core create secret generic stram-logto-secrets \
  --from-literal=DB_URL="postgres://logto:${LOGTO_DB_PASSWORD}@logto-db.stram-data.svc.cluster.local:5432/logto" \
  --dry-run=client -o yaml | kubectl apply -f -

kubectl -n stram-data create secret generic stram-r2-secrets \
  --from-literal=AWS_ACCESS_KEY_ID="${R2_ACCESS_KEY_ID}" \
  --from-literal=AWS_SECRET_ACCESS_KEY="${R2_SECRET_ACCESS_KEY}" \
  --from-literal=R2_ENDPOINT="${R2_ENDPOINT}" \
  --from-literal=R2_BUCKET="${R2_BUCKET:-stram-data-lake}" \
  --dry-run=client -o yaml | kubectl apply -f -

kubectl -n stram-data create secret generic stram-provider-secrets \
  --from-literal=TIINGO_API_KEY="${TIINGO_API_KEY:-}" \
  --from-literal=FRED_API_KEY="${FRED_API_KEY:-}" \
  --from-literal=EIA_API_KEY="${EIA_API_KEY:-}" \
  --from-literal=FINNHUB_API_KEY="${FINNHUB_API_KEY:-}" \
  --from-literal=ALPACA_API_KEY="${ALPACA_API_KEY:-}" \
  --from-literal=ALPACA_SECRET_KEY="${ALPACA_SECRET_KEY:-}" \
  --from-literal=MASSIVE_API_KEY="${MASSIVE_API_KEY:-}" \
  --from-literal=BEA_USER_ID="${BEA_USER_ID:-}" \
  --from-literal=SEC_USER_AGENT="${SEC_USER_AGENT:-}" \
  --dry-run=client -o yaml | kubectl apply -f -

echo "==> Applying stram-mcp secrets"
kubectl -n stram-mcp create secret generic stram-mcp-secrets \
  --from-literal=STOCK_DATABASE_URL="${STOCK_DB_URL}" \
  --from-literal=STRAM_QUANT_MCP_CLIENT_SECRET="${STRAM_QUANT_MCP_CLIENT_SECRET}" \
  --from-literal=STRAM_QUAL_MCP_CLIENT_SECRET="${STRAM_QUAL_MCP_CLIENT_SECRET}" \
  --dry-run=client -o yaml | kubectl apply -f -

kubectl -n stram-mcp create secret generic stram-mcp-files \
  --from-literal=quant_audit_key="${QUANT_AUDIT_KEY}" \
  --from-literal=qual_audit_key="${QUAL_AUDIT_KEY}" \
  --from-literal=quant_data_client_secret="${QUANT_DATA_CLIENT_SECRET}" \
  --dry-run=client -o yaml | kubectl apply -f -

echo "==> Applying stram-core secrets"
kubectl -n stram-core create secret generic stram-core-secrets \
  --from-literal=STRAM_DATABASE_URL="${STRAM_DB_URL}" \
  --from-literal=STRAM_BARS_API_DSN="${STOCK_DB_URL}" \
  --from-literal=STRAM_REALTIME_API_DSN="${STOCK_DB_URL}" \
  --from-literal=STRAM_NEWS_API_DSN="${STOCK_DB_URL}" \
  --from-literal=NEO4J_PASSWORD="${NEO4J_PASSWORD}" \
  --from-literal=OPENROUTER_API_KEY="${OPENROUTER_API_KEY}" \
  --from-literal=STRAM_QUANT_MCP_CLIENT_SECRET="${STRAM_QUANT_MCP_CLIENT_SECRET}" \
  --from-literal=STRAM_QUAL_MCP_CLIENT_SECRET="${STRAM_QUAL_MCP_CLIENT_SECRET}" \
  --from-literal=LANGFUSE_PUBLIC_KEY="${LANGFUSE_PUBLIC_KEY:-}" \
  --from-literal=LANGFUSE_SECRET_KEY="${LANGFUSE_SECRET_KEY:-}" \
  --from-literal=KEYCLOAK_CLIENT_ID="${LOGTO_CLIENT_ID}" \
  --from-literal=KEYCLOAK_CLIENT_SECRET="${LOGTO_CLIENT_SECRET}" \
  --from-literal=SESSION_SECRET="${SESSION_SECRET}" \
  --dry-run=client -o yaml | kubectl apply -f -

# The images are private: with a token that can read packages, let the cluster pull them.
if [[ -n "${GHCR_TOKEN:-}" ]]; then
  for ns in stram-core stram-data stram-mcp; do
    kubectl -n "$ns" create secret docker-registry ghcr-pull --docker-server=ghcr.io \
      --docker-username="${GHCR_USER:?set GHCR_USER with GHCR_TOKEN}" --docker-password="${GHCR_TOKEN}" \
      --dry-run=client -o yaml | kubectl apply -f -
    kubectl -n "$ns" patch serviceaccount default -p '{"imagePullSecrets":[{"name":"ghcr-pull"}]}'
  done
fi

echo "==> All Kubernetes secrets applied cleanly."

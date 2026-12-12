#!/usr/bin/env bash
# Throwaway secrets for overlays/rehearsal. Nothing here works outside that cluster.
set -euo pipefail
random() { openssl rand -hex 32; }
for name in POSTGRES_PASSWORD NEO4J_PASSWORD LOGTO_CLIENT_SECRET SESSION_SECRET LOGTO_DB_PASSWORD \
  STRAM_QUANT_MCP_CLIENT_SECRET STRAM_QUAL_MCP_CLIENT_SECRET QUANT_AUDIT_KEY QUAL_AUDIT_KEY \
  QUANT_DATA_CLIENT_SECRET R2_ACCESS_KEY_ID R2_SECRET_ACCESS_KEY; do
  export "${name}=$(random)"
done
export OPENROUTER_API_KEY="rehearsal-not-a-key" LOGTO_CLIENT_ID="rehearsal" \
  R2_ENDPOINT="https://r2.invalid" SEC_USER_AGENT="stram-rehearsal rehearsal@example.com"
cd "$(dirname "${BASH_SOURCE[0]}")/.."
./scripts/create-secrets.sh

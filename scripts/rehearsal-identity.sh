#!/usr/bin/env bash
# Registers, in the rehearsal's empty Logto, what Quant needs to start: an RSA signing key, the data
# service as an API resource, and a machine client allowed to read it. On a real installation the
# same three things are created in the Logto admin console.
set -euo pipefail

# A new Logto signs with an elliptic-curve key, which neither the data service nor the MCPs accept.
kubectl -n stram-core exec deploy/logto -- npm run cli -- db config rotate oidc.privateKeys --type rsa >/dev/null

secret=$(kubectl -n stram-mcp get secret stram-mcp-files -o jsonpath='{.data.quant_data_client_secret}' | base64 -d)
kubectl -n stram-data exec -i logto-db-0 -- psql -U logto -d logto -q -v ON_ERROR_STOP=1 -v secret="$secret" <<'SQL'
INSERT INTO applications (tenant_id, id, name, secret, type, oidc_client_metadata)
VALUES ('default', 'stram-quant-data', 'Quant MCP to data service', :'secret', 'MachineToMachine',
        '{"redirectUris": [], "postLogoutRedirectUris": []}')
ON CONFLICT DO NOTHING;
INSERT INTO application_secrets (tenant_id, application_id, name, value)
VALUES ('default', 'stram-quant-data', 'rehearsal', :'secret')
ON CONFLICT DO NOTHING;
-- The data service refuses tokens that live longer than 900 seconds.
INSERT INTO resources (tenant_id, id, name, indicator, access_token_ttl)
VALUES ('default', 'stram-data-api', 'Stram data service', 'https://data.stram.invalid', 600)
ON CONFLICT DO NOTHING;
INSERT INTO roles (tenant_id, id, name, description, type)
VALUES ('default', 'stram-data-reader', 'stram-data-reader', 'Reads the data service', 'MachineToMachine')
ON CONFLICT DO NOTHING;
INSERT INTO scopes (tenant_id, id, resource_id, name, description)
SELECT 'default', 'stram-s' || n, 'stram-data-api', name, name
FROM unnest(ARRAY['catalog:read', 'series:read', 'derived:read', 'analytics:read', 'lineage:read',
                  'news:read', 'news:text']) WITH ORDINALITY AS t(name, n)
ON CONFLICT DO NOTHING;
INSERT INTO roles_scopes (tenant_id, id, role_id, scope_id)
SELECT 'default', 'stram-rs' || right(id, 1), 'stram-data-reader', id FROM scopes WHERE resource_id = 'stram-data-api'
ON CONFLICT DO NOTHING;
INSERT INTO applications_roles (tenant_id, id, application_id, role_id)
VALUES ('default', 'stram-quant-reader', 'stram-quant-data', 'stram-data-reader')
ON CONFLICT DO NOTHING;
SQL

kubectl -n stram-core rollout restart deployment/logto
kubectl -n stram-core rollout status deployment/logto --timeout=180s
for d in stram-data-service; do kubectl -n stram-data rollout restart "deployment/$d"; done
kubectl -n stram-mcp rollout restart deployment/stram-quant-mcp deployment/stram-qual-mcp

# Stram Infrastructure (`stram_infra`)

Cloud-portable **K3s / Kubernetes** infrastructure-as-code for Stram using **Kustomize** (`base/` + `overlays/`).

- **Pre-seed target (`overlays/k3s-vps`):** Single **16 GB RAM OVHCloud VPS** running K3s + NVMe `local-path` + Cloudflare R2 (\$0 egress) + Logto + Langfuse Cloud Free Tier (~6.5–7.5 GB steady-state RAM).
- **Cloud scale-out target (`overlays/cloud`):** OVHCloud Managed Kubernetes / EKS / GKE with cloud NVMe CSI storage, multi-replica HA, and HorizontalPodAutoscalers — **zero application code changes**.

## Cluster Topology

| Namespace | Workloads | Exposure |
| --- | --- | --- |
| `stram-core` | `stram-ui` (:3000), `stram-api` (:8000), `stram-worker`, `stram-migrate` (Job) | **Only `stram-ui`** is exposed publicly at `https://stram.com` via Ingress + Let's Encrypt TLS |
| `stram-mcp` | `stram-quant-mcp` (:8000), `stram-qual-mcp` (:8000) | Internal `ClusterIP` only (NetworkPolicy allows `stram-core` only) |
| `stram-data` | `postgres` (consolidated `stram` + `stock_data`), `neo4j`, `kafka` (KRaft), `stram-data-*` stream workers, collector CronJobs, hourly Cloudflare R2 sync CronJob | Internal `ClusterIP` only (NetworkPolicy allows `stram-core`, `stram-mcp`, `stram-data`) |

## Quickstart: OVHCloud 16 GB VPS (K3s)

1. **Bootstrap K3s + cert-manager on the VPS:**
   ```bash
   DOMAIN=stram.com LETSENCRYPT_EMAIL=ops@stram.com ./scripts/bootstrap-k3s-vps.sh
   ```
2. **Update non-secret Logto issuer URL** in `base/config/stram-config.yaml` (`KEYCLOAK_ISSUER_URL`, `STRAM_MCP_ISSUER_URL`, `STRAM_MCP_JWKS_URL`).
3. **Create Kubernetes Secrets** (never commit secrets to Git):
   ```bash
   # Export POSTGRES_PASSWORD, NEO4J_PASSWORD, OPENROUTER_API_KEY,
   # LOGTO_CLIENT_ID, LOGTO_CLIENT_SECRET, SESSION_SECRET,
   # STRAM_QUANT_MCP_CLIENT_SECRET, STRAM_QUAL_MCP_CLIENT_SECRET,
   # R2_ACCESS_KEY_ID, R2_SECRET_ACCESS_KEY, R2_ENDPOINT
   ./scripts/create-secrets.sh
   ```
4. **Deploy the cluster:**
   ```bash
   kubectl apply -k overlays/k3s-vps
   kubectl -n stram-core wait --for=condition=complete job/stram-migrate --timeout=180s
   kubectl get pods -A
   ```

## Migrating to Cloud Managed Kubernetes Later

1. Provision your managed cluster (e.g. **OVHCloud Managed Kubernetes** with free control plane, or EKS/GKE).
2. Point `kubeconfig` at the new cluster, run `./scripts/create-secrets.sh`, and restore Postgres/Neo4j snapshots + R2 lake data.
3. Apply the cloud overlay instead of `k3s-vps`:
   ```bash
   kubectl apply -k overlays/cloud
   ```
   - Swaps `local-path` → cloud NVMe CSI (`csi-cinder-high-speed`, `gp3`, or `standard-rwo`).
   - Scales `stram-ui`, `stram-api`, and `stram-worker` to 2+ replicas with `HorizontalPodAutoscaler`s.
   - When ready to offload databases to managed Postgres/Kafka/Neo4j, remove `databases/` from the overlay and update the DSNs in `stram-core-secrets` — every app service continues working unchanged.

## Local Validation

```bash
./scripts/validate.sh
```

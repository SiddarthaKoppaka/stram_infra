# Stram Infrastructure (`stram_infra`)

Cloud-portable **K3s / Kubernetes** infrastructure-as-code for Stram using **Kustomize** (`base/` + `overlays/`).

- **Pre-seed target (`overlays/k3s-vps`):** Single **16 GB RAM OVHCloud VPS** running K3s + NVMe `local-path` + Cloudflare R2 (\$0 egress) + Logto + Langfuse Cloud Free Tier (~6.5–7.5 GB steady-state RAM).
- **Cloud scale-out target (`overlays/cloud`):** OVHCloud Managed Kubernetes / EKS / GKE with cloud NVMe CSI storage, multi-replica HA, and HorizontalPodAutoscalers — **zero application code changes**.

## Cluster Topology

| Namespace | Workloads | Exposure |
| --- | --- | --- |
| `stram-core` | `stram-ui` (:3000), `stram-api` (:8000), `stram-worker`, `stram-migrate` (Job) | **Only `stram-ui`** is exposed publicly at `https://stram.invalid` via Ingress + Let's Encrypt TLS |
| `stram-mcp` | `stram-quant-mcp` (:8000), `stram-qual-mcp` (:8000) | Internal `ClusterIP` only (NetworkPolicy allows `stram-core` only) |
| `stram-data` | `postgres` (consolidated `stram` + `stock_data`), `neo4j`, `kafka` (KRaft), `stram-data-*` stream workers, collector CronJobs, hourly Cloudflare R2 sync CronJob | Internal `ClusterIP` only (NetworkPolicy allows `stram-core`, `stram-mcp`, `stram-data`) |

## Before anything is applied

- **Domain.** `stram.invalid` is a placeholder that cannot resolve. Replace it with a domain you own
  (`stram.com` belongs to someone else):
  ```bash
  grep -rl 'stram\.invalid' base scripts | xargs sed -i 's/stram\.invalid/YOUR-DOMAIN/g'
  ```
  DNS records are needed for the apex, `www`, `auth` and `data`.
- **Images.** Run the `Publish GHCR Images` workflow (it needs the `STRAM_REPOS_TOKEN` repository
  secret); it builds all five for `linux/amd64`. Keep the packages **private**: this repository is
  public and most of the code is not. For the cluster to pull them, export `GHCR_USER` and a
  `GHCR_TOKEN` with `read:packages` before `create-secrets.sh`.
- **Settings file.** The API and worker read `config.toml`. The one inside the image has sign-in
  **off**. Prepare a copy with `[auth] enabled = true`, your Logto issuer and the in-cluster MCP
  addresses, and load it with `scripts/create-config.sh`.

## Quickstart: single VPS (K3s)

1. Bootstrap K3s and cert-manager on the server (Ubuntu or Debian):
   ```bash
   DOMAIN=YOUR-DOMAIN LETSENCRYPT_EMAIL=you@YOUR-DOMAIN ./scripts/bootstrap-k3s-vps.sh
   ```
2. Load secrets and settings. `scripts/create-secrets.sh` lists every variable it needs:
   ```bash
   ./scripts/create-secrets.sh
   ./scripts/create-config.sh /path/to/config.toml
   ```
3. Deploy:
   ```bash
   kubectl apply -k overlays/k3s-vps
   kubectl -n stram-data wait --for=condition=complete job/stram-data-init --timeout=600s
   kubectl get pods -A
   ```
   The MCP servers restart until step 4 is done, and the worker may restart once while migrations run.
4. Set up Logto (`kubectl -n stram-core port-forward svc/logto 3002:3002`, then the admin console):
   - Rotate the signing key to **RSA**. A new Logto signs with an elliptic-curve key that the data
     service and the MCP servers reject:
     ```bash
     kubectl -n stram-core exec deploy/logto -- npm run cli -- db config rotate oidc.privateKeys --type rsa
     kubectl -n stram-core rollout restart deploy/logto
     ```
   - API resource `https://data.YOUR-DOMAIN`, token lifetime **600 seconds** (900 is the data service's
     limit; Logto's default is 3600), with the scopes in `STRAM_MCP_DATA_SCOPES`.
   - Machine-to-machine application for Quant with that resource's scopes. Its id goes in
     `STRAM_MCP_DATA_CLIENT_ID`, its secret in `QUANT_DATA_CLIENT_SECRET`.
   - The web sign-in application, the two agent clients and the MCP API resources, as on the current
     server.

`scripts/rehearsal-identity.sh` shows the same data-service setup as SQL.

## Rehearsal (no server, no keys, no domain)

`overlays/rehearsal` runs the whole stack in a throwaway K3s with locally built images, random
secrets, a private certificate authority and empty databases. Scheduled jobs are suspended. Images are
tagged `rehearsal` and imported with `k3s ctr -n k8s.io images import`.

```bash
./scripts/rehearsal-secrets.sh
./scripts/create-config.sh /path/to/STRAM/config.toml
kubectl apply -k overlays/rehearsal
./scripts/rehearsal-trust.sh
kubectl -n stram-data wait --for=condition=complete job/stram-data-init --timeout=600s
./scripts/rehearsal-identity.sh
```

It proves that every service starts. It does **not** prove sign-in, a research run, data collection or
any call to a paid provider.

## Not covered yet

- **Data.** The stock database (about 32 GB), the app database, Neo4j, the lake (about 18 GB) and Logto's
  users have to be copied from the current server. Nothing here does that.
- **Knowledge-graph sync.** `kg_sync/` exists only on the current server, in no git repository, so it
  has no image and no CronJob.
- **Backups.** The server's `news-backup` timer has no equivalent; `stram-lake-r2-sync` covers the lake
  only.
- **`data.YOUR-DOMAIN` and `auth`.** Quant will not start without an HTTPS address for the data service
  that it trusts. Either publish `data.YOUR-DOMAIN` (every request needs a signed token) and let the
  ingress proxy into `stram-data`, or teach Quant to trust a private certificate authority. Neither is
  in `base`; only the rehearsal does it.
- **Database roles.** Every service connects as the database owner; the current server uses narrower
  roles for readers.
- **Managed Kubernetes.** The lake is one directory shared by three volumes on a single node. On a
  cloud cluster with block storage they would be three separate, empty-to-each-other disks.
- **Langfuse.** Tracing is off unless the settings file turns it on.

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

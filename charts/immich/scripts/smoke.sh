#!/usr/bin/env bash
set -euo pipefail

# renovate: datasource=github-releases depName=cloudnative-pg/cloudnative-pg
CNPG_VERSION=v1.31.0
# renovate: datasource=docker depName=ghcr.io/cloudnative-pg/postgresql versioning=docker
POSTGRES_TAG=19.0-standard-trixie
# renovate: datasource=docker depName=ghcr.io/pgsty/cnpg/vchord versioning=docker
VCHORD_TAG=1.5.0-19
# renovate: datasource=docker depName=docker.io/valkey/valkey versioning=docker
VALKEY_TAG=9.2.2

CHART_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cluster="${IMMICH_SMOKE_CLUSTER:-immich-smoke}"
tag="${IMMICH_SMOKE_TAG:-main}"
ns=immich
export KUBECONFIG="${TMPDIR:-/tmp}/kind-${cluster}.kubeconfig"
created=0

log() {
  printf '==> %s\n' "$*"
}

diagnostics() {
  kubectl get pods --all-namespaces -o wide || true
  kubectl -n "$ns" describe pods || true
  kubectl -n "$ns" logs --all-containers --prefix --tail 200 --selector app.kubernetes.io/instance=immich || true
}

finish() {
  local status=$?
  if [[ $status -ne 0 ]]; then
    diagnostics
  fi
  if [[ $created -eq 1 && "${IMMICH_SMOKE_KEEP:-}" != 1 ]]; then
    kind delete cluster --name "$cluster" >/dev/null 2>&1 || true
  fi
  exit "$status"
}
trap finish EXIT

log "creating kind cluster $cluster"
kind create cluster --name "$cluster" --wait 2m
created=1

[[ "${VCHORD_TAG##*-}" == "${POSTGRES_TAG%%.*}" ]] || { echo "VCHORD_TAG is built for PostgreSQL ${VCHORD_TAG##*-}, not ${POSTGRES_TAG%%.*}" >&2; exit 1; }

cnpg="${CNPG_VERSION#v}"
log "installing CloudNativePG $cnpg"
kubectl apply --server-side -f "https://raw.githubusercontent.com/cloudnative-pg/cloudnative-pg/release-${cnpg%.*}/releases/cnpg-${cnpg}.yaml"
kubectl -n cnpg-system rollout status deployment/cnpg-controller-manager --timeout 5m

kubectl create namespace "$ns"

log "creating the PostgreSQL cluster"
kubectl -n "$ns" apply -f - <<MANIFEST
apiVersion: postgresql.cnpg.io/v1
kind: Cluster
metadata:
  name: immich-postgres
spec:
  instances: 1
  imageName: ghcr.io/cloudnative-pg/postgresql:${POSTGRES_TAG}
  postgresql:
    extensions:
      - name: vchord
        image:
          reference: ghcr.io/pgsty/cnpg/vchord:${VCHORD_TAG}
    shared_preload_libraries:
      - vchord
  storage:
    size: 1Gi
  bootstrap:
    initdb:
      database: immich
      owner: immich
---
apiVersion: postgresql.cnpg.io/v1
kind: Database
metadata:
  name: immich
spec:
  cluster:
    name: immich-postgres
  name: immich
  owner: immich
  extensions:
    - name: vector
    - name: vchord
      version: "${VCHORD_TAG%-*}"
    - name: cube
    - name: earthdistance
    - name: pg_trgm
    - name: unaccent
    - name: uuid-ossp
MANIFEST

log "creating Valkey and the library claim"
kubectl -n "$ns" apply -f - <<MANIFEST
apiVersion: apps/v1
kind: Deployment
metadata:
  name: valkey
spec:
  selector:
    matchLabels:
      app: valkey
  template:
    metadata:
      labels:
        app: valkey
    spec:
      securityContext:
        runAsNonRoot: true
        runAsUser: 999
        runAsGroup: 999
        seccompProfile:
          type: RuntimeDefault
      containers:
        - name: valkey
          image: docker.io/valkey/valkey:${VALKEY_TAG}
          ports:
            - name: valkey
              containerPort: 6379
          readinessProbe:
            exec:
              command:
                - valkey-cli
                - ping
          securityContext:
            allowPrivilegeEscalation: false
            capabilities:
              drop:
                - ALL
---
apiVersion: v1
kind: Service
metadata:
  name: valkey
spec:
  selector:
    app: valkey
  ports:
    - name: valkey
      port: 6379
      targetPort: valkey
---
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: immich-data
spec:
  accessModes:
    - ReadWriteOnce
  resources:
    requests:
      storage: 1Gi
MANIFEST

kubectl -n "$ns" wait cluster/immich-postgres --for=condition=Ready --timeout 10m
kubectl -n "$ns" wait database/immich --for=jsonpath='{.status.applied}'=true --timeout 5m
kubectl -n "$ns" rollout status deployment/valkey --timeout 5m

log "installing the chart with images tagged $tag"
helm install immich "$CHART_DIR" \
  --namespace "$ns" \
  --set database.existingSecret=immich-postgres-app \
  --set redis.host=valkey \
  --set server.persistence.data.existingClaim=immich-data \
  --set server.image.tag="$tag" \
  --set machineLearning.image.tag="$tag" \
  --set monitoring.metrics.enabled=true \
  --set config.trash.days=7 \
  --set networkPolicy.enabled=true \
  --set 'networkPolicy.postgres.podSelector.cnpg\.io/cluster=immich-postgres' \
  --set networkPolicy.redis.podSelector.app=valkey \
  --wait \
  --timeout 15m

log "running helm test"
helm test immich --namespace "$ns" --logs

log "checking the database"
tables=$(kubectl -n "$ns" exec immich-postgres-1 -c postgres -- \
  psql -U postgres -d immich -tAc "select count(*) from information_schema.tables where table_schema = 'public' and table_catalog = 'immich' and table_name = 'asset'")
[[ "$tables" == 1 ]] || { echo "the server did not run its migrations" >&2; exit 1; }
owner=$(kubectl -n "$ns" exec immich-postgres-1 -c postgres -- \
  psql -U postgres -d immich -tAc "select tableowner from pg_tables where schemaname = 'public' and tablename = 'asset'")
[[ "$owner" == immich ]] || { echo "the asset table is owned by $owner, not immich" >&2; exit 1; }

log "moving the background jobs to their own Deployment"
helm upgrade immich "$CHART_DIR" \
  --namespace "$ns" \
  --reuse-values \
  --set microservices.enabled=true \
  --wait \
  --timeout 15m
helm test immich --namespace "$ns" --logs

jobs_log=""
for _ in {1..60}; do
  jobs_log=$(kubectl -n "$ns" logs deployment/immich-microservices)
  if [[ "$jobs_log" == *"Immich Microservices is running"* ]]; then
    break
  fi
  sleep 5
done
[[ "$jobs_log" == *"Immich Microservices is running"* ]] || { echo "the background jobs did not start" >&2; exit 1; }
[[ "$jobs_log" != *"Starting api worker"* ]] || { echo "the background job pod also runs the API" >&2; exit 1; }
server_log=$(kubectl -n "$ns" logs deployment/immich-server)
[[ "$server_log" != *"Starting microservices worker"* ]] || { echo "the server pod still runs the background jobs" >&2; exit 1; }

log "smoke test passed"

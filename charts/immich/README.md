# immich

High performance self-hosted photo and video management solution

This chart runs the Immich server and the machine learning service, each as one Deployment. It runs no database and no Redis: you bring a PostgreSQL with VectorChord and a Redis-compatible server. It has no subcharts and creates no Secrets and no PersistentVolumeClaims. It is not an official Immich chart, but it runs the official Immich images. Chart version `2.3.4-5` runs Immich `v2.3.4`, and `5` is the build number of the chart.

## Install

You need:

- Kubernetes 1.35 or later.
- PostgreSQL with VectorChord. The [PostgreSQL with CloudNativePG](#postgresql-with-cloudnativepg) section sets one up.
- A Redis-compatible server, such as Valkey. The [Redis-compatible server](#redis-compatible-server) section sets one up.
- A PersistentVolumeClaim for the library, mounted at `/data`. You can also mount a volume directly, such as an NFS share, as described in [Storage](#storage).

```sh
helm install immich oci://ghcr.io/onedr0p/charts/immich --devel \
  --namespace immich --create-namespace \
  --values values.yaml
```

Helm treats a version with a build number as a pre-release. `--devel` installs the newest one. To install a specific one, use `--version` instead.

`values.yaml` sets at least:

```yaml
database:
  existingSecret: immich-postgres-app
redis:
  host: valkey.immich.svc
server:
  persistence:
    data:
      existingClaim: immich-library
```

Wait for the server to become ready. On the first start, the server runs database migrations before it answers, which can take a few minutes. Run `helm test immich -n immich` to check that the server and machine learning answer.

Then create the admin account. Until it exists, anyone who can reach Immich can create it. If Immich will be public through an Ingress, an HTTPRoute or a LoadBalancer Service, create the account before you enable it. Forward a port to the server and open `http://localhost:2283`:

```sh
kubectl -n immich port-forward service/immich-server 2283:2283
```

## PostgreSQL with CloudNativePG

Immich needs PostgreSQL with the VectorChord and pgvector extensions. See [Pre-existing Postgres](https://docs.immich.app/administration/postgres-standalone) for the supported versions.

With [CloudNativePG](https://cloudnative-pg.io/), the standard PostgreSQL image includes pgvector, and VectorChord mounts into it as an [image volume extension](https://cloudnative-pg.io/documentation/current/imagevolume_extensions/). This needs PostgreSQL 18 or later, Kubernetes 1.35 or later, and containerd 2.1 or later or CRI-O 1.31 or later. On an older cluster, use a PostgreSQL image with VectorChord built in, such as `ghcr.io/tensorchord/cloudnative-vectorchord`.

```yaml
apiVersion: postgresql.cnpg.io/v1
kind: Cluster
metadata:
  name: immich-postgres
  namespace: immich
spec:
  instances: 2
  imageName: ghcr.io/cloudnative-pg/postgresql:19.0-standard-trixie
  postgresql:
    extensions:
      - name: vchord
        image:
          reference: ghcr.io/pgsty/cnpg/vchord:1.5.0-19
    shared_preload_libraries:
      - vchord
  storage:
    size: 10Gi
  bootstrap:
    initdb:
      database: immich
      owner: immich
---
apiVersion: postgresql.cnpg.io/v1
kind: Database
metadata:
  name: immich
  namespace: immich
spec:
  cluster:
    name: immich-postgres
  name: immich
  owner: immich
  extensions:
    - name: vector
    - name: vchord
      version: "1.5.0"
    - name: cube
    - name: earthdistance
    - name: pg_trgm
    - name: unaccent
    - name: uuid-ossp
```

Set `database.existingSecret` to `immich-postgres-app`. CloudNativePG creates that Secret, and its `uri` key holds the connection URL.

- The `immich` role owns the database but is not a superuser. The `Database` resource creates the extensions that Immich would otherwise create itself.
- To update VectorChord, change the extension image and the `version` in the `Database` resource together. CloudNativePG runs `ALTER EXTENSION ... UPDATE TO`, and the server checks its vector indexes when it next starts.

## Redis-compatible server

Set `redis.host` and `redis.port`. For a password, set `redis.existingSecret` to a Secret that holds it under `redis.key`. Immich queues its jobs with BullMQ, so use a server that BullMQ supports, such as Valkey or Redis. For Dragonfly, follow its BullMQ guidance. For other settings, such as Sentinel, set the `REDIS_*` variables in `server.env`, listed in [Environment Variables](https://docs.immich.app/install/environment-variables).

This Valkey Deployment is enough for one Immich install:

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: valkey
  namespace: immich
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
          image: docker.io/valkey/valkey:9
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
  namespace: immich
spec:
  selector:
    app: valkey
  ports:
    - name: valkey
      port: 6379
      targetPort: valkey
```

Set `redis.host` to `valkey`. Valkey keeps the job queues inside its container, so a restart of the pod drops the jobs that are waiting.

## Storage

| Path | Container | Value | Without a claim |
| --- | --- | --- | --- |
| `/data` | server | `server.persistence.data.existingClaim` | `server.persistence.data.volume` is required |
| `/cache` | server | `server.persistence.cache.existingClaim` | emptyDir |
| `/cache` | machine learning | `machineLearning.persistence.cache.existingClaim` | emptyDir, so models download again after every restart |

The chart creates no claims, so `helm uninstall` does not delete a library on an existing claim or an NFS share. Both pods run as user and group 1000, and `fsGroup` lets them write to a new volume. Kubernetes changes the ownership of a volume's files only when the volume's root directory does not match (`fsGroupChangePolicy: OnRootMismatch`). Even so, the first mount of a large library owned by another user can take a long time. Some storage drivers, such as many NFS drivers, ignore `fsGroup`. On those, give user 1000 access to the share yourself.

To mount the library without a claim, set `server.persistence.data.volume` to one writable Kubernetes volume, for example an NFS share:

```yaml
server:
  persistence:
    data:
      volume:
        nfs:
          server: nas.example.com
          path: /photos
```

If other apps share the claim or volume, set `server.persistence.data.subPath` to the folder of the library, for example `apps/immich`. Immich then sees only that folder, but `fsGroup` still applies to the whole volume. Kubernetes can change the group and the permissions of the files of your other apps. To prevent this, turn off `fsGroup`, create the folder yourself and give user 1000 access to it:

```yaml
server:
  podSecurityContext:
    fsGroup: null
  persistence:
    data:
      existingClaim: shared
      subPath: apps/immich
```

Do not change `subPath` after the install, because Immich does not find your photos in another folder.

Use an `emptyDir` or `ephemeral` volume only for a test. Kubernetes deletes the volume together with the pod, and your photos with it.

The Deployments use the `Recreate` strategy by default. An upgrade stops the old pod before it starts the new one, so two pods never mount a ReadWriteOnce claim at the same time.

To run more than one server, set `server.replicas`. Every replica mounts the same library, so the library must be an NFS volume or a ReadWriteMany claim, for example on CephFS. A claim in `server.persistence.cache.existingClaim` must also be ReadWriteMany. With such storage, you can use a rolling update, so a restart does not stop Immich:

```yaml
server:
  replicas: 2
  strategy:
    type: RollingUpdate
    rollingUpdate:
      maxSurge: 1
      maxUnavailable: 0
```

With a rolling update, a version upgrade runs the old and new servers at the same time. The new server runs its database migrations while the old server still runs.

With more than one server, the chart also creates a PodDisruptionBudget, which limits how many servers a node drain stops at the same time. By default, the drain stops one server and waits until its replacement is ready. A server that is not ready does not block the drain. To change the limit, use `server.podDisruptionBudget`. If the budget allows no server to stop, for example with `minAvailable: 2` and two servers, the drain does not finish.

## Hardware transcoding

The server can transcode videos on a GPU, as described in [Hardware Transcoding](https://docs.immich.app/features/hardware-transcoding). Give the server pod the device through your cluster:

- With a device plugin, request the device in `server.resources`, for example `gpu.intel.com/i915: 1` or `nvidia.com/gpu: 1`. If your cluster needs a RuntimeClass for NVIDIA, also set `server.runtimeClassName`.
- With dynamic resource allocation, list the claim in `server.resourceClaims` and reference it in `server.resources.claims`.

The pod runs as user 1000. If a group on the node owns the device, such as `video` or `render`, add the ID of that group to `server.podSecurityContext.supplementalGroups`. Then select the acceleration in the video transcoding settings, or set `config.ffmpeg.accel`, for example to `qsv`.

## Background jobs

By default, the server pod answers the web and mobile apps and also runs the background jobs, such as thumbnails and video transcoding. To run the jobs in a pod of their own, set `microservices.enabled`. The jobs then have CPU and memory limits of their own, so a job that runs out of memory does not restart the web API. Only the pod that transcodes needs the GPU:

```yaml
microservices:
  enabled: true
  resources:
    limits:
      gpu.intel.com/i915: 1
```

The pod uses the image, environment, init containers, volumes and security contexts of `server`. It has its own replicas, resources, device claims, RuntimeClass and scheduling values, so set the device for [hardware transcoding](#hardware-transcoding) there instead of under `server`.

Both pods mount the library. A ReadWriteOnce claim works only when both pods run on the same node. To run them on different nodes, use an NFS volume or a ReadWriteMany claim, as described in [Storage](#storage).

The background job pod has no health checks, because it has no fixed port to check. If the jobs crash, the container exits and Kubernetes restarts it. Kubernetes does not notice jobs that hang.

## Machine learning

Set `machineLearning.image.variant` to `cuda`, `openvino`, `rocm`, `armnn` or `rknn` for hardware acceleration, as described in [Hardware-Accelerated Machine Learning](https://docs.immich.app/features/ml-hardware-acceleration). Request the device in `machineLearning.resources`, for example `nvidia.com/gpu: 1`, and set `machineLearning.runtimeClassName` when your cluster needs it.

To run more than one machine learning pod, set `machineLearning.replicas`. The Service balances the connections from the server across the pods. Every pod loads its own copy of the models, so each one needs its own memory and its own GPU. Without a cache claim, every pod downloads the models itself. A shared cache claim must be ReadWriteMany. The chart also creates a PodDisruptionBudget for them, as described in [Storage](#storage).

To run machine learning elsewhere, set `machineLearning.enabled: false` and set `config.machineLearning.urls`. When the chart runs machine learning, it points the server at it and refuses `config.machineLearning.urls`.

## Settings and secrets

`config` holds Immich settings with the same structure as the [config file](https://docs.immich.app/install/config-file). The chart writes it to a ConfigMap as it is, without templating, so storage template patterns stay intact. A setting in `config` is locked in the web UI. The rest stay editable. A change to `config` restarts the server.

```yaml
config:
  trash:
    days: 7
  oauth:
    enabled: true
    issuerUrl: https://auth.example.com
    clientId: immich
server:
  env:
    IMMICH_CONFIG_OAUTH_CLIENT_SECRET:
      valueFrom:
        secretKeyRef:
          name: immich-oauth
          key: client-secret
```

A ConfigMap is plain text, so the chart refuses `oauth.clientSecret`, `notifications.smtp.transport.password` and `notifications.apprise.password` in `config`. Set each one as an `IMMICH_CONFIG_*` variable in `server.env` from a Secret instead. Every setting has a variable: `IMMICH_CONFIG_` followed by its path in upper snake case. A variable overrides the config file. The chart also refuses variables in `server.env` that it sets itself, such as `DB_URL` and `IMMICH_PORT`.

To manage the file yourself, put it under the `config.yaml` key of a ConfigMap and set `existingConfigMap`. A change to that ConfigMap restarts nothing. Restart the server with `kubectl rollout restart deployment/immich-server`.

A change to a Secret that the pods read also restarts nothing. To restart the pods when a Secret changes, use a tool such as [Reloader](https://github.com/stakater/Reloader) with `server.annotations`.

## Web traffic

Set `ingress.enabled` or `httpRoute.enabled` to route a hostname to the server. Uploads can be large: with ingress-nginx, set `nginx.ingress.kubernetes.io/proxy-body-size: "0"` in `ingress.annotations`, and raise any upload size or timeout limit of your proxy or Gateway. For the HTTPRoute, set `httpRoute.timeouts`, for example `request: 600s`.

Immich reads the client IP address from the `X-Forwarded-For` header of trusted proxies only. By default, it trusts private address ranges, which include most pod networks. If your ingress controller or Gateway uses other addresses, for example `100.64.0.0/10`, set `IMMICH_TRUSTED_PROXIES` in `server.env`. The variable replaces the default ranges, so list every range that you trust.

## Monitoring

Set `monitoring.metrics.enabled` to expose the server's Prometheus metrics on ports 8081 (api) and 8082 (microservices) through the `immich-server-metrics` Service. With the Prometheus Operator, also set `monitoring.serviceMonitor.enabled`. If the [background jobs](#background-jobs) run in a pod of their own, port 8082 moves to the `immich-microservices-metrics` Service, and the ServiceMonitor covers both Services. See [Monitoring](https://docs.immich.app/features/monitoring).

Set `monitoring.dashboards.enabled` to create a ConfigMap with a Grafana dashboard. It shows the version, users, background jobs, machine learning, database and storage calls, CPU and memory. The Grafana sidecar of kube-prometheus-stack imports it. If you use the Grafana Operator, also set `monitoring.dashboards.grafanaOperator.enabled` and the labels of your Grafana in `monitoring.dashboards.grafanaOperator.matchLabels`. Without the chart, import `dashboards/immich.json` into Grafana yourself.

Set `monitoring.prometheusRule.enabled` to create a Prometheus Operator PrometheusRule with these alerts. It requires `monitoring.serviceMonitor.enabled`.

| Alert | Fires when | Severity | Wait |
| --- | --- | --- | --- |
| `ImmichMetricsMissing` | Prometheus receives no metrics from the API port or the background job port. | critical | `metricsMissingFor`, 10m |
| `ImmichJobsFailing` | More than 10% of the jobs of one type fail, with at least 10 jobs in 15 minutes. Skipped jobs do not count. | warning | `jobsFailingFor`, 10m |
| `ImmichQueueStuck` | A queue runs jobs and finishes none of them. | warning | `queueStuckFor`, 2h |

`ImmichQueueStuck` leaves out the storage template migration and the integrity checks, because one of their jobs can run for hours. `additionalRuleLabels` adds labels to every rule, for example to route the alerts in Alertmanager, and `additionalRuleAnnotations` adds annotations.

## Network policies

Set `networkPolicy.enabled` to limit the traffic of the server, background job and machine learning pods. Any client can then reach the server ports. The [background job](#background-jobs) pod accepts traffic only on its metrics port. Only the server, the background job pod and the `helm test` pod can reach machine learning. All of these pods can reach the cluster's DNS and the TCP ports in `networkPolicy.egressPorts` at any address. The default port, 443, covers model downloads, the version check, OAuth and webhooks. The server and the background job pod can also reach PostgreSQL, the Redis-compatible server and machine learning.

`networkPolicy.type` selects the policy API:

- `default` makes standard `networking.k8s.io/v1` NetworkPolicies.
- `cilium` makes `cilium.io/v2` CiliumNetworkPolicies.
- `calico` makes `projectcalico.org/v3` NetworkPolicies.
- `auto`, the default, uses the Cilium or the Calico API when the cluster serves it, and the standard API otherwise.

Helm finds the cluster's APIs only when it connects to the cluster. If you render the chart with `helm template`, set `type` or pass `--api-versions`.

Without a pod selector, the server can reach the PostgreSQL port and the Redis port of every pod in the namespace. For the CloudNativePG cluster and the Valkey server above, select their pods:

```yaml
networkPolicy:
  enabled: true
  postgres:
    podSelector:
      cnpg.io/cluster: immich-postgres
  redis:
    podSelector:
      app: valkey
```

If PostgreSQL or Valkey runs in another namespace, set `networkPolicy.postgres.namespace` or `networkPolicy.redis.namespace`. If your cluster runs NodeLocal DNSCache, list its address in `networkPolicy.dns.nodeLocalAddresses`.

If the server uses a service on another port, for example an SMTP relay or an OAuth provider in the cluster, add a rule to `networkPolicy.extraEgress`. The rules use the `egress` format of a standard NetworkPolicy:

```yaml
networkPolicy:
  extraEgress:
    - to:
        - namespaceSelector:
            matchLabels:
              kubernetes.io/metadata.name: mail
      ports:
        - port: 587
          protocol: TCP
```

## Backups

The chart does not back up your photos or your database. Immich includes [FUTO Backups](https://docs.futo.cloud/), which makes encrypted backups of both. Set it up under Backups in the Immich administration. It needs no values in this chart:

- The backups run in the server pod, also if the [background jobs](#background-jobs) run in a pod of their own. If you set limits in `server.resources`, leave enough memory for the backups.
- Immich keeps the encryption key in the PostgreSQL database. Save the recovery key outside the cluster. Without it, you cannot restore the backups after you lose the database.
- The backups connect to port 443 only. `networkPolicy.egressPorts` allows it by default.
- The backup cache is the `restic-cache` folder of the library. If the library is on slow network storage, mount another volume there:

```yaml
server:
  volumes:
    - name: restic-cache
      emptyDir: {}
  volumeMounts:
    - name: restic-cache
      mountPath: /data/restic-cache
```

An `emptyDir` is empty in every new pod, and the next backup fills it again.

To restore a backup to a new cluster, install the chart and do not create an admin account. Select Restore From Backup on the welcome page instead, as described in [Restoring files](https://docs.futo.cloud/guides/restore).

## Upgrades and going back

Before every upgrade, back up the database first and the library second. The server runs database migrations when it starts, and older releases cannot run on a migrated database. Rolling back the chart does not undo the migrations, so going back means restoring the database backup taken before the upgrade, for example with CloudNativePG's recovery. The restored database does not know the photos that you uploaded after the backup, and it still lists the photos that you deleted after it. If Immich moved files after the backup, for example for a new storage template, also restore the library backup. Without it, the database points to files that are no longer there. See [Backup and Restore](https://docs.immich.app/administration/backup-and-restore). Read the [release notes](https://github.com/immich-app/immich/releases) before a major upgrade.

Renovate does not update a version with a build number by default. Add this rule to your Renovate configuration:

```json
{
  "packageRules": [
    {
      "matchPackageNames": ["ghcr.io/onedr0p/charts/immich"],
      "versioning": "regex:^(?<major>\\d+)\\.(?<minor>\\d+)\\.(?<patch>\\d+)-(?<build>\\d+)$"
    }
  ]
}
```

Pass your values file to every `helm upgrade`, or use `--reset-then-reuse-values`. Do not use `--reuse-values`, because it also keeps the default values of the old chart version.

## Moving from immich-charts

This chart replaces the chart from [immich-app/immich-charts](https://github.com/immich-app/immich-charts). It cannot upgrade a release of that chart in place, because its values, resource names and selectors are different. It rejects values that it does not know, such as `controllers`, `immich` and `valkey`. Your database and your library stay as they are. Both charts mount the library claim at `/data`, so the file paths that Immich stores stay valid.

| immich-charts | This chart |
| --- | --- |
| `controllers.main.containers.main.image.tag` | `server.image.tag` and `machineLearning.image.tag`. Leave them empty to run the Immich version of the chart. |
| `server.controllers.main.containers.main.image` and `resources` | `server.image` and `server.resources` |
| `machine-learning.controllers.main.containers.main.image.tag` with a suffix, such as `v2.3.4-cuda` | `machineLearning.image.variant`, such as `cuda` |
| `machine-learning.controllers.main.containers.main.resources` | `machineLearning.resources`, with the GPU request, such as `nvidia.com/gpu: 1` |
| `DB_HOSTNAME`, `DB_PORT`, `DB_USERNAME`, `DB_PASSWORD` and `DB_DATABASE_NAME` | `database.existingSecret` and `database.key`: a Secret key that holds the connection URL |
| `DB_SSL_MODE` | `?sslmode=require` at the end of the connection URL. Immich ignores `DB_SSL_MODE` when it connects with a URL. |
| `REDIS_HOSTNAME`, `REDIS_PORT` and `REDIS_PASSWORD` | `redis.host`, `redis.port`, and `redis.existingSecret` with `redis.key` |
| `valkey.enabled` | Your own Redis-compatible server |
| `IMMICH_MACHINE_LEARNING_URL` | If `machine-learning.enabled` is `false`, `config.machineLearning.urls`. If not, remove it, because the chart sets it. |
| Other variables in an `env`, such as `DB_SKIP_MIGRATIONS` or `TZ` | `server.env`, and `machineLearning.env` for the variables that machine learning reads |
| `immich.persistence.library.existingClaim` | `server.persistence.data.existingClaim` |
| Other persistence items, such as an external library | `server.volumes` and `server.volumeMounts`, at the same paths. An item without `globalMounts` mounts at `/<item name>`, and a `hostPath` item mounts at its `hostPath`. |
| `immich.configuration` | `config`. Move the secrets to `server.env`, as described in [Settings and secrets](#settings-and-secrets). |
| `immich.configurationKind: Secret` | Not supported. Use `config` for the settings and `server.env` for the secrets. |
| `immich.existingConfiguration` | `existingConfigMap`. Rename its key from `immich-config.yaml` to `config.yaml`. |
| `immich.metrics.enabled` | `monitoring.metrics.enabled` and `monitoring.serviceMonitor.enabled` |
| `server.ingress.main` | `ingress`. Each path has `path` and `pathType`, and routes to the server. |
| `machine-learning.enabled` | `machineLearning.enabled` |
| `machine-learning.persistence.cache` | `machineLearning.persistence.cache.existingClaim`. Create the claim yourself. |

To move a release:

1. Back up the database.
2. Write the values for this chart with the table above.
3. If you do not use CloudNativePG, create a Secret that holds the connection URL. Encode special characters in the password, for example `@` as `%40`:

   ```sh
   kubectl -n immich create secret generic immich-database \
     --from-literal=uri='postgresql://immich:PASSWORD@postgres.example.com:5432/immich'
   ```

4. If the old release ran Valkey, deploy your own Redis-compatible server, as described in [Redis-compatible server](#redis-compatible-server). The old Valkey goes away with the old release.
5. Keep the data that the old release owns. When you remove the old release, Helm deletes every claim that the old chart created. The volume of a deleted claim is often deleted with it. A claim that you created yourself stays, such as the library claim of immich-charts. Find each claim that the old chart created and that holds data. Set `retain: true` on its persistence item, then upgrade the old release. The claim then stays, and you can set it as an existing claim in this chart.
6. Remove the old release. If Flux or Argo CD manages it, remove it there, or the tool installs it again. If not, run `helm uninstall immich -n immich`. A machine learning cache claim holds only models, which download again.
7. Install this chart, as described in [Install](#install). You can use the same release name.
8. Run `helm test immich -n immich`, then sign in and make sure that your library is there.

If you deployed Immich with the bjw-s app-template chart, follow the same steps, and map your values by what they do. app-template can create the library claim itself. In that case, do step 5 for the library claim, or the removal deletes your photos. If you ran the jobs in a separate controller with `IMMICH_WORKERS_EXCLUDE`, set `microservices.enabled` and remove the `IMMICH_WORKERS_*` variables. If app-template mounted the library directly from NFS, set the same share in `server.persistence.data.volume`. If it mounted the library with a `subPath`, set the same folder in `server.persistence.data.subPath`. If your library was mounted at `/usr/src/app/upload`, Immich finds it at `/data` when it first starts. It then rewrites the file paths in the database. On a large library, this takes a long time. Paths of external libraries do not change, so mount them at the same paths with `server.volumes` and `server.volumeMounts`.

## Values

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| config | object | `{}` | Immich settings, with the same structure as the config file. Rendered into a ConfigMap as it is, without templating. Passwords and keys are refused: set them as `IMMICH_CONFIG_*` variables in `server.env` instead. |
| database.existingSecret | string | `""` | Required. Secret holding the PostgreSQL connection URL. A CloudNativePG cluster's `<cluster>-app` Secret works as it is. |
| database.key | string | `"uri"` | Key of the connection URL in that Secret. |
| existingConfigMap | string | `""` | Existing ConfigMap with a `config.yaml` key, used as the config file instead of `config`. |
| fullnameOverride | string | `""` | Replaces the full resource name prefix. |
| httpRoute.annotations | object | `{}` | HTTPRoute annotations. |
| httpRoute.enabled | bool | `false` | Expose the server through a Gateway API HTTPRoute. |
| httpRoute.hostnames | list | `[]` | Hostnames the route matches. |
| httpRoute.labels | object | `{}` | HTTPRoute labels. |
| httpRoute.parentRefs | list | `[]` | Gateways and listeners the route attaches to. |
| httpRoute.timeouts | object | `{}` | Timeouts of the route rule, for example `request: 600s` for large uploads. |
| imagePullSecrets | list | `[]` | Secrets for pulling images from a private registry. |
| ingress.annotations | object | `{}` | Ingress annotations. |
| ingress.className | string | `""` | IngressClass name. |
| ingress.enabled | bool | `false` | Expose the server through an Ingress. |
| ingress.hosts | list | `[{"host":"immich.example.com","paths":[{"path":"/","pathType":"Prefix"}]}]` | Ingress hosts and their paths. A host without paths routes `/`. |
| ingress.tls | list | `[]` | Ingress TLS configuration. |
| machineLearning.affinity | object | `{}` | Affinity. |
| machineLearning.annotations | object | `{}` | Deployment annotations, for example `reloader.stakater.com/auto: "true"` to restart the pods when a Secret they read changes. |
| machineLearning.enabled | bool | `true` | Run the machine learning service. When disabled, set `config.machineLearning` to point to another instance or to turn machine learning off. |
| machineLearning.env | object | `{}` | Environment variables of the machine learning container, keyed by name. A value is a string, or a map with `value` or `valueFrom`. The variables that the chart sets are refused. |
| machineLearning.envFrom | list | `[]` | Secrets and ConfigMaps loaded as environment variables. |
| machineLearning.image.digest | string | `""` | Image digest. Empty uses the tag alone. A digest overrides the tag and the variant, so use the digest of the variant's image and update it with every upgrade. |
| machineLearning.image.pullPolicy | string | `"IfNotPresent"` | Image pull policy. |
| machineLearning.image.repository | string | `"ghcr.io/immich-app/immich-machine-learning"` | Machine learning image repository. |
| machineLearning.image.tag | string | `""` | Image tag. Empty uses the chart's appVersion. |
| machineLearning.image.variant | string | `""` | Hardware acceleration variant, appended to the tag. |
| machineLearning.initContainers | list | `[]` | Init containers of the machine learning pod. An init container with `restartPolicy: Always` runs as a sidecar. |
| machineLearning.livenessProbe | object | `{"httpGet":{"path":"/ping","port":"http"},"periodSeconds":30,"timeoutSeconds":2}` | Liveness probe. |
| machineLearning.nodeSelector | object | `{}` | Node selector. |
| machineLearning.persistence.cache.existingClaim | string | `""` | Existing PersistentVolumeClaim mounted at `/cache`, which holds downloaded models. Empty uses an emptyDir, so models download again after every restart. |
| machineLearning.podAnnotations | object | `{}` | Pod annotations. |
| machineLearning.podDisruptionBudget.enabled | bool | `true` | Create a PodDisruptionBudget when `machineLearning.replicas` is more than 1. It limits how many pods a node drain stops at the same time. |
| machineLearning.podDisruptionBudget.maxUnavailable | int | `1` | Number or percentage of pods that can be unavailable. |
| machineLearning.podDisruptionBudget.minAvailable | string | `""` | Number or percentage of pods that must stay available. If set, it replaces `maxUnavailable`. |
| machineLearning.podLabels | object | `{}` | Pod labels. |
| machineLearning.podSecurityContext | object | `{"fsGroup":1000,"fsGroupChangePolicy":"OnRootMismatch","runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}}` | Pod security context. Machine learning runs as user and group 1000. |
| machineLearning.priorityClassName | string | `""` | PriorityClass of the pod. |
| machineLearning.readinessProbe | object | `{"httpGet":{"path":"/ping","port":"http"},"periodSeconds":10,"timeoutSeconds":2}` | Readiness probe. |
| machineLearning.replicas | int | `1` | Number of machine learning pods. Each one loads its own models. See [Machine learning](#machine-learning). |
| machineLearning.resourceClaims | list | `[]` | Dynamic resource allocation claims of the pod, such as a GPU. Reference them in `resources.claims`. |
| machineLearning.resources | object | `{}` | Resource requests and limits, for example a GPU. |
| machineLearning.runtimeClassName | string | `""` | RuntimeClass of the pod, for example `nvidia`. |
| machineLearning.securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]}}` | Container security context. |
| machineLearning.service.port | int | `3003` | Service port. |
| machineLearning.startupProbe | object | `{"failureThreshold":180,"httpGet":{"path":"/ping","port":"http"},"periodSeconds":10,"timeoutSeconds":2}` | Startup probe. With preloaded models, machine learning downloads and loads them before it listens, so it allows 30 minutes. |
| machineLearning.strategy | object | `{"type":"Recreate"}` | Deployment update strategy. |
| machineLearning.tolerations | list | `[]` | Tolerations. |
| machineLearning.topologySpreadConstraints | list | `[]` | Topology spread constraints. Select the pods with the `app.kubernetes.io/instance` and `app.kubernetes.io/component` labels. |
| machineLearning.volumeMounts | list | `[]` | Additional volume mounts of the machine learning container. |
| machineLearning.volumes | list | `[]` | Additional volumes. |
| microservices.affinity | object | `{}` | Affinity. |
| microservices.annotations | object | `{}` | Deployment annotations, for example `reloader.stakater.com/auto: "true"` to restart the pods when a Secret they read changes. |
| microservices.enabled | bool | `false` | Run the background jobs, such as thumbnails and transcoding, in a Deployment of their own instead of in the server pod. Both pods mount the library. The pod uses the image, environment, init containers, volumes and security contexts of `server`. See [Background jobs](#background-jobs). |
| microservices.nodeSelector | object | `{}` | Node selector. |
| microservices.podAnnotations | object | `{}` | Pod annotations. |
| microservices.podLabels | object | `{}` | Pod labels. |
| microservices.priorityClassName | string | `""` | PriorityClass of the pod. |
| microservices.replicas | int | `1` | Number of background job pods. |
| microservices.resourceClaims | list | `[]` | Dynamic resource allocation claims of the pod, such as a GPU. Reference them in `resources.claims`. |
| microservices.resources | object | `{}` | Resource requests and limits, for example a GPU for transcoding. |
| microservices.runtimeClassName | string | `""` | RuntimeClass of the pod, for example `nvidia` for hardware transcoding. |
| microservices.strategy | object | `{"type":"Recreate"}` | Deployment update strategy. |
| microservices.tolerations | list | `[]` | Tolerations. |
| microservices.topologySpreadConstraints | list | `[]` | Topology spread constraints. Select the pods with the `app.kubernetes.io/instance` and `app.kubernetes.io/component` labels. |
| monitoring.dashboards.annotations | object | `{}` | ConfigMap annotations, for example `grafana_folder` if your Grafana sidecar reads the folder from it. |
| monitoring.dashboards.enabled | bool | `false` | Create a ConfigMap with a Grafana dashboard for the metrics, labeled `grafana_dashboard: "1"` for the Grafana sidecar of kube-prometheus-stack. Requires `monitoring.metrics.enabled`. |
| monitoring.dashboards.grafanaOperator.allowCrossNamespaceImport | bool | `true` | Let a Grafana in another namespace import the dashboard. |
| monitoring.dashboards.grafanaOperator.enabled | bool | `false` | Create a GrafanaDashboard for the Grafana Operator, and leave out the sidecar label. |
| monitoring.dashboards.grafanaOperator.folder | string | `""` | Folder of the dashboard. Empty uses the default folder of Grafana. |
| monitoring.dashboards.grafanaOperator.matchLabels | object | `{}` | Labels of the Grafana that imports the dashboard. Required if `monitoring.dashboards.grafanaOperator.enabled` is `true`. |
| monitoring.dashboards.grafanaOperator.resyncPeriod | string | `"10m"` | How often the operator compares the dashboard with Grafana. |
| monitoring.dashboards.labels | object | `{}` | ConfigMap labels. |
| monitoring.dashboards.namespace | string | `""` | Namespace of the dashboard objects. Empty uses the release namespace. |
| monitoring.metrics.enabled | bool | `false` | Expose the server's Prometheus metrics on ports 8081 (api) and 8082 (microservices) through a metrics Service. |
| monitoring.prometheusRule.additionalRuleAnnotations | object | `{}` | Extra annotations on every alert rule. |
| monitoring.prometheusRule.additionalRuleLabels | object | `{}` | Extra labels on every alert rule, for example a routing label for Alertmanager. The labels that a rule sets itself win. |
| monitoring.prometheusRule.annotations | object | `{}` | PrometheusRule annotations. |
| monitoring.prometheusRule.enabled | bool | `false` | Create a Prometheus Operator PrometheusRule with alerts for missing metrics, failing jobs and stuck queues. Requires `monitoring.serviceMonitor.enabled`. |
| monitoring.prometheusRule.jobsFailingFor | string | `"10m"` | How long more than 10% of the jobs of one type must fail (at least 10 jobs in 15 minutes) before ImmichJobsFailing fires. |
| monitoring.prometheusRule.labels | object | `{}` | PrometheusRule labels. |
| monitoring.prometheusRule.metricsMissingFor | string | `"10m"` | How long the metrics of a pod can be missing before ImmichMetricsMissing fires. An update that migrates the database can take longer. |
| monitoring.prometheusRule.queueStuckFor | string | `"2h"` | How long a queue can run jobs without finishing one before ImmichQueueStuck fires. Increase it if the conversion of one video takes longer. |
| monitoring.serviceMonitor.enabled | bool | `false` | Create a Prometheus Operator ServiceMonitor for the metrics Service. Requires `monitoring.metrics.enabled`. |
| monitoring.serviceMonitor.interval | string | `"30s"` | Scrape interval. |
| monitoring.serviceMonitor.labels | object | `{}` | ServiceMonitor labels. |
| monitoring.serviceMonitor.scrapeTimeout | string | `"10s"` | Scrape timeout. |
| nameOverride | string | `""` | Replaces the chart name in resource names. |
| networkPolicy.dns.namespace | string | `"kube-system"` | Namespace of the cluster's DNS pods. |
| networkPolicy.dns.nodeLocalAddresses | list | `[]` | Addresses of a NodeLocal DNSCache, such as `169.254.20.10`. The Cilium flavor allows DNS to the node itself instead, because Cilium gives the node's addresses the host identity. |
| networkPolicy.dns.podSelector | object | `{}` | Labels of the cluster's DNS pods. Empty means `k8s-app: kube-dns`. |
| networkPolicy.egressPorts | list | `[443]` | TCP ports that the server and machine learning pods can reach at any address. Port 443 covers model downloads, the version check, OAuth and webhooks. CiliumNetworkPolicy allows at most 40 ports in a rule. |
| networkPolicy.enabled | bool | `false` | Create NetworkPolicies for the server, background job and machine learning pods. The server accepts its ports from any peer. The background job pods accept only their metrics port. Machine learning accepts only the server, the background job pods and the `helm test` pod. All of them reach the cluster's DNS, the ports in `egressPorts` and what `extraEgress` adds. The server and the background job pods also reach PostgreSQL, Redis and machine learning. |
| networkPolicy.extraEgress | list | `[]` | More egress rules for the server and machine learning pods, in the `egress` format of a networking.k8s.io/v1 NetworkPolicy. They render as a NetworkPolicy of their own in every flavor, because Cilium and Calico allow what any policy that selects a pod allows. |
| networkPolicy.postgres.namespace | string | `""` | Namespace of the PostgreSQL pods. Empty means the release namespace. |
| networkPolicy.postgres.podSelector | object | `{}` | Labels of the PostgreSQL pods, such as `cnpg.io/cluster: immich-postgres`. CloudNativePG also gives that label to the pods of a Pooler. Empty selects every pod in `namespace`. |
| networkPolicy.postgres.port | int | `5432` | Port of the PostgreSQL pods. |
| networkPolicy.redis.namespace | string | `""` | Namespace of the Redis-compatible pods. Empty means the release namespace. |
| networkPolicy.redis.podSelector | object | `{}` | Labels of the Redis-compatible pods, such as `app: valkey`. Empty selects every pod in `namespace`. |
| networkPolicy.redis.port | int | `nil` | Port of the Redis-compatible pods. Empty means `redis.port`. Set it if the Service maps `redis.port` to another pod port, because policies match the pod port. |
| networkPolicy.type | string | `"auto"` | Policy flavor: `default` (networking.k8s.io/v1 NetworkPolicy), `cilium` (cilium.io/v2 CiliumNetworkPolicy), `calico` (projectcalico.org/v3 NetworkPolicy) or `auto`. `auto` is `cilium` when the cluster serves CiliumNetworkPolicy, `calico` when it serves Calico's NetworkPolicy, and `default` otherwise. `helm template` without `--api-versions` renders `default`. |
| redis.existingSecret | string | `""` | Secret holding the password. Empty connects without a password. |
| redis.host | string | `""` | Required. Hostname of the Redis-compatible server. |
| redis.key | string | `"password"` | Key of the password in that Secret. |
| redis.port | int | `6379` | Port of the Redis-compatible server. |
| server.affinity | object | `{}` | Affinity. |
| server.annotations | object | `{}` | Deployment annotations, for example `reloader.stakater.com/auto: "true"` to restart the pods when a Secret they read changes. |
| server.env | object | `{}` | Environment variables of the server container, keyed by name. A value is a string, or a map with `value` or `valueFrom`. The variables that the chart sets are refused. |
| server.envFrom | list | `[]` | Secrets and ConfigMaps loaded as environment variables. |
| server.image.digest | string | `""` | Image digest. Empty uses the tag alone. A digest overrides the tag, so update it with every upgrade. |
| server.image.pullPolicy | string | `"IfNotPresent"` | Image pull policy. |
| server.image.repository | string | `"ghcr.io/immich-app/immich-server"` | Server image repository. |
| server.image.tag | string | `""` | Image tag. Empty uses the chart's appVersion. |
| server.initContainers | list | `[]` | Init containers of the server pod. An init container with `restartPolicy: Always` runs as a sidecar. |
| server.livenessProbe | object | `{"httpGet":{"path":"/api/server/ping","port":"http"},"periodSeconds":30,"timeoutSeconds":2}` | Liveness probe. |
| server.nodeSelector | object | `{}` | Node selector. |
| server.persistence.cache.existingClaim | string | `""` | Existing PersistentVolumeClaim mounted at `/cache`, which holds downloaded data that must persist. Empty uses an emptyDir. |
| server.persistence.data.existingClaim | string | `""` | Existing PersistentVolumeClaim mounted at `/data`, which holds uploads, thumbnails, encoded videos and backups. Required if `server.persistence.data.volume` is empty. |
| server.persistence.data.subPath | string | `""` | Folder of the claim or volume to mount at `/data`, for example `apps/immich`. Empty mounts all of it. `server.podSecurityContext.fsGroup` still applies to the whole volume. |
| server.persistence.data.volume | object | `{}` | Volume mounted at `/data` instead of a claim, in the format of a pod volume without its `name`, for example `nfs` with `server` and `path`. Kubernetes deletes an `emptyDir` or `ephemeral` volume, and your library, together with the pod. |
| server.podAnnotations | object | `{}` | Pod annotations. |
| server.podDisruptionBudget.enabled | bool | `true` | Create a PodDisruptionBudget when `server.replicas` is more than 1. It limits how many pods a node drain stops at the same time. |
| server.podDisruptionBudget.maxUnavailable | int | `1` | Number or percentage of pods that can be unavailable. |
| server.podDisruptionBudget.minAvailable | string | `""` | Number or percentage of pods that must stay available. If set, it replaces `maxUnavailable`. |
| server.podLabels | object | `{}` | Pod labels. |
| server.podSecurityContext | object | `{"fsGroup":1000,"fsGroupChangePolicy":"OnRootMismatch","runAsGroup":1000,"runAsNonRoot":true,"runAsUser":1000,"seccompProfile":{"type":"RuntimeDefault"}}` | Pod security context. The server runs as user and group 1000. |
| server.priorityClassName | string | `""` | PriorityClass of the pod. |
| server.readinessProbe | object | `{"httpGet":{"path":"/api/server/ping","port":"http"},"periodSeconds":10,"timeoutSeconds":2}` | Readiness probe. |
| server.replicas | int | `1` | Number of server pods. More than one needs a ReadWriteMany library claim or an NFS volume. See [Storage](#storage). |
| server.resourceClaims | list | `[]` | Dynamic resource allocation claims of the pod, such as a GPU. Reference them in `resources.claims`. |
| server.resources | object | `{}` | Resource requests and limits. |
| server.runtimeClassName | string | `""` | RuntimeClass of the pod, for example `nvidia` for hardware transcoding. |
| server.securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]}}` | Container security context. |
| server.service.annotations | object | `{}` | Service annotations. |
| server.service.port | int | `2283` | Service port. |
| server.service.type | string | `"ClusterIP"` | Service type. |
| server.startupProbe | object | `{"failureThreshold":360,"httpGet":{"path":"/api/server/ping","port":"http"},"periodSeconds":10,"timeoutSeconds":2}` | Startup probe. The server runs database migrations and vector reindexing before it listens, so it allows 60 minutes. |
| server.strategy | object | `{"type":"Recreate"}` | Deployment update strategy. `Recreate` keeps two pods from mounting a ReadWriteOnce claim at the same time. |
| server.tolerations | list | `[]` | Tolerations. |
| server.topologySpreadConstraints | list | `[]` | Topology spread constraints. Select the pods with the `app.kubernetes.io/instance` and `app.kubernetes.io/component` labels. |
| server.volumeMounts | list | `[]` | Additional volume mounts of the server container. |
| server.volumes | list | `[]` | Additional volumes. |
| tests.image.pullPolicy | string | `"IfNotPresent"` | Pull policy of the `helm test` image. |
| tests.image.repository | string | `"mirror.gcr.io/curlimages/curl"` | Image of the `helm test` pod. |
| tests.image.tag | string | `"latest"` | Tag of the `helm test` image. |

---
sidebar_position: 40
---

# Kubernetes

You can deploy Immich on Kubernetes using the official Helm chart, published at `oci://ghcr.io/immich-app/charts/immich`. Its versions follow Immich releases. See [the chart's README](https://github.com/immich-app/immich/blob/main/charts/immich/README.md) for installation, PostgreSQL with CloudNativePG, and all of its values.

The chart replaces the one from [immich-charts](https://github.com/immich-app/immich-charts) and cannot upgrade its releases in place.

You can view some [examples](https://kubesearch.dev/#/immich) of how other people run Immich on Kubernetes, using the official chart or otherwise.

:::caution DNS in Alpine containers
Immich makes use of Alpine container images. These can encounter [a DNS resolution bug](https://stackoverflow.com/a/65593511) on Kubernetes clusters if the host
nodes have a search domain set, like:

```
$ cat /etc/resolv.conf
search home.lan
nameserver 192.168.1.1
```

:::

# Minecraft Server Helm Chart (K3s)

A reusable, hardened Helm chart for running a persistent **Paper** Minecraft server (`itzg/minecraft-server`) on **K3s** or single-node Kubernetes clusters.

## Features

* **Persistent storage:** Unconditional `local-path` PVC mounted at `/data`, with `helm.sh/resource-policy: keep` enabled by default (`persistence.keepOnUninstall: true`).
* **Hardening defaults:** Toggleable `NetworkPolicy`, `podSecurityContext` / `securityContext` pass-throughs, and strict `values.schema.json` validation that rejects unknown settings.
* **Clean extension hooks:** `extraEnv`, `extraVolumes`, `extraVolumeMounts`, and `extraContainers` allow attaching secrets, config maps, or sidecars/relays without modifying chart templates.
* **Pi-friendly image defaults:** `image.pullPolicy` defaults to `IfNotPresent` to avoid redundant large image pulls on restart.

## Repository Layout

```text
minecraft-k3s/
├── .github/
│   └── workflows/
│       ├── helm-lint.yml
│       └── release-chart.yml
├── Makefile
├── README.md
└── charts/
    └── minecraft-server/
        ├── Chart.yaml
        ├── values.yaml
        ├── values.schema.json
        └── templates/
            ├── _helpers.tpl
            ├── pvc.yaml
            ├── statefulset.yaml
            ├── service.yaml
            ├── service-headless.yaml
            ├── networkpolicy.yaml
            └── NOTES.txt
```

## Quick Start

### 1. Deploy With Default `values.yaml`

```bash
kubectl create namespace minecraft --dry-run=client -o yaml | kubectl apply -f -

helm upgrade --install minecraft ./charts/minecraft-server \
  --namespace minecraft
```

### 2. Deploy With Environment-Specific Overrides (Recommended)

Keep server-specific configuration (hardware tuning, plugin lists, `NodePort`, whitelists, relay hooks) in a **separate private repository** or a gitignored local file (`values.local.yaml`), and layer it on top of the chart defaults:

```bash
helm upgrade --install minecraft ./charts/minecraft-server \
  --namespace minecraft \
  -f /path/to/your-private-ops-repo/values-prod.yaml
```

> **Note:** Keep credentials (RCON passwords, VPS relay tokens) in Kubernetes `Secret`s rather than committing them to any Git repository—public or private.

## Configuration Overview

| Key | Default | Purpose |
| --- | --- | --- |
| `fullnameOverride` | `""` | Name for all resources, instead of the release name. Changing it on an existing install also changes which world volume is used; see [Renaming an existing install](#renaming-an-existing-install). |
| `image.tag` | `2026.12.1-java25` | Pinned `itzg/minecraft-server` release. |
| `image.pullPolicy` | `IfNotPresent` | Avoids re-pulling `itzg/minecraft-server` on every restart. |
| `minecraft.plugins.modrinthProjects` | `[]` | List of Modrinth project slugs, optionally pinned to a version (e.g., `["viaversion", "coreprotect:25.0"]`). |
| `minecraft.whitelist` | `[]` | List of player names. When set, it replaces the server's whitelist on every start. |
| `terminationGracePeriodSeconds` | `120` | Time allowed for a clean shutdown. `STOP_DURATION` is set to 10 seconds less. |
| `persistence.storageClassName` | `local-path` | StorageClass for world data at `/data`. |
| `persistence.keepOnUninstall` | `true` | Adds `helm.sh/resource-policy: keep` to prevent Helm from deleting the PVC on uninstall. |
| `networkPolicy.enabled` | `true` | Toggles `templates/networkpolicy.yaml`. |
| `automountServiceAccountToken` | `false` | Whether the pod gets a Kubernetes API token. The server does not need one. |
| `hostUsers` | `true` | Set to `false` to run the pod in its own user namespace, so its users map to unprivileged IDs on the host. Needs support from the cluster and storage. |
| `podSecurityContext` / `securityContext` | `{}` | Optional pod and container security hardening overrides. |
| `extraEnv`, `extraVolumes`, `extraVolumeMounts` | `[]` | Pass-through hooks for secrets, config maps, or future TCP relays. |
| `extraContainers` | `[]` | Sidecar containers added to the server pod, such as backups. |

## Upgrading

### To 0.3.0

Back up your world first; the upgrade restarts the server.

**Resources have shorter names.** They are now named after the release, so release `minecraft` gives the pod `minecraft-0` instead of `minecraft-minecraft-server-0`. The volume claim holding your world is renamed too, so choose one of these before upgrading:

* **Keep your current names (simplest):** set `fullnameOverride` to the old name, such as `minecraft-minecraft-server`. Nothing else is needed.
* **Switch to the new names:** follow [Renaming an existing install](#renaming-an-existing-install).

If you do neither, the chart stops the upgrade before changing anything. That check needs access to the cluster, so it **does not work** with tools that only render the chart, such as `helm template` or Argo CD. With those, the server could start with a new, empty world.

Also check your values for these changes:

* **Unknown settings are rejected.** A misspelled or unsupported key now fails the upgrade instead of being ignored.
* **The default image is pinned** to a release instead of `latest`. Set `image.tag` to use a different one.
* **The pod no longer gets a Kubernetes API token.** Set `automountServiceAccountToken: true` if a sidecar needs it.
* **Shutdown can take up to 120 seconds**, set by `terminationGracePeriodSeconds`.

### Renaming an existing install

Renaming an install also renames its volume claim. To keep your world, move its volume to the new claim. This example moves release `minecraft` from the names used before 0.3.0 to the current ones. If a GitOps tool manages the release, pause it first.

1. Back up the world and copy the backup to another machine.
2. Keep the volume when its claim is deleted. Continue only if this prints `Retain`:

   ```bash
   PV=$(kubectl get pvc -n minecraft minecraft-minecraft-server-data -o jsonpath='{.spec.volumeName}')
   kubectl patch pv "$PV" -p '{"spec":{"persistentVolumeReclaimPolicy":"Retain"}}'
   kubectl get pv "$PV" -o jsonpath='{.spec.persistentVolumeReclaimPolicy}{"\n"}'
   ```

3. Uninstall the release, wait for the pod to stop, and delete the old claim:

   ```bash
   helm uninstall minecraft -n minecraft
   kubectl wait -n minecraft --for=delete pod/minecraft-minecraft-server-0 --timeout=180s
   kubectl delete pvc -n minecraft minecraft-minecraft-server-data
   ```

4. Reserve the volume for the new claim. Continue only if its status is `Available`:

   ```bash
   kubectl patch pv "$PV" --type=json -p '[{"op":"replace","path":"/spec/claimRef","value":{"apiVersion":"v1","kind":"PersistentVolumeClaim","namespace":"minecraft","name":"minecraft-data"}}]'
   kubectl get pv "$PV"
   ```

5. Install again, without `fullnameOverride` in your values. Check that `minecraft-data` is bound to the same volume:

   ```bash
   helm upgrade --install minecraft ./charts/minecraft-server -n minecraft -f your-values.yaml
   kubectl get pvc -n minecraft minecraft-data
   ```

## Linting & Validation

Run local checks before opening a pull request:

```bash
# Validate JSON Schema syntax directly
python3 -m json.tool charts/minecraft-server/values.schema.json > /dev/null

# Lint chart with defaults
helm lint ./charts/minecraft-server

# Render templates (NetworkPolicy enabled and disabled)
helm template mc ./charts/minecraft-server --namespace minecraft > /dev/null
helm template mc ./charts/minecraft-server --namespace minecraft --set networkPolicy.enabled=false > /dev/null
```

### GitHub Actions CI

`.github/workflows/helm-lint.yml` runs `helm lint` and `helm template` checks on pull requests touching `charts/minecraft-server/**` and on pushes to `main`.

## Chart Metadata & Icon

`charts/minecraft-server/Chart.yaml` supports an optional HTTPS `icon` URL (for example, a square image in `assets/minecraft-icon.png` referenced via `raw.githubusercontent.com`). Leaving it unset only produces a cosmetic `[INFO]` notice during `helm lint` and does not block rendering or deployments.

## Operational Checks

With the release name `minecraft` used above, the pod is `minecraft-0`.

```bash
# Watch server startup logs
kubectl logs -n minecraft -f minecraft-0

# Check loaded plugins via RCON
kubectl exec -n minecraft -it minecraft-0 -- rcon-cli plugins

# Add a player to the whitelist (only if minecraft.whitelist is empty;
# otherwise add them there, or the change is reset on restart)
kubectl exec -n minecraft -it minecraft-0 -- rcon-cli whitelist add <username>
```

## AI Usage

Portions of this repository—including Helm chart scaffolding, `values.schema.json` validation rules, `NetworkPolicy` and `securityContext` hardening configurations, GitHub Actions CI workflows, and documentation—were drafted with AI assistance. All manifests, values, and security settings are reviewed, linted, and tested against the target K3s cluster before deployment.

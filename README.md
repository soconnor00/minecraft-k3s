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
| `fullnameOverride` | `""` | Sets the exact name for all resources (e.g., `minecraft` gives the pod `minecraft-0`). Changing it on an existing install creates a new, empty world volume. |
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

With the release name `minecraft` used above, the pod is `minecraft-minecraft-server-0`.

```bash
# Watch server startup logs
kubectl logs -n minecraft -f minecraft-minecraft-server-0

# Check loaded plugins via RCON
kubectl exec -n minecraft -it minecraft-minecraft-server-0 -- rcon-cli plugins

# Add a player to the whitelist (only if minecraft.whitelist is empty;
# otherwise add them there, or the change is reset on restart)
kubectl exec -n minecraft -it minecraft-minecraft-server-0 -- rcon-cli whitelist add <username>
```

## AI Usage

Portions of this repository—including Helm chart scaffolding, `values.schema.json` validation rules, `NetworkPolicy` and `securityContext` hardening configurations, GitHub Actions CI workflows, and documentation—were drafted with AI assistance. All manifests, values, and security settings are reviewed, linted, and tested against the target K3s cluster before deployment.

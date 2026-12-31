# Minecraft Server Helm Chart (K3s)

A reusable, hardened Helm chart for running a persistent **Paper** Minecraft server (`itzg/minecraft-server`) on **K3s** or single-node Kubernetes clusters.

## Features

* **Persistent storage:** Unconditional `local-path` PVC mounted at `/data`, with `helm.sh/resource-policy: keep` enabled by default (`persistence.keepOnUninstall: true`).
* **Optional backups:** A built-in [`itzg/mc-backup`](https://github.com/itzg/docker-mc-backup) sidecar saves the world on a schedule, off by default. See [Backups](#backups).
* **Hardening defaults:** Runs as a non-root user with no extra privileges, with a toggleable `NetworkPolicy` and strict `values.schema.json` validation that rejects unknown settings.
* **Clean extension hooks:** `extraEnv`, `extraVolumes`, `extraVolumeMounts`, and `extraContainers` allow attaching secrets, config maps, or sidecars without modifying chart templates.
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
            ├── _backup.tpl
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

Install a published version of the chart, with no need to clone this repository. See [Releases](https://github.com/soconnor00/minecraft-k3s/releases) for the latest version:

```bash
helm upgrade --install minecraft oci://ghcr.io/soconnor00/charts/minecraft-server \
  --version 0.5.1 \
  --namespace minecraft --create-namespace
```

To install from a clone instead, replace the `oci://` address with `./charts/minecraft-server` and leave out `--version`.

The whitelist is on and empty by default, so nobody can join until you [add players](#operational-checks). Players on your network connect to `<node-ip>:30565`.

### 2. Deploy With Environment-Specific Overrides (Recommended)

Keep server-specific configuration (hardware tuning, plugin lists, `NodePort`, whitelists) in a **separate private repository** or a gitignored local file (`values.local.yaml`), and layer it on top of the chart defaults:

```bash
helm upgrade --install minecraft oci://ghcr.io/soconnor00/charts/minecraft-server \
  --version 0.5.1 \
  --namespace minecraft --create-namespace \
  -f /path/to/your-private-ops-repo/values-prod.yaml
```

> **Note:** Keep credentials (RCON passwords, tunnel keys) in Kubernetes `Secret`s rather than committing them to any Git repository—public or private.

## Configuration Overview

| Key | Default | Purpose |
| --- | --- | --- |
| `fullnameOverride` | `""` | Name for all resources, instead of the release name. Changing it on an existing install also changes which world volume is used; see [Renaming an existing install](#renaming-an-existing-install). |
| `image.tag` | `2026.12.1-java25` | Pinned `itzg/minecraft-server` release. |
| `image.pullPolicy` | `IfNotPresent` | Avoids re-pulling `itzg/minecraft-server` on every restart. |
| `minecraft.version` | `26.3` | Minecraft version. Back up first: a newer version upgrades the world, which can't be undone by changing it back. |
| `minecraft.paperBuild` | `""` | Paper build to run, such as `"278"`. Uses the latest build for `minecraft.version` when empty. Change both together. Only applies when `minecraft.type` is `PAPER`. |
| `minecraft.memory` | `2G` | Java heap size. Keep it well below `resources.limits.memory`, since Java needs extra memory on top. |
| `minecraft.onlineMode` | `true` | Checks that players own the account they join with. The whitelist can't be trusted without it. |
| `minecraft.enableWhitelist` | `true` | Only lets whitelisted players join. |
| `minecraft.motd` | `""` | Message in the server list. Use `§` codes for colors and `\n` for a second line. |
| `minecraft.hideOnlinePlayers` | `null` | Set to `true` to show only the player count in the server list, not names. |
| `minecraft.icon.url` | `""` | Address of an image to use as the server icon. |
| `minecraft.icon.configMap` / `minecraft.icon.key` | `""` / `server-icon.png` | Use an image stored in a ConfigMap instead; see [Server Icon](#server-icon). |
| `minecraft.plugins.modrinthProjects` | `[]` | List of Modrinth project slugs, optionally pinned to a version (e.g., `["viaversion", "coreprotect:25.0"]`). |
| `minecraft.whitelist` | `[]` | List of player names. When set, it replaces the server's whitelist on every start. |
| `resources` | 2560Mi / 3072Mi memory | CPU and memory requests and limits. |
| `service.type` / `service.nodePort` | `NodePort` / `30565` | How the server is exposed on your network, and on which port. |
| `terminationGracePeriodSeconds` | `120` | Time allowed for a clean shutdown. `STOP_DURATION` is set to 10 seconds less. |
| `persistence.storageClassName` | `local-path` | StorageClass for world data at `/data`. |
| `persistence.keepOnUninstall` | `true` | Adds `helm.sh/resource-policy: keep` to prevent Helm from deleting the PVC on uninstall. |
| `backup.enabled` | `false` | Adds a backup sidecar; see [Backups](#backups). |
| `backup.secrets` | `[]` | Secrets whose keys are passed to the backup container as environment variables. Use a name, or `name` and `optional: true` for one that may not exist. |
| `backup.env` | restic, every 24h | Environment variables for the backup container. |
| `backup.image`, `backup.resources`, `backup.extraVolumeMounts` | see `values.yaml` | Image, resources and extra mounts for the backup container. |
| `networkPolicy.enabled` | `true` | Only allows incoming connections to the Minecraft port, and outgoing ones to DNS and public ports 80 and 443. Applies to sidecars too. |
| `networkPolicy.extraEgress` | `[]` | Extra outgoing connections to allow; see [Allowing More Outgoing Connections](#allowing-more-outgoing-connections). |
| `automountServiceAccountToken` | `false` | Whether the pod gets a Kubernetes API token. The server does not need one. |
| `hostUsers` | `true` | Set to `false` to run the pod in its own user namespace, so its users map to unprivileged IDs on the host. Needs support from the cluster and storage. |
| `podSecurityContext` | user, group and `fsGroup` 1000, `RuntimeDefault` seccomp | Pod security settings. Yours are merged with the defaults. |
| `securityContext` | non-root, no privilege escalation, no capabilities | Security settings for the Minecraft and backup containers. Yours are merged with the defaults. |
| `extraEnv`, `extraVolumes`, `extraVolumeMounts` | `[]` | Pass-through hooks for secrets, config maps, and extra volumes. |
| `extraContainers` | `[]` | Sidecar containers added to the server pod. For backups, use `backup` instead. |

### Server Icon

Store a 64×64 PNG in a ConfigMap, in the same namespace as the server:

```bash
kubectl create configmap minecraft-icon -n minecraft --from-file=server-icon.png
```

Then set it in your values:

```yaml
minecraft:
  icon:
    configMap: minecraft-icon
```

Restart the server after changing the image. If you deploy the image with Flux, add it to `.sourceignore` with a leading `!`, because Flux skips `.png` files by default.

Clearing `motd`, `hideOnlinePlayers` or `icon` leaves the last value in the world volume. To undo one, set a new value instead, such as `hideOnlinePlayers: false`.

## Backups

Backups are off by default. When enabled, a sidecar uses [restic](https://restic.net) to save an encrypted copy of the world five minutes after each server start, then every 24 hours. It keeps 7 daily, 4 weekly and 6 monthly backups.

1. Create a Secret with your storage details. This example is for S3-compatible storage such as Backblaze B2:

   ```bash
   (
     read -rp  "Repository (s3:https://<endpoint>/<bucket>/minecraft): " R
     read -rp  "Access key ID: " K
     read -rsp "Secret access key (hidden): " A; echo
     read -rsp "Restic password (hidden): " P; echo
     kubectl create secret generic minecraft-backup -n minecraft --from-env-file=/dev/stdin <<EOF
   RESTIC_REPOSITORY=$R
   AWS_ACCESS_KEY_ID=$K
   AWS_SECRET_ACCESS_KEY=$A
   RESTIC_PASSWORD=$P
   EOF
   )
   ```

   Choose your own restic password and keep a copy somewhere other than the server. **Without it, the backups cannot be opened.**

2. Turn backups on in your values. This restarts the server:

   ```yaml
   backup:
     enabled: true
     secrets:
       - minecraft-backup
   ```

3. Check that it works:

   ```bash
   kubectl logs -n minecraft minecraft-0 -c backup
   kubectl exec -n minecraft minecraft-0 -c backup -- restic snapshots
   kubectl exec -n minecraft minecraft-0 -c backup -- backup now
   ```

Try restoring a backup before you rely on it.

### Customizing Backups

`backup.env` accepts any [`mc-backup` environment variable](https://github.com/itzg/docker-mc-backup#environment-variables). Yours are merged with the chart's defaults, so only list what you want to change. Set one to `null` to use `mc-backup`'s own default instead:

```yaml
backup:
  env:
    BACKUP_INTERVAL: 6h
    PAUSE_IF_NO_PLAYERS: true
    PRUNE_RESTIC_RETENTION: "--keep-daily 14"
    EXCLUDES: null
```

Put passwords and keys in a Secret, not in `backup.env`.

* **Excluded files:** by default, `.jar` files, logs and caches are not backed up. If you add plugins or mods by hand, keep your own copies, or set `EXCLUDES` to `""` to back up everything.
* **Failure alerts:** add `HEALTHCHECK_URL` to one of your Secrets, set to a [healthchecks.io](https://healthchecks.io) ping URL, to report the result of each backup. Setting your own `POST_BACKUP_SCRIPT` replaces this. If you keep it in a separate Secret, mark that Secret as optional so the server can start without it:

  ```yaml
  backup:
    secrets:
      - minecraft-backup
      - name: minecraft-backup-alerts
        optional: true
  ```

* **Other methods:** set `BACKUP_METHOD`. Methods that write to a folder, such as `tar`, need a volume mounted at `/backups` using `extraVolumes` and `backup.extraVolumeMounts`.
* **Network access:** the chart's `NetworkPolicy` only allows public ports 80 and 443, so SFTP and storage on your own network are blocked unless you [allow them](#allowing-more-outgoing-connections). SFTP also needs an SSH key and known host mounted in the backup container.
* **When something is wrong:** a failed backup is retried after five minutes and does not affect players. A Secret that does not exist stops the whole pod from becoming ready, so create it first or mark it as optional.

## Allowing More Outgoing Connections

The server can only connect out to DNS and to public addresses on ports 80 and 443. To allow more, such as a NAS for backups or a database for a plugin, add standard Kubernetes egress rules:

```yaml
networkPolicy:
  extraEgress:
    - to:
        - ipBlock:
            cidr: 192.168.1.50/32
      ports:
        - protocol: TCP
          port: 22
```

These rules apply to the whole pod, including Minecraft and its plugins, so name a single address and port where you can. A rule without `to` allows that port to every address, and one without `ports` allows every port.

## Access From Outside Your Network

A tunnel service such as [playit.gg](https://playit.gg) lets friends join without opening a port on your router or sharing your home IP address. The chart does not include one.

Run the tunnel agent as its own Deployment in a separate namespace, not in `extraContainers`. The chart's `NetworkPolicy` also applies to sidecars and blocks the ports many tunnels need. Keeping the agent separate also keeps it away from your world files and RCON.

Point the tunnel at the server's address inside the cluster, which is `<release>.<namespace>.svc.cluster.local:25565`. For the Quick Start install:

```text
minecraft.minecraft.svc.cluster.local:25565
```

Before sharing the address:

* **Keep `minecraft.onlineMode` and `minecraft.enableWhitelist` set to `true`.** Anyone can find a public address, and these are what keep strangers out.
* **Don't rely on IP bans.** All players can appear to come from the tunnel agent's IP address, so banning one could block everyone.
* **Limit what the agent can reach.** Give it a `NetworkPolicy` that only allows DNS, the Minecraft port and the public internet.

## Upgrading

### To 0.6.0

Back up your world first; the upgrade restarts the server.

**The server no longer starts as root.** It now runs as user and group 1000 from the start, with no extra privileges. Before, the default image started as root and then switched to user 1000, so most worlds already belong to the right user. Check before upgrading:

```bash
kubectl exec -n minecraft minecraft-0 -c minecraft -- find /data -mindepth 1 ! -user 1000
```

If this prints nothing, you can upgrade. If it lists files, the server may not be able to write to them, so do one of these:

* **Keep your current user:** if you run the server as a different user, such as with `UID` and `GID` in `extraEnv`, set the IDs here instead. Those variables no longer have any effect:

  ```yaml
  podSecurityContext:
    runAsUser: 1001
    runAsGroup: 1001
    fsGroup: 1001
  ```

* **Go back to the old behavior:** use `null`, because `{}` keeps the defaults:

  ```yaml
  podSecurityContext: null
  securityContext: null
  ```

If you use backups that write to a folder, such as `tar`, that folder must also be writable by the same user. Containers in `extraContainers` get the pod settings too, unless they set their own.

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

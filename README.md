# KubeWatch

A lightweight, native desktop client for browsing and managing Kubernetes clusters, built with Qt 6 and C++23.
KubeWatch wraps `kubectl` behind a fast, resizable, sortable/filterable table UI so you can inspect cluster state
without leaving a GUI, while still landing back on `kubectl`/`aws` for every actual cluster call.

## Features

- **Cluster navigation tree** — Pods, Deployments, StatefulSets, DaemonSets, Jobs, Services, Ingresses, ConfigMaps,
  Secrets, PersistentVolumeClaims, Nodes and Namespaces, grouped under Workloads / Service / Config and Storage /
  Cluster.
- **Context & namespace switcher** — pick the active kubeconfig context and namespace (or "All namespaces") from the
  toolbar; the selection is remembered across restarts.
- **Sortable, paginated, filterable tables** — every resource list supports column sorting, a configurable page size,
  and a name-prefix search box.
- **Health traffic light** — Pods, Deployments and Jobs show a red/orange/green status light at a glance (pod not
  running, fewer ready replicas than desired, job failed/suspended, etc.).
- **Resource detail dialogs** — double-click a row to open a Kubernetes-Dashboard-style detail view (Metadata,
  resource info, conditions, replica sets, events, ...) for Pods, Deployments, Jobs, Services, Ingresses, Nodes and
  Namespaces.
- **Row actions** — right-click a row for **Edit** (opens the live YAML in an editor and applies it via `kubectl` on
  save), **Delete** (with confirmation), and **Logs** (for Pods, and for Jobs via their owned Pods).
- **Live log panel** — a dockable log pane at the bottom of the window with auto-scroll toggle and copy-to-clipboard.
- **OneLogin / AWS SSO sign-in** — authenticates against OneLogin (SAML + MFA/OTP), then calls AWS STS
  `AssumeRoleWithSAML` to mint short-lived AWS credentials, which are wired into `kubectl`'s exec-based auth plugin
  for EKS clusters.
- **Auto-update checks** — polls a `version.txt` published on GitHub Pages, both periodically and on demand from the
  toolbar, with a one-click download link.
- **Material dark UI** in Qt Quick, with an overview page and settings (page size, auto-refresh, OneLogin) kept
  in a local JSON config file.

## Requirements

- `kubectl`, configured with the context(s) you want to browse, available on `PATH`.
- `aws` CLI available on `PATH` if you use the OneLogin/AWS SSO sign-in flow (needed for `AssumeRoleWithSAML`).
- Windows, macOS or Linux with a Qt 6.10+ runtime (bundled by the installer builds).

## Installation

Download the latest installer/package for your platform from the
[GitHub Releases](https://github.com/jensvogt/kubewatch/releases) page (Windows/macOS/Linux builds are produced by
CI using the Qt Installer Framework). KubeWatch checks for new versions on startup and offers to download updates
from the same place.

### Debian / Ubuntu (APT)

On Debian, Ubuntu and their derivatives (amd64), install from the APT repository so that new versions arrive with
the usual system updates:

```bash
sudo install -d -m 0755 /etc/apt/keyrings
curl -fsSL https://jensvogt.github.io/kubewatch/apt/kubewatch.gpg | sudo tee /etc/apt/keyrings/kubewatch.gpg > /dev/null
echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/kubewatch.gpg] https://jensvogt.github.io/kubewatch/apt stable main" \
  | sudo tee /etc/apt/sources.list.d/kubewatch.list
sudo apt update
sudo apt install kubewatch
```

From then on, `sudo apt update && sudo apt upgrade` updates KubeWatch along with everything else. The application
installs to `/usr/local/kubewatch` and adds a desktop entry.

### macOS

The macOS build is a DMG for Apple Silicon (arm64) Macs. To download the latest version and install it from the
terminal:

```bash
VERSION=$(curl -fsSL https://jensvogt.github.io/kubewatch/version.txt)
curl -fLO "https://jensvogt.github.io/kubewatch/kubewatch-${VERSION}-macos.dmg"
hdiutil attach "kubewatch-${VERSION}-macos.dmg" -nobrowse -mountpoint /Volumes/kubewatch
rm -rf /Applications/kubewatch.app        # only when updating an earlier version
ditto /Volumes/kubewatch/kubewatch.app /Applications/kubewatch.app
hdiutil detach /Volumes/kubewatch
rm "kubewatch-${VERSION}-macos.dmg"
open /Applications/kubewatch.app
```

To update later, run the same commands again.

> **"kubewatch" is damaged and can't be opened / Apple could not verify "kubewatch"**
>
> The app is signed locally but not notarized by Apple. macOS therefore blocks it when it carries the
> `com.apple.quarantine` attribute, which browsers (and AirDrop, mail etc.) attach to everything they download.
> `curl` does not set it, so the commands above are not affected. If you downloaded the DMG with a browser and
> macOS refuses to open the app, remove the attribute once after copying the app to `/Applications`:
>
> ```bash
> xattr -dr com.apple.quarantine /Applications/kubewatch.app
> ```
>
> `xattr -l /Applications/kubewatch.app` shows whether the attribute is still there. Only do this for an app
> you downloaded from the official release page.

## Building from source

Requirements: CMake 3.28+, a C++23 compiler (MSVC, Clang or GCC), and Qt 6.5+ (Core, Gui, Network, Svg, Qml, Quick, QuickControls2).

```bash
cmake -S . -B build -DCMAKE_PREFIX_PATH=/path/to/Qt/6.x.y/<kit>
cmake --build build --target kubewatch
```

On Windows with MSVC, run this from a Developer Command Prompt (or after sourcing `vcvars64.bat`) so the standard
library headers resolve correctly. The build copies the required Qt runtime DLLs and platform/icon-engine/TLS
plugins next to the executable automatically.

## Configuration

On first launch, KubeWatch writes a small JSON config file to `~/.kubewatch/kubewatch.json`:

```json
{
  "ui": {
    "style-type": "dark",
    "page-size": 25,
    "busy-indicator-delay-ms": 500
  },
  "general": {
    "update-check-period": 86400
  }
}
```

| Key | Description |
|---|---|
| `ui.page-size` | Default rows per page for resource tables. |
| `general.update-check-period` | Seconds between background update checks. |

The last-used context, namespace and navigation selection are also persisted here automatically.

## Usage

1. On startup, sign in via the OneLogin dialog (user, password, then the MFA code). OneLogin and AWS settings
   can be changed on the **Settings** page.
2. Pick a **Context** and **Namespace** from the top bar. Switching to a context whose AWS session is still
   valid needs no new login; an expired session prompts for one.
3. Start from the **Overview** page, or pick a resource type in the side navigation.
4. Use the search box above a table to filter, click column headers to sort, and use the pager to move
   between pages.
5. Click a row for its details page, or right-click for **Edit** / **Delete** / **Logs** / **Restart** /
   **Scale**.
6. Watch the log panel at the bottom (toggle it from the top bar) for a live feed of activity.

## Project layout

```
main.cpp                 Application setup, exposes the C++ objects to QML
include/, src/
  AppSettings             Settings shown and edited in QML, stored in ~/.kubewatch/kubewatch.json
  kubectl/                KubeClient (the QML-facing client), kubectl/REST access, list-row shaping
  onelogin/               OneLogin SAML + AWS STS login
  utils/                  Formatting helpers, config, logging, update checker
qml/
  Main.qml                Window, top bar, routing, dialogs
  pages/                  Overview, resource lists, per-kind details pages, logs, settings
  components/             Side navigation, tables, cards, dialogs, formatting helpers
installer/                Qt Installer Framework packaging config
resources/                Application icon
```

## Versioning & releases

KubeWatch uses [release-please](https://github.com/googleapis/release-please) with conventional commits to manage
versioning and `CHANGELOG.md`; merges to `master` that warrant a release are built and packaged for Windows, macOS
and Linux by GitHub Actions.

The Linux `.deb` is also published as a signed APT repository under `/apt` on GitHub Pages. It is signed with the
key in the `APT_GPG_PRIVATE_KEY` repository secret (plus `APT_GPG_PASSPHRASE` if the key has one); without that
secret the release is published without the repository. One-time setup:

```bash
gpg --batch --pinentry-mode loopback --passphrase= --quick-gen-key "KubeWatch APT repository" ed25519 sign never
gpg --armor --output apt-signing-key.asc --export-secret-keys "KubeWatch APT repository"
gh secret set APT_GPG_PRIVATE_KEY < apt-signing-key.asc   # PowerShell: cmd /c "gh secret set APT_GPG_PRIVATE_KEY < apt-signing-key.asc"
```

These work in bash and in PowerShell (`--passphrase=` instead of `--passphrase ''`, which Windows PowerShell would
drop). Don't pipe the export straight into `gh` in Windows PowerShell: it puts a byte order mark in front of the
key. Move `apt-signing-key.asc` somewhere safe afterwards - it is the unencrypted private key. If the key has a
passphrase, store it in the `APT_GPG_PASSPHRASE` secret.

Keep that key for good (back it up): installs trust the key they downloaded, so a new key means every user has to
fetch it again before `apt update` accepts the repository.

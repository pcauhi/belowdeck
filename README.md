<p align="center">
  <img src="docs/images/icon.png" width="128" alt="Belowdeck icon">
</p>

<h1 align="center">Belowdeck</h1>

<p align="center">
  <b>Everything running under your Mac, one glass menu away.</b><br>
  A native macOS menu bar app and dashboard for Lima VMs, Docker containers (Colima, OrbStack, Docker Desktop),
  launchd background jobs, listening ports and HTTP checks, on this Mac and on your other Macs over SSH.
</p>

<p align="center">
  <a href="#install">Install</a> · <a href="#how-it-works">How it works</a> · <a href="#security-model">Security</a> ·
  <a href="#contributions-welcome">Contribute</a>
</p>

<p align="center">
  <img src="docs/images/dashboard-dark.png" width="860" alt="Dashboard in dark mode: containers with live stats">
  <br>
  <img src="docs/images/dashboard-light.png" width="860" alt="Dashboard in light mode: containers with live stats">
</p>

<p align="center">
  <img src="docs/images/panel-dark.png" width="300" alt="Menu bar panel, dark">
  &nbsp;
  <img src="docs/images/panel-light.png" width="300" alt="Menu bar panel, light">
</p>

<p align="center">
  <img src="docs/images/vm-dark.png" width="425" alt="A Lima VM and the services inside it, dark">
  &nbsp;
  <img src="docs/images/vm-light.png" width="425" alt="A Lima VM and the services inside it, light">
  <br>
  <sub>Every screenshot is the app's <code>--demo</code> mode: made-up machines, apps and ports.</sub>
</p>

---

## The story

My Macs run more than I can see: Linux VMs, containers, launchd jobs I wrote months ago, a database, a preview server.
Each tool has its own CLI, and only some of them have a window. When something quietly stopped, I found out days later.

So I asked [Claude Code](https://claude.com/claude-code) for one place that shows all of it, for every Mac I own, with a
dot that turns red when something needs me. That's Belowdeck: the part of the ship you don't see, but that keeps it going.

---

## What it does

- **Menu bar icon** that tells you at a glance: plain when all is good, a red count when something is down, an orange
  mark when Belowdeck itself needs you (a bad config, a production machine not answering).
- **The Mac itself** on each machine's card: CPU, GPU and memory with small graphs, and disk space. The icon warns
  when a disk is over 90% full or memory is running short.
- **Panel** grouped by machine: Computers (Lima VMs), Apps (containers), Background jobs (launchd) and Checks, with
  sparklines, and a detail view with stats, services and logs without leaving the menu. The panel is its own window
  that always fits its content.
- **Product marks** next to what Belowdeck recognises: Postgres, Redis, Mattermost, Ubuntu, Colima, Lima, Hermes and
  about 40 more, matched from the image, container name, launchd label, systemd unit or VM. Anything unknown gets a
  plain symbol in the same tile. Sources and licences are in [Resources/Brands/NOTICE.md](Resources/Brands/NOTICE.md).
- **Dashboard** with three panes in Liquid Glass (macOS 26, with a material fallback on 15):
  - **Apps:** containers grouped by Compose project, volumes, images, builds, networks.
  - **Computers:** Lima VMs with the systemd services inside them, disks, OS images, snapshots
    (honest about vz VMs, which `limactl` can't snapshot). Colima's own VM shows up too, marked as Colima's.
  - **This machine:** launchd jobs (filtered by label), listening TCP ports, HTTP checks.
  - **History:** what changed (Activity) and every action you ran (Action log).
  - Detail pane with **Info**, live **Stats** graphs and **Logs** (docker logs, journalctl inside the VM, a job's log file).
- **Several Macs.** Each machine is local or an SSH host from your own `~/.ssh/config`. Belowdeck sends one read-only
  script per poll over a shared connection (`ControlMaster`, `BatchMode`), using your ssh agent. It stores no secrets.
- **Settings window** (the gear, or ⌘,): Open at login, Dock icon, refresh intervals, a global dashboard shortcut,
  machines, HTTP checks, launchd filters and which machines allow actions.
- **Read only by default.** Start, stop and restart only on machines where you set `"allowActions": true`, only on
  things Belowdeck actually saw, and always behind a sheet that shows the exact command. Machines with
  `"role": "production"` are always view only. Every action is written to `actions.log`.

## Requirements

- **macOS 15 or later.** Liquid Glass needs macOS 26; macOS 15 gets a material fallback.
- **Swift 6** to build (Xcode 16+ or the Command Line Tools).
- Any of these, only for what you want to see: [Lima](https://lima-vm.io) (`limactl`), a Docker CLI
  ([Colima](https://github.com/abiosoft/colima), OrbStack or Docker Desktop). launchd and ports need nothing extra.
- For other machines: SSH key login that already works from Terminal.

## Install

There is no prebuilt, signed or notarised download yet, so build it from source:

```bash
git clone https://github.com/pcauhi/belowdeck.git
cd belowdeck
scripts/bundle.sh --install     # builds Belowdeck.app, copies it to /Applications and opens it
```

The app is ad-hoc signed. The first time, macOS may ask you to allow it in **System Settings → Privacy & Security**.
To uninstall, quit it, then delete `/Applications/Belowdeck.app` and `~/Library/Application Support/Belowdeck`.

> **Building without Xcode:** the Command Line Tools for macOS 27 don't ship SwiftUI's macro plugin. `scripts/bundle.sh`
> picks a macOS 26 SDK for you when Xcode isn't installed.

To look around without reading anything on your Mac: `swift build && .build/debug/Belowdeck --demo --preview-dashboard`.

## Usage

1. Click the menu bar icon for the panel. Plain means all is good, a red count means something is down.
2. Click a row for stats, services and logs. **Open Dashboard** (⌘D) gives the full three pane view.
3. Open Settings (the gear, or ⌘,) to add machines, HTTP checks and launchd filters.
4. Want start, stop and restart? Turn on actions for that machine. Each one asks first and shows the exact command.

## Configuration

On first launch Belowdeck writes `~/Library/Application Support/Belowdeck/config.json` with this Mac only. The gear in
the panel opens Settings, which reads and writes that same file: it keeps your key order and any keys it doesn't know,
checks the result before saving, and makes one backup (`config.backup-<date>.json`) the first time it changes the file
in a session. You can still edit the file by hand; changes are picked up within a few seconds. A fuller example is in
[config.example.json](config.example.json):

```json
{
  "machines": [
    { "id": "dev",  "name": "Studio",   "connection": "local",            "allowActions": true },
    { "id": "prod", "name": "Prod mini", "connection": { "ssh": "prod-mini" }, "role": "production" }
  ],
  "launchd": { "labels": ["com.example.*"] },
  "checks":  [ { "name": "API health", "url": "http://127.0.0.1:8091/health" } ]
}
```

- `connection` is `"local"` or `{ "ssh": "<host alias from ~/.ssh/config>" }`. Key-based login only.
- `sources` limits what is read on a machine: any of `lima`, `docker`, `launchd`, `ports`.
- `launchd.labels` picks the jobs you care about (`*` wildcards). Empty shows everything but Apple's.
- `lima.units` names the systemd units to watch inside each VM; by default Belowdeck shows every non-stock service.

Your own logos live outside it too: put `acme.svg` (or `acme-light.svg` and `acme-dark.svg`) in
`~/Library/Application Support/Belowdeck/Brands/` and anything with "acme" in its name shows it. SVG, PNG or PDF,
read at launch.

Before contributing, turn on the leak check, which stops keys, private addresses and email addresses at `git push`:
`git config core.hooksPath .githooks`. List your own names and hosts, one per line, in
`~/.config/belowdeck/private-terms` and it stops those too.

Your `config.json` lives outside the repository. `config.json`, `config.local.json` and `.env` are also gitignored, so a
copy of your settings in a checkout isn't committed by accident.

### A server that reports about itself

For a production Linux VM you don't want to give a shell: on the server, make an SSH user whose key can only print a
report (`command="…",restrict`), in the same `@@bd:begin … @@bd:end` sections a poll returns (`lima.list`,
`lima.inside <name>`, `docker.ps`, `docker.stats`). Belowdeck sends its usual script, the server ignores it, and the
report is what you see. Add it like any SSH machine, with `"sources": ["lima", "docker"]` and `"role": "production"`.
A unit block may carry `Note=22 min ago`, shown in place of the unit state. There are no logs for such a machine.

An answer that finishes normally with no `host` section, listing exactly one VM and that VM's `lima.inside` section, is
taken to be about the server itself. The same goes for a fixed copy of the poll script that leaves `host` out.
Its card then shows load, memory and disk graphs, from the load, memory and disk lines after `@@bd:usage` in
`lima.inside` (`cat /proc/loadavg; free -b; df -B1 /`).

<p><img src="docs/images/server-light.png" width="380" alt="A server card with load, memory and disk graphs"></p>

## Security model

- **Read only by default.** The poll script only reads; a test fails if it gains a start, stop, restart,
  kill or delete command.
- **Actions are opt in per machine** (`allowActions`), never offered for `"role": "production"`, limited to names seen
  in the last poll, shell quoted, confirmed on a sheet showing the exact command, and logged to `actions.log`.
- **SSH is your SSH.** Belowdeck runs `/usr/bin/ssh` with `BatchMode=yes`, so your `~/.ssh/config`, keys and agent
  apply. It never asks for or stores a password or key.
- **Local data only.** No account, no telemetry, no update check. The only network requests are your SSH connections
  and the HTTP checks you configure.
- **Know the limit:** these rules are enforced by the app, not by the server. An SSH key that gives a shell still gives
  a shell. For a machine you care about, use a key that can only print a report (below).
- Logs shown in the app, and the output saved in `actions.log`, can contain whatever your services print. Check them
  before sharing a screenshot or a file.
- Inside a VM, reading a service's log and running a service action use `sudo -n`.

Found a problem? Please report it privately: see [SECURITY.md](SECURITY.md).

## Keyboard

| Keys | Where | Does |
| --- | --- | --- |
| ⌘D | Panel | Open the dashboard |
| ⌘, | Panel | Open Settings |
| Esc | Panel | Back from an item to the machine |
| ⌘F | Dashboard | Search the list (Esc clears it) |
| ↑ ↓ | Dashboard list | Move the selection |
| ← → | Dashboard list | Close or open a Compose project |
| ⌘1 to ⌘5 | Dashboard detail | Info, Stats, Logs, Terminal, Files |
| Return / Esc | Confirm sheet | Run the action / cancel |

Belowdeck follows Reduce Motion (cross-fades instead of slides) and Reduce Transparency (solid surfaces instead of
glass). Every row, button and graph has a VoiceOver label.

## How it works

```
 menu bar app ──► one poll script (read commands only) ──► /bin/sh -s            (this Mac)
      ▲                                              └──► ssh <host> /bin/sh -s  (another Mac)
      └────────────── sections of output, parsed into a snapshot ◄───┘
```

Each poll builds one shell script (`docker ps`, `limactl list`, `systemctl show` inside running VMs, `launchctl list`,
`lsof`), wraps every command in `@@bd:begin … @@bd:end` markers so one failure doesn't hide the rest, and parses what
comes back. Nothing is installed on the other machine and no port is opened. HTTP checks run from this Mac.

```
Sources/
  BelowdeckCore/             library, no UI
    Model/                   containers, VMs, services, jobs, ports, checks, snapshots
    Parsers/                 docker, limactl, systemctl, journalctl, launchctl and lsof output
    Runner/                  local and SSH runners, the batched poll script
    Policy/                  which actions are allowed, the exact commands, the action log
    Collector.swift          turns one poll into a machine snapshot
    Config/                  config.json model, and an order-keeping editor for Settings
    Brands.swift             which product mark goes with an image, label, unit or VM
  Belowdeck/                 the app: menu bar item and panel (AppKit + SwiftUI), dashboard, Settings
Resources/Brands/            the bundled marks and NOTICE.md
Tests/BelowdeckCoreTests/    parser tests on sample tool output with made-up names
```

Polls run every 5 s while the panel or dashboard is open and every 30 s otherwise. Heavier reads (volumes, images,
inside-VM services) run less often.

## FAQ

**Does it change anything on my Mac?** Not unless you turn on actions and confirm one. It writes its own config, backup,
`actions.log` and SSH connection sockets.

**Do I need Lima or Docker?** No. Missing tools are reported as not installed, and you can limit `sources` per machine.

**Does the other Mac need Belowdeck?** No. It only needs to accept your SSH key.

**Can it watch a Linux server?** The poll is made for Macs. A Linux server can be shown if it prints its own report (see
[above](#a-server-that-reports-about-itself)).

**Why are there no snapshots for my VM?** `limactl snapshot` doesn't work with the `vz` VM type.

**Is there a download?** Not yet. See the roadmap.

## Roadmap

- Signed and notarised releases
- Terminal and Files tabs in the dashboard (shown, not built yet)
- Notifications when something goes down
- More sources, such as Podman, Tart and UTM

## Contributions welcome

Bug reports, parser fixes, new sources and design fixes are all welcome. Start with [CONTRIBUTING.md](CONTRIBUTING.md)
and please follow the [Code of Conduct](CODE_OF_CONDUCT.md).

```bash
swift build
swift test
# Command Line Tools only (no Xcode): use a 26.x SDK and point at the testing macro plugin
SDKROOT=$(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX26*.sdk | tail -1) \
  swift test -Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
```

`.build/debug/Belowdeck --demo --preview-dashboard` opens the dashboard with placeholder data;
`--open-panel` opens the menu bar panel, `--preview-settings general` opens Settings on a pane, `--config <path>` uses
another config file, and `--poll-once` prints what one poll of each machine found. The header of
`Sources/Belowdeck/BelowdeckApp.swift` lists every flag.

Belowdeck is not affiliated with Docker, Colima, OrbStack, Lima, Apple or any other product whose mark it shows.
Product names are trademarks of their owners.

## License

[MIT](LICENSE). The bundled product marks keep their own terms: see [NOTICE.md](Resources/Brands/NOTICE.md).

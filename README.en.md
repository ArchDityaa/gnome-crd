<p align="center">
  <img src="docs/images/banner.svg" alt="RICH LINUX — GNOME 26 Wayland on Chrome Remote Desktop" width="900">
</p>

<p align="center">
  <a href="https://github.com/ArchDityaa/gnome-crd/actions/workflows/lint.yml"><img src="https://github.com/ArchDityaa/gnome-crd/actions/workflows/lint.yml/badge.svg" alt="Lint"></a>
  <a href="https://github.com/ArchDityaa/gnome-crd/blob/main/LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue.svg" alt="License: MIT"></a>
  <img src="https://img.shields.io/badge/runner-ubuntu--24.04%20%7C%2026.04-E95420.svg" alt="Runner: Ubuntu 24.04 and 26.04">
  <img src="https://img.shields.io/badge/session-max%206h-orange.svg" alt="Session: max 6h">
  <img src="https://img.shields.io/badge/desktop-GNOME-4A86CF.svg" alt="Desktop: GNOME">
  <img src="https://img.shields.io/badge/desktop-Cinnamon-7A2ECF.svg" alt="Desktop: Cinnamon">
  <img src="https://img.shields.io/badge/access-Chrome%20Remote%20Desktop-4285F4.svg" alt="Access: Chrome Remote Desktop">
  <img src="https://img.shields.io/badge/PRs-welcome-brightgreen.svg" alt="PRs welcome">
</p>

Run a **full GNOME desktop** in the cloud, for free — just copy this repo.
Connect from your browser via Chrome Remote Desktop — nothing to install locally.

> [!IMPORTANT]
> **A private repo is still recommended; public repos are allowed with a risk
> confirmation.** The workflow prints the authorization form URL (token in the
> `#` fragment) and the E2E key to the logs and Job Summary. On a public repo,
> anyone can read them — someone else could register your desktop to their
> Google account and **hijack your session**. Therefore:
>
> - **Private repo** → the workflow runs right away (safe).
> - **Public repo** → runs only after you tick **`confirm_public`** on the
>   *Run workflow* form. The authorization window is shortened 30 → 15
>   minutes, the default PIN is rejected, and **you bear all consequences**.
>
> **Forks of public repos stay public** and cannot be made private — that is a
> legitimate public path as long as you understand the risk. For the safe
> path, use **Use this template → Create a new repository → Private**. See
> [Repo visibility: private recommended, public at your own risk](#repo-visibility-private-recommended-public-at-your-own-risk).

[Versi Bahasa Indonesia →](README.md)

> ✅ **Verified on 7 November 2026:** **GNOME 26 Wayland** runs smoothly
> through Chrome Remote Desktop — **AV1 video at ~60 fps**, PipeWire audio, and
> working animations. Details, evidence, and caveats:
> [**docs/wayland-crd.md**](docs/wayland-crd.md).

## Table of Contents

- [Repo visibility: private recommended, public at your own risk](#repo-visibility-private-recommended-public-at-your-own-risk)
- [Good for](#good-for)
- [At a glance](#at-a-glance)
- [What you get](#what-you-get)
- [Desktop variants](#desktop-variants)
- [GNOME 26 Wayland (verified)](#gnome-26-wayland-verified)
- [Requirements](#requirements)
- [Usage (5 steps)](#usage-5-steps)
- [After you connect](#after-you-connect)
- [Limitations & important notes](#limitations--important-notes)
- [Quick troubleshooting](#quick-troubleshooting)
- [Repository layout](#repository-layout)
- [Contributing](#contributing)
- [Credits](#credits)
- [Developer](#developer)

---

## Repo visibility: private recommended, public at your own risk

When the desktop is ready, the workflow serves the Chrome Remote Desktop
authorization form through `scripts/lib/tunnel-manager.py`, which runs several
providers in parallel: **Cloudflare Named Tunnel** and **Tailscale Funnel** (if
you supply your own secrets), **localhost.run**, **Pinggy**, and **Cloudflare
quick tunnel**. Every candidate is verified via DNS, HTTPS, and `/api/health`
with a per-run **nonce** before its URL is announced; the best-priority
candidate becomes primary and the rest stay warm as automatic failover backups.
With no extra secrets, the workflow still runs without any third-party account.

The form uses a **random 128-bit token in the `#` fragment** (never sent to the
tunnel server) and requires the `X-CRD-Token` header. The `start-host` command
is **encrypted end-to-end in the browser** (WebCrypto: PBKDF2-SHA256 120,000
iterations + AES-256-CBC + HMAC-SHA256) with a **16-character E2E key** printed
alongside the URL; the server rejects a wrong token or key (404/400).

The URL, token, and E2E key are intentionally printed to the **Actions log** and
**Job Summary** so you can open it. On a public repo, anyone can read them.
Therefore:

| | **Private repo (recommended)** | **Public repo (with confirmation)** |
|---|---|---|
| Actions minutes | counts against quota (free: 2,000 min/month) | **unlimited** (public runners) |
| Authorization window | ~30 minutes | **~15 minutes** |
| Default PIN `123456` | allowed (not recommended) | **rejected** — `CRD_PIN` secret required |
| Form URL + E2E key | only you (and collaborators) | **readable by anyone** |
| Session-hijack risk | low | **real** — at your own risk |
| Support if hijacked | supported | issues closed (`won't fix`) |

When does a public repo make sense? When the workflow cannot run in your
private repo — the Actions minutes quota is exhausted, Actions is disabled by
org policy, or you are already using a fork (a fork of a public repo
[cannot be made private](https://docs.github.com/en/pull-requests/collaborating-with-pull-requests/working-with-forks/about-permissions-and-visibility-of-forks)).
In public mode the workflow demands an explicit confirmation: tick
**`confirm_public`** on the *Run workflow* form, and automatic mitigations
kick in (15-minute window, non-default PIN required, submit rate limiting,
risk banner on the form).

> Private-repo logs are still sensitive. Do not share logs, artifacts, or the
> Job Summary containing the form URL and E2E key. Close the form tab when done.

### Bring your own tunnel (optional)

Want a stable URL that does not depend on random public tunnels? Add secrets
under **Settings → Secrets and variables → Actions**:

- **Cloudflare Named Tunnel:** `CLOUDFLARE_TUNNEL_TOKEN` and
  `CLOUDFLARE_TUNNEL_HOSTNAME` (e.g. `crd.example.com`). Create a
  remote-managed tunnel in the Cloudflare dashboard with that public hostname
  and a service ingress of `http://localhost:8787`, then copy the tunnel token.
  Cloudflare manages the DNS record; the workflow downloads `cloudflared` and
  runs it with that token.
- **Tailscale Funnel:** `TS_AUTHKEY`. Enable HTTPS and Funnel on the tailnet
  (including the `funnel` node attribute in the ACL), then add the auth key.
  The workflow installs Tailscale when the secret is present; the manager runs
  `tailscale up` (`--authkey`, `--hostname`, no accept-routes/DNS) + `tailscale
  funnel --bg 8787`. The default hostname is `crd-auth-NNNN`; set the repo
  variable `CRD_TS_HOSTNAME` (hostname label, no domain) for a fixed name. The
  verified URL is `https://<hostname>.<tailnet>.ts.net`.

Optionally set the repo variable `CRD_TUNNEL_PROVIDERS` to choose/order
providers, e.g. `owned,tailscale,localhost.run,pinggy,cloudflare` (`owned` is
an alias for Cloudflare Named). Providers without secrets are skipped, and the
default remains localhost.run, Pinggy, and Cloudflare quick. Provider
credentials are never printed to the manager log.

### Continue OpenCode sessions across runs (optional, Cinnamon 26)

The Cinnamon 26 workflow installs `@opencode/cli` via `npm install -g` and can
persist OpenCode state to the private GitHub repo
`ArchDityaa/gnome-crd-session-backup` (branch `state`), so sessions, config,
provider credentials, `~/.9router`, and uncommitted repo changes survive runner
replacement. Enable it with secrets under **Settings → Secrets and variables →
Actions**:

- `SESSION_BACKUP_TOKEN` — token with read/write access to the private backup repo.
- `SESSION_STATE_PASSPHRASE` — snapshot encryption passphrase (AES-256-CBC +
  PBKDF2 200,000 iterations). Keep a safe copy; snapshots cannot be restored
  without it.

Optional: variable `OPENCODE_STATE_REPO` (default
`ArchDityaa/gnome-crd-session-backup`), `OPENCODE_CLI_VERSION` (pin the npm
version), `OPENCODE_SYNC_INTERVAL` (seconds, default 300),
`OPENCODE_SYNC_INITIAL_DELAY` (delay before the first sync, default 60 seconds),
and `OPENCODE_SYNC_RETRY_DELAY` (retry delay after a failed sync, default 30
seconds). Snapshots are synced every 5 minutes plus a final checkpoint before
the job ends (with a safety timeout), and restored before the desktop starts.
`~/.config/gh` is excluded, and so are runtime/log files:
`~/.9router/runtime`, `~/.9router/logs`, `~/.9router/model-catalog*.json`,
`~/.9router/launcher.pid`, `~/.9router/db/backups`, OpenCode log/service/pty,
and SQLite WAL/SHM files (recreated by the online SQLite backup). Uncommitted
repo changes are extracted separately to `~/restore/repo-wip-<snapshot>` (not
applied automatically). Without the secrets above, the workflow runs normally
as before.

---

## Good for

- Experimenting with the GNOME desktop environment (extensions, themes, layouts)
- Testing and running GUI tools (VS Code, Chrome, virt-manager, GNOME Boxes)
- Trying Linux applications in a clean, disposable environment
- Learning the terminal and Linux without risking your own machine

## At a glance

<p align="center">
  <img src="docs/images/workflow-en.svg" alt="Workflow: fork repo, enable Actions, run workflow, Ubuntu runner, form URL, authorize, paste command, device registered, connect, desktop ready" width="900">
</p>

> **Important:** you no longer get the Chrome Remote Desktop auth code at the
> start. The workflow waits until the desktop is ready, then shows a web form.
> The code you create after that is used immediately, so it will not expire
> during installation.

---

## What you get

One **Ubuntu** virtual machine (4 vCPU / 16 GB RAM) with a pre-configured
**GNOME** or **Cinnamon** desktop, alive for up to **6 hours**, then it shuts
down automatically. Every run is a clean environment — when it ends, it's gone.
Runner is `ubuntu-24.04` for GNOME 24.04 and `ubuntu-26.04` for Cinnamon 26
and GNOME 26 + CRD (Wayland BETA). Cinnamon uses 26.04 to provide the current
Chrome Remote Desktop package dependencies.

| Pre-installed | Notes |
|---|---|
| **GNOME Desktop** | Full `ubuntu` GNOME session (not XFCE) — `GNOME 24.04` workflow |
| **Cinnamon Desktop** | Cinnamon 6.4 X11 + Nemo + Muffin — `Cinnamon 26` workflow |
| **GNOME 26 Wayland (verified)** | Headless GNOME Shell 50 on Ubuntu 26.04, 1280x720 virtual monitor, AV1/~60 fps video, PipeWire audio, animations on — [details](docs/wayland-crd.md) |
| **Google Chrome** | Ready to sign in to your Google account |
| **VS Code** | `code` |
| **Chrome Remote Desktop** | The main access path |
| **virt-manager + libvirt/QEMU** | For running VMs inside (nested). GNOME also includes GNOME Boxes |
| **Catppuccin Macchiato + Mauve** | GTK/Cinnamon Shell theme, Zafiro Nord Dark Black icons (Cinnamon 26) & Papirus icons (GNOME 24.04), cursors, JetBrainsMono Nerd Font — the Wayland BETA workflow uses the default GNOME/Ubuntu theme with **automatic dark mode** |
| **safe-upgrade** | A drop-in replacement for `apt upgrade` that won't kill your session |

Plus: timezone **Asia/Jakarta (WIB)**, auto-lock/screensaver disabled; on Cinnamon, the Lock Screen keyboard shortcut (`Ctrl+Alt+L`) is also cleared. The
Cinnamon 26 workflow ships the Catppuccin wallpaper and full theme with a
**clean Desktop (no application shortcuts)**; GNOME 24.04 ships the Catppuccin
wallpaper, full theme, and a Safe Upgrade desktop shortcut. Only `GNOME 26 + CRD
(Wayland BETA)` is intentionally **vanilla** — default GNOME/Ubuntu: no
third-party themes, an empty desktop (no shortcuts), with **automatic dark mode**
(`color-scheme='prefer-dark'` + `gtk-theme='Yaru-dark'` for legacy GTK3 apps).
The Ubuntu wallpaper and look (Yaru + Ubuntu Sans) are set **explicitly via
dconf** with the dark variant `ubuntu-wallpaper-d.png`; this is required because
CRD forces GNOME Wayland sessions into `GNOME` mode, so `[schema:ubuntu]`
overrides never apply.

### Desktop variants

| | **GNOME 24.04** | **Cinnamon 26** |
|---|---|---|
| Workflow | `.github/workflows/gnome24.yml` | `.github/workflows/cinnamon.yml` |
| Desktop | GNOME (`ubuntu` session, X11) | Cinnamon 6.4 (`cinnamon` session, X11) |
| CRD device | `gnome` | `cinnamon` |
| File manager | Nautilus | Nemo |
| Note | Animations forced on via an extension | Animations may stay off under software rendering (llvmpipe); when active, animations are slowed 2x via `CINNAMON_SLOWDOWN_FACTOR=2`; clean Desktop with no application shortcuts |

### GNOME 26 Wayland (verified)

[`gnome26-wayland-beta.yml`](.github/workflows/gnome26-wayland-beta.yml) runs a
**headless GNOME Shell 50 Wayland** session on the `ubuntu-26.04` runner with a
`1280x720` virtual monitor and a vanilla desktop. Verified on **7 November
2026** ([run 42378799566](https://github.com/ArchDityaa/gnome-crd/actions/runs/42378799566)):

- **AV1 video at ~60 fps** (adaptive to client/network),
- **audio** through the CRD PipeWire instance,
- **animations** enabled despite software rendering,
- keyboard/mouse input via Mutter RemoteDesktop/EI,
- **performance tuning** at job start: sysctl (swappiness=10, cache pressure=50,
  lowered dirty ratios, netdev_max_backlog=2000) and `irqbalance` enabled for
  interrupt distribution across 4 CPU cores — no restart, safe for CRD process.
  Details & how to revert: **[docs/performance.md](docs/performance.md)**.

CRD's Wayland mode is still **experimental upstream**. If the screen goes
blank, wait 1–2 minutes and reconnect — the watchdog restarts the host
automatically. Full guide, architecture, and troubleshooting:
**[docs/wayland-crd.md](docs/wayland-crd.md)**.

GNOME 24.04 runs on `ubuntu-24.04`; Cinnamon 26 and GNOME 26 Wayland run on
`ubuntu-26.04`. User `runner` and the web authorization flow are the same.
Pick either workflow when you run Actions.

---

<!-- SCREENSHOTS: this block is commented out until real images exist.
     How to capture and upload: docs/adding-screenshots.md
     Once the files are in docs/images/, remove the opening comment line
     along with the closing line, then uncomment each  tag.

     Images needed:
       - docs/images/desktop.png   — GNOME/Cinnamon desktop with Catppuccin theme
       - docs/images/overview.png  — GNOME overview / Activities
       - docs/images/apps.png      — VS Code and Chrome running in the CRD session
       - docs/images/safe-upgrade.png — Running sudo safe-upgrade
-->

## Requirements

- A **GitHub** account (free). Public repos get unlimited Actions minutes.
- A **Google** account (for Chrome Remote Desktop).
- Chrome/Chromium (to open the Remote Access page).
- No Cloudflare/Tailscale account needed — the default uses localhost.run, Pinggy, and Cloudflare quick. Bring-your-own-tunnel secrets are optional.

No credit card, no server, no self-hosted runner.

---

## Usage (5 steps)

### 1. Set up your repo — private (recommended) or public (at your own risk)

**Safe path:** click **Use this template** → **Create a new repository** →
choose **Private**. Or create an empty private repo, then push/import this
code into it.

**Public path:** a fork or public repo works too — but you must tick
**`confirm_public`** when running the workflow and bear the risk yourself
(see [Repo visibility](#repo-visibility-private-recommended-public-at-your-own-risk)).

### 2. Enable Actions in your repo

**This is the step people most often miss.** GitHub may disable workflows on a
new repo.

> **Settings** → **Actions** → **General** → select **Allow all actions and
> reusable workflows** → **Save**.

### 3. Run the workflow (no auth input)

**Public repo — create the `CRD_PIN` secret FIRST, before running.** The
workflow validates the PIN at the very start of the job and stops within
seconds if the secret is missing (the default PIN `123456` is rejected).
Skip this and the run fails fast — no installation time wasted.

1. Open the **Actions** tab in your repo.
2. Select **GNOME 24.04** (or **GNOME 26 + CRD (Wayland BETA)**) or **Cinnamon 26** in the left sidebar.
3. Click **Run workflow** (top right). **Public repo:** tick
   **`confirm_public`** first — without it the workflow stops with a
   confirmation error.
4. Click the green **Run workflow**.

**Change the PIN:** add a `CRD_PIN` secret under
**Settings → Secrets and variables → Actions → New repository secret**
(value: at least 6 digits). If unset, the default PIN is `123456`.
**On a public repo a non-default `CRD_PIN` is mandatory** — the workflow
refuses to start with the default PIN (fail-fast validation at the beginning
of the job).

### 4. Open the auth form and authorize

After installation finishes (**~20–40 minutes**), the log shows:

```
[OK] FORM OTORISASI SIAP
```

The primary URL, backup URLs, and **E2E key** also appear in the run's **Job
Summary**. A URL is announced only after DNS, HTTPS, and the nonce-checked
`/api/health` pass (up to ~15 minutes), so it can be opened from your phone or
another network. Copy the **E2E key** (`XXXX-XXXX-XXXX-XXXX`) from the log or
Summary and enter it in the form before submitting. If the primary path fails,
the form lists healthy backups and the new primary URL is announced again.

Then:

1. In another tab, open <https://remotedesktop.google.com/headless> and sign in
   to your Google account.
2. Click **Begin** → **Next** → **Authorize**.
3. Under **"Set up another computer" / "Debian Linux"**, copy the **ENTIRE**
   command shown. It looks like:

   ```bash
   DISPLAY= /opt/google/chrome-remote-desktop/start-host --code="4/0Ab..." --redirect-url="https://remotedesktop.google.com/_/oauthredirect" --name=$(hostname)
   ```

4. Paste that command into the form, enter the **E2E key**, and submit.

The form shows live status, including healthy tunnel paths. If registration fails (wrong, expired, or already
used code), get a **NEW code** from the headless page and submit it again in the
same form — **no workflow re-run needed** while the authorization window is open
(~30 minutes on a private repo, ~15 minutes on a public repo; on a public repo
submissions are capped at 3 per run).

The form has been refreshed: responsive two-column layout, a **grayscale
monochrome** theme with **Auto / Light / Dark** modes (top-right button), and
an **ID / EN** language toggle. A 4-step guide, status, countdown, progress bar, and command validation
are shown inline. Use **Paste**, **Clear**, or **Copy device name** to fill it
faster, and <kbd>Ctrl</kbd>/<kbd>Cmd</kbd>+<kbd>Enter</kbd> to submit. Commands
and OAuth codes are **not** stored in the browser; only the language/theme
preferences (`crd.lang`, `crd.theme`) are saved in `localStorage`.

> **Do not share the form URL or E2E key.** The token sits in the `#` fragment
> and the E2E key protects the command; both last for the authorization window
> (~30 minutes on a private repo, ~15 minutes on a public repo).

### 5. Wait & connect

Once the log shows:

```
[OK] CHROME REMOTE DESKTOP READY
```

open <https://remotedesktop.google.com/access>, pick the device named **gnome**
(GNOME workflow) or **cinnamon** (Cinnamon workflow), and enter the PIN.

| | |
|---|---|
| **User** | `runner` (passwordless sudo; random OS password per run) |
| **PIN** | `123456` (or your `CRD_PIN` secret) |
| **Device** | `gnome` / `cinnamon` (depending on the workflow) |
| **Duration** | up to ~6 hours, then the VM is shut down automatically |

> The legacy **`gnome.yml`** workflow was **removed** from the repo. All active
> workflows (`gnome24.yml`, `cinnamon.yml`, `gnome26-wayland-beta.yml`) use the
> web authorization flow: get the CRD command **after** the desktop is ready,
> then paste it into the form.

---

## After you connect

- **Terminal:** press <kbd>Super</kbd> → search *Terminal*, or use the panel/dash icon.
- **File manager:** Nautilus on GNOME, **Nemo** on Cinnamon.
- **Upgrade packages safely:**

  ```bash
  sudo safe-upgrade
  ```

  A **Safe Upgrade** shortcut on the Desktop is only included in the GNOME
  24.04 workflow; Cinnamon 26 and Wayland BETA intentionally keep the Desktop
  clean with no shortcuts. **Do not** run plain `sudo apt upgrade -y` — it can
  restart Chrome Remote Desktop and drop your session.
- **Run VMs (KVM):** use `virt-manager` (both variants), or **GNOME Boxes** on
  GNOME. x86 runners have KVM, so VMs run with hardware acceleration.
- **Theme:** Catppuccin Macchiato (Mauve) is already active on the GNOME 24.04
  & Cinnamon 26 workflows (Wayland BETA uses the default GNOME/Ubuntu theme
  with **automatic dark mode** — `prefer-dark` + `Yaru-dark`, managed via the
  dconf file `/etc/dconf/db/local.d/97-crd-dark-mode`). On
  Cinnamon, change it via **Themes** → *Desktop*; if `cinnamon.css` misbehaves,
  restore the built-in theme with `gsettings set org.cinnamon.theme name ''`.

---

> ⚠ **Important Security Notice**
>
> The authorization form uses a **random 128-bit token** (in the `#` fragment)
> and a **16-character E2E key**; both act as temporary credentials (~30
> minutes on a private repo, ~15 minutes on a public repo). Anyone who knows
> the URL and E2E key during the window can submit a registration command.
> **Do not share the URL or E2E key**, and close the form tab when done.
>
> **A private repo is still recommended.** A public repo is allowed only after
> a risk confirmation (tick `confirm_public` on the *Run workflow* form); on a
> public repo the URL in the logs/Job Summary is readable by anyone and the
> session can be hijacked — **you bear the consequences yourself**.

## Limitations & important notes

- **6 hours per run, maximum.** This is the GitHub-hosted job limit. Plan your
  work and push results elsewhere, because the VM is destroyed afterwards.
- **Disposable instance.** Nothing persists between runs, except OpenCode state
  in the Cinnamon 26 workflow when the backup secrets are configured (see
  *Continue OpenCode sessions across runs*).
- **Limited auth window.** After the desktop is ready, the web form accepts a
  command for ~30 minutes (private repo) or ~15 minutes (public repo) only. The
  timer resets when the primary URL changes after a failover or tunnel restart,
  so you can open the newly verified replacement URL. If it expires, the
  workflow stops and must be re-run (the `.deb` cache makes re-runs faster).
- **Public tunnels use multiple providers (localhost.run, Pinggy, Cloudflare
  quick; optional Cloudflare Named/Tailscale).** Every candidate is verified via
  DNS + HTTPS + nonce-checked `/api/health`; the primary is chosen by priority
  and fails over to warm backups. Free providers have no SLA. If the manager
  dies, the workflow restarts it up to 3 times and announces the new verified
  URL.
- **Use within GitHub Actions ToS.** GitHub permits Actions for *production,
  testing, deployment, or publication* of software. This repo is intended for
  **experiments and tool testing**; don't use it as general-purpose hosting or
  for crypto mining.
- **Credential safety:**
  - The form uses a **random 128-bit token** in the `#` fragment + the
    `X-CRD-Token` header, and encrypts the command **E2E** with a 16-character
    key. Anyone who knows the URL and E2E key during the window can submit a
    registration command. **Do not share the URL or E2E key**, and close the
    form tab when done.
  - **Private repo recommended; public repo at your own risk.** On a public
    repo, logs and the **Job Summary** (including URL, fragment token, and E2E
    key) are readable by anyone — the session can be hijacked. Public mode
    forces a confirmation (`confirm_public`), a 15-minute window, a non-default
    PIN, and capped submissions; the risk can still not be eliminated, and
    **hijacked sessions are unsupported**.
  - The OAuth code (`--code=...`) is still **single-use**. It is created after
    the desktop is ready, so it won't expire during installation.
  - Change the default PIN `123456`. CRD access still requires your Google
    login, but a strong PIN is recommended — and **mandatory** on a public
    repo.
- **Staying up to date:** a private copy does not auto-update. Pull changes from
  the source repo manually (`git pull` / re-import) to get the latest fixes.

---

## Quick troubleshooting

| Problem | Cause & fix |
|---|---|
| Workflow missing from the Actions tab | Actions not enabled → **Settings → Actions → General → Allow all actions**. |
| Workflow stops with "Konfirmasi diperlukan" | Public repo without risk confirmation. Tick **`confirm_public`** on the *Run workflow* form (at your own risk), or use a private copy (**Use this template → Private**). |
| Form URL does not appear | Check the **Authorize & Register Chrome Remote Desktop (Web UI)** step log. If you see `[FAIL] Tunnel publik tidak lolos verifikasi`, re-run the workflow (the `.deb` cache is reused). |
| Form shows 502/1033 or fails to load | Try the backup URL shown in the log/form (the primary path may be failing over). If no URL is shown yet, the manager is still waiting for DNS + HTTPS + nonce verification. |
| Form rejects submit: "Kunci E2E salah" | Re-copy the `XXXX-XXXX-XXXX-XXXX` key from the log/Job Summary (not the URL token). It changes every run. |
| Registration through the form fails | The OAuth code expired or was already used. Get a **fresh** command at <https://remotedesktop.google.com/headless>, then submit it again in the same form. No re-run needed while the authorization window is open. |
| Submit rejected "Terlalu banyak percobaan"/"Batas percobaan" | You are on a public repo: submissions are rate-limited (10/min) and capped at 3 per run. Wait ~1 minute, or re-run the workflow. |
| Workflow stops with "Mode publik menuntut CRD_PIN non-default" | A public repo rejects the `123456` PIN. Create the **`CRD_PIN`** secret (min. 6 digits, not 123456) under **Settings → Secrets and variables → Actions**, then re-run. |
| The authorization window expired | The workflow stops. Re-run it; the `.deb` cache makes installation much faster. |
| GNOME 26 Wayland: blank screen after connecting | The CRD host can crash during an EI reconnect (`gnome_remote_desktop_session.cc:319`). Wait 1–2 minutes and reconnect; the watchdog restarts the host automatically. If it persists, see [troubleshooting #15](docs/troubleshooting.md#15-wayland-layar-hitamblank-setelah-connect) or use GNOME 24.04. |
| GNOME 26 Wayland: no audio | Enable audio in the CRD client and check the volume; see [troubleshooting #16](docs/troubleshooting.md#16-audio-tidak-terdengar-di-wayland). |
| Device not shown in Remote Access | Wait until the log shows `[OK] CHROME REMOTE DESKTOP READY`. If it's still missing, refresh the page and check `systemctl status chrome-remote-desktop@runner`. |
| Session drops while updating packages | You used plain `apt upgrade`. Use `sudo safe-upgrade`. |
| Odd resolution / small screen | Cinnamon 26 uses `1024x768` (4:3, matching the user's environment); GNOME 24.04 & GNOME 26 Wayland use `1280x720` (16:9). X11 variants register the mode via `xrandr`/RandR, Wayland uses a virtual monitor. Adjust via *Settings → Displays*. |
| `virt-manager`: libvirt "Permission denied" | Log out and back in to the desktop session, or run VMs via GNOME Boxes (GNOME variant). |
| GNOME Boxes: **"No KVM!"** when creating a VM | Ubuntu 26.04 patches libvirt's default URI to `qemu:///system` (LP #2027838), while Boxes runs `virsh capabilities` without `-c`. The workflow writes `~/.config/libvirt/libvirt.conf` (`uri_default = "qemu:///session"`); see [troubleshooting #9](docs/troubleshooting.md#9-virt-manager--gnome-boxes-bermasalah). |
| Cinnamon: black screen after connecting | Try the `cinnamon2d` fallback: change the `exec` line in `~/.chrome-remote-desktop-session` to `exec /usr/bin/cinnamon-session --session cinnamon2d`, then restart `chrome-remote-desktop@runner`. |
| Cinnamon: animations don't run | This can happen when Cinnamon detects software rendering (llvmpipe) and disables effects. When animations are active, the workflow slows them 2x via `CINNAMON_SLOWDOWN_FACTOR=2`. |
| `Cannot access KVM` | KVM is available on x86 runners. Check `ls -l /dev/kvm`; if it exists but still fails, open an issue with the run log. |

Full guide: [`docs/troubleshooting.md`](docs/troubleshooting.md) ·
FAQ: [`docs/faq.md`](docs/faq.md) ·
Wayland documentation: [`docs/wayland-crd.md`](docs/wayland-crd.md) ·
How to add screenshots: [`docs/adding-screenshots.md`](docs/adding-screenshots.md) ·
Development guide: [**Wiki**](https://github.com/ArchDityaa/gnome-crd/wiki)

---

## Repository layout

```
.
├── .github/
│   ├── workflows/
│   │   ├── gnome24.yml          # main GNOME workflow (Ubuntu 24.04, X11)
│   │   ├── cinnamon.yml         # Cinnamon 26 workflow (X11, device 'cinnamon')
│   │   ├── gnome26-wayland-beta.yml # GNOME 26 Wayland (verified; upstream BETA)
│   │   └── lint.yml             # CI: actionlint + yamllint + shellcheck
│   ├── ISSUE_TEMPLATE/
│   └── dependabot.yml
├── scripts/
│   ├── gnome24/                 # one script per GNOME 24.04 workflow step
│   ├── cinnamon/                # one script per Cinnamon 26 workflow step
│   ├── wayland/                 # one script per GNOME 26 Wayland workflow step
│   │   └── lib/logging.sh       # logging helper for every Wayland step
│   ├── crd-web-auth.py          # auth form server (header token + E2E + status)
│   ├── lib/
│   │   ├── crd-tunnel.sh        # bash wrapper for tunnel-manager
│   │   ├── opencode-state.sh    # OpenCode state encryption/API helper
│   │   ├── tunnel-manager.py    # multi-provider orchestration + failover
│   │   └── tunnel_verify.py     # DNS + HTTPS + nonce health verification
│   └── safe-upgrade.sh          # session-safe upgrade helper
├── assets/
│   ├── gnome24/                 # apt pins, dconf, .desktop, session, extension
│   ├── cinnamon/                # apt pins, dconf, .desktop, session, autostart
│   └── wayland/                 # apt pins, dconf, systemd units, extension
├── docs/
│   ├── images/banner.svg
│   ├── images/archdityaa.png
│   ├── images/badges/            # social icons (Simple Icons, CC0)
│   ├── images/workflow-id.svg
│   ├── images/workflow-en.svg
│   ├── images/wayland-proof-2026-11-07.png
│   ├── wayland-crd.md
│   ├── adding-screenshots.md
│   ├── troubleshooting.md
│   └── faq.md
├── .yamllint.yml                # YAML linter configuration
├── README.md                    # Indonesian
├── README.en.md                 # this file
├── CHANGELOG.md
└── LICENSE
```

Every substantive workflow `run:` block simply calls one script under `scripts/<workflow>/`
(strict 1:1 extraction, no shared step scripts across variants). Static content
such as apt pins, dconf, `.desktop` files, session templates, systemd units and
the GNOME Shell extension lives in `assets/<workflow>/`, keeping the YAML short
and readable.

---

## Contributing

Pull requests are very welcome. All YAML, workflows and shell scripts are
validated automatically by the **Lint** CI on every push to `main` and every
pull request.

Run the same linters locally before pushing:

```bash
pip install yamllint
yamllint .
# shellcheck reads the repo rules from .shellcheckrc (SC2016/SC2034/SC2012
# are intentional); -x follows sourced files.
find scripts assets -name '*.sh' -print0 | xargs -0 shellcheck -x
python3 -m py_compile scripts/crd-web-auth.py scripts/lib/*.py scripts/wayland/*.py
python3 -m unittest discover -s tests -v
# actionlint: https://github.com/rhysd/actionlint
actionlint -ignore SC2016 -ignore SC2034 -ignore SC2012 \
  -ignore 'label "ubuntu-26.04" is unknown'
```

---

## Credits

- [Catppuccin](https://github.com/catppuccin) — GTK theme, cursors, terminal, wallpaper
- [Zafiro Nord Dark](https://github.com/zayronxio/Zafiro-Nord-Dark) — Cinnamon 26 icon theme
- [Papirus](https://github.com/PapirusDevelopmentTeam/papirus-icon-theme) — GNOME 24.04 icon theme
- [Nerd Fonts](https://github.com/ryanoasis/nerd-fonts) — JetBrainsMono
- Google Chrome Remote Desktop
- [Simple Icons](https://simpleicons.org/) — social icons (CC0)

---

## Developer

<div align="center">
  <a href="https://github.com/ArchDityaa" title="GitHub: ArchDityaa"><img src="docs/images/archdityaa.png" width="96" height="96" alt="ArchDityaa"></a>
  <h3>ArchDityaa</h3>
  <p><sub>Developer &amp; maintainer · <a href="https://masadityaaa.vercel.app" title="Portfolio: masadityaaa.vercel.app">masadityaaa.vercel.app</a></sub></p>
  <p>
    <a href="https://github.com/ArchDityaa" title="GitHub: ArchDityaa"><img src="docs/images/badges/github.svg" height="34" alt="GitHub: ArchDityaa"></a>
    <a href="https://www.instagram.com/aaaditz_/" title="Instagram: aaaditz_"><img src="docs/images/badges/instagram.svg" height="34" alt="Instagram: aaaditz_"></a>
    <a href="https://www.tiktok.com/@kiraadityaa" title="TikTok: kiraadityaa"><img src="docs/images/badges/tiktok.svg" height="34" alt="TikTok: kiraadityaa"></a>
    <a href="https://wa.me/6281553362795" title="WhatsApp: 0815-5336-2795"><img src="docs/images/badges/whatsapp.svg" height="34" alt="WhatsApp: 0815-5336-2795"></a>
  </p>
  <p><sub>© ArchDityaa · <a href="LICENSE">MIT License</a> · <a href="#table-of-contents">Back to top ↑</a></sub></p>
</div>

# hypr-kvm

Centralized **Arch Linux (Hyprland)** KVM & monitor input controller using **DDC/CI (`ddcutil`)** and **[Lan Mouse](https://github.com/feschber/lan-mouse)**.

Switch your shared monitor's HDMI input **and** route your keyboard & mouse between your Arch/Hyprland PC and a macOS (or Linux/Windows) laptop — automatically on screen-edge crossing or via keyboard shortcuts — with a one-key pause/resume toggle.

```mermaid
flowchart LR
    subgraph ARCH["Arch Linux / Hyprland (Single Controller)"]
        SVC["lan-mouse.service<br/>(lan-mouse-kvm wrapper)"]
        SW["hdmi-switch<br/>(ddcutil VCP 0x60)"]
        KB["Hyprland Keybinds<br/>SUPER+SHIFT+M / P / R"]
        SVC -- "enter_hook (left edge)" --> SW
        SVC -- "entered this device /<br/>Ctrl+Alt+Backspace" --> SW
        KB --> SW
        KB -. "pause-toggle" .-> SVC
    end

    SVC <== "LAN UDP:4242 (DTLS)<br/>Mouse & Keyboard" ==> MAC["macOS / Laptop<br/>(Lan Mouse v0.11.0)"]
    SW -- "HDMI I2C (DDC/CI)" --> MON["Shared Monitor<br/>HDMI 1 (PC) ↔ HDMI 2 (Laptop)"]
```

## Features
- **Single-host monitor control:** Manages both HDMI 1 and HDMI 2 directly from Arch via `ddcutil` (works with monitors like Dell S-series that accept DDC/CI on both ports; optional SSH + `m1ddc` fallback supported if your monitor ignores inactive-port DDC/CI).
- **Automatic peripheral + display sync:**
  - Crossing from **Laptop → Arch** automatically flips the monitor to HDMI 1 and routes laptop keyboard/touchpad to Arch.
  - Crossing from **Arch → Laptop** (or pressing `SUPER + SHIFT + M`) flips the monitor to HDMI 2 and forwards PC keyboard & mouse to the laptop.
  - Pressing **`Ctrl + Alt + Backspace`** on your PC keyboard while controlling the laptop releases capture **and** flips the monitor back to Arch.
- **Race-condition, DHCP & hotplug resilience:**
  - Waits for Wayland socket and LAN IPv4 route readiness on boot before launching `lan-mouse daemon`.
  - Automatically self-heals the peer's IPv4 address via `lan-mouse cli set-ips` (using `getent`/mDNS `.local` resolution and authenticated inbound peer connections) so router DHCP lease changes do not break switching.
  - Automatically re-enters capture if the first edge-touch triggers a fresh DTLS handshake (`releasing capture: not connected` → `client (0) connected`).
  - Automatically re-captures after an HDMI hotplug blink (`compositor released mouse`) so your PC keyboard stays attached to the laptop.
  - Per-direction debounce cooldown prevents edge-jitter flicker.
- **Instant Pause / Independent Mode:** Press **`SUPER + SHIFT + P`** (or `hdmi-switch pause-toggle`) to stop `lan-mouse.service` and make both machines 100% independent; press again to resume.
- **SSH-friendly:** Works cleanly over headless SSH (`ssh user@pc ~/.local/bin/scripts/hdmi-switch status|toggle|pc|mac`) without crashing on missing desktop notification daemons.

## Prerequisites
- **Arch Linux** with **Hyprland** (supports both Hyprland Lua `hyprland.lua` and classic `hyprland.conf`).
- Monitor with **DDC/CI** enabled in its OSD menu (*Others → DDC/CI → On*).
- Both machines on the same LAN with UDP port `4242` reachable.

## Quick Install (Arch Linux)

```bash
git clone https://github.com/godsplanhk/hypr-kvm.git
cd hypr-kvm
./install.sh
```

`install.sh` will:
1. Install `ddcutil`, `i2c-tools`, and `lan-mouse` via `pacman` (skip with `./install.sh --no-deps`).
2. Load and persist `i2c-dev` (`/etc/modules-load.d/i2c-dev.conf`) and add your user to the `i2c` group.
3. Symlink `hdmi-switch` and `lan-mouse-kvm` into `~/.local/bin/scripts/`.
4. Install and start `~/.config/systemd/user/lan-mouse.service`.
5. Auto-detect your monitor's I2C bus and serial number into `~/.config/hdmi-switch.conf`.
6. Generate `~/.config/lan-mouse/config.toml` from the template (if not already present) and print your machine's Lan Mouse SHA-256 fingerprint.

### Add Hyprland Autostart & Keybindings
Copy the snippet matching your Hyprland config format:
- **Hyprland Lua (`~/.config/hypr/hyprland.lua`):** see [hypr/hyprland.lua.snippet](hypr/hyprland.lua.snippet)
- **Classic Hyprland (`~/.config/hypr/hyprland.conf`):** see [hypr/hyprland.conf.snippet](hypr/hyprland.conf.snippet)

## macOS Companion Setup
1. Download the **exact matching release** of `Lan Mouse` (`v0.11.0`, commit `0d2190e7`, `lan-mouse-proto-v0.3.0`) from [feschber/lan-mouse Releases](https://github.com/feschber/lan-mouse/releases/tag/v0.11.0).
   > **Important:** Both machines must match the exact `lan-mouse-proto` commit (`0d2190e7`), otherwise DTLS connects and immediately disconnects with `No discriminant in enum EventType matches the value 11`.
2. Move `Lan Mouse.app` to `/Applications` and clear macOS quarantine:
   ```zsh
   xattr -rd com.apple.quarantine "/Applications/Lan Mouse.app"
   ```
3. Open `Lan Mouse.app` and grant **Accessibility** and **Input Monitoring** in **System Settings → Privacy & Security**.
4. Exchange SHA-256 fingerprints between macOS and `~/.config/lan-mouse/config.toml` on Arch.
5. In macOS `Lan Mouse.app`, add your Arch PC's `.local` hostname (e.g., `hk.local`, once mDNS is enabled below) or LAN IP on the **opposite edge** (`right` if Arch has Mac on `left`) and toggle it **Active**.
6. *(Recommended)* Enable `.local` mDNS on Arch via `systemd-resolved` + NetworkManager so both `lan-mouse` and macOS survive DHCP IP changes:
   > **Note:** `lan-mouse` uses `hickory-resolver`, which queries `/etc/resolv.conf` directly and bypasses `/etc/nsswitch.conf` (`nss-mdns` / `avahi-daemon`). Using `systemd-resolved` as the local DNS stub (`127.0.0.53`) makes `.local` resolution work natively in `lan-mouse` and also advertises `<arch-hostname>.local` for your Mac. Even without this, `lan-mouse-kvm` automatically resolves `.local` peers via UDP mDNS and learns inbound peer IPs.
   ```bash
   sudo mkdir -p /etc/systemd/resolved.conf.d
   printf '[Resolve]\nMulticastDNS=yes\n' | sudo tee /etc/systemd/resolved.conf.d/mdns.conf >/dev/null
   sudo systemctl enable --now systemd-resolved.service
   sudo ln -sf /run/systemd/resolve/stub-resolv.conf /etc/resolv.conf
   # Replace "Wired connection 1" / enp37s0 with your active NetworkManager connection & interface:
   sudo nmcli connection modify "Wired connection 1" connection.mdns 2
   sudo nmcli device reapply enp37s0
   ```

## Controls Reference

| Action | Trigger |
|---|---|
| Toggle HDMI 1 ↔ HDMI 2 (+ sync peripherals) | `SUPER + SHIFT + M` or `hdmi-switch toggle` |
| Temporarily pause / resume KVM & monitor auto-sync | `SUPER + SHIFT + P` or `hdmi-switch pause-toggle` |
| Snap PC keyboard + monitor back from Mac → Arch | `Ctrl + Alt + Backspace` |
| Restart `lan-mouse.service` | `SUPER + SHIFT + R` |
| Check active HDMI input & KVM sync state | `hdmi-switch status` |
| Follow live daemon logs | `journalctl --user -u lan-mouse.service -f` |

## Configuration
- **`~/.config/hdmi-switch.conf`** — Monitor I2C bus, serial number, VCP `0x60` hex codes (`0x11` / `0x12`), edge warp coordinates, hotplug delay, and optional `MAC_SSH_HOST` fallback. See [config/hdmi-switch.conf.example](config/hdmi-switch.conf.example).
- **`~/.config/lan-mouse/config.toml`** — Peer hostname/IPs, edge position, `capture_backend = "layer-shell"`, `emulation_backend = "wlroots"`, `release_bind`, and `authorized_fingerprints`. See [config/lan-mouse.config.toml.example](config/lan-mouse.config.toml.example).

## Uninstall

```bash
./uninstall.sh
```

## License
[MIT](LICENSE)

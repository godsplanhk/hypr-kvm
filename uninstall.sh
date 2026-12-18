#!/usr/bin/env bash
set -euo pipefail

BIN_DIR="${HOME}/.local/bin/scripts"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}"
SYSTEMD_USER_DIR="${CONFIG_DIR}/systemd/user"

echo "==> Stopping and disabling lan-mouse.service"
systemctl --user disable --now lan-mouse.service 2>/dev/null || true

echo "==> Removing systemd unit and script symlinks"
rm -f "$SYSTEMD_USER_DIR/lan-mouse.service"
rm -f "$BIN_DIR/hdmi-switch" "$BIN_DIR/lan-mouse-kvm"
rm -f /tmp/kvm-sync.paused /tmp/hdmi-switch*.last /tmp/hdmi-switch.lock
systemctl --user daemon-reload

echo "==> Done! Your personal configs in ~/.config/hdmi-switch.conf and ~/.config/lan-mouse/ were left intact."

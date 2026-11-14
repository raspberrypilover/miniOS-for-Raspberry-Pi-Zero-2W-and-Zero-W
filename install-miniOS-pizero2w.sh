#!/usr/bin/env bash
# miniOS per Raspberry Pi Zero 2 W (512 MB RAM) su Raspberry Pi OS Full 64-bit
# Desktop leggero (Openbox + tint2 + icone), Desktop remoto (RDP), VNC,
# Chromium ottimizzato che NON parte da solo.
# Uso:  sudo VNC_PASS=tuapassword bash install-miniOS-pizero2w.sh
set -uo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Esegui con sudo"; exit 1; }
U="${SUDO_USER:-pi}"
H="$(getent passwd "$U" | cut -d: -f6)"
VNC_PASS="${VNC_PASS:-pizero2w}"
export DEBIAN_FRONTEND=noninteractive

echo "==> Rimozione software pesante"
for p in libreoffice* wolfram-engine sonic-pi scratch* nuscratch bluej greenfoot* \
         thonny geany* realvnc-vnc-* vlc* cups* printer-driver-* system-config-printer* \
         minecraft-pi claws-mail* qpdfview* mu-editor rpi-connect* piwiz; do
  apt-get purge -y "$p" >/dev/null 2>&1 || true
done
apt-get autoremove -y --purge

echo "==> Installazione pacchetti"
apt-get update
apt-get install -y --no-install-recommends \
  xserver-xorg-core xserver-xorg-input-libinput xinit x11-xserver-utils \
  openbox tint2 pcmanfm lxterminal fonts-dejavu-core unclutter \
  zram-tools dphys-swapfile xrdp xorgxrdp x11vnc
apt-get install -y --no-install-recommends chromium 2>/dev/null \
  || apt-get install -y --no-install-recommends chromium-browser
CHROMIUM="$(command -v chromium || command -v chromium-browser)"
[ -n "$CHROMIUM" ] || { echo "Chromium non trovato"; exit 1; }

echo "==> Servizi: spengo il desktop originale e quelli inutili"
systemctl set-default multi-user.target
for s in lightdm gdm3 sddm bluetooth hciuart ModemManager avahi-daemon triggerhappy \
         apt-daily.timer apt-daily-upgrade.timer man-db.timer cups cups-browsed; do
  systemctl disable --now "$s" 2>/dev/null || true
done
adduser xrdp ssl-cert >/dev/null 2>&1 || true
systemctl enable xrdp

echo "==> Memoria: zram + swap + sysctl"
printf 'ALGO=zstd\nPERCENT=100\nPRIORITY=100\n' > /etc/default/zramswap
sed -i 's/^#\?CONF_SWAPSIZE=.*/CONF_SWAPSIZE=512/' /etc/dphys-swapfile
printf 'vm.swappiness=100\nvm.vfs_cache_pressure=200\nvm.page-cluster=0\nvm.min_free_kbytes=8192\n' \
  > /etc/sysctl.d/99-lowmem.conf
grep -q '^tmpfs /tmp' /etc/fstab || echo 'tmpfs /tmp tmpfs defaults,noatime,size=64m 0 0' >> /etc/fstab

echo "==> config.txt (Bluetooth lasciato ACCESO)"
CFG=/boot/firmware/config.txt; [ -f "$CFG" ] || CFG=/boot/config.txt
cp -n "$CFG" "$CFG.orig"
sed -i '/# --- mini-begin/,/# --- mini-end/d' "$CFG"
printf '# --- mini-begin\ngpu_mem=64\ndisable_splash=1\ndtparam=audio=off\ncamera_auto_detect=0\n# --- mini-end\n' >> "$CFG"

echo "==> Policy Chromium"
mkdir -p /etc/chromium/policies/managed
cat > /etc/chromium/policies/managed/mini.json <<'EOF'
{"HomepageLocation":"https://www.duckduckgo.com","TranslateEnabled":false,
 "MetricsReportingEnabled":false,"BackgroundModeEnabled":false,
 "PasswordManagerEnabled":false,"SyncDisabled":true,"MediaRouterEnabled":false}
EOF

echo "==> Launcher Chromium ottimizzato"
cat > /usr/local/bin/chromium-lite <<EOF
#!/bin/sh
exec $CHROMIUM --disk-cache-dir=/tmp/chromium-cache --disk-cache-size=33554432 \\
  --enable-low-end-device-mode --renderer-process-limit=1 --in-process-gpu \\
  --js-flags="--max-old-space-size=128" --disable-extensions --disable-sync \\
  --disable-features=Translate,OptimizationHints,MediaRouter \\
  --no-first-run --no-default-browser-check --disable-background-networking \\
  --password-store=basic "\$@"
EOF
chmod +x /usr/local/bin/chromium-lite
cat > /usr/share/applications/chromium-lite.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=Browser
Exec=/usr/local/bin/chromium-lite
Icon=chromium
Categories=Network;WebBrowser;
EOF

echo "==> Configurazione utente $U"
sudo -u "$U" mkdir -p "$H/Desktop" "$H/.config/tint2" "$H/.config/pcmanfm/default" "$H/.vnc"
for f in chromium-lite pcmanfm lxterminal; do
  cp "/usr/share/applications/$f.desktop" "$H/Desktop/" 2>/dev/null || true
done
chmod +x "$H"/Desktop/*.desktop

cat > "$H/.config/pcmanfm/default/pcmanfm.conf" <<'EOF'
[config]
quick_exec=1
EOF
cat > "$H/.config/pcmanfm/default/desktop-items-0.conf" <<'EOF'
[*]
wallpaper_mode=color
desktop_bg=#2b3a55
desktop_fg=#ffffff
show_documents=0
show_trash=0
show_mounts=0
EOF

cat > "$H/.config/tint2/tint2rc" <<'EOF'
panel_items = LTSC
panel_position = bottom center horizontal
panel_size = 100% 52
panel_padding = 8 4 8
launcher_padding = 6 4 6
launcher_icon_size = 40
launcher_item_app = /usr/share/applications/chromium-lite.desktop
launcher_item_app = /usr/share/applications/pcmanfm.desktop
launcher_item_app = /usr/share/applications/lxterminal.desktop
taskbar_mode = single_desktop
task_font = sans 12
task_icon_size = 32
time1_format = %H:%M
time1_font = sans 14
EOF

# Sessione desktop (usata sia da RDP sia dal monitor). Chromium NON parte da solo.
cat > "$H/.xsession" <<'EOF'
#!/bin/sh
xset s off -dpms 2>/dev/null
pcmanfm --desktop &
tint2 &
exec openbox
EOF
chmod +x "$H/.xsession"

# Monitor HDMI: avvio grafico su tty1 con VNC
cat > "$H/.xinitrc" <<'EOF'
#!/bin/sh
x11vnc -forever -usepw -display :0 -bg -quiet
exec "$HOME/.xsession"
EOF
chmod +x "$H/.xinitrc"
cat > "$H/.bash_profile" <<'EOF'
if [ -z "$DISPLAY" ] && [ "$(tty)" = "/dev/tty1" ]; then
  exec startx -- vt1
fi
EOF

# Autologin su tty1
mkdir -p /etc/systemd/system/getty@tty1.service.d
printf '[Service]\nExecStart=\nExecStart=-/sbin/agetty --autologin %s --noclear %%I $TERM\n' "$U" \
  > /etc/systemd/system/getty@tty1.service.d/autologin.conf

x11vnc -storepasswd "$VNC_PASS" "$H/.vnc/passwd" >/dev/null 2>&1
chown -R "$U":"$U" "$H/Desktop" "$H/.config" "$H/.vnc" "$H/.xsession" "$H/.xinitrc" "$H/.bash_profile"

apt-get autoremove -y --purge; apt-get clean
echo
echo "FATTO. Riavvia con: sudo reboot"
echo "  Desktop remoto Windows: IP del Pi, utente $U"
echo "  VNC (schermo HDMI):     IP:5900, password: $VNC_PASS"

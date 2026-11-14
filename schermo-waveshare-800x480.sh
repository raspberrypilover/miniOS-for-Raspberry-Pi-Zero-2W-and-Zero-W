#!/usr/bin/env bash
# Forza 800x480 su HDMI (schermo Waveshare 4.3") con backup.
# Uso:    sudo bash schermo-waveshare-800x480.sh          (applica)
# Annulla: sudo bash schermo-waveshare-800x480.sh annulla
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Esegui con sudo"; exit 1; }
F=/boot/firmware/cmdline.txt
[ -f "$F" ] || F=/boot/cmdline.txt

if [ "${1:-}" = "annulla" ]; then
  [ -f "$F.waveshare.bak" ] && cp "$F.waveshare.bak" "$F" && echo "Ripristinato." || echo "Nessun backup trovato."
  exit 0
fi

[ -f "$F.waveshare.bak" ] || cp "$F" "$F.waveshare.bak"
if grep -q 'video=HDMI-A-1' "$F"; then
  echo "Già impostato."
else
  sed -i '1 s|$| video=HDMI-A-1:800x480@60D|' "$F"
fi
echo "Contenuto di $F:"; cat "$F"
echo
echo "Righe (deve essere 1 o 0): $(wc -l < "$F")"
echo "Ora: sudo shutdown now, collega lo schermo (alimentato a parte), riaccendi."

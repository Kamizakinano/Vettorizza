#!/bin/zsh
# Rinnovo automatico della firma gratuita (scade dopo 7 giorni).
# Lanciato ogni ora da launchd: se l'ultima installazione ha più di 20 ore, reinstalla (in pratica ogni giorno in cui sei a casa).
# Funziona quando l'iPhone è sulla stessa Wi-Fi del Mac ed è sbloccato; altrimenti riprova l'ora dopo.
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
cd "$(dirname "$0")/.."
log="build/auto_refresh.log"
mkdir -p build
now=$(date +%s)
# copia sul Mac: si rinnova da sola, non serve l'iPhone
lastmac=$(cat build/.last_mac_install 2>/dev/null || echo 0)
if [ -d "$HOME/Applications/MakerDash.app" ] && [ $(( now - lastmac )) -ge 72000 ]; then
  if ./scripts/install_mac.sh >> "$log" 2>&1; then echo "$(date '+%F %T') Mac OK" >> "$log"; else echo "$(date '+%F %T') Mac non riuscito" >> "$log"; fi
fi
last=$(cat build/.last_install 2>/dev/null || echo 0)
age=$(( (now - last) / 86400 ))
[ $(( now - last )) -lt 72000 ] && exit 0
echo "$(date '+%F %T') firma di $age giorni: provo a reinstallare" >> "$log"
if ./scripts/install_iphone.sh >> "$log" 2>&1; then
  echo "$(date '+%F %T') OK" >> "$log"
  osascript -e 'display notification "Firma rinnovata per altri 7 giorni" with title "MakerDash"' 2>/dev/null
else
  echo "$(date '+%F %T') non riuscito (iPhone bloccato o non sulla Wi-Fi?)" >> "$log"
  # avviso solo se manca poco alla scadenza, al massimo una volta ogni 6 ore
  if [ "$age" -ge 5 ]; then
    lastwarn=$(cat build/.last_warn 2>/dev/null || echo 0)
    if [ $(( now - lastwarn )) -ge 21600 ]; then
      date +%s > build/.last_warn
      osascript -e 'display notification "Sblocca l’iPhone vicino al Mac: la firma di MakerDash scade a breve" with title "MakerDash"' 2>/dev/null
    fi
  fi
fi

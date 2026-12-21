#!/bin/zsh
# Rinnovo automatico della firma gratuita (scade dopo 7 giorni).
# Lanciato ogni ora da launchd: se l'ultima installazione ha più di 20 ore, reinstalla (in pratica ogni giorno in cui sei a casa).
# Funziona quando l'iPhone è sulla stessa Wi-Fi del Mac ed è sbloccato; altrimenti riprova l'ora dopo.
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
cd "$(dirname "$0")/.."
log="build/auto_refresh.log"
mkdir -p build
now=$(date +%s)
# La copia sul Mac NON si rinnova più in automatico: compilarla senza "gruppo app"
# faceva togliere il gruppo dal profilo di firma e bloccava l'installazione sull'iPhone.
last=$(cat build/.last_install 2>/dev/null || echo 0)
age=$(( (now - last) / 86400 ))
# scadenza reale della firma installata: Xcode riusa lo stesso profilo finché non scade,
# quindi a ridosso della scadenza bisogna riprovare ogni ora (non aspettare 20 ore)
exp=$(strings build/Build/Products/Debug-iphoneos/MakerDash.app/embedded.mobileprovision 2>/dev/null | grep -A1 "<key>ExpirationDate</key>" | tail -1 | sed -E 's/.*<date>(.*)Z<\/date>.*/\1/')
expsec=$(TZ=UTC date -j -f "%Y-%m-%dT%H:%M:%S" "$exp" +%s 2>/dev/null || echo 0)
soon=0; [ $(( expsec - now )) -lt 86400 ] && soon=1
[ $(( now - last )) -lt 72000 ] && [ $soon -eq 0 ] && exit 0
echo "$(date '+%F %T') firma di $age giorni: provo a reinstallare" >> "$log"
if ./scripts/install_iphone.sh >> "$log" 2>&1; then
  echo "$(date '+%F %T') OK" >> "$log"
  osascript -e 'display notification "Firma rinnovata per altri 7 giorni" with title "MakerDash"' 2>/dev/null
else
  if grep -q "doesn't match the entitlements" build.log 2>/dev/null; then
    reason="problema di firma: apri Xcode (serve Claude)"
  else
    reason="iPhone bloccato o non sulla Wi-Fi?"
  fi
  echo "$(date '+%F %T') non riuscito ($reason)" >> "$log"
  # avviso solo se manca poco alla scadenza, al massimo una volta ogni 6 ore
  if [ "$age" -ge 4 ] || [ "${reason#problema}" != "$reason" ]; then
    lastwarn=$(cat build/.last_warn 2>/dev/null || echo 0)
    if [ $(( now - lastwarn )) -ge 21600 ]; then
      date +%s > build/.last_warn
      osascript -e "display notification \"Rinnovo firma non riuscito: $reason\" with title \"MakerDash\"" 2>/dev/null
    fi
  fi
fi

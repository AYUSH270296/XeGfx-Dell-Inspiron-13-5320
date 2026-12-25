#!/bin/bash
# O gargalo da UHD e a GPU desenhando ou o custo fixo? A mesma animacao em 1080p, 1440p, 1800p e 4K reduzido, com o relogio da GPU fixo
# (sem isso a GPU sobe o relogio no 4K e a conta mente). Primeiro a 120 Hz (o limite), depois a 60 Hz (o dia a dia), e no fim a GPU passada por passada. ~4 min. A tela apaga por ~1 s a cada troca de tamanho; nao mexa no Mac.
# Precisa do boot-arg xeintelfbhidpi=1. No fim o relogio, o reforco e a resolucao voltam ao que eram.
#   sudo bash g15/medir/ab-pixels.sh [MHz, padrao 1200] [voltas, padrao 2]
R=$(cd "$(dirname "$0")/../.." && pwd); [ "$(id -u)" = 0 ] && [ -n "$SUDO_USER" ] || { echo "rode com sudo"; exit 1; }
[ -x "$R/out/pixels" ] || { echo "falta out/pixels (compilar: swiftc -O g15/medir/pixels.swift -o out/pixels)"; exit 1; }
F=${1:-1200}; V=${2:-2}; case "$F$V" in *[!0-9]*|"") echo "MHz e voltas sao numeros"; exit 1;; esac
c() { sysctl -n debug.xegfx_freq | grep -oE "$1 [0-9]+" | head -1 | cut -d' ' -f2; }
# o reforco sobe o piso por uma fracao de segundo quando a tela se mexe: desliga e espera soltar, senao ele e lido como se fosse o piso de sempre
RF=$(sysctl -n debug.xeaccel_boost); if [ -n "$RF" ] && [ "$RF" != 0 ]; then trap 'sysctl -w debug.xeaccel_boost="$RF" >/dev/null' EXIT
  sysctl -w debug.xeaccel_boost=0 >/dev/null; for _ in $(seq 1 50); do [ "$(sysctl -n debug.xeaccel_boost_now)" = 0 ] && [ "$(c min)" != "$(c RP0)" ] && break; sleep 0.1; done; fi
MI=$(c min); MA=$(c max); [ -n "$MI" ] && [ -n "$MA" ] && [ -n "$RF" ] || { echo "sem debug.xegfx_freq ou debug.xeaccel_boost"; exit 1; }
{ [ "$F" -ge "$MI" ] && [ "$F" -le "$MA" ]; } || { echo "o relogio vai de $MI a $MA MHz"; exit 1; }
volta() { sysctl -w debug.xegfx_freq_min="$MI" debug.xegfx_freq_max="$MA" debug.xeaccel_boost="$RF" >/dev/null
  echo "relogio de volta em $(c min)-$(c max) MHz, reforco $(sysctl -n debug.xeaccel_boost)"; }
source "$R/g15/medir/passtime.sh"; trap 'pt_desliga; volta' EXIT; trap 'exit 1' INT TERM
O=$R/out/ab-pixels-$(date +%H%M%S).txt; pmset -g batt | head -1
sysctl -w debug.xeaccel_boost=0 debug.xegfx_freq_min="$F" >/dev/null && sysctl -w debug.xegfx_freq_max="$F" >/dev/null || exit 1
sleep 0.5; echo "relogio fixo: $(c min)-$(c max) MHz"
S=0; : > "$O"; for hz in 120 60; do printf '\n######## %s Hz ########\n' "$hz" | tee -a "$O"
  launchctl asuser "$(id -u "$SUDO_USER")" sudo -u "$SUDO_USER" env TAXA="$hz" "$R/out/pixels" "$V" 2>/dev/null | tee -a "$O"; s=${PIPESTATUS[0]}; [ "$s" = 0 ] || { S=$s; break; }; sleep 1; done
# 3a parte: quanto cada passada do WindowServer custa em cada tamanho (o cronometro do plugin, ligado no xe-live, so para o WindowServer)
gpu() { local T LOG P; T=$(mktemp -d /tmp/ab-pixels.XXXXXX); chmod 755 "$T"; echo parado > "$T/fase"; chmod 666 "$T/fase"
  pt_liga || return 1; sleep 1.5; LOG=$(pt_log); [ -n "$LOG" ] || { pt_desliga; echo "sem o log de passadas do WindowServer"; return 1; }
  launchctl asuser "$(id -u "$SUDO_USER")" sudo -u "$SUDO_USER" env TAXA=120 IDA=1 FASE="$T/fase" "$R/out/pixels" "$V" >/dev/null 2>&1 & P=$!
  : > "$T/marcas"; while kill -0 $P 2>/dev/null; do
    echo "$(perl -MTime::HiRes=time -e 'printf "%.3f", time') $(wc -l < "$LOG") $(cat "$T/fase" 2>/dev/null || echo parado)" >> "$T/marcas"; sleep 0.01; done
  pt_desliga; wait $P; local s=$?; sleep 0.5; python3 -I "$R/g15/medir/pixels-gpu.py" "$T/marcas" "$LOG" "${O%.txt}-passadas.txt" | tee -a "$O"; chown "$SUDO_USER" "${O%.txt}-passadas.txt"; return $s; }
if [ "$S" = 0 ]; then printf '\n######## GPU ########\n' | tee -a "$O"; gpu || S=$?; fi
chown "$SUDO_USER" "$O"; [ "$S" = 0 ] && echo "PRONTO, gravado em $O" || echo "PAROU (saida $S), o que deu esta em $O"

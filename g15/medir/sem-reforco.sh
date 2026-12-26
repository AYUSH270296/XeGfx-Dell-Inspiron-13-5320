# Para usar com "." nos scripts que fixam o relogio da GPU: desliga o reforco do acelerador e espera o piso soltar ANTES de le-lo.
# Sem isto o piso lido era o do reforco (1450) e o script deixava o relogio preso no maximo ao sair (25/12). Devolva com reforco_volta.
RF=$(sysctl -n debug.xeaccel_boost 2>/dev/null || echo 0)
reforco_volta() { [ "$RF" = 0 ] || sysctl debug.xeaccel_boost="$RF" >/dev/null 2>&1 || true; }
if [ "$RF" != 0 ]; then sysctl debug.xeaccel_boost=0 >/dev/null; for _ in $(seq 1 50); do [ "$(sysctl -n debug.xeaccel_boost_now 2>/dev/null)" = 0 ] && [ "$(sysctl -n debug.xegfx_freq | sed -E 's/.* min ([0-9]+).*/\1/')" != "$(sysctl -n debug.xegfx_freq | sed -E 's/.* RP0 ([0-9]+).*/\1/')" ] && break; sleep 0.1; done; fi

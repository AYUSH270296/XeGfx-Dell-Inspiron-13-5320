# Cronometro das passadas do WindowServer (o "passtime" do plugin), para os testes que o usam: source, como root.
# Liga o bit 131072 do segundo numero do xe-live, que o plugin rele em ate 0,3 s e que se desliga sozinho em 2 min. O bit 65536
# e os outros ficam como estavam. pt_desliga e para o trap de quem chama: devolve o arquivo original, byte a byte.
PT_X=${PT_X:-/Library/GPUBundles/nvmtl-xe/xe-live}; PT_P=${PT_P:-/Library/GPUBundles/NVMTLDriverXe.bundle/Contents/MacOS/NVMTLDriverXe}
PT_WS=$(pgrep -x WindowServer | head -1); PT_LIGOU=
pt_grava() { printf '%s\n' "$1" > "$PT_X.novo" && chmod 644 "$PT_X.novo" && mv -f "$PT_X.novo" "$PT_X"; }
pt_log() { ls "/tmp/nvmtl-passtime-$PT_WS.log" 2>/dev/null || find /private/var/folders -name "nvmtl-passtime-$PT_WS.log" 2>/dev/null | head -1; }
pt_liga() { local a b
  LC_ALL=C grep -aq NVMTL_PASSTIME "$PT_P" || { echo "o plugin instalado nao tem esta chave: instale o pacote novo"; return 1; }
  PT_ERA=$(cat "$PT_X" 2>/dev/null); read -r a b _ <<< "$PT_ERA"
  case "$a$b" in *[!0-9]*|"") echo "xe-live estranho: '$PT_ERA'"; return 1;; esac; [ -n "$b" ] || { echo "xe-live sem o segundo numero: '$PT_ERA'"; return 1; }
  PT_LIGOU=1; pt_grava "$a $((b | 131072))"; }
pt_desliga() { [ -n "$PT_LIGOU" ] || return 0; pt_grava "$PT_ERA"; PT_LIGOU=; echo "xe-live de volta: $(cat "$PT_X")"; }

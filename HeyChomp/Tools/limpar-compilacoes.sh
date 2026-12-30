#!/bin/bash
# Apaga compilações do HeyChomp paradas há mais de 12 horas. Só toca nas pastas abaixo, que a
# próxima compilação refaz. Roda no começo dos testes da equipe e a cada instalação no Mac.
set -uo pipefail
root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
for build in "${HOME:?}"/Library/Caches/HeyChomp-equipe/*/ "${root:?}"/.build/*/ /private/tmp/heychomp-*/; do
    build="${build%/}"
    [[ -d "$build" && ! -L "$build" && "$build" != *previous-app* ]] || continue
    # Em /tmp, só o que tem cara de compilação do Xcode.
    [[ "$build" != /private/tmp/* || ( -d "$build/Build" && -f "$build/info.plist" ) ]] || continue
    [[ -z "$(/usr/bin/find "$build" -mmin -720 -print -quit 2>/dev/null)" ]] || continue
    if /usr/bin/pgrep -f "xcodebuild.*$(basename "$build")" >/dev/null; then continue; fi
    /bin/rm -rf "${build:?}" && echo "Compilação antiga apagada: $build"
done
exit 0

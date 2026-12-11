#!/bin/bash
# Compila o transpilador e testa cada tests/exemplos/*.rb:
#   .rb -> .js (transpilador) -> node -> compara com o .out ao lado
# Se o ruby estiver instalado, compara também com a execução original.
# Uso (a partir de qualquer pasta): bash tests/run_exemplos.sh

raiz=$(cd "$(dirname "$0")/.." && pwd)

(cd "$raiz/src" && bison -d ruby2js.y && flex ruby2js.l \
    && gcc ruby2js.tab.c lex.yy.c -o ruby2js) || { echo "falha ao compilar"; exit 1; }

mkdir -p "$raiz/build"
falhas=0
for rb in "$raiz"/tests/exemplos/*.rb; do
    nome=$(basename "$rb" .rb)
    js="$raiz/build/$nome.js"
    obtido="$raiz/build/$nome.txt"
    entrada="${rb%.rb}.in"; [ -f "$entrada" ] || entrada=/dev/null   # entrada do gets
    "$raiz/src/ruby2js" "$rb" "$js" && node "$js" < "$entrada" > "$obtido"
    if ! diff -u "${rb%.rb}.out" "$obtido"; then
        echo "FALHOU: $nome"; falhas=$((falhas + 1)); continue
    fi
    if command -v ruby > /dev/null && ! ruby "$rb" < "$entrada" | diff -u - "$obtido"; then
        echo "DIFERE DO RUBY: $nome"; falhas=$((falhas + 1)); continue
    fi
    echo "ok: $nome"
done

[ "$falhas" -eq 0 ] && echo "todos passaram" || { echo "$falhas com falha"; exit 1; }

#!/bin/bash

# Executa os 18 exemplos originais da disciplina:
# Ruby -> JavaScript -> Node.js
#
# Uso:
#   bash tests/run_origem.sh
#   bash tests/run_origem.sh --interativo
#   bash tests/run_origem.sh --arquivo condicionais
#   bash tests/run_origem.sh --arquivo condicionais --interativo

raiz=$(cd "$(dirname "$0")/.." && pwd)

interativo=false
arquivo=""

exemplos=(
    ola_mundo
    tipagem_dinamica
    variaveis_e_referencias
    tipos_de_dados
    expressoes_e_operadores
    condicionais
    repeticao_e_controle_de_fluxo
    metodos_e_parametros
    lambdas_procs_e_delegacao
    colecoes_e_ranges
    sobrecarga_de_operadores
    tratamento_de_excecoes
    excecoes_proprias
    threads_e_concorrencia
    mutex_e_sincronizacao
    programacao_assincrona_e_ractors
    fibers_e_corrotinas
    eventos_e_callbacks
)

uso() {
    echo "Uso:"
    echo "  bash tests/run_origem.sh"
    echo "  bash tests/run_origem.sh --interativo"
    echo "  bash tests/run_origem.sh --arquivo NOME"
    echo "  bash tests/run_origem.sh --arquivo NOME --interativo"
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --interativo)
            interativo=true
            shift
            ;;
        --arquivo)
            if [[ -z "${2:-}" ]]; then
                echo "Erro: informe o nome do arquivo."
                uso
                exit 1
            fi
            arquivo="${2%.rb}"
            shift 2
            ;;
        -h|--help)
            uso
            exit 0
            ;;
        *)
            echo "Opção desconhecida: $1"
            uso
            exit 1
            ;;
    esac
done

if [[ -n "$arquivo" ]]; then
    encontrado=false

    for exemplo in "${exemplos[@]}"; do
        if [[ "$exemplo" == "$arquivo" ]]; then
            encontrado=true
            break
        fi
    done

    if [[ "$encontrado" == false ]]; then
        echo "Erro: exemplo não encontrado: $arquivo"
        uso
        exit 1
    fi

    exemplos=("$arquivo")
fi

if ! command -v node >/dev/null 2>&1; then
    echo "Erro: Node.js não encontrado."
    exit 1
fi

echo "Compilando o transpilador..."

if ! (
    cd "$raiz/src" &&
    bison -d ruby2js.y &&
    flex ruby2js.l &&
    gcc ruby2js.tab.c lex.yy.c -o ruby2js
); then
    echo "Erro ao compilar o transpilador."
    exit 1
fi

pasta_saida="$raiz/build"
mkdir -p "$pasta_saida"

total=${#exemplos[@]}
sucessos=0
falhas=0

echo
echo "======================================"
echo " TESTES DOS EXEMPLOS ORIGINAIS"
echo "======================================"
echo "Quantidade: $total"
if [[ "$interativo" == true ]]; then
    echo "Modo: interativo"
else
    echo "Modo: respostas predefinidas"
fi
echo

for nome in "${exemplos[@]}"; do
    rb="$raiz/tests/origem/$nome.rb"
    js="$pasta_saida/origem_$nome.js"
    obtido="$pasta_saida/origem_$nome.txt"
    entrada="$raiz/tests/entradas/origem/$nome.in"

    echo "--------------------------------------"
    echo "Testando: $nome"
    echo "--------------------------------------"

    if [[ ! -f "$rb" ]]; then
        echo "FALHOU: arquivo Ruby não encontrado."
        falhas=$((falhas + 1))
        continue
    fi

    if ! "$raiz/src/ruby2js" "$rb" "$js"; then
        echo "FALHOU: erro ao transpilar."
        falhas=$((falhas + 1))
        continue
    fi

    if [[ "$interativo" == true ]]; then
        echo "Execute e responda às perguntas, se houver:"
        if node "$js"; then
            echo "OK: $nome"
            sucessos=$((sucessos + 1))
        else
            echo "FALHOU: erro na execução JavaScript."
            falhas=$((falhas + 1))
        fi
    else
        if [[ -f "$entrada" ]]; then
            echo "Entrada: respostas predefinidas"
        else
            entrada="/dev/null"
            echo "Entrada: nenhuma"
        fi

        if node "$js" < "$entrada" > "$obtido"; then
            cat "$obtido"
            echo "OK: $nome"
            sucessos=$((sucessos + 1))
        else
            cat "$obtido"
            echo "FALHOU: erro na execução JavaScript."
            falhas=$((falhas + 1))
        fi
    fi

    echo
done

echo "======================================"
echo " RESULTADO FINAL"
echo "======================================"
echo "Total:    $total"
echo "Sucessos: $sucessos"
echo "Falhas:   $falhas"

if [[ "$falhas" -eq 0 ]]; then
    echo "Todos os exemplos foram executados com sucesso!"
    exit 0
else
    echo "Alguns exemplos apresentaram falhas."
    exit 1
fi

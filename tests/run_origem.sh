
#!/bin/bash

# Executa e compara os 18 exemplos originais da disciplina.
#
# Uso:
#   bash tests/run_origem.sh
#   bash tests/run_origem.sh --interativo
#   bash tests/run_origem.sh --arquivo condicionais
#   bash tests/run_origem.sh --comparar
#   bash tests/run_origem.sh --comparar --arquivo condicionais

raiz=$(cd "$(dirname "$0")/.." && pwd)

interativo=false
comparar=false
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
    echo "  bash tests/run_origem.sh --comparar"
    echo "  bash tests/run_origem.sh --comparar --arquivo NOME"
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --interativo)
            interativo=true
            shift
            ;;
        --comparar)
            comparar=true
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

if [[ "$interativo" == true && "$comparar" == true ]]; then
    echo "Erro: não é possível combinar --interativo e --comparar."
    exit 1
fi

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

if [[ "$comparar" == true ]]; then
    if ! command -v ruby >/dev/null 2>&1; then
        echo "Erro: Ruby não encontrado."
        exit 1
    fi

    if ! command -v timeout >/dev/null 2>&1; then
        echo "Erro: comando timeout não encontrado."
        exit 1
    fi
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
equivalentes=0
diferentes=0
nao_comparaveis=0

temporaria=""

if [[ "$comparar" == true ]]; then
    temporaria=$(mktemp -d)
    trap 'rm -rf "$temporaria"' EXIT
fi

echo
echo "======================================"
echo " TESTES DOS EXEMPLOS ORIGINAIS"
echo "======================================"
echo "Quantidade: $total"

if [[ "$comparar" == true ]]; then
    echo "Modo: comparação Ruby x JavaScript"
    echo "Ruby: $(ruby --version)"
    echo "Node: $(node --version)"
elif [[ "$interativo" == true ]]; then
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

        if [[ "$comparar" == true ]]; then
            nao_comparaveis=$((nao_comparaveis + 1))
        fi

        continue
    fi

    if [[ "$comparar" == true ]]; then

        ruby_out="$temporaria/${nome}_ruby.txt"
        node_out="$temporaria/${nome}_node.txt"
        ruby_err="$temporaria/${nome}_ruby.err"
        node_err="$temporaria/${nome}_node.err"

        # Verifica se o programa necessita de entrada.
        if grep -Eq 'gets|STDIN|readline|readlines' "$rb"; then
            if [[ ! -f "$entrada" ]]; then
                echo "NAO COMPARAVEL: arquivo de entrada não encontrado."
                nao_comparaveis=$((nao_comparaveis + 1))
                continue
            fi
        else
            entrada="/dev/null"
        fi

        # Executa o programa original em Ruby.
        if timeout 30s ruby "$rb" < "$entrada" \
            > "$ruby_out" 2> "$ruby_err"; then
            status_ruby=0
        else
            status_ruby=$?
        fi

        # Executa o programa transpilado em JavaScript.
        if timeout 30s node "$js" < "$entrada" \
            > "$node_out" 2> "$node_err"; then
            status_node=0
        else
            status_node=$?
        fi

        # Uma execução com erro não é considerada equivalente.
        if [[ "$status_ruby" -ne 0 || "$status_node" -ne 0 ]]; then
            echo "NAO COMPARAVEL: erro ou timeout na execução."
            echo "Código de saída Ruby: $status_ruby"
            echo "Código de saída Node: $status_node"

            if [[ -s "$ruby_err" ]]; then
                echo "Erro Ruby:"
                cat "$ruby_err"
            fi

            if [[ -s "$node_err" ]]; then
                echo "Erro JavaScript:"
                cat "$node_err"
            fi

            nao_comparaveis=$((nao_comparaveis + 1))
            continue
        fi

        # Compara as saídas das duas linguagens.
        if diff -q "$ruby_out" "$node_out" >/dev/null; then
            echo "EQUIVALENTE: as saídas são iguais."
            equivalentes=$((equivalentes + 1))
        else
            echo "DIFERENTE: as saídas não correspondem."
            echo
            diff -u "$ruby_out" "$node_out" || true
            diferentes=$((diferentes + 1))
        fi

    elif [[ "$interativo" == true ]]; then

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
echo "Total: $total"

if [[ "$comparar" == true ]]; then
    echo "Equivalentes:      $equivalentes"
    echo "Diferentes:        $diferentes"
    echo "Não comparáveis:   $nao_comparaveis"
    echo "======================================"

    if [[ "$diferentes" -gt 0 || "$nao_comparaveis" -gt 0 ]]; then
        exit 1
    fi
else
    echo "Sucessos: $sucessos"
    echo "Falhas:   $falhas"
    echo "======================================"

    if [[ "$falhas" -gt 0 ]]; then
        exit 1
    fi
fi

exit 0

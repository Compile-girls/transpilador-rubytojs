/* ruby2js.y: gramática Bison do transpilador Ruby -> JavaScript
 *
 * Seções do arquivo (procure por "Issue N" para achar a de cada issue):
 *   1. FUNÇÕES EM C   issue 1 pronta; as outras são stubs para trocar
 *   2. TOKENS         os 88 tokens, agrupados por issue
 *   3. REGRAS         uma seção por issue
 *   4. EPÍLOGO        yyerror e main
 *
 * Compilar: bison -d ruby2js.y
 */

%{
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdarg.h>
#include <ctype.h>

extern int yylex(void);
extern int yylineno;
extern FILE *yyin;
void yyerror(const char *mensagem);

static FILE *saida = NULL;   /* arquivo .js de saída (aberto em main) */
static int usa_temporario = 0;   /* o programa tem && ou || (issue 6) */


/* ==================== 1. FUNÇÕES EM C ==================== */

/* ---- Issue 1: funções de apoio (prontas) ---- */

/* como sprintf, mas devolve texto alocado (use free depois) */
char *formatar(const char *formato, ...) {
    va_list args, copia;
    va_start(args, formato);
    va_copy(copia, args);
    int n = vsnprintf(NULL, 0, formato, copia);
    va_end(copia);
    char *texto = malloc((size_t)n + 1);
    vsnprintf(texto, (size_t)n + 1, formato, args);
    va_end(args);
    return texto;
}

/* concatena dois textos em um novo (NULL conta como vazio) */
char *juntar(const char *a, const char *b) {
    if (!a) a = "";
    if (!b) b = "";
    char *r = malloc(strlen(a) + strlen(b) + 1);
    strcpy(r, a);
    strcat(r, b);
    return r;
}

/* põe 2 espaços no começo de cada linha não vazia */
char *indentar(const char *texto) {
    if (!texto) return strdup("");
    size_t cap = strlen(texto) * 3 + 3, pos = 0;
    char *r = malloc(cap);
    int inicio = 1;
    for (const char *p = texto; *p; p++) {
        if (inicio && *p != '\n') { r[pos++] = ' '; r[pos++] = ' '; }
        r[pos++] = *p;
        inicio = (*p == '\n');
    }
    r[pos] = '\0';
    return r;
}

/* grava o .js: cabeçalho + programa dentro de uma função async
 * (CommonJS não aceita await no topo do arquivo) */
void emitir_programa(const char *corpo) {
    char *indentado = indentar(corpo);
    fprintf(saida, "'use strict';\n");
    fprintf(saida, "Object.assign(globalThis, require('../src/ruby_runtime.js'));\n\n");
    fprintf(saida, "(async () => {\n%s%s})();\n",
            usa_temporario ? "  let rb$t;   // valor da esquerda em && e ||\n" : "",
            indentado);
    free(indentado);
}

/* ---- Issues 2 a 23: stubs ----
 * Troque o corpo e ajuste a assinatura na issue correspondente. */

/* ---- Issue 2: strings e saída ---- */

/* escapa texto cru para dentro de uma template literal JS (`...`) */
static char *escapar_texto(const char *t) {
    char *r = malloc(strlen(t) * 2 + 1);
    size_t pos = 0;
    for (; *t; t++) {
        switch (*t) {
            case '\\': case '`': case '$': r[pos++] = '\\'; r[pos++] = *t; break;
            case '\n': r[pos++] = '\\'; r[pos++] = 'n'; break;
            case '\r': r[pos++] = '\\'; r[pos++] = 'r'; break;
            default:   r[pos++] = *t;
        }
    }
    r[pos] = '\0';
    return r;
}

/* puts "a", "b"  ->  rbPuts(`a`, `b`)   (args NULL = sem argumentos) */
char *gerar_saida(const char *funcao, const char *args) {
    return formatar("%s(%s)", funcao, args ? args : "");
}

/* corpo já escapado -> template literal */
char *gerar_string(const char *corpo) {
    return formatar("`%s`", corpo);
}

/* #{expr}  ->  ${rbToS(expr)} */
char *gerar_interpolacao(const char *expr) {
    return formatar("${rbToS(%s)}", expr);
}

/* ---- Issue 3: aritmética ---- */

/* literal numérico (texto já sem sublinhados, vindo do léxico):
 *   15_000 -> 15000        inteiro vira number do JS
 *   200.0  -> rbFloat(200.0)   decimal vira RbFloat, que imprime "200.0"
 * Limite: inteiro acima de 2**53 perde precisão (o Ruby tem inteiro sem limite). */
char *gerar_numero(const char *texto, int decimal) {
    return decimal ? formatar("rbFloat(%s)", texto) : strdup(texto);
}

/* Todo operador vira chamada de função do runtime. Assim Integer x Float,
 * divisão inteira x decimal e '%.2f' % valor ficam no runtime, e a precedência
 * já está no aninhamento das chamadas:
 *   10 + 5 * 2  ->  rbSomarOp(10, rbMultiplicar(5, 2))
 * + e - usam rbSomarOp e rbSubtrairOp, que a issue 14 também usa. */
char *gerar_binario(const char *op, const char *esq, const char *dir) {
    const char *funcao;
    if      (strcmp(op, "+") == 0) funcao = "rbSomarOp";
    else if (strcmp(op, "-") == 0) funcao = "rbSubtrairOp";
    else if (strcmp(op, "*") == 0) funcao = "rbMultiplicar";
    else if (strcmp(op, "/") == 0) funcao = "rbDividir";
    else if (strcmp(op, "%") == 0) funcao = "rbResto";
    else                           funcao = "rbPotencia";   /* ** */
    return formatar("%s(%s, %s)", funcao, esq, dir);
}

/* menos unário: -x -> rbNegar(x) (mantém Float: -200.0 imprime "-200.0").
 * Inteiro literal sai direto: -5 -> (-5) */
char *gerar_unario(const char *operando) {
    if (strspn(operando, "0123456789") == strlen(operando))
        return formatar("(-%s)", operando);
    return formatar("rbNegar(%s)", operando);
}

/* ( expr ) -> (expr): os parênteses ficam no JS para os geradores infixos
 * das issues 6 e 7 (&&, ||, ?:) */
char *gerar_agrupamento(const char *expr) {
    return formatar("(%s)", expr);
}

/* ---- Issue 4: variáveis, atribuições e escopo ---- */

/* Como o Ruby e o JS tratam variáveis é diferente:
 *   Ruby: x = 1 cria a variável sem avisar; if e while NÃO criam escopo;
 *         só def e blocos (do |x| ... end) criam.
 *   JS:   precisa de let/const na primeira vez; { } cria escopo.
 * Por isso o transpilador guarda uma PILHA DE ESCOPOS com os nomes já
 * declarados. Na primeira atribuição sai "let x = ...", nas seguintes só "x = ...". */

#define MAX_ESCOPOS   64
#define ESCOPO_BLOCO  0   /* do |x| ... end: enxerga as variáveis de fora */
#define ESCOPO_METODO 1   /* def: NÃO enxerga as variáveis de fora        */

typedef struct {
    char **nomes;        /* variáveis declaradas neste escopo */
    int    n_nomes;
    int    isolado;      /* ESCOPO_METODO = 1: a busca para aqui */
    int    profundidade; /* quantos if/while/begin estão abertos aqui dentro */
    char **pendentes;    /* variáveis criadas dentro de if/while/begin: o let
                            delas tem que sair ANTES do bloco mais externo */
    int    n_pendentes;
} Escopo;

static Escopo escopos[MAX_ESCOPOS];   /* escopos[0] é o programa inteiro */
static int topo = 0;                  /* índice do escopo atual */

static int lista_tem(char **lista, int n, const char *nome) {
    for (int i = 0; i < n; i++)
        if (strcmp(lista[i], nome) == 0) return 1;
    return 0;
}

static void lista_add(char ***lista, int *n, const char *nome) {
    *lista = realloc(*lista, sizeof(char *) * (size_t)(*n + 1));
    (*lista)[(*n)++] = strdup(nome);
}

static void lista_limpar(char ***lista, int *n) {
    for (int i = 0; i < *n; i++) free((*lista)[i]);
    free(*lista);
    *lista = NULL;
    *n = 0;
}

/* abre um escopo novo: use ESCOPO_METODO ao entrar num def e ESCOPO_BLOCO ao
 * entrar num bloco do |x| ... end */
void abrir_escopo(int isolado) {
    if (topo + 1 >= MAX_ESCOPOS) {
        fprintf(stderr, "erro: escopos aninhados demais (máximo %d)\n", MAX_ESCOPOS);
        exit(1);
    }
    topo++;
    memset(&escopos[topo], 0, sizeof(Escopo));
    escopos[topo].isolado = isolado;
}

/* fecha o escopo atual: as variáveis dele deixam de existir */
void fechar_escopo(void) {
    if (topo == 0) return;
    lista_limpar(&escopos[topo].nomes, &escopos[topo].n_nomes);
    lista_limpar(&escopos[topo].pendentes, &escopos[topo].n_pendentes);
    topo--;
}

/* anota que o nome existe no escopo atual (use também para os parâmetros
 * de def e de bloco, logo depois de abrir_escopo) */
void declarar_variavel(const char *nome) {
    if (!lista_tem(escopos[topo].nomes, escopos[topo].n_nomes, nome))
        lista_add(&escopos[topo].nomes, &escopos[topo].n_nomes, nome);
}

/* 1 se o nome já foi declarado e é visível daqui. A busca sobe do escopo
 * atual para os de fora e para ao passar por um def. Constantes (maiúscula)
 * são sempre visíveis, como no Ruby. */
int variavel_declarada(const char *nome) {
    int constante = isupper((unsigned char)nome[0]);
    for (int i = topo; i >= 0; i--) {
        if (lista_tem(escopos[i].nomes, escopos[i].n_nomes, nome)) return 1;
        if (escopos[i].isolado && !constante) break;
    }
    return 0;
}

/* Chame abrir_bloco_js() ao ENTRAR no corpo de um if/while/begin (que viram
 * { } no JS mas não são escopo no Ruby) e fechar_bloco_js() ao SAIR.
 * fechar_bloco_js() devolve o texto "let a, b;\n" com as variáveis criadas lá
 * dentro; ao terminar o bloco mais externo, ponha esse texto ANTES dele
 * (e dê free). Se nenhuma variável foi criada, devolve "". */
void abrir_bloco_js(void) {
    escopos[topo].profundidade++;
}

char *fechar_bloco_js(void) {
    Escopo *e = &escopos[topo];
    if (e->profundidade > 0) e->profundidade--;
    if (e->profundidade > 0 || e->n_pendentes == 0) return strdup("");
    char *lista = strdup("");
    for (int i = 0; i < e->n_pendentes; i++) {
        char *a = juntar(lista, i > 0 ? ", " : "");
        char *b = juntar(a, e->pendentes[i]);
        free(lista); free(a);
        lista = b;
    }
    char *r = formatar("let %s;\n", lista);
    free(lista);
    lista_limpar(&e->pendentes, &e->n_pendentes);
    return r;
}

/* Palavras que o Ruby aceita como nome de variável mas o JS não (var, new...).
 * Ganham um _ no fim: var -> var_ */
static char *nome_js(const char *nome) {
    static const char *reservadas[] = {
        "var", "new", "function", "delete", "typeof", "void", "this", "null",
        "undefined", "default", "switch", "const", "let", "static", "export",
        "import", "with", "await", "arguments", "eval", "enum", "extends",
        "finally", "catch", "try", "throw", "instanceof", "debugger", "continue",
        "package", "private", "protected", "public", "interface", "implements",
        NULL
    };
    for (int i = 0; reservadas[i]; i++)
        if (strcmp(nome, reservadas[i]) == 0) return formatar("%s_", nome);
    return strdup(nome);
}

/* uso de uma variável dentro de uma expressão */
char *gerar_variavel(const char *nome) {
    return nome_js(nome);
}

/* nome = expr
 *   1ª vez: let nome = expr   (CONSTANTE vira const nome = expr)
 *   depois: nome = expr
 *   1ª vez dentro de if/while/begin: sai só "nome = expr" e o nome vai para a
 *   lista de pendentes; o "let nome;" é posto antes do bloco por fechar_bloco_js() */
char *gerar_atribuicao(const char *nome, const char *expr) {
    char *js = nome_js(nome);
    char *r;
    if (variavel_declarada(nome)) {
        r = formatar("%s = %s", js, expr);
    } else {
        declarar_variavel(nome);
        if (escopos[topo].profundidade > 0) {
            lista_add(&escopos[topo].pendentes, &escopos[topo].n_pendentes, js);
            r = formatar("%s = %s", js, expr);
        } else if (isupper((unsigned char)nome[0])) {
            r = formatar("const %s = %s", js, expr);
        } else {
            r = formatar("let %s = %s", js, expr);
        }
    }
    free(js);
    return r;
}

/* nome += expr  ->  nome = rbSomarOp(nome, expr)
 * nome -= expr  ->  nome = rbSubtrairOp(nome, expr)
 * Usa as funções do runtime para somar texto, decimal e vetor como no Ruby.
 * Se o nome ainda não existe, o Ruby também dá erro (nil não soma): aqui
 * sai "let nome = rbSomarOp(null, expr)" e o runtime lança o erro. */
char *gerar_atribuicao_composta(const char *nome, const char *op, const char *expr) {
    const char *funcao = strcmp(op, "+") == 0 ? "rbSomarOp" : "rbSubtrairOp";
    char *js = nome_js(nome);
    char *r;
    if (variavel_declarada(nome)) {
        r = formatar("%s = %s(%s, %s)", js, funcao, js, expr);
    } else {
        char *valor = formatar("%s(null, %s)", funcao, expr);
        r = gerar_atribuicao(nome, valor);
        free(valor);
    }
    free(js);
    return r;
}

/* ---- Issue 5: tipos e valores ----
 * true e false são os booleanos do JS e nil é null. */
char *gerar_booleano(int valor) {
    return strdup(valor ? "true" : "false");
}

char *gerar_nil(void) {
    return strdup("null");
}

/* :nome -> rbSimbolo('nome'); o mesmo nome devolve sempre o mesmo objeto */
char *gerar_simbolo(const char *nome) {
    return formatar("rbSimbolo('%s')", nome);
}

/* Integer, String... num "when" ou num == são as classes do Ruby (no JS esses
 * nomes são outra coisa ou não existem) */
static char *classe_embutida(const char *js) {
    static const char *classes[] = {"Integer", "Float", "String", "Symbol", "Array",
        "Hash", "Range", "NilClass", "TrueClass", "FalseClass", NULL};
    for (int i = 0; classes[i]; i++)
        if (strcmp(js, classes[i]) == 0 && !variavel_declarada(js))
            return formatar("rbClasseNomeada('%s')", js);
    return strdup(js);
}

/* ---- Issue 6: operadores relacionais e lógicos ----
 * == e != usam rbIgual (1 == 1.0 é true; vetores e hashes comparam o conteúdo).
 * <, >, <= e >= são os do JS (o RbFloat entra como número, pelo valueOf). */
char *gerar_comparacao(const char *op, const char *esq, const char *dir) {
    if (strcmp(op, "==") == 0 || strcmp(op, "!=") == 0) {
        char *a = classe_embutida(esq), *b = classe_embutida(dir);
        char *r = formatar(op[0] == '=' ? "rbIgual(%s, %s)" : "(!rbIgual(%s, %s))", a, b);
        free(a); free(b);
        return r;
    }
    return formatar("(%s %s %s)", esq, op, dir);
}

/* && e || devolvem um dos operandos (não true/false) e só avaliam o da direita
 * se precisar. O || do JS não serve: lá 0 e "" são falsos. rb$t guarda o valor
 * da esquerda para não avaliar duas vezes; com o $ ele não bate com nenhuma
 * variável do Ruby.
 *   a || b  ->  (rbVerdadeiro(rb$t = a) ? rb$t : b)
 *   a && b  ->  (rbVerdadeiro(rb$t = a) ? b : rb$t) */
char *gerar_logico(const char *op, const char *esq, const char *dir) {
    usa_temporario = 1;
    if (strcmp(op, "||") == 0)
        return formatar("(rbVerdadeiro(rb$t = %s) ? rb$t : %s)", esq, dir);
    return formatar("(rbVerdadeiro(rb$t = %s) ? %s : rb$t)", esq, dir);
}

/* !x -> (!rbVerdadeiro(x)): só nil e false são falsos */
char *gerar_negacao(const char *operando) {
    return formatar("(!rbVerdadeiro(%s))", operando);
}

/* ---- Issue 7: condicionais ----
 *
 * No Ruby if e case têm valor (x = if ... end); no JS são só comandos. Por isso
 * cada instrução é guardada nas duas formas (Trecho) e a forma certa é escolhida
 * quando se sabe onde ela aparece. */

typedef struct Trecho {
    char *antes;     /* num corpo com várias linhas: os comandos antes do último */
    char *comando;   /* o (último) comando, terminado em ";\n" ou "}\n" */
    char *valor;     /* o mesmo (último) comando como expressão */
    int   eh_if;     /* é uma cadeia if/else? então no else sai "else if" */
} Trecho;

/* "let" de variáveis criadas dentro de if/case: saem antes do comando */
static char *declaracoes = NULL;

static void guardar_declaracoes(char *texto) {   /* fica dona de texto */
    char *tudo = juntar(declaracoes, texto);
    free(declaracoes);
    free(texto);
    declaracoes = tudo;
}

/* todas as funções abaixo ficam donas dos textos e Trechos que recebem */
static Trecho *novo_trecho(char *comando, char *valor) {
    Trecho *t = calloc(1, sizeof *t);
    t->antes = strdup("");
    t->comando = comando;
    t->valor = valor;
    return t;
}

static void liberar_trecho(Trecho *t) {
    if (!t) return;
    free(t->antes); free(t->comando); free(t->valor); free(t);
}

Trecho *trecho_vazio(void) {
    return novo_trecho(strdup(""), strdup("null"));
}

Trecho *trecho_expressao(char *expr) {
    return novo_trecho(formatar("%s;\n", expr), expr);
}

/* atribuição: como valor vai entre parênteses */
Trecho *trecho_atribuicao(char *atribuicao) {
    Trecho *t = novo_trecho(formatar("%s;\n", atribuicao), formatar("(%s)", atribuicao));
    free(atribuicao);
    return t;
}

/* corpo + mais uma linha */
Trecho *juntar_trechos(Trecho *corpo, Trecho *linha) {
    char *antes = juntar(corpo->antes, corpo->comando);
    char *tudo = juntar(antes, linha->antes);
    free(antes);
    free(linha->antes);
    linha->antes = tudo;
    if (*tudo) linha->eh_if = 0;
    liberar_trecho(corpo);
    return linha;
}

static char *como_comandos(const Trecho *t) {
    return juntar(t->antes, t->comando);
}

/* como expressão; um corpo com várias linhas vira função imediata */
static char *como_valor(const Trecho *t) {
    if (!*t->antes) return strdup(t->valor);
    char *corpo = formatar("%sreturn %s;\n", t->antes, t->valor);
    char *indentado = indentar(corpo);
    char *r = formatar("(() => {\n%s})()", indentado);
    free(corpo); free(indentado);
    return r;
}

/* if/case usado dentro de uma expressão */
char *valor_de(Trecho *t) {
    char *r = como_valor(t);
    liberar_trecho(t);
    return r;
}

static char *bloco_js(const Trecho *t) {
    char *texto = como_comandos(t), *indentado = indentar(texto);
    char *r = formatar("{\n%s}", indentado);
    free(texto); free(indentado);
    return r;
}

/* if (cond) { entao } else { senao }, e o ternário equivalente.
 * cond já é um booleano do JS; senao pode ser NULL. */
static Trecho *montar_if(const char *cond, Trecho *entao, Trecho *senao) {
    char *sim = bloco_js(entao), *comando;
    if (!senao) {
        comando = formatar("if (%s) %s\n", cond, sim);
    } else if (senao->eh_if) {
        comando = formatar("if (%s) %s else %s", cond, sim, senao->comando);
    } else {
        char *nao = bloco_js(senao);
        comando = formatar("if (%s) %s else %s\n", cond, sim, nao);
        free(nao);
    }
    char *a = como_valor(entao);
    char *b = senao ? como_valor(senao) : strdup("null");
    Trecho *t = novo_trecho(comando, formatar("(%s ? %s : %s)", cond, a, b));
    t->eh_if = 1;
    free(sim); free(a); free(b);
    liberar_trecho(entao); liberar_trecho(senao);
    return t;
}

Trecho *gerar_if(const char *cond, Trecho *entao, Trecho *senao) {
    char *c = formatar("rbVerdadeiro(%s)", cond);
    Trecho *t = montar_if(c, entao, senao);
    free(c);
    return t;
}

Trecho *gerar_unless(const char *cond, Trecho *entao, Trecho *senao) {
    char *c = formatar("!rbVerdadeiro(%s)", cond);
    Trecho *t = montar_if(c, entao, senao);
    free(c);
    return t;
}

/* um padrão de "when": rbCasa(padrao, rb$caso), ligado aos anteriores por || */
char *gerar_padrao(const char *anteriores, const char *padrao) {
    char *p = classe_embutida(padrao);
    char *r = anteriores ? formatar("%s || rbCasa(%s, rb$caso)", anteriores, p)
                         : formatar("rbCasa(%s, rb$caso)", p);
    free(p);
    return r;
}

/* case sujeito ... end: o sujeito é avaliado uma vez só e guardado em rb$caso.
 * "cadeia" são os when, já montados como if / else if. */
Trecho *gerar_case(const char *sujeito, Trecho *cadeia) {
    char *corpo = formatar("const rb$caso = %s;\n%s", sujeito, cadeia->comando);
    char *indentado = indentar(corpo);
    Trecho *t = novo_trecho(formatar("{\n%s}\n", indentado),
                            formatar("((rb$caso) => %s)(%s)", cadeia->valor, sujeito));
    free(corpo); free(indentado);
    liberar_trecho(cadeia);
    return t;
}

char *gerar_ternario(const char *cond, const char *sim, const char *nao) {
    return formatar("(rbVerdadeiro(%s) ? %s : %s)", cond, sim, nao);
}

/* instrução if cond / instrução unless cond.
 * A instrução já foi gerada quando o if aparece. Se ela criava uma variável
 * ("let x = 1"), o let tem que sair de dentro do if: no Ruby x continua
 * existindo (nil) quando a condição não vale. */
Trecho *gerar_modificador(Trecho *instrucao, int negado, const char *cond) {
    const char *c = instrucao->comando;
    size_t prefixo = strncmp(c, "let ", 4) == 0 ? 4 : strncmp(c, "const ", 6) == 0 ? 6 : 0;
    if (prefixo) {
        const char *igual = strstr(c, " = ");
        guardar_declaracoes(formatar("let %.*s;\n", (int)(igual - c - prefixo), c + prefixo));
        char *comando = strdup(c + prefixo);
        char *valor = formatar("(%.*s)", (int)strlen(comando) - 2, comando);   /* sem ";\n" */
        free(instrucao->comando); free(instrucao->valor);
        instrucao->comando = comando;
        instrucao->valor = valor;
    }
    return negado ? gerar_unless(cond, instrucao, NULL) : gerar_if(cond, instrucao, NULL);
}

/* fim de um comando da lista: se não há if/case/while aberto, os "let"
 * guardados saem antes dele */
char *fechar_instrucao(Trecho *t) {
    char *r = como_comandos(t);
    liberar_trecho(t);
    if (declaracoes && escopos[topo].profundidade == 0) {
        char *tudo = juntar(declaracoes, r);
        free(r); free(declaracoes);
        declaracoes = NULL;
        r = tudo;
    }
    return r;
}

/* Issue 8 */
/* Issue 8: repeticoes e blocos.
 * Trechos preservam comandos de varias linhas e permitem reutilizar o corpo
 * das condicionais. O callback usa return para next e sinais internos para
 * break/redo (tratados por rbCada no runtime). */


enum {
    CONTEXTO_LACO,
    CONTEXTO_BLOCO
};

typedef struct {
    int tipo;
    unsigned int id;
} Contexto;

#define MAX_CONTEXTOS 256

static Contexto pilha_contextos[MAX_CONTEXTOS];
static int topo_contextos = -1;
static unsigned int proximo_id_laco = 1;

static void empilhar_contexto(int tipo) {
    if (topo_contextos >= MAX_CONTEXTOS - 1) {
        fprintf(stderr, "Erro: limite de contextos excedido.\n");
        exit(EXIT_FAILURE);
    }

    pilha_contextos[++topo_contextos].tipo = tipo;

    if (tipo == CONTEXTO_LACO) {
        pilha_contextos[topo_contextos].id = proximo_id_laco++;
    } else {
        pilha_contextos[topo_contextos].id = 0;
    }
}

static void desempilhar_contexto(void) {
    if (topo_contextos >= 0) {
        topo_contextos--;
    }
}

static Contexto *contexto_atual(void) {
    if (topo_contextos < 0) {
        return NULL;
    }

    return &pilha_contextos[topo_contextos];
}

char *gerar_while(const char *cond, Trecho *corpo) {
    Contexto *ctx = contexto_atual();
    unsigned int id = ctx ? ctx->id : 0;

    char *texto = como_comandos(corpo);
    char *ind = indentar(texto);

    char *miolo = formatar(
        "rbRedo%u: do {\n%s  break rbRedo%u;\n} while (true);\n",
        id, ind, id
    );

    char *ind_miolo = indentar(miolo);

    char *r = formatar(
        "rbLoop%u: while (rbVerdadeiro(%s)) {\n%s}\n",
        id, cond, ind_miolo
    );

    free(texto);
    free(ind);
    free(miolo);
    free(ind_miolo);
    liberar_trecho(corpo);

    return r;
}

char *gerar_until(const char *cond, Trecho *corpo) {
    Contexto *ctx = contexto_atual();
    unsigned int id = ctx ? ctx->id : 0;

    char *texto = como_comandos(corpo);
    char *ind = indentar(texto);

    char *miolo = formatar(
        "rbRedo%u: do {\n%s  break rbRedo%u;\n} while (true);\n",
        id, ind, id
    );

    char *ind_miolo = indentar(miolo);

    char *r = formatar(
        "rbLoop%u: while (!rbVerdadeiro(%s)) {\n%s}\n",
        id, cond, ind_miolo
    );

    free(texto);
    free(ind);
    free(miolo);
    free(ind_miolo);
    liberar_trecho(corpo);

    return r;
}

char *gerar_for(const char *nome, const char *colecao, Trecho *corpo) {
    Contexto *ctx = contexto_atual();
    unsigned int id = ctx ? ctx->id : 0;

    char *texto = como_comandos(corpo);
    char *ind = indentar(texto);
    char *js = nome_js(nome);

    char *miolo = formatar(
        "rbRedo%u: do {\n%s  break rbRedo%u;\n} while (true);\n",
        id, ind, id
    );

    char *ind_miolo = indentar(miolo);

    char *r = formatar(
        "rbLoop%u: for (let %s of %s) {\n%s}\n",
        id, js, colecao, ind_miolo
    );

    free(texto);
    free(ind);
    free(js);
    free(miolo);
    free(ind_miolo);
    liberar_trecho(corpo);

    return r;
}
char *gerar_break(void) {
    Contexto *ctx = contexto_atual();

    if (!ctx) {
        return strdup("break;");
    }

    if (ctx->tipo == CONTEXTO_BLOCO) {
        return strdup("throw rbBreak;");
    }

    return formatar("break rbLoop%u;", ctx->id);
}

char *gerar_next(void) {
    Contexto *ctx = contexto_atual();

    if (!ctx) {
        return strdup("continue;");
    }

    if (ctx->tipo == CONTEXTO_BLOCO) {
        return strdup("return;");
    }

    return formatar("continue rbLoop%u;", ctx->id);
}

char *gerar_redo(void) {
    Contexto *ctx = contexto_atual();

    if (!ctx) {
        return strdup("/* redo */ continue;");
    }

    if (ctx->tipo == CONTEXTO_BLOCO) {
        return strdup("throw rbRedo;");
    }

    return formatar("continue rbRedo%u;", ctx->id);
}

static void declarar_parametros_bloco(const char *lista) {
    if (!lista || !*lista) return;
    char *copia = strdup(lista), *save = NULL;
    for (char *p = strtok_r(copia, ",", &save); p; p = strtok_r(NULL, ",", &save)) {
        while (*p == ' ') p++;
        if (*p) declarar_variavel(p);
    }
    free(copia);
}
char *gerar_bloco(const char *parametros, Trecho *corpo) {
    char *texto;

    /*
     * No Ruby, a última expressão de um bloco é seu valor de retorno.
     * Mantemos comandos de controle e estruturas de repetição como comandos.
     */
    if (corpo->valor &&
        *corpo->valor &&
        strncmp(corpo->valor, "throw rbBreak;", 14) != 0 &&
        strncmp(corpo->valor, "throw rbRedo;", 13) != 0 &&
        strcmp(corpo->valor, "return;") != 0 &&
        strncmp(corpo->valor, "rbLoop", 6) != 0) {

        texto = formatar(
            "%sreturn %s;\n",
            corpo->antes,
            corpo->valor
        );
    } else {
        texto = como_comandos(corpo);
    }

    char *ind = indentar(texto);

    char *r = formatar(
        "function(%s) {\n%s}",
        parametros ? parametros : "",
        ind
    );

    free(texto);
    free(ind);
    liberar_trecho(corpo);

    return r;
}

/* ---- Issue 9: arrays e hashes ----
 * Array é o Array do JS e Hash é RbHash (runtime). Indexar, inserir e os métodos
 * de coleção são chamadas ao runtime: o mesmo x[i] serve para Array, Hash e
 * String, e o runtime escolhe. */

/* [a, b, c] -> [a, b, c]   (elementos NULL = vetor vazio) */
char *gerar_vetor(const char *elementos) {
    return formatar("[%s]", elementos ? elementos : "");
}

/* %w[a b c] -> [`a`, `b`, `c`]: o texto vem do léxico sem %w e sem os delimitadores */
char *gerar_palavras(const char *texto) {
    char *r = strdup(""), *copia = strdup(texto), *save = NULL;
    for (char *p = strtok_r(copia, " \t\r\n", &save); p; p = strtok_r(NULL, " \t\r\n", &save)) {
        char *t = escapar_texto(p), *s = gerar_string(t);
        char *novo = formatar("%s%s%s", r, *r ? ", " : "", s);
        free(t); free(s); free(r);
        r = novo;
    }
    char *v = gerar_vetor(r);
    free(r); free(copia);
    return v;
}

/* chave => valor  ->  [chave, valor]  (um par dentro de RbHash.de([...])) */
char *gerar_par(const char *chave, const char *valor) {
    return formatar("[%s, %s]", chave, valor);
}

/* { pares } -> RbHash.de([[k, v], ...])   (pares NULL = hash vazio) */
char *gerar_hash(const char *pares) {
    if (!pares) return strdup("new RbHash()");
    return formatar("RbHash.de([%s])", pares);
}

/* obj[i] -> rbIndice(obj, i) */
char *gerar_indexacao(const char *obj, const char *indice) {
    return formatar("rbIndice(%s, %s)", obj, indice);
}

/* obj[i] = v        ->  rbDefinirIndice(obj, i, v)
 * obj[i] += v       ->  rbDefinirIndice(obj, i, rbSomarOp(rbIndice(obj, i), v))
 * op é "=", "+" ou "-". Nas formas compostas obj e i aparecem duas vezes no JS:
 * tudo certo para variável e literal; uma chamada com efeito colateral no
 * índice (h[f()] += 1) seria avaliada duas vezes. */
char *gerar_atribuicao_indice(const char *obj, const char *indice, const char *op, const char *valor) {
    if (strcmp(op, "=") == 0)
        return formatar("rbDefinirIndice(%s, %s, %s)", obj, indice, valor);
    return formatar("rbDefinirIndice(%s, %s, %s(rbIndice(%s, %s), %s))", obj, indice,
                    strcmp(op, "+") == 0 ? "rbSomarOp" : "rbSubtrairOp", obj, indice, valor);
}

/* lista << v -> rbInserir(lista, v)   (devolve a própria lista: a << 1 << 2 funciona) */
char *gerar_insercao(const char *alvo, const char *valor) {
    return formatar("rbInserir(%s, %s)", alvo, valor);
}

/* Issue 10 */
/* (adiantado pela issue 7, para "when 1..5") a..b e a...b */
char *gerar_intervalo(const char *inicio, const char *fim, int exclusivo) {
    return formatar("new RbRange(%s, %s%s)", inicio, fim, exclusivo ? ", true" : "");
}

/* (adiantado pela issue 5, para .class e .inspect) alvo.nome(args)
 * Chamada em objeto é sempre chamada de método, com ou sem parênteses:
 *   obj.nome  e  obj.nome()  ->  rbChamar(obj, 'nome')
 * O runtime escolhe entre o método do objeto e a tabela rbMetodos.
 * args NULL = sem argumentos. */
char *gerar_chamada_metodo(const char *alvo, const char *nome, const char *args) {
    /* (issue 9) Hash.new e Hash.new(0): hash vazio, com valor padrão se houver */
    if (strcmp(alvo, "Hash") == 0 && strcmp(nome, "new") == 0)
        return formatar("new RbHash(%s)", args ? args : "");
    if (args) return formatar("rbChamar(%s, '%s', %s)", alvo, nome, args);
    return formatar("rbChamar(%s, '%s')", alvo, nome);
}
/* Chamada de função sem objeto: format(...), sprintf(...), etc. */
char *gerar_chamada_funcao(const char *nome, const char *args) {
    if (strcmp(nome, "format") == 0 || strcmp(nome, "sprintf") == 0)
        return formatar("rbFormat(%s)", args ? args : "");

    return formatar("%s(%s)", nome, args ? args : "");
}

/* alvo.nome do ... end  e  alvo.nome { ... }   (bloco já gerado como function)
 * each vira rbCada; Hash.new { |h, k| ... } vira rbHashComPadrao (issue 9) */
char *gerar_chamada_bloco(
    const char *alvo,
    const char *nome,
    const char *args,
    const char *bloco
) {
    if (strcmp(nome, "each") == 0)
        return formatar("rbCada(%s, %s)", alvo, bloco);

    if (strcmp(alvo, "Hash") == 0 && strcmp(nome, "new") == 0)
        return formatar("rbHashComPadrao(%s)", bloco);

    if (args)
        return formatar(
            "rbChamar(%s, '%s', %s, %s)",
            alvo, nome, args, bloco
        );

    return formatar(
        "rbChamar(%s, '%s', %s)",
        alvo, nome, bloco
    );
}

/* Issue 11 */
char *gerar_metodo(void) { return NULL; }
char *gerar_parametro(void) { return NULL; }
char *gerar_chamada(void) { return NULL; }
char *gerar_retorno(void) { return NULL; }
char *aplicar_retorno_implicito(void) { return NULL; }

/* Issue 12 */
char *gerar_lambda(void) { return NULL; }
char *gerar_proc(void) { return NULL; }
char *gerar_yield(void) { return NULL; }
char *gerar_passagem_bloco(void) { return NULL; }
char *gerar_require(void) { return NULL; }
char *gerar_delegacao(void) { return NULL; }

/* Issue 13 */
char *gerar_classe(void) { return NULL; }
char *gerar_construtor(void) { return NULL; }
char *gerar_metodo_instancia(void) { return NULL; }
char *gerar_metodo_classe(void) { return NULL; }
char *gerar_new(void) { return NULL; }
char *gerar_attr_reader(void) { return NULL; }
char *gerar_var_instancia(void) { return NULL; }

/* Issue 14 */
char *gerar_heranca(void) { return NULL; }
char *gerar_operador(void) { return NULL; }
char *nome_operador(void) { return NULL; }

/* Issue 15 */
char *gerar_tratamento(void) { return NULL; }
char *gerar_resgate(void) { return NULL; }
char *gerar_garantia(void) { return NULL; }
char *gerar_raise(void) { return NULL; }

/* Issue 16 */
char *gerar_classe_erro(void) { return NULL; }
char *gerar_super(void) { return NULL; }

/* Issue 17 */
char *gerar_parametro_bloco(void) { return NULL; }
char *gerar_chamada_callback(void) { return NULL; }

/* Issue 18 */
char *gerar_fiber(void) { return NULL; }
char *gerar_fiber_yield(void) { return NULL; }
char *gerar_loop(void) { return NULL; }

/* Issue 19 */
char *gerar_thread(void) { return NULL; }
char *gerar_value(void) { return NULL; }
char *gerar_sleep(void) { return NULL; }
char *gerar_escopo_constante(void) { return NULL; }
char *marcar_funcao_async(void) { return NULL; }

/* Issue 20 */
char *gerar_mutex(void) { return NULL; }
char *gerar_synchronize(void) { return NULL; }

/* Issue 21 */
char *gerar_async(void) { return NULL; }
char *gerar_tarefa(void) { return NULL; }
char *gerar_wait(void) { return NULL; }

/* Issue 22 */
char *gerar_ractor(void) { return NULL; }

/* Issue 23 */
char *gerar_global(void) { return NULL; }
char *gerar_var_classe(void) { return NULL; }

%}

%union {
  char *str;
  struct Trecho *trecho;   /* issue 7: instrução como comando e como valor */
}


/* ==================== 2. TOKENS (88) ==================== */

/* Issue 1: Estrutura executável */
%token FIMDELINHA FIMARQUIVO ERRO_LEXICO ABRE_PAR FECHA_PAR VIRGULA

/* Issue 2: Strings e saída */
%token <str> STRING STRING_MEIO
%token PUTS PRINT P STRING_INICIO INTERP_INICIO INTERP_FIM STRING_FIM

/* Issue 3: Aritmética */
%token <str> NUMERO_INTEIRO NUMERO_DECIMAL
%token MAIS MENOS VEZES DIVIDIDO RESTO ELEVADO

/* Issue 4: Variáveis e atribuições */
%token <str> IDENTIFICADOR CONSTANTE
%token IGUAL MAIS_IGUAL MENOS_IGUAL

/* Issue 5: Tipos e valores */
%token <str> SIMBOLO
%token VERDADEIRO FALSO NIL PONTO

/* Issue 6: Operadores relacionais e lógicos */
%token IGUAL_IGUAL DIFERENTE MAIOR MENOR MAIOR_IGUAL MENOR_IGUAL E_LOGICO OU_LOGICO NAO_LOGICO

/* Issue 7: Condicionais */
%token IF ELSIF ELSE UNLESS CASE WHEN THEN END INTERROGACAO DOIS_PONTOS

/* Issue 8: Repetições */
%token WHILE UNTIL FOR IN DO BREAK NEXT REDO BARRA

/* Issue 9: Arrays e hashes */
%token <str> ROTULO LISTA_PALAVRAS
%token ABRE_COL FECHA_COL ABRE_CHAVE FECHA_CHAVE INSERE

/* Issue 10: Ranges e iteração */
%token PONTO_PONTO TRES_PONTOS

/* Issue 11: Métodos e parâmetros */
%token DEF RETURN

/* Issue 12: Blocos, lambdas e procs */
%token SETA E_COMERCIAL YIELD REQUIRE

/* Issue 13: Classes e objetos */
%token <str> VAR_INSTANCIA
%token CLASS SELF

/* Issue 15: Tratamento de exceções */
%token BEGIN_BLOCO RESCUE ENSURE RAISE SETA_HASH

/* Issue 16: Exceções personalizadas */
%token SUPER

/* Issue 19: Threads */
%token DOIS_PONTOS_DUPLO

/* Issue 23: Referências e escopos */
%token <str> VAR_GLOBAL VAR_CLASSE

/* Precedência (do mais fraco ao mais forte), igual à do Ruby: os lógicos são os
 * mais fracos, == e != vêm abaixo de < > <= >= e o ! é o mais forte de todos
 * (!a == b é (!a) == b). */

/* Conflito de `puts (1 + 2) * 3`: depois de `puts ( expressao` e com ) na
 * frente, o ) tanto fecha a chamada puts(...) quanto o agrupamento (...).
 * Resolvido por precedência a favor do agrupamento, que é o que o Ruby faz.
 * Para puts(1) o resultado é o mesmo, só sai um par de parênteses a mais. */
%precedence ARGUMENTO_UNICO   /* só para %prec (não vem do léxico) */
%precedence FECHA_PAR

%right INTERROGACAO DOIS_PONTOS
%nonassoc PONTO_PONTO TRES_PONTOS
%left  OU_LOGICO
%left  E_LOGICO
%nonassoc IGUAL_IGUAL DIFERENTE
%left  MAIOR MENOR MAIOR_IGUAL MENOR_IGUAL
%left  INSERE   /* a << b: abaixo de + - e acima das comparações, como no Ruby */
%left  MAIS MENOS
%left  VEZES DIVIDIDO RESTO
%precedence UMENOS  /* só para %prec do menos unário (não vem do léxico):
                        abaixo de ** e acima de * / %, como no Ruby: -2 ** 2 = -4 */
%right ELEVADO
%right NAO_LOGICO

%start programa

%type <str> comandos comando
%type <str> saida nome_saida argumentos expressoes string partes_string
%type <str> vetor hash pares par indexacao
%type <str> expressao primario
%type <str> atribuicao alvo
%type <str> literal chamada_encadeada chamada_funcao
%type <str> expressao_relacional expressao_logica
%type <str> valor lista_when ternario intervalo parametros_bloco bloco repeticao
%type <trecho> instrucao modificador condicional senao senao_final
%type <trecho> casos resto_casos corpo linhas controle


%%

/* ==================== 3. REGRAS ==================== */

/* ---- Issue 1: Estrutura executável ---- */

programa : comandos FIMARQUIVO
             { emitir_programa($1); free($1); }
         ;

comandos : /* vazio */
             { $$ = strdup(""); }
         | comandos comando
             { $$ = juntar($1, $2); free($1); free($2); }
         ;

/* Cada linha é uma instrução. As outras issues acrescentam as suas em
 * "instrucao": assim elas podem ir dentro de um if ou ter um "if"/"unless" no
 * fim (issue 7). */
comando   : FIMDELINHA
              { $$ = strdup(""); }
          | instrucao FIMDELINHA
              { $$ = fechar_instrucao($1); }
          ;

instrucao : saida
              { $$ = trecho_expressao($1); }
          | atribuicao
              { $$ = trecho_atribuicao($1); }
          | expressao
              { $$ = trecho_expressao($1); }
          | condicional
          | modificador
          | repeticao { $$ = trecho_expressao($1); }
          | controle { $$ = $1; }
          ;

/* ---- Issue 2: Strings e saída ----
 * regras: saida, string, partes_string, argumentos */

saida    : nome_saida
             { $$ = gerar_saida($1, NULL); free($1); }
         | nome_saida argumentos
             { $$ = gerar_saida($1, $2); free($1); free($2); }
         | nome_saida ABRE_PAR FECHA_PAR
             { $$ = gerar_saida($1, NULL); free($1); }
         | nome_saida ABRE_PAR argumentos FECHA_PAR
             { $$ = gerar_saida($1, $3); free($1); free($3); }
         ;

/* nome da função do runtime para puts, print e p */
nome_saida : PUTS  { $$ = strdup("rbPuts"); }
           | PRINT { $$ = strdup("rbPrint"); }
           | P     { $$ = strdup("rbP"); }
           ;

/* Issue 9: os argumentos podem terminar em pares nomeados (foo(1, a: 2)), que
 * viram um hash só no último argumento, como no Ruby. "expressoes" é a lista
 * simples, também usada nos elementos de [ ]. */
argumentos : expressoes
           | pares
               { $$ = gerar_hash($1); free($1); }
           | expressoes VIRGULA pares
               { char *h = gerar_hash($3);
                 $$ = formatar("%s, %s", $1, h); free($1); free($3); free(h); }
           ;

expressoes : expressao %prec ARGUMENTO_UNICO
           | expressoes VIRGULA expressao
               { $$ = formatar("%s, %s", $1, $3); free($1); free($3); }
           ;

string   : STRING
             { char *t = escapar_texto($1);
               $$ = gerar_string(t); free(t); free($1); }
         | STRING_INICIO partes_string STRING_FIM
             { $$ = gerar_string($2); free($2); }
         ;

/* Dentro de #{ } cabe uma expressão (issue 3). */
partes_string : /* vazio */
                  { $$ = strdup(""); }
              | partes_string STRING_MEIO
                  { char *t = escapar_texto($2);
                    $$ = juntar($1, t); free(t); free($1); free($2); }
              | partes_string INTERP_INICIO expressao INTERP_FIM
                  { char *i = gerar_interpolacao($3);
                    $$ = juntar($1, i); free(i); free($1); free($3); }
              | partes_string INTERP_INICIO condicional INTERP_FIM   /* issue 7 */
                  { char *v = valor_de($3), *i = gerar_interpolacao(v);
                    $$ = juntar($1, i); free(i); free(v); free($1); }
              ;

/* ---- Issue 3: Aritmética ----
 * regras: expressao, primario
 * A precedência vem das declarações %left/%right lá em cima. */

expressao : expressao MAIS expressao
              { $$ = gerar_binario("+", $1, $3); free($1); free($3); }
          | expressao MENOS expressao
              { $$ = gerar_binario("-", $1, $3); free($1); free($3); }
          | expressao VEZES expressao
              { $$ = gerar_binario("*", $1, $3); free($1); free($3); }
          | expressao DIVIDIDO expressao
              { $$ = gerar_binario("/", $1, $3); free($1); free($3); }
          | expressao RESTO expressao
              { $$ = gerar_binario("%", $1, $3); free($1); free($3); }
          | expressao ELEVADO expressao
              { $$ = gerar_binario("**", $1, $3); free($1); free($3); }
          | expressao INSERE expressao   /* issue 9 */
              { $$ = gerar_insercao($1, $3); free($1); free($3); }
          | MENOS expressao %prec UMENOS
              { $$ = gerar_unario($2); free($2); }
          | expressao_relacional   /* issue 6 */
          | expressao_logica       /* issue 6 */
          | ternario               /* issue 7 */
          | intervalo              /* issue 10 */
          | primario
          | chamada_funcao
          | chamada_encadeada
          ;

/* string entra aqui para valer como operando: '%.2f' % saldo */
primario  : NUMERO_INTEIRO
              { $$ = gerar_numero($1, 0); free($1); }
          | NUMERO_DECIMAL
              { $$ = gerar_numero($1, 1); free($1); }
          | ABRE_PAR expressao FECHA_PAR
              { $$ = gerar_agrupamento($2); free($2); }
          | string
          | IDENTIFICADOR
              { $$ = gerar_variavel($1); free($1); }
          | CONSTANTE
              { $$ = gerar_variavel($1); free($1); }
          | literal            /* issue 5 */
          | vetor              /* issue 9 */
          | hash               /* issue 9 */
          | indexacao          /* issue 9 */
          | ABRE_PAR condicional FECHA_PAR   /* issue 7 */
              { char *v = valor_de($2); $$ = gerar_agrupamento(v); free(v); }
          ;

/* ---- Issue 4: Variáveis e atribuições ----
 * regras: atribuicao, alvo
 * (o uso de uma variável numa expressão é IDENTIFICADOR/CONSTANTE em primario) */

atribuicao : alvo IGUAL valor
               { $$ = gerar_atribuicao($1, $3); free($1); free($3); }
           | alvo MAIS_IGUAL valor
               { $$ = gerar_atribuicao_composta($1, "+", $3); free($1); free($3); }
           | alvo MENOS_IGUAL valor
               { $$ = gerar_atribuicao_composta($1, "-", $3); free($1); free($3); }
           /* issue 9: lista[i] = v, hash[k] = v, hash[k] += 1 */
           | primario ABRE_COL expressao FECHA_COL IGUAL valor
               { $$ = gerar_atribuicao_indice($1, $3, "=", $6); free($1); free($3); free($6); }
           | primario ABRE_COL expressao FECHA_COL MAIS_IGUAL valor
               { $$ = gerar_atribuicao_indice($1, $3, "+", $6); free($1); free($3); free($6); }
           | primario ABRE_COL expressao FECHA_COL MENOS_IGUAL valor
               { $$ = gerar_atribuicao_indice($1, $3, "-", $6); free($1); free($3); free($6); }
           ;

/* o que pode ficar à direita do = (issue 7: if e case também têm valor) */
valor      : expressao
           | condicional
               { $$ = valor_de($1); }
           ;

/* o que pode ficar à esquerda do = (as issues 9 e 13 acrescentam x[i] e @x) */
alvo       : IDENTIFICADOR
           | CONSTANTE
           ;

/* ---- Issue 5: Tipos e valores ----
 * regras: literal */

literal : VERDADEIRO
            { $$ = gerar_booleano(1); }
        | FALSO
            { $$ = gerar_booleano(0); }
        | NIL
            { $$ = gerar_nil(); }
        | SIMBOLO
            { $$ = gerar_simbolo($1); free($1); }
        ;

/* ---- Issue 6: Operadores relacionais e lógicos ----
 * regras: expressao_logica, expressao_relacional */

expressao_relacional
    : expressao IGUAL_IGUAL expressao
        { $$ = gerar_comparacao("==", $1, $3); free($1); free($3); }
    | expressao DIFERENTE expressao
        { $$ = gerar_comparacao("!=", $1, $3); free($1); free($3); }
    | expressao MAIOR expressao
        { $$ = gerar_comparacao(">", $1, $3); free($1); free($3); }
    | expressao MENOR expressao
        { $$ = gerar_comparacao("<", $1, $3); free($1); free($3); }
    | expressao MAIOR_IGUAL expressao
        { $$ = gerar_comparacao(">=", $1, $3); free($1); free($3); }
    | expressao MENOR_IGUAL expressao
        { $$ = gerar_comparacao("<=", $1, $3); free($1); free($3); }
    ;

expressao_logica
    : expressao E_LOGICO expressao
        { $$ = gerar_logico("&&", $1, $3); free($1); free($3); }
    | expressao OU_LOGICO expressao
        { $$ = gerar_logico("||", $1, $3); free($1); free($3); }
    | NAO_LOGICO expressao
        { $$ = gerar_negacao($2); free($2); }
    ;

/* ---- Issue 7: Condicionais ----
 * regras: condicional, senao, casos, ternario, modificador */

/* abrir_bloco_js / fechar_bloco_js: variáveis criadas lá dentro continuam
 * existindo depois do end, como no Ruby */
condicional
    : IF { abrir_bloco_js(); } expressao entao corpo senao END
        { $$ = gerar_if($3, $5, $6); free($3);
          guardar_declaracoes(fechar_bloco_js()); }
    | UNLESS { abrir_bloco_js(); } expressao entao corpo senao_final END
        { $$ = gerar_unless($3, $5, $6); free($3);
          guardar_declaracoes(fechar_bloco_js()); }
    | CASE { abrir_bloco_js(); } expressao fim_opcional casos END
        { $$ = gerar_case($3, $5); free($3);
          guardar_declaracoes(fechar_bloco_js()); }
    ;

entao        : FIMDELINHA
             | THEN
             ;

fim_opcional : /* vazio */
             | FIMDELINHA
             ;

senao        : senao_final
             | ELSIF expressao entao corpo senao
                 { $$ = gerar_if($2, $4, $5); free($2); }
             ;

senao_final  : /* vazio */
                 { $$ = NULL; }
             | ELSE corpo
                 { $$ = $2; }
             ;

casos        : WHEN lista_when entao corpo resto_casos
                 { $$ = montar_if($2, $4, $5); free($2); }
             ;

resto_casos  : senao_final
             | casos
             ;

lista_when   : expressao
                 { $$ = gerar_padrao(NULL, $1); free($1); }
             | lista_when VIRGULA expressao
                 { $$ = gerar_padrao($1, $3); free($1); free($3); }
             ;

/* linhas de dentro de um if/case; a última pode vir sem quebra de linha:
 * if x then puts 1 end */
corpo        : linhas
             | linhas instrucao
                 { $$ = juntar_trechos($1, $2); }
             ;

linhas       : /* vazio */
                 { $$ = trecho_vazio(); }
             | linhas FIMDELINHA
             | linhas instrucao FIMDELINHA
                 { $$ = juntar_trechos($1, $2); }
             ;

modificador  : instrucao IF expressao
                 { $$ = gerar_modificador($1, 0, $3); free($3); }
             | instrucao UNLESS expressao
                 { $$ = gerar_modificador($1, 1, $3); free($3); }
             ;

ternario     : expressao INTERROGACAO expressao DOIS_PONTOS expressao
                 { $$ = gerar_ternario($1, $3, $5); free($1); free($3); free($5); }
             ;

/* ---- Issue 8: Repetições ----
 * while/until/for aceitam corpo em linhas; controles são comandos próprios.
 * Os blocos são anexados a chamadas de método (ex.: itens.each do |x|). */
repeticao : WHILE expressao entao
              {
                  abrir_bloco_js();
                  empilhar_contexto(CONTEXTO_LACO);
              }
              corpo END
              {
                  $$ = gerar_while($2, $5);
                  guardar_declaracoes(fechar_bloco_js());
                  desempilhar_contexto();
                  free($2);
              }
          | UNTIL expressao entao
              {
                  abrir_bloco_js();
                  empilhar_contexto(CONTEXTO_LACO);
              }
              corpo END
              {
                  $$ = gerar_until($2, $5);
                  guardar_declaracoes(fechar_bloco_js());
                  desempilhar_contexto();
                  free($2);
              }
          | FOR IDENTIFICADOR IN expressao entao
              {
                  abrir_bloco_js();
                  empilhar_contexto(CONTEXTO_LACO);
              }
              corpo END
              {
                  $$ = gerar_for($2, $4, $7);
                  guardar_declaracoes(fechar_bloco_js());
                  desempilhar_contexto();
                  free($2);
                  free($4);
              }
          ;

controle : BREAK { $$ = trecho_expressao(gerar_break()); }
         | NEXT  { $$ = trecho_expressao(gerar_next()); }
         | REDO  { $$ = trecho_expressao(gerar_redo()); }
         ;

parametros_bloco : /* vazio */ { $$ = strdup(""); }
                 | BARRA IDENTIFICADOR BARRA { $$ = nome_js($2); free($2); }
                 | BARRA IDENTIFICADOR VIRGULA IDENTIFICADOR BARRA
                     { char *a = nome_js($2), *b = nome_js($4);
                       $$ = formatar("%s, %s", a, b); free(a); free(b); free($2); free($4); }
                 ;

bloco : DO parametros_bloco
        {
            empilhar_contexto(CONTEXTO_BLOCO);
            abrir_escopo(ESCOPO_BLOCO);
            declarar_parametros_bloco($2);
        }
        corpo END
        {
            $$ = gerar_bloco($2, $4);
            free($2);
            fechar_escopo();
            desempilhar_contexto();
        }
      | ABRE_CHAVE parametros_bloco
        {
            empilhar_contexto(CONTEXTO_BLOCO);
            abrir_escopo(ESCOPO_BLOCO);
            declarar_parametros_bloco($2);
        }
        corpo FECHA_CHAVE
        {
            $$ = gerar_bloco($2, $4);
            free($2);
            fechar_escopo();
            desempilhar_contexto();
        }
      ;

/* ---- Issue 9: Arrays e hashes ----
 * regras: vetor, hash, pares, par, indexacao, chamada
 * (a chamada de método com bloco, como ["a"].each do |x|, é a
 * chamada_encadeada da issue 5, mais abaixo: primario aceita vetor e hash) */

/* o elemento final pode ter vírgula sobrando: [1, 2,] e {a: 1,} */
vetor : ABRE_COL FECHA_COL
          { $$ = gerar_vetor(NULL); }
      | ABRE_COL expressoes FECHA_COL
          { $$ = gerar_vetor($2); free($2); }
      | ABRE_COL expressoes VIRGULA FECHA_COL
          { $$ = gerar_vetor($2); free($2); }
      | LISTA_PALAVRAS
          { $$ = gerar_palavras($1); free($1); }
      ;

hash  : ABRE_CHAVE FECHA_CHAVE
          { $$ = gerar_hash(NULL); }
      | ABRE_CHAVE pares FECHA_CHAVE
          { $$ = gerar_hash($2); free($2); }
      | ABRE_CHAVE pares VIRGULA FECHA_CHAVE
          { $$ = gerar_hash($2); free($2); }
      ;

pares : par
      | pares VIRGULA par
          { $$ = formatar("%s, %s", $1, $3); free($1); free($3); }
      ;

/* "chave" => valor, nome: valor e nome: (sem valor: usa a variável de mesmo
 * nome, { produto:, preco: } = { produto: produto, preco: preco }) */
par   : expressao SETA_HASH expressao
          { $$ = gerar_par($1, $3); free($1); free($3); }
      | ROTULO expressao
          { char *k = gerar_simbolo($1);
            $$ = gerar_par(k, $2); free(k); free($1); free($2); }
      | ROTULO
          { char *k = gerar_simbolo($1), *v = gerar_variavel($1);
            $$ = gerar_par(k, v); free(k); free(v); free($1); }
      ;

indexacao : primario ABRE_COL expressao FECHA_COL
              { $$ = gerar_indexacao($1, $3); free($1); free($3); }
          ;

/* ---- Issue 10: Ranges e iteração ----
 * regras: intervalo, chamada_encadeada */

/* (adiantado pela issue 7, para "when 1..5") */
intervalo : expressao PONTO_PONTO expressao
              { $$ = gerar_intervalo($1, $3, 0); free($1); free($3); }
          | expressao TRES_PONTOS expressao
              { $$ = gerar_intervalo($1, $3, 1); free($1); free($3); }
          ;

/* (adiantado pela issue 5) obj.metodo, obj.metodo(), obj.metodo(a, b) */
/* Chamadas sem receptor: format(...), sprintf(...), funcao(...) */
chamada_funcao
    : IDENTIFICADOR ABRE_PAR FECHA_PAR
        { $$ = gerar_chamada_funcao($1, NULL);
          free($1); }

    | IDENTIFICADOR ABRE_PAR argumentos FECHA_PAR
        { $$ = gerar_chamada_funcao($1, $3);
          free($1); free($3); }
    ;

chamada_encadeada
    : primario PONTO IDENTIFICADOR bloco
        { $$ = gerar_chamada_bloco($1, $3, NULL, $4);
          free($1); free($3); free($4); }

    | primario PONTO IDENTIFICADOR ABRE_PAR FECHA_PAR bloco
        { $$ = gerar_chamada_bloco($1, $3, NULL, $6);
          free($1); free($3); free($6); }

    | primario PONTO IDENTIFICADOR ABRE_PAR argumentos FECHA_PAR bloco
        { $$ = gerar_chamada_bloco($1, $3, $5, $7);
          free($1); free($3); free($5); free($7); }

    | primario PONTO IDENTIFICADOR
        { $$ = gerar_chamada_metodo($1, $3, NULL);
          free($1); free($3); }

    | primario PONTO IDENTIFICADOR ABRE_PAR FECHA_PAR
        { $$ = gerar_chamada_metodo($1, $3, NULL);
          free($1); free($3); }

    | primario PONTO IDENTIFICADOR ABRE_PAR argumentos FECHA_PAR
        { $$ = gerar_chamada_metodo($1, $3, $5);
          free($1); free($3); free($5); }

    /* Encadeamento: resultado de uma chamada pode receber outro método. */
| chamada_encadeada PONTO IDENTIFICADOR bloco
        { $$ = gerar_chamada_bloco($1, $3, NULL, $4);
          free($1); free($3); free($4); }

    | chamada_encadeada PONTO IDENTIFICADOR ABRE_PAR FECHA_PAR bloco
        { $$ = gerar_chamada_bloco($1, $3, NULL, $6);
          free($1); free($3); free($6); }

    | chamada_encadeada PONTO IDENTIFICADOR ABRE_PAR argumentos FECHA_PAR bloco
        { $$ = gerar_chamada_bloco($1, $3, $5, $7);
          free($1); free($3); free($5); free($7); }

    | chamada_encadeada PONTO IDENTIFICADOR
        { $$ = gerar_chamada_metodo($1, $3, NULL);
          free($1); free($3); }

    | chamada_encadeada PONTO IDENTIFICADOR ABRE_PAR FECHA_PAR
        { $$ = gerar_chamada_metodo($1, $3, NULL);
          free($1); free($3); }

    | chamada_encadeada PONTO IDENTIFICADOR ABRE_PAR argumentos FECHA_PAR
        { $$ = gerar_chamada_metodo($1, $3, $5);
          free($1); free($3); free($5); }
    ;


/* ---- Issue 11: Métodos e parâmetros ----
 * regras: definicao_metodo, parametros, parametro, retorno,
 *   chamada_sem_parenteses */

/* ---- Issue 12: Blocos, lambdas e procs ----
 * regras: lambda, argumento_bloco */

/* ---- Issue 13: Classes e objetos ----
 * regras: classe, corpo_classe, metodo_classe */

/* ---- Issue 14: Herança e sobrecarga ----
 * regras: heranca, nome_metodo */

/* ---- Issue 15: Tratamento de exceções ----
 * regras: tratamento, resgates, resgate, garantia, lancamento */

/* ---- Issue 16: Exceções personalizadas ----
 * regras: chamada_super */

/* ---- Issue 17: Eventos e callbacks ----
 * regras: parametro_bloco_nomeado */

/* ---- Issue 18: Fibers ----
 * regras: reutiliza chamada e bloco */

/* ---- Issue 19: Threads ----
 * regras: constante_com_escopo */

/* ---- Issue 20: Mutex ----
 * regras: reutiliza chamada e bloco */

/* ---- Issue 21: Async ----
 * regras: reutiliza chamada e bloco */

/* ---- Issue 22: Ractors ----
 * regras: reutiliza chamada e bloco */

/* ---- Issue 23: Referências e escopos ----
 * regras: variavel */


%%

/* ==================== 4. EPÍLOGO ==================== */

void yyerror(const char *mensagem) {
    fprintf(stderr, "erro de sintaxe na linha %d: %s\n", yylineno, mensagem);
}

int main(int argc, char **argv) {
    if (argc < 3) {
        fprintf(stderr, "uso: %s entrada.rb saida.js\n", argv[0]);
        return 2;
    }
    yyin = fopen(argv[1], "r");
    if (!yyin) { perror(argv[1]); return 2; }
    saida = fopen(argv[2], "w");
    if (!saida) { perror(argv[2]); return 2; }
    int codigo = yyparse();
    fclose(yyin);
    fclose(saida);
    return codigo;
}

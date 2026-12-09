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
    fprintf(saida, "(async () => {\n%s})();\n", indentado);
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

/* definidas na seção da issue 13 (classes) */
char *resolver_nome_em_classe(const char *nome);
char *gerar_var_instancia(const char *nome);

/* uso de uma variável dentro de uma expressão. Dentro de classe (issue 13),
 * constante da classe vira Classe.NOME e nome sem variável local vira
 * chamada de método em self: saldo -> rbChamar(this, 'saldo') */
char *gerar_variavel(const char *nome) {
    char *r = resolver_nome_em_classe(nome);
    return r ? r : nome_js(nome);
}

/* nome = expr
 *   1ª vez: let nome = expr   (CONSTANTE vira const nome = expr)
 *   depois: nome = expr
 *   1ª vez dentro de if/while/begin: sai só "nome = expr" e o nome vai para a
 *   lista de pendentes; o "let nome;" é posto antes do bloco por fechar_bloco_js() */
char *gerar_atribuicao(const char *nome, const char *expr) {
    if (nome[0] == '@') {   /* @x = expr (issue 13): sem let */
        char *v = gerar_var_instancia(nome);
        char *r = formatar("%s = %s", v, expr);
        free(v);
        return r;
    }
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
    char *js = nome[0] == '@' ? gerar_var_instancia(nome) : nome_js(nome);
    char *r;
    if (nome[0] == '@' || variavel_declarada(nome)) {
        r = formatar("%s = %s(%s, %s)", js, funcao, js, expr);
    } else {
        char *valor = formatar("%s(null, %s)", funcao, expr);
        r = gerar_atribuicao(nome, valor);
        free(valor);
    }
    free(js);
    return r;
}

/* Issue 5 */
char *gerar_booleano(void) { return NULL; }
char *gerar_nil(void) { return NULL; }

/* (adiantado pela issue 9, para h[:a] e chaves a: 1) :nome -> rbSimbolo('nome') */
char *gerar_simbolo(const char *nome) {
    return formatar("rbSimbolo('%s')", nome);
}

/* Issue 6 */
char *gerar_comparacao(void) { return NULL; }
char *gerar_logico(void) { return NULL; }
char *gerar_negacao(void) { return NULL; }

/* Issue 7 */
char *gerar_if(void) { return NULL; }
char *gerar_unless(void) { return NULL; }
char *gerar_case(void) { return NULL; }
char *gerar_ternario(void) { return NULL; }
char *gerar_modificador(void) { return NULL; }

/* Issue 8 */
char *gerar_while(void) { return NULL; }
char *gerar_until(void) { return NULL; }
char *gerar_for(void) { return NULL; }
char *gerar_break(void) { return NULL; }
char *gerar_next(void) { return NULL; }
char *gerar_redo(void) { return NULL; }

char *aplicar_retorno_implicito(const char *corpo);   /* issue 11 */
char *indentar(const char *texto);

/* (adiantado pela issue 9) bloco do |x| ... end ou { |x| ... } -> arrow function
 * com retorno implícito (map e select usam o valor do bloco):
 *   do |k, v| puts k end  ->  (k, v) => {\n  return rbPuts(k);\n}
 * O escopo do bloco (ESCOPO_BLOCO) é aberto pela gramática antes dos
 * parâmetros. Chame logo depois de reduzir o corpo. */
char *gerar_bloco(const char *params, const char *corpo) {
    char *c = aplicar_retorno_implicito(corpo);
    char *r;
    if (!*c) {
        r = formatar("(%s) => {}", params);
    } else {
        char *ind = indentar(c);
        r = formatar("(%s) => {\n%s}", params, ind);
        free(ind);
    }
    free(c);
    return r;
}

/* ---- Issue 9: arrays e hashes ----
 * Arrays são Array do JS; hashes são RbHash do runtime (chave pode ser
 * símbolo, string, número...; mantém a ordem; tem valor padrão).
 *   [1, 2]            ->  [1, 2]
 *   %w[a b]           ->  [`a`, `b`]
 *   {a: 1, "b" => 2}  ->  RbHash.de([[rbSimbolo('a'), 1], [`b`, 2]])
 *   {}                ->  new RbHash()
 *   Hash.new(0)       ->  new RbHash(0)            (veja gerar_chamada_metodo)
 *   x[i]              ->  rbIndice(x, i)
 *   x[i] = v          ->  rbDefinirIndice(x, i, v)
 *   x[i] += v         ->  rbDefinirIndice(x, i, rbSomarOp(rbIndice(x, i), v))
 *   a << b            ->  rbInserir(a, b)
 * Os métodos (first, size, join, include?...) passam por rbChamar e a
 * tabela rbMetodos do runtime. */

/* itens já separados por vírgula (NULL = vazio) */
char *gerar_vetor(const char *itens) {
    return formatar("[%s]", itens ? itens : "");
}

/* %w[a b c]: separa o texto nos espaços e quebras de linha */
char *gerar_vetor_palavras(const char *texto) {
    char *copia = strdup(texto), *itens = strdup("");
    for (char *p = strtok(copia, " \t\r\n"); p; p = strtok(NULL, " \t\r\n")) {
        char *esc = escapar_texto(p);
        char *t = formatar("%s%s`%s`", itens, *itens ? ", " : "", esc);
        free(esc); free(itens);
        itens = t;
    }
    free(copia);
    char *r = gerar_vetor(itens);
    free(itens);
    return r;
}

/* chave => valor -> [chave, valor] */
char *gerar_par(const char *chave, const char *valor) {
    return formatar("[%s, %s]", chave, valor);
}

/* pares já separados por vírgula (NULL = hash vazio) */
char *gerar_hash(const char *pares) {
    if (!pares) return strdup("new RbHash()");
    return formatar("RbHash.de([%s])", pares);
}

char *gerar_indexacao(const char *alvo, const char *indice) {
    return formatar("rbIndice(%s, %s)", alvo, indice);
}

/* op: "=" ou "+" / "-" (para += e -=) */
char *gerar_atribuicao_indice(const char *alvo, const char *indice, const char *op,
                              const char *expr) {
    if (strcmp(op, "=") == 0)
        return formatar("rbDefinirIndice(%s, %s, %s)", alvo, indice, expr);
    char *atual = gerar_indexacao(alvo, indice);
    char *novo = gerar_binario(op, atual, expr);
    char *r = formatar("rbDefinirIndice(%s, %s, %s)", alvo, indice, novo);
    free(atual); free(novo);
    return r;
}

char *gerar_insercao(const char *alvo, const char *valor) {
    return formatar("rbInserir(%s, %s)", alvo, valor);
}

/* Issue 10 */
char *gerar_intervalo(void) { return NULL; }

char *gerar_new(const char *classe, const char *args);   /* issue 13 */

/* (adiantado pela issue 13) alvo.nome(args)
 * Convenção usada em TODA a gramática: chamada em objeto é sempre chamada de
 * MÉTODO, com ou sem parênteses (obj.nome e obj.nome() geram o mesmo JS).
 * Por isso attr_reader gera métodos, não getters.
 *   Classe.new(a)  ->  new Classe(a)
 *   obj.nome       ->  rbChamar(obj, 'nome')   (o runtime escolhe entre o
 *                      método do objeto e a tabela rbMetodos)
 *   self.nome      ->  rbChamar(this, 'nome')  (também via rbChamar: self.class
 *                      e self.to_s vêm de rbMetodos, não existem em this)
 *   obj.each do |x| ... end  ->  rbChamar(obj, 'each', (x) => {...})
 *                      (issue 9: o bloco vai como último argumento)
 *   Hash.new(0)    ->  new RbHash(0)
 *   Hash.new { |h, k| ... }  ->  rbHashComPadrao((h, k) => {...})
 * args e bloco NULL = não tem. */
char *gerar_chamada_metodo(const char *alvo, const char *nome, const char *args,
                           const char *bloco) {
    if (!args) args = "";
    if (strcmp(nome, "new") == 0 && strcmp(alvo, "Hash") == 0) {
        if (bloco) return formatar("rbHashComPadrao(%s)", bloco);
        return formatar("new RbHash(%s)", args);
    }
    if (strcmp(nome, "new") == 0) return gerar_new(alvo, args);
    char *todos = !bloco ? strdup(args)
                : *args  ? formatar("%s, %s", args, bloco) : strdup(bloco);
    char *r = *todos ? formatar("rbChamar(%s, '%s', %s)", alvo, nome, todos)
                     : formatar("rbChamar(%s, '%s')", alvo, nome);
    free(todos);
    return r;
}

/* Issue 11 */
char *gerar_metodo(void) { return NULL; }
char *gerar_chamada(void) { return NULL; }
char *gerar_retorno(void) { return NULL; }

/* (adiantado pela issue 13) parâmetro de def: declara o nome no escopo do
 * método (chame depois de abrir_escopo). padrao NULL = sem valor padrão.
 *   saldo = 0  ->  saldo = 0   (default do JS) */
char *gerar_parametro(const char *nome, const char *padrao) {
    declarar_variavel(nome);
    char *js = nome_js(nome);
    if (!padrao) return js;
    char *r = formatar("%s = %s", js, padrao);
    free(js);
    return r;
}

/* (adiantado pela issue 13) retorno implícito: o método Ruby devolve o valor
 * do último comando. Cada regra de comando chama anotar_comando(texto, ok)
 * com ok = 1 se dá para pôr "return " na frente. O último comando do corpo é
 * o último anotado antes do END (comandos internos de if/while são anotados
 * antes do comando de fora), e o texto dele é o final do corpo.
 * comandos vazio zera a anotação (corpo vazio não tem retorno). */
static size_t ultimo_cmd_tam = 0;
static int ultimo_cmd_retornavel = 0;

void anotar_comando(const char *texto, int retornavel) {
    ultimo_cmd_tam = strlen(texto);
    ultimo_cmd_retornavel = retornavel;
}

void zerar_ultimo_comando(void) {
    ultimo_cmd_tam = 0;
    ultimo_cmd_retornavel = 0;
}

/* "a;\nb;\n" -> "a;\nreturn b;\n" (devolve texto novo) */
char *aplicar_retorno_implicito(const char *corpo) {
    size_t n = strlen(corpo);
    if (!ultimo_cmd_retornavel || ultimo_cmd_tam == 0 || ultimo_cmd_tam > n)
        return strdup(corpo);
    size_t inicio = n - ultimo_cmd_tam;
    return formatar("%.*sreturn %s", (int)inicio, corpo, corpo + inicio);
}

/* Issue 12 */
char *gerar_lambda(void) { return NULL; }
char *gerar_proc(void) { return NULL; }
char *gerar_yield(void) { return NULL; }
char *gerar_passagem_bloco(void) { return NULL; }
char *gerar_require(void) { return NULL; }
char *gerar_delegacao(void) { return NULL; }

/* ---- Issue 13: classes e objetos ----
 *
 * class Conta < Base            class Conta extends Base {
 *   LIMITE = 3                    static LIMITE = 3;
 *   attr_reader :saldo            saldo() { return this._saldo; }
 *   def initialize(s)             constructor(s) { super(); this._saldo = s; }
 *     @saldo = s
 *   end
 *   def dobro                     dobro() { return rbMultiplicar(rbChamar(this, 'saldo'), 2); }
 *     saldo * 2
 *   end
 *   def self.criar                static criar() { return new Conta(Conta.LIMITE); }
 *     Conta.new(LIMITE)
 *   end
 * end                           }
 *
 * Convenções:
 *   - @x vira this._x. O _ é obrigatório: attr_reader gera o MÉTODO x() no
 *     protótipo, e uma propriedade this.x no objeto esconderia esse método.
 *   - obj.x é sempre chamada de método (veja gerar_chamada_metodo).
 *   - Constante da classe vira static e, dentro da classe, Classe.NOME.
 *   - Dentro de método, nome sem variável local é método de self: rbChamar(this, 'x').
 *   - Classes não se aninham (class dentro de class não é aceito). */

static char  *classe_atual = NULL;       /* NULL fora de class ... end */
static char  *superclasse_atual = NULL;  /* NULL se não tem < Base */
static char **constantes_classe = NULL;  /* constantes declaradas na classe */
static int    n_constantes_classe = 0;
static int    dentro_metodo = 0;         /* > 0 dentro de def (de classe) */

/* chamada pelo cabeçalho "class Nome [< Base]", antes do corpo */
void iniciar_classe(const char *nome, const char *base) {
    classe_atual = strdup(nome);
    superclasse_atual = base ? strdup(base) : NULL;
}

/* chamadas no começo (depois do nome) e no fim de cada def da classe */
void abrir_metodo(void) {
    abrir_escopo(ESCOPO_METODO);
    dentro_metodo++;
}

void fechar_metodo(void) {
    fechar_escopo();
    dentro_metodo--;
}

/* usada por gerar_variavel: devolve NULL se o nome não muda por estar na classe */
char *resolver_nome_em_classe(const char *nome) {
    if (!classe_atual) return NULL;
    if (isupper((unsigned char)nome[0])) {
        if (lista_tem(constantes_classe, n_constantes_classe, nome))
            return formatar("%s.%s", classe_atual, nome);
        return NULL;
    }
    if (dentro_metodo && !variavel_declarada(nome))
        return formatar("rbChamar(this, '%s')", nome);
    return NULL;
}

/* @saldo -> this._saldo   (o texto vem do léxico com o @) */
char *gerar_var_instancia(const char *nome) {
    return formatar("this._%s", nome[0] == '@' ? nome + 1 : nome);
}

/* Classe.new(args) -> new Classe(args). Alvo que não é um nome simples
 * (ex.: rbChamar(...)) vai entre parênteses: new (alvo)(args) */
char *gerar_new(const char *classe, const char *args) {
    if (!args) args = "";
    if (strpbrk(classe, "( `"))
        return formatar("new (%s)(%s)", classe, args);
    return formatar("new %s(%s)", classe, args);
}

/* monta "cabecalho {\n corpo }\n" com o corpo indentado ("{}" se vazio) */
static char *bloco_metodo(const char *cabecalho, const char *corpo) {
    if (!*corpo) return formatar("%s {}\n", cabecalho);
    char *ind = indentar(corpo);
    char *r = formatar("%s {\n%s}\n", cabecalho, ind);
    free(ind);
    return r;
}

/* def initialize(params) -> constructor(params). Numa subclasse o JS exige
 * super() antes de usar this; se o corpo não chama super, ele é posto no
 * começo (a issue 16 trata o super com argumentos). */
char *gerar_construtor(const char *params, const char *corpo) {
    char *c = (superclasse_atual && !strstr(corpo, "super("))
                  ? juntar("super();\n", corpo) : strdup(corpo);
    char *cab = formatar("constructor(%s)", params);
    char *r = bloco_metodo(cab, c);
    free(c); free(cab);
    return r;
}

/* def nome(params) ... end -> nome(params) { ... } com retorno implícito.
 * Chame logo depois de reduzir o corpo (usa a anotação do último comando). */
char *gerar_metodo_instancia(const char *nome, const char *params, const char *corpo) {
    if (strcmp(nome, "initialize") == 0) return gerar_construtor(params, corpo);
    char *c = aplicar_retorno_implicito(corpo);
    char *cab = formatar("%s(%s)", nome, params);
    char *r = bloco_metodo(cab, c);
    free(c); free(cab);
    return r;
}

/* def self.nome(params) ... end -> static nome(params) { ... } */
char *gerar_metodo_classe(const char *nome, const char *params, const char *corpo) {
    char *c = aplicar_retorno_implicito(corpo);
    char *cab = formatar("static %s(%s)", nome, params);
    char *r = bloco_metodo(cab, c);
    free(c); free(cab);
    return r;
}

/* attr_reader :a, :b -> um método por nome: a() { return this._a; }
 * nomes vem separado por vírgula ("a,b"). Devolve NULL se a macro não é
 * attr_reader (attr_writer/attr_accessor não são suportados ainda). */
char *gerar_attr_reader(const char *macro, const char *nomes) {
    if (strcmp(macro, "attr_reader") != 0) {
        fprintf(stderr, "erro na linha %d: '%s' não é suportado no corpo da classe\n",
                yylineno, macro);
        return NULL;
    }
    char *copia = strdup(nomes), *r = strdup("");
    for (char *n = strtok(copia, ","); n; n = strtok(NULL, ",")) {
        char *m = formatar("%s%s() {\n  return this._%s;\n}\n", *r ? "\n" : "", n, n);
        char *t = juntar(r, m);
        free(r); free(m);
        r = t;
    }
    free(copia);
    return r;
}

/* LIMITE = 3 no corpo da classe -> static LIMITE = 3; */
char *gerar_constante_classe(const char *nome, const char *expr) {
    if (!lista_tem(constantes_classe, n_constantes_classe, nome))
        lista_add(&constantes_classe, &n_constantes_classe, nome);
    return formatar("static %s = %s;\n", nome, expr);
}

/* junta os membros do corpo com uma linha em branco entre eles */
char *juntar_membro(const char *corpo, const char *membro) {
    if (!*corpo) return strdup(membro);
    return formatar("%s\n%s", corpo, membro);
}

/* fecha a classe: monta o texto e limpa o estado da classe atual */
char *gerar_classe(const char *corpo) {
    char *cab = superclasse_atual
                    ? formatar("class %s extends %s", classe_atual, superclasse_atual)
                    : formatar("class %s", classe_atual);
    char *r = bloco_metodo(cab, corpo);
    free(cab);
    free(classe_atual); classe_atual = NULL;
    free(superclasse_atual); superclasse_atual = NULL;
    lista_limpar(&constantes_classe, &n_constantes_classe);
    return r;
}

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

/* Precedência (do mais fraco ao mais forte). A issue 6 acrescenta, ANTES de
 * MAIS e MENOS, as linhas dos operadores lógicos e relacionais:
 *   %left  OU_LOGICO
 *   %left  E_LOGICO
 *   %right NAO_LOGICO
 *   %nonassoc IGUAL_IGUAL DIFERENTE MAIOR MENOR MAIOR_IGUAL MENOR_IGUAL
 */

/* Conflito de `puts (1 + 2) * 3`: depois de `puts ( expressao` e com ) na
 * frente, o ) tanto fecha a chamada puts(...) quanto o agrupamento (...).
 * Resolvido por precedência a favor do agrupamento, que é o que o Ruby faz.
 * Para puts(1) o resultado é o mesmo, só sai um par de parênteses a mais. */
%precedence ARGUMENTO_UNICO   /* só para %prec (não vem do léxico) */
%precedence FECHA_PAR

%left  INSERE       /* a << b (issue 9): abaixo de + e -, acima dos relacionais
                       (as linhas da issue 6 entram ANTES desta) */
%left  MAIS MENOS
%left  VEZES DIVIDIDO RESTO
%precedence UMENOS  /* só para %prec do menos unário (não vem do léxico):
                        abaixo de ** e acima de * / %, como no Ruby: -2 ** 2 = -4 */
%right ELEVADO

%start programa

%type <str> comandos comando
%type <str> saida nome_saida argumentos string partes_string
%type <str> expressao primario
%type <str> atribuicao alvo
%type <str> chamada_encadeada parametros lista_parametros parametro
%type <str> classe corpo_classe membro_classe metodo_classe lista_simbolos
%type <str> vetor hash pares par args_chamada argumentos_chamada
%type <str> bloco bloco_opcional parametros_bloco lista_parametros_bloco


%%

/* ==================== 3. REGRAS ==================== */

/* ---- Issue 1: Estrutura executável ---- */

programa : comandos FIMARQUIVO
             { emitir_programa($1); free($1); }
         ;

comandos : /* vazio */
             { $$ = strdup(""); zerar_ultimo_comando(); }
         | comandos comando
             { $$ = juntar($1, $2); free($1); free($2); }
         ;

/* Por enquanto só a linha em branco. As outras issues acrescentam aqui
 * as suas alternativas (ex.: comando : expressao FIMDELINHA). */
comando  : FIMDELINHA
             { $$ = strdup(""); }
         | saida FIMDELINHA
             { $$ = formatar("%s;\n", $1); anotar_comando($$, 1); free($1); }
         | atribuicao FIMDELINHA
             { $$ = formatar("%s;\n", $1);
               /* "return let x = 1" não é JS válido */
               anotar_comando($$, strncmp($1, "let ", 4) != 0 && strncmp($1, "const ", 6) != 0);
               free($1); }
         | expressao FIMDELINHA
             { $$ = formatar("%s;\n", $1); anotar_comando($$, 1); free($1); }
         | classe FIMDELINHA
             { $$ = $1; anotar_comando($$, 0); }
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

argumentos : expressao %prec ARGUMENTO_UNICO
           | argumentos VIRGULA expressao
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
          | MENOS expressao %prec UMENOS
              { $$ = gerar_unario($2); free($2); }
          | expressao INSERE expressao   /* issue 9 */
              { $$ = gerar_insercao($1, $3); free($1); free($3); }
          | primario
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
          | VAR_INSTANCIA
              { $$ = gerar_var_instancia($1); free($1); }
          | SELF
              { $$ = strdup("this"); }
          | chamada_encadeada
          | SIMBOLO   /* (adiantado pela issue 9, para h[:a]) */
              { $$ = gerar_simbolo($1); free($1); }
          | vetor
          | hash
          | primario ABRE_COL expressao FECHA_COL   /* indexação (issue 9) */
              { $$ = gerar_indexacao($1, $3); free($1); free($3); }
          ;

/* ---- Issue 4: Variáveis e atribuições ----
 * regras: atribuicao, alvo
 * (o uso de uma variável numa expressão é IDENTIFICADOR/CONSTANTE em primario) */

atribuicao : alvo IGUAL expressao
               { $$ = gerar_atribuicao($1, $3); free($1); free($3); }
           | alvo MAIS_IGUAL expressao
               { $$ = gerar_atribuicao_composta($1, "+", $3); free($1); free($3); }
           | alvo MENOS_IGUAL expressao
               { $$ = gerar_atribuicao_composta($1, "-", $3); free($1); free($3); }
           /* x[i] = v, x[i] += v, x[i] -= v (issue 9) */
           | primario ABRE_COL expressao FECHA_COL IGUAL expressao
               { $$ = gerar_atribuicao_indice($1, $3, "=", $6); free($1); free($3); free($6); }
           | primario ABRE_COL expressao FECHA_COL MAIS_IGUAL expressao
               { $$ = gerar_atribuicao_indice($1, $3, "+", $6); free($1); free($3); free($6); }
           | primario ABRE_COL expressao FECHA_COL MENOS_IGUAL expressao
               { $$ = gerar_atribuicao_indice($1, $3, "-", $6); free($1); free($3); free($6); }
           ;

/* o que pode ficar à esquerda do = (as issues 9 e 13 acrescentam x[i] e @x) */
alvo       : IDENTIFICADOR
           | CONSTANTE
           | VAR_INSTANCIA   /* issue 13: @x = ... (gerar_atribuicao vê o @) */
           ;

/* ---- Issue 5: Tipos e valores ----
 * regras: literal */

/* ---- Issue 6: Operadores relacionais e lógicos ----
 * regras: expressao_logica, expressao_relacional */

/* ---- Issue 7: Condicionais ----
 * regras: condicional, senao, casos, ternario, modificador */

/* ---- Issue 8: Repetições ----
 * regras: repeticao, controle, bloco, parametros_bloco */

/* (adiantado pela issue 9, para ["a", "b"].each do |x| ... end)
 * O escopo do bloco é aberto antes dos parâmetros, para eles serem
 * declarados nele (a ação no meio vira $2). */
bloco : DO { abrir_escopo(ESCOPO_BLOCO); } parametros_bloco comandos END
          { $$ = gerar_bloco($3, $4); fechar_escopo(); free($3); free($4); }
      | ABRE_CHAVE { abrir_escopo(ESCOPO_BLOCO); } parametros_bloco comandos FECHA_CHAVE
          { $$ = gerar_bloco($3, $4); fechar_escopo(); free($3); free($4); }
      ;

parametros_bloco : /* vazio */
                     { $$ = strdup(""); }
                 | BARRA BARRA
                     { $$ = strdup(""); }
                 | BARRA lista_parametros_bloco BARRA
                     { $$ = $2; }
                 ;

lista_parametros_bloco : IDENTIFICADOR
                           { declarar_variavel($1); $$ = nome_js($1); free($1); }
                       | lista_parametros_bloco VIRGULA IDENTIFICADOR
                           { declarar_variavel($3); char *n = nome_js($3);
                             $$ = formatar("%s, %s", $1, n); free(n); free($1); free($3); }
                       ;

/* ---- Issue 9: Arrays e hashes ----
 * regras: vetor, hash, pares, par, indexacao, chamada
 * A indexação x[i] fica em primario e x[i] = v em atribuicao. A vírgula
 * depois do último item é aceita: [1, 2,] e {a: 1,} */

vetor : ABRE_COL FECHA_COL
          { $$ = gerar_vetor(NULL); }
      | ABRE_COL argumentos FECHA_COL
          { $$ = gerar_vetor($2); free($2); }
      | ABRE_COL argumentos VIRGULA FECHA_COL
          { $$ = gerar_vetor($2); free($2); }
      | LISTA_PALAVRAS
          { $$ = gerar_vetor_palavras($1); free($1); }
      ;

hash : ABRE_CHAVE FECHA_CHAVE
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

/* a: 1 (chave símbolo), "a" => 1 (qualquer chave) e produto: (sem valor:
 * usa a variável ou método produto, como no Ruby 3.1) */
par : ROTULO expressao
        { char *k = gerar_simbolo($1); $$ = gerar_par(k, $2); free(k); free($1); free($2); }
    | ROTULO
        { char *k = gerar_simbolo($1), *v = gerar_variavel($1);
          $$ = gerar_par(k, v); free(k); free(v); free($1); }
    | expressao SETA_HASH expressao
        { $$ = gerar_par($1, $3); free($1); free($3); }
    ;

/* ---- Issue 10: Ranges e iteração ----
 * regras: intervalo, chamada_encadeada */

/* (adiantado pela issue 13) obj.metodo, obj.metodo(), obj.metodo(a, b),
 * com bloco opcional no fim (issue 9). Com ou sem parênteses o JS é o
 * mesmo (veja gerar_chamada_metodo). */
chamada_encadeada : primario PONTO IDENTIFICADOR args_chamada bloco_opcional
                      { $$ = gerar_chamada_metodo($1, $3, $4, $5);
                        free($1); free($3); free($4); free($5); }
                  ;

/* NULL = sem parênteses */
args_chamada : /* vazio */
                 { $$ = NULL; }
             | ABRE_PAR FECHA_PAR
                 { $$ = NULL; }
             | ABRE_PAR argumentos_chamada FECHA_PAR
                 { $$ = $2; }
             ;

/* argumentos nomeados (a: 1, produto:) vão no fim, juntos num hash,
 * como o Ruby faz com um método que recebe um hash */
argumentos_chamada : argumentos
                   | pares
                       { $$ = gerar_hash($1); free($1); }
                   | argumentos VIRGULA pares
                       { char *h = gerar_hash($3);
                         $$ = formatar("%s, %s", $1, h); free(h); free($1); free($3); }
                   ;

bloco_opcional : /* vazio */
                   { $$ = NULL; }
               | bloco
               ;

/* ---- Issue 11: Métodos e parâmetros ----
 * regras: definicao_metodo, parametros, parametro, retorno,
 *   chamada_sem_parenteses */

/* (adiantado pela issue 13) parâmetros de def; cada um é declarado no escopo
 * do método, que precisa estar aberto antes (abrir_metodo) */
parametros : /* vazio */
               { $$ = strdup(""); }
           | ABRE_PAR FECHA_PAR
               { $$ = strdup(""); }
           | ABRE_PAR lista_parametros FECHA_PAR
               { $$ = $2; }
           ;

lista_parametros : parametro
                 | lista_parametros VIRGULA parametro
                     { $$ = formatar("%s, %s", $1, $3); free($1); free($3); }
                 ;

parametro : IDENTIFICADOR
              { $$ = gerar_parametro($1, NULL); free($1); }
          | IDENTIFICADOR IGUAL expressao
              { $$ = gerar_parametro($1, $3); free($1); free($3); }
          ;

/* ---- Issue 12: Blocos, lambdas e procs ----
 * regras: lambda, argumento_bloco */

/* ---- Issue 13: Classes e objetos ----
 * regras: classe, cabecalho_classe, corpo_classe, membro_classe,
 *   metodo_classe, lista_simbolos
 * O cabeçalho é reduzido antes do corpo: assim o nome da classe e as
 * constantes já são conhecidos quando os métodos são lidos. */

classe : cabecalho_classe corpo_classe END
           { $$ = gerar_classe($2); free($2); }
       ;

cabecalho_classe : CLASS CONSTANTE FIMDELINHA
                     { iniciar_classe($2, NULL); free($2); }
                 | CLASS CONSTANTE MENOR CONSTANTE FIMDELINHA
                     { iniciar_classe($2, $4); free($2); free($4); }
                 ;

corpo_classe : /* vazio */
                 { $$ = strdup(""); }
             | corpo_classe FIMDELINHA
             | corpo_classe membro_classe FIMDELINHA
                 { $$ = juntar_membro($1, $2); free($1); free($2); }
             ;

membro_classe : metodo_classe
              | CONSTANTE IGUAL expressao
                  { $$ = gerar_constante_classe($1, $3); free($1); free($3); }
              | IDENTIFICADOR lista_simbolos
                  { $$ = gerar_attr_reader($1, $2); free($1); free($2);
                    if (!$$) YYABORT; }
              | IDENTIFICADOR ABRE_PAR lista_simbolos FECHA_PAR
                  { $$ = gerar_attr_reader($1, $3); free($1); free($3);
                    if (!$$) YYABORT; }
              ;

/* nomes dos símbolos separados por vírgula: :a, :b -> "a,b" */
lista_simbolos : SIMBOLO
               | lista_simbolos VIRGULA SIMBOLO
                   { $$ = formatar("%s,%s", $1, $3); free($1); free($3); }
               ;

/* def nome(...) e def self.nome(...). A ação no meio abre o escopo do método
 * antes dos parâmetros, para eles serem declarados nele. */
metodo_classe : DEF IDENTIFICADOR { abrir_metodo(); } parametros FIMDELINHA comandos END
                  { $$ = gerar_metodo_instancia($2, $4, $6);
                    fechar_metodo(); free($2); free($4); free($6); }
              | DEF SELF PONTO IDENTIFICADOR { abrir_metodo(); } parametros FIMDELINHA comandos END
                  { $$ = gerar_metodo_classe($4, $6, $8);
                    fechar_metodo(); free($4); free($6); free($8); }
              ;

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

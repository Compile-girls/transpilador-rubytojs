/* ruby2js.y: gramática Bison do transpilador Ruby -> JavaScript
 *
 * Seções do arquivo (procure por "Issue N" para achar a de cada issue):
 *   1. FUNÇÕES EM C   a geração do JavaScript, em funções agrupadas por issue
 *   2. TOKENS         os tokens, agrupados por issue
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
static int usou_retry = 0;       /* retry dentro de um rescue: o begin vira um laço (issue 29) */
static int n_tentar = 0;
static char **globais = NULL;    /* as $globais usadas, declaradas no começo (issue 23) */
static int n_globais = 0;
static int nivel_resgate = 0;    /* quantos rescue estão abertos agora (issue 26) */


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
    /* (issue 23) let $a = null, $b = null;  o Ruby devolve nil para uma global sem valor */
    char *declaracao_globais = strdup("");
    for (int i = 0; i < n_globais; i++) {
        char *novo = formatar("%s%s%s = null", declaracao_globais, i ? ", " : "  let ", globais[i]);
        free(declaracao_globais);
        declaracao_globais = novo;
    }
    fprintf(saida, "'use strict';\n");
    fprintf(saida, "Object.assign(globalThis, require('../src/ruby_runtime.js'));\n\n");
    fprintf(saida, "(async () => {\n%s%s%s%s})();\n",
            usa_temporario ? "  let rb$t;   // valor da esquerda em && e ||\n" : "",
            declaracao_globais, n_globais ? ";\n" : "",
            indentado);
    free(declaracao_globais);
    free(indentado);
}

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

/* (issue 26) "a" "b" (dois literais vizinhos, também com \ no fim da linha) valem um só:
 * `a` e `b` viram `ab` */
char *juntar_literais(const char *a, const char *b) {
    size_t la = strlen(a);
    char *r = malloc(la + strlen(b) + 1);
    memcpy(r, a, la - 1);            /* sem a crase do fim de a */
    strcpy(r + la - 1, b + 1);       /* sem a crase do começo de b */
    return r;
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
    if (decimal) return formatar("rbFloat(%s)", texto);
    /* issue 29: inteiro acima de 2**53 vira BigInt (o runtime soma, multiplica... sem perder dígitos) */
    if (strlen(texto) > 15) return formatar("rbBig(%sn)", texto);
    return strdup(texto);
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

/* esquece um nome do escopo atual (a variável do rescue só existe dentro dele) */
void remover_variavel(const char *nome) {
    Escopo *e = &escopos[topo];
    for (int i = 0; i < e->n_nomes; i++) {
        if (strcmp(e->nomes[i], nome) == 0) {
            free(e->nomes[i]);
            e->nomes[i] = e->nomes[e->n_nomes - 1];
            e->n_nomes--;
            return;
        }
    }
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
    if (strcmp(nome, "TypeError") == 0) return strdup("RbTypeError");   /* issue 26: não o do JS */
    if (strcmp(nome, "Math") == 0) return strdup("RbMath");             /* issue 29: Math.sqrt devolve Float */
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

/* ---- Issue 13: o que o resto do gerador precisa saber das classes ----
 * As classes já declaradas (com a superclasse e as constantes de cada uma) e qual
 * é a classe aberta agora. O restante da issue 13 fica mais abaixo. */

typedef struct {
    char  *nome;
    char  *base;             /* superclasse, ou NULL */
    char **constantes;       /* LIMITE = 3 no corpo da classe */
    int    n_constantes;
    char **vars;             /* @@total, sem o @@ (issue 23) */
    int    n_vars;
    /* issue 29: módulos, visibilidade, reabrir e aninhar */
    int    modulo;           /* module, e não class */
    int    modo;             /* o que os próximos def são: 0 public, 1 private, 2 protected */
    int    module_function;  /* depois de module_function */
    char **privados;   int n_privados;
    char **protegidos; int n_protegidos;
    char  *pos;              /* comandos depois da declaração: include, extend, alias, define_method */
    char  *js_nome;          /* nome no JS de uma classe reaberta (Foo$r1), ou NULL */
    int    reaberta;         /* 0 nova, 1 reabertura de classe do programa, 2 de classe embutida */
    int    pai;              /* classe ou módulo onde esta foi declarada, ou -1 */
    char  *aninhadas;        /* JS das classes declaradas dentro desta (saem antes dela) */
} Classe;

#define MAX_CLASSES 64
static Classe classes[MAX_CLASSES];
static int    n_classes = 0;
static int    classe_atual = -1;    /* índice em classes; -1 fora de class ... end */

/* anexa texto ao fim de um char * guardado (dono do ponteiro) */
static void anexar(char **destino, const char *texto) {
    char *novo = juntar(*destino ? *destino : "", texto);
    free(*destino);
    *destino = novo;
}

static void tirar_nome(char ***lista, int *n, const char *nome) {
    for (int i = 0; i < *n; i++)
        if (strcmp((*lista)[i], nome) == 0) {
            free((*lista)[i]);
            (*lista)[i] = (*lista)[*n - 1];
            (*n)--;
            return;
        }
}

/* private/protected/public de um método: vale o último que foi dito (issue 29) */
static void marcar_visibilidade(Classe *c, const char *nome, int modo) {
    tirar_nome(&c->privados, &c->n_privados, nome);
    tirar_nome(&c->protegidos, &c->n_protegidos, nome);
    if (modo == 1) lista_add(&c->privados, &c->n_privados, nome);
    else if (modo == 2) lista_add(&c->protegidos, &c->n_protegidos, nome);
}

static char *ultimo_def_nome = NULL;   /* nome do último def da classe (private def nome, issue 29) */
static int em_singleton = 0;           /* dentro de class << self: os def são static (issue 29) */
static int usa_visibilidade = 0;       /* o programa tem private ou protected: chamadas com objeto passam por rbChamarEx (issue 29) */
static Classe *classe_corrente(void) { return classe_atual >= 0 ? &classes[classe_atual] : NULL; }

static Classe *achar_classe(const char *nome) {
    for (int i = 0; i < n_classes; i++)
        if (strcmp(classes[i].nome, nome) == 0) return &classes[i];
    return NULL;
}

/* Constante visível na classe atual, na superclasse, na dela...: devolve
 * "Dono.NOME" (texto novo) ou NULL se o nome não é constante de classe. Dentro dos
 * métodos a constante é a propriedade static da classe: LIMITE vira Conta.LIMITE. */
static char *constante_da_classe(const char *nome) {
    if (classe_atual < 0 || !isupper((unsigned char)nome[0])) return NULL;
    Classe *c = &classes[classe_atual];
    for (int i = 0; c && i < MAX_CLASSES; i++) {
        if (lista_tem(c->constantes, c->n_constantes, nome))
            return formatar("%s.%s", c->nome, nome);
        c = c->base ? achar_classe(c->base) : NULL;
    }
    return NULL;
}

/* @saldo -> this._saldo (o texto vem do léxico com o @). O _ é obrigatório:
 * attr_reader gera o MÉTODO saldo() no protótipo, e uma propriedade this.saldo
 * no objeto esconderia esse método. */
char *gerar_var_instancia(const char *nome) {
    return formatar("this._%s", nome[0] == '@' ? nome + 1 : nome);
}

/* (issue 23) $x, @@x e @x como alvo ou valor: o texto vem do léxico com o prefixo.
 * Devolve o JS, ou NULL se for uma variável comum. */
char *gerar_global(const char *nome);
char *gerar_var_classe(const char *nome);
static char *variavel_especial(const char *nome) {
    if (nome[0] == '$') return gerar_global(nome);
    if (nome[0] == '@' && nome[1] == '@') return gerar_var_classe(nome);
    if (nome[0] == '@') return gerar_var_instancia(nome);
    return NULL;
}

/* uso de uma variável dentro de uma expressão (dentro de uma classe, a
 * constante da classe vira Classe.NOME) */
char *gerar_variavel(const char *nome) {
    char *constante = constante_da_classe(nome);
    return constante ? constante : nome_js(nome);
}

/* (issue 20) lambdas que esperam (sleep, mutex.synchronize...) viram async no JS,
 * e as chamadas a elas (nome.call) levam await. Guarda o nome da variável que
 * recebeu uma lambda async; se o mesmo nome passa a guardar outra coisa, deixa
 * de esperar. */
static char **lambdas_async = NULL;
static int n_lambdas_async = 0;

static int lambda_async(const char *nome) {
    return lista_tem(lambdas_async, n_lambdas_async, nome);
}

static void marcar_lambda_async(const char *nome, const char *expr) {
    int espera = strncmp(expr, "async (", 7) == 0;
    if (espera && !lambda_async(nome)) lista_add(&lambdas_async, &n_lambdas_async, nome);
    if (!espera)
        for (int i = 0; i < n_lambdas_async; i++)
            if (strcmp(lambdas_async[i], nome) == 0) lambdas_async[i][0] = '\0';
}

/* nome = expr
 *   1ª vez: let nome = expr   (CONSTANTE vira const nome = expr)
 *   depois: nome = expr
 *   1ª vez dentro de if/while/begin: sai só "nome = expr" e o nome vai para a
 *   lista de pendentes; o "let nome;" é posto antes do bloco por fechar_bloco_js() */
char *gerar_atribuicao(const char *nome, const char *expr) {
    if (nome[0] == '@' || nome[0] == '$') {   /* (issue 13) @x = expr: propriedade do objeto, sem let;
                                               * (issue 23) $x e @@x também não levam let */
        char *v = variavel_especial(nome);
        char *i = formatar("%s = %s", v, expr);
        free(v);
        return i;
    }
    char *js = nome_js(nome);
    char *r;
    marcar_lambda_async(js, expr);   /* issue 20 */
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
/* (issue 29) o novo valor de "x op= expr", sendo "atual" o texto que lê x:
 *   + - * / % **   ->  rbSomarOp(x, e), rbSubtrairOp, rbMultiplicar, rbDividir, rbResto, rbPotencia
 *   ||              ->  x só muda se for nil ou false (e não é avaliado se já tem valor)
 *   &&              ->  x só muda se já tiver valor */
static char *conta_composta(const char *op, const char *atual, const char *expr) {
    const char *f = NULL;
    if      (strcmp(op, "+") == 0)  f = "rbSomarOp";
    else if (strcmp(op, "-") == 0)  f = "rbSubtrairOp";
    else if (strcmp(op, "*") == 0)  f = "rbMultiplicar";
    else if (strcmp(op, "/") == 0)  f = "rbDividir";
    else if (strcmp(op, "%") == 0)  f = "rbResto";
    else if (strcmp(op, "**") == 0) f = "rbPotencia";
    if (f) return formatar("%s(%s, %s)", f, atual, expr);
    if (strcmp(op, "||") == 0)
        return formatar("(rbVerdadeiro(%s) ? %s : %s)", atual, atual, expr);
    return formatar("(rbVerdadeiro(%s) ? %s : %s)", atual, expr, atual);   /* && */
}

/* nome op= expr  ->  nome = conta(nome, expr)
 * Usa as funções do runtime para somar texto, decimal e vetor como no Ruby.
 * Se o nome ainda não existe, o Ruby também dá erro (nil não soma): aqui
 * sai "let nome = rbSomarOp(null, expr)" e o runtime lança o erro.
 * x ||= v com x nunca definido é só x = v. */
char *gerar_atribuicao_composta(const char *nome, const char *op, const char *expr) {
    if (nome[0] == '@' || nome[0] == '$') {   /* (issue 13) @x += expr  ->  this._x = rbSomarOp(this._x, expr)
                                               * (issue 23) $x e @@x, igual */
        char *v = variavel_especial(nome);
        char *c = conta_composta(op, v, expr);
        char *i = formatar("%s = %s", v, c);
        free(c); free(v);
        return i;
    }
    char *js = nome_js(nome);
    char *r;
    if (variavel_declarada(nome)) {
        char *c = conta_composta(op, js, expr);
        r = formatar("%s = %s", js, c);
        free(c);
    } else if (strcmp(op, "||") == 0) {
        r = gerar_atribuicao(nome, expr);
    } else if (strcmp(op, "&&") == 0) {
        r = gerar_atribuicao(nome, "null");
    } else {
        char *c = conta_composta(op, "null", expr);
        r = gerar_atribuicao(nome, c);
        free(c);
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
    /* issue 29: < > <= >= pelo runtime: texto, objeto com <=> e erro (comparison of X with Y failed) */
    const char *f = strcmp(op, "<") == 0 ? "rbMenor" : strcmp(op, ">") == 0 ? "rbMaior"
                  : strcmp(op, "<=") == 0 ? "rbMenorIgual" : "rbMaiorIgual";
    return formatar("%s(%s, %s)", f, esq, dir);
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
    char *retorno;   /* (issue 11) o comando com "return" na última instrução; NULL = derivar do valor */
    int   eh_begin;  /* (issue 29) begin ... end sem rescue: com while/until no fim é do-while */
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
    free(t->antes); free(t->comando); free(t->valor); free(t->retorno); free(t);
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
    /* (issue 11) "let x = v" não vale como expressão: devolve-se x depois de declarar */
    size_t prefixo = strncmp(atribuicao, "let ", 4) == 0 ? 4 : strncmp(atribuicao, "const ", 6) == 0 ? 6 : 0;
    if (prefixo) {
        const char *igual = strstr(atribuicao, " = ");
        t->retorno = formatar("%s;\nreturn %.*s;\n", atribuicao, (int)(igual - atribuicao - prefixo), atribuicao + prefixo);
    }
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
/* ---- Issue 11: retorno implícito ----
 * No Ruby o valor da última expressão de um método ou bloco é o valor devolvido.
 * Aqui a última instrução vira "return ...". Se ela é um if/else, o return vai
 * para o fim de cada ramo (por isso o Trecho guarda o campo "retorno"). */

/* o texto já é um comando que desvia o fluxo (return, break, next...)? */
static int eh_fluxo(const char *v) {
    return strncmp(v, "return", 6) == 0 || strncmp(v, "throw ", 6) == 0 ||
           strncmp(v, "break", 5) == 0 || strncmp(v, "continue", 8) == 0 ||
           strncmp(v, "/* redo */", 10) == 0;
}

/* os comandos do trecho, com return na última instrução (devolve texto novo) */
char *aplicar_retorno_implicito(const Trecho *t) {
    if (t->retorno) return juntar(t->antes, t->retorno);
    if (eh_fluxo(t->valor)) return como_comandos(t);
    if (strncmp(t->valor, "rbLoop", 6) == 0) {   /* while/for: o valor do laço é nil */
        char *c = como_comandos(t), *r = juntar(c, "return null;\n");
        free(c);
        return r;
    }
    return formatar("%sreturn %s;\n", t->antes, t->valor);
}

/* { ... } com o retorno implícito dentro (ramo de um if) */
static char *bloco_retorno(const Trecho *t) {
    char *texto = aplicar_retorno_implicito(t), *indentado = indentar(texto);
    char *r = formatar("{\n%s}", indentado);
    free(texto); free(indentado);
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
    /* (issue 11) a mesma instrução com return no fim de cada ramo */
    char *rsim = bloco_retorno(entao);
    if (!senao) {
        t->retorno = formatar("if (%s) %s\nreturn null;\n", cond, rsim);
    } else if (senao->eh_if) {
        t->retorno = formatar("if (%s) %s else %s", cond, rsim, senao->retorno);
    } else {
        char *rnao = bloco_retorno(senao);
        t->retorno = formatar("if (%s) %s else %s\n", cond, rsim, rnao);
        free(rnao);
    }
    free(rsim);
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

/* (issue 29) case com valor ou sem valor: o when de um case sem valor é uma condição */
static int pilha_case[64];
static int topo_case = 0;
static void entrar_case(int com_valor) { if (topo_case < 64) pilha_case[topo_case++] = com_valor; }
static void sair_case(void) { if (topo_case > 0) topo_case--; }

/* um padrão de "when": rbCasa(padrao, rb$caso), ligado aos anteriores por || */
char *gerar_padrao(const char *anteriores, const char *padrao) {
    if (topo_case > 0 && !pilha_case[topo_case - 1])
        return anteriores ? formatar("%s || rbVerdadeiro(%s)", anteriores, padrao)
                          : formatar("rbVerdadeiro(%s)", padrao);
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
    /* (issue 11) o mesmo case com return nos ramos */
    char *rcorpo = formatar("const rb$caso = %s;\n%s", sujeito, cadeia->retorno);
    char *rind = indentar(rcorpo);
    t->retorno = formatar("{\n%s}\n", rind);
    free(rcorpo); free(rind);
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

/* (issue 29) instrucao while cond / instrucao until cond; begin ... end while cond executa
 * o corpo uma vez antes de testar (do-while). O corpo é uma instrução só: sem break/next. */
Trecho *gerar_laco_modificador(Trecho *instrucao, int ate, const char *cond) {
    char *c = formatar(ate ? "!rbVerdadeiro(%s)" : "rbVerdadeiro(%s)", cond);
    char *corpo = como_comandos(instrucao);
    char *ind = indentar(corpo);
    char *cmd = instrucao->eh_begin ? formatar("do {\n%s} while (%s);\n", ind, c)
                                    : formatar("while (%s) {\n%s}\n", c, ind);
    Trecho *t = novo_trecho(cmd, strdup("null"));
    t->retorno = formatar("%sreturn null;\n", cmd);
    free(c); free(corpo); free(ind);
    liberar_trecho(instrucao);
    return t;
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
    CONTEXTO_BLOCO,
    CONTEXTO_METODO,  /* (issue 11) def: o return dentro de um bloco precisa saber até onde sobe */
    CONTEXTO_LAMBDA   /* (issue 12) ->(x) { }: return, next e break saem só da lambda */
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
        "rbLoop%u: for (%s of %s) {\n%s}\n",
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
char *gerar_break(void);
char *gerar_next(void);
/* break valor / next valor (issue 29): no bloco o valor vira o resultado do método (break) ou da volta (next);
 * no while, for e loop de instrução o valor é descartado */
char *gerar_break_valor(const char *valor) {
    Contexto *ctx = contexto_atual();
    if (ctx && ctx->tipo == CONTEXTO_BLOCO) return formatar("throw rbBreakCom(%s);", valor);
    if (ctx && ctx->tipo == CONTEXTO_LAMBDA) return formatar("return %s;", valor);
    return gerar_break();
}
char *gerar_next_valor(const char *valor) {
    Contexto *ctx = contexto_atual();
    if (ctx && (ctx->tipo == CONTEXTO_BLOCO || ctx->tipo == CONTEXTO_LAMBDA)) return formatar("return %s;", valor);
    return gerar_next();
}
char *gerar_break(void) {
    Contexto *ctx = contexto_atual();

    if (!ctx) {
        return strdup("break;");
    }

    if (ctx->tipo == CONTEXTO_LAMBDA) {   /* (issue 12) break numa lambda encerra a lambda */
        return strdup("return;");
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

    if (ctx->tipo == CONTEXTO_BLOCO || ctx->tipo == CONTEXTO_LAMBDA) {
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
    /* a lista é JS: "a, [b, c], ...resto" (issue 29); cada nome vira variável */
    if (!lista || !*lista) return;
    for (const char *p = lista; *p; ) {
        if (isalpha((unsigned char)*p) || *p == '_') {
            const char *ini = p;
            while (isalnum((unsigned char)*p) || *p == '_') p++;
            char *nome = strndup(ini, (size_t)(p - ini));
            declarar_variavel(nome);
            free(nome);
        } else {
            p++;
        }
    }
}
/* (issue 11) "locais" são os let das variáveis criadas dentro de if/while do
 * corpo: ficam no começo da função, e não fora do bloco */
char *gerar_bloco(const char *parametros, Trecho *corpo, const char *locais) {
    /* No Ruby, a última expressão de um bloco é seu valor de retorno. */
    char *texto = aplicar_retorno_implicito(corpo);
    char *todo = juntar(locais, texto);
    char *ind = indentar(todo);

    /* (issue 13) função de seta, e não function(): ela mantém o this de fora.
     * Dentro de um método de classe o bloco precisa do this do método para
     * enxergar @x (this._x), como o bloco do Ruby enxerga o self. */
    char *r = formatar(
        "(%s) => {\n%s}",
        parametros ? parametros : "",
        ind
    );

    free(texto);
    free(todo);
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

/* %i[a b c] -> [rbSimbolo('a'), rbSimbolo('b'), rbSimbolo('c')] (issue 29) */
char *gerar_lista_simbolos(const char *texto) {
    char *r = strdup(""), *copia = strdup(texto), *save = NULL;
    for (char *p = strtok_r(copia, " \t\r\n", &save); p; p = strtok_r(NULL, " \t\r\n", &save)) {
        char *s = gerar_simbolo(p);
        char *novo = formatar("%s%s%s", r, *r ? ", " : "", s);
        free(s); free(r);
        r = novo;
    }
    char *v = gerar_vetor(r);
    free(r); free(copia);
    return v;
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
    char *atual = formatar("rbIndice(%s, %s)", obj, indice);
    char *c = conta_composta(op, atual, valor);   /* issue 29: * / % ** || && também */
    char *r = formatar("rbDefinirIndice(%s, %s, %s)", obj, indice, c);
    free(atual); free(c);
    return r;
}

/* (issue 29) objeto.nome = v  ->  rbAtribuirAttr(objeto, 'nome', v): chama o método nome=
 * (attr_accessor, attr_writer ou def nome=(v)) e devolve v, como o Ruby.
 * objeto.nome += 1, ||= etc. leem com nome e gravam com nome= */
char *gerar_atribuicao_attr(const char *obj, const char *nome, const char *op, const char *valor) {
    if (nome[0] == '\001') nome++;
    if (strcmp(op, "=") == 0)
        return formatar("rbAtribuirAttr(%s, '%s', %s)", obj, nome, valor);
    char *atual = formatar("rbChamar(%s, '%s')", obj, nome);
    char *c = conta_composta(op, atual, valor);
    char *r = formatar("rbAtribuirAttr(%s, '%s', %s)", obj, nome, c);
    free(atual); free(c);
    return r;
}

/* (issue 29) a, b = b, a   a, *resto = lista   x, y = ponto
 * "destinos" vem da gramática: itens separados por \3, cada um "V nome", "I obj \2 indice" ou
 * "A obj \2 nome", com * na frente do que recebe o resto. A direita é avaliada antes de
 * qualquer atribuição, numa constante (rb$m1), e cada destino pega a sua parte. */
static unsigned contador_multipla = 0;

static char *atribuir_destino(const char *dest, const char *valor) {
    if (dest[0] == 'V') return gerar_atribuicao(dest + 1, valor);
    char *copia = strdup(dest + 1);
    char *sep = strchr(copia, '\2');
    *sep = '\0';
    char *r = dest[0] == 'I' ? gerar_atribuicao_indice(copia, sep + 1, "=", valor)
                              : gerar_atribuicao_attr(copia, sep + 1, "=", valor);
    free(copia);
    return r;
}

Trecho *gerar_atribuicao_multipla(const char *destinos, const char *direita, int unico) {
    char *temp = formatar("rb$m%u", ++contador_multipla);
    char *fonte = unico ? formatar("rbDesempacotar(%s)", direita) : formatar("[%s]", direita);
    char *antes = formatar("const %s = %s;\n", temp, fonte);
    free(fonte);

    char *copia = strdup(destinos);
    char *itens[64];
    int n = 0, splat = -1;
    for (char *p = copia; n < 64; ) {
        itens[n] = p;
        if (p[0] == '*') { splat = n; itens[n] = p + 1; }
        n++;
        char *fim = strchr(p, '\3');
        if (!fim) break;
        *fim = '\0';
        p = fim + 1;
    }
    for (int i = 0; i < n; i++) {
        char *valor;
        if (splat < 0 || i < splat)
            valor = formatar("(%s[%d] ?? null)", temp, i);
        else if (i == splat)
            valor = formatar("%s.slice(%d, Math.max(%d, %s.length - %d))", temp, i, i, temp, n - i - 1);
        else
            valor = formatar("(%s[Math.max(%d, %s.length - %d) + %d] ?? null)", temp, splat, temp, n - splat - 1, i - splat - 1);
        char *comando = atribuir_destino(itens[i], valor);
        char *linha = formatar("%s%s;\n", antes, comando);
        free(antes); free(comando); free(valor);
        antes = linha;
    }
    free(copia);

    Trecho *t = novo_trecho(strdup(""), temp);   /* o valor de a, b = 1, 2 é o vetor [1, 2] */
    free(t->antes);
    t->antes = antes;
    return t;
}

/* lista << v -> rbInserir(lista, v)   (devolve a própria lista: a << 1 << 2 funciona) */
/* (issue 29) o texto é um nome que se pode reatribuir: variável local ou @x (não constante nem $x) */
static int alvo_regravavel(const char *t) {
    if (strncmp(t, "this._", 6) == 0) t += 6;
    else if (!(islower((unsigned char)t[0]) || t[0] == '_')) return 0;
    if (!*t) return 0;
    for (; *t; t++) if (!(isalnum((unsigned char)*t) || *t == '_')) return 0;
    return 1;
}

/* No Ruby a string é um objeto que muda no lugar; aqui ela é um valor do JS, que não muda.
 * Por isso s << x vira s = rbInserir(s, x): vale quando s é uma variável (ou @x); uma
 * string passada a outro método e alterada lá dentro não muda a de quem chamou. */
char *gerar_insercao(const char *alvo, const char *valor) {
    if (alvo_regravavel(alvo))
        return formatar("(%s = rbInserir(%s, %s))", alvo, alvo, valor);
    return formatar("rbInserir(%s, %s)", alvo, valor);
}

/* Issue 10 */
/* (adiantado pela issue 7, para "when 1..5") a..b e a...b */
char *gerar_intervalo(const char *inicio, const char *fim, int exclusivo) {
    return formatar("new RbRange(%s, %s%s)", inicio, fim, exclusivo ? ", true" : "");
}

/* (issue 12) o texto é só um nome de variável ou de função do JS (regra, pagar)? */
static int eh_nome_simples(const char *t) {
    if (!*t) return 0;
    for (; *t; t++)
        if (!isalnum((unsigned char)*t) && *t != '_' && *t != '$') return 0;
    return 1;
}

/* (issue 12) "(x)" -> "x". No começo de uma instrução, nome(x) chega como o nome
 * seguido do agrupamento (x) (veja o ARGUMENTO_UNICO lá em cima). Devolve texto
 * novo; um texto como "(a) + (b)", que não é um único par, fica como está. */
static char *tirar_parenteses(const char *t) {
    size_t n = strlen(t);
    if (n >= 2 && t[0] == '(' && t[n - 1] == ')') {
        int prof = 0;
        for (size_t i = 0; i < n; i++) {
            if (t[i] == '(') prof++;
            else if (t[i] == ')' && --prof == 0 && i < n - 1) return strdup(t);
        }
        char *r = malloc(n - 1);
        memcpy(r, t + 1, n - 2);
        r[n - 2] = '\0';
        return r;
    }
    return strdup(t);
}

/* (issue 13) gerar_new fica na seção da issue 13; estas classes do Ruby não
 * viram "new X(...)" (o X do JS é outra coisa ou não existe) */
char *gerar_new(const char *classe, const char *args);

static int classe_sem_new_do_js(const char *alvo) {
    static const char *nomes[] = {"Array", "String", "Object", "Struct", "Set", "Integer",
                                  "Float", "Range", "Time", "Symbol", NULL};
    for (int i = 0; nomes[i]; i++)
        if (strcmp(alvo, nomes[i]) == 0) return 1;
    return 0;
}

/* (issue 12) proc e lambda: o bloco já gerado ((x) => { }) é a própria
 * lambda/proc. Definidas na seção da issue 12. */
char *gerar_lambda(const char *funcao);
char *gerar_proc(const char *funcao);
char *gerar_chamada_callback(const char *callback, const char *args);   /* issue 17 */
char *gerar_fiber(const char *bloco);                                   /* issue 18 */
char *gerar_fiber_yield(const char *args);
char *gerar_loop(const char *bloco);

/* (issue 19) defs que esperam (sleep, thread.value...) viram async e as chamadas
 * a eles levam await. usou_thread: já houve Thread.new, então .value espera um
 * Thread (sem isso um attr_reader :value comum ganharia await). */
static char **metodos_async = NULL;
static int n_metodos_async = 0;
static int usou_thread = 0;
static int usou_async = 0;   /* (issue 21) require "async": .async, .sleep e .wait esperam */

static int metodo_async(const char *nome) {
    return lista_tem(metodos_async, n_metodos_async, nome);
}

/* js -> (await js), e libera o js */
static char *esperar(char *js) {
    char *r = formatar("(await %s)", js);
    free(js);
    return r;
}

char *gerar_thread(const char *args, const char *bloco);                 /* issue 19 */
char *gerar_value(const char *alvo, int lista);
char *gerar_sleep(const char *args);
char *gerar_escopo_constante(const char *escopo, const char *nome);
char *marcar_funcao_async(const char *nome, const char *corpo);
static char *funcao_async(const char *bloco);                            /* issue 20 */
char *gerar_mutex(void);
char *gerar_synchronize(const char *alvo, const char *bloco);
char *gerar_async(const char *bloco);                                    /* issue 21 */
char *gerar_tarefa(const char *alvo, const char *bloco);
char *gerar_wait(const char *alvo, int lista);
char *gerar_constante_com_bloco(const char *nome, const char *bloco);
char *gerar_ractor(const char *args, const char *bloco);                 /* issue 22 */

/* (adiantado pela issue 5, para .class e .inspect) alvo.nome(args)
 * Chamada em objeto é sempre chamada de método, com ou sem parênteses:
 *   obj.nome  e  obj.nome()  ->  rbChamar(obj, 'nome')
 * O runtime escolhe entre o método do objeto e a tabela rbMetodos.
 * args NULL = sem argumentos. */
static char *chamada_metodo_normal(const char *alvo, const char *nome, const char *args) {
    /* (issue 9) Hash.new e Hash.new(0): hash vazio, com valor padrão se houver */
    if (strcmp(alvo, "Hash") == 0 && strcmp(nome, "new") == 0)
        return formatar("new RbHash(%s)", args ? args : "");
    /* (issue 20) Mutex.new */
    if (strcmp(alvo, "Mutex") == 0 && strcmp(nome, "new") == 0)
        return gerar_mutex();
    /* (issue 13) Classe.new(a) -> new Classe(a). Array.new, String.new... não são
     * classes do JS com o mesmo sentido: ficam como chamada de método comum. */
    if (strcmp(nome, "new") == 0 && !classe_sem_new_do_js(alvo))
        return gerar_new(alvo, args);
    /* (issue 19) thread.value e threads.map(&:value) esperam os threads */
    if (usou_thread && strcmp(nome, "value") == 0 && !args)
        return gerar_value(alvo, 0);
    if (usou_thread && strcmp(nome, "map") == 0 && args &&
        strcmp(args, "rbBlocoSimbolo(rbSimbolo('value'))") == 0)
        return gerar_value(alvo, 1);
    /* (issue 26) thread.join e threads.each(&:join) esperam o fim das threads */
    if (usou_thread && strcmp(nome, "join") == 0 && !args)
        return formatar("(await rbChamar(%s, 'join'))", alvo);
    if (usou_thread && (strcmp(nome, "each") == 0 || strcmp(nome, "map") == 0) && args &&
        strcmp(args, "rbBlocoSimbolo(rbSimbolo('join'))") == 0)
        return formatar("(await Promise.all(rbChamar(%s, 'map', rbBlocoSimbolo(rbSimbolo('join')))))", alvo);
    /* (issue 21) tarefa.wait, tarefas.map(&:wait) e tarefa.sleep(s) esperam */
    if (usou_async && strcmp(nome, "wait") == 0 && !args)
        return gerar_wait(alvo, 0);
    if (usou_async && (strcmp(nome, "map") == 0 || strcmp(nome, "each") == 0) && args &&
        strcmp(args, "rbBlocoSimbolo(rbSimbolo('wait'))") == 0)
        return gerar_wait(alvo, 1);
    if (usou_async && strcmp(nome, "sleep") == 0 && args)
        return esperar(formatar("rbChamar(%s, 'sleep', %s)", alvo, args));
    /* (issue 18) fiber.resume(v): o resume do RbFiber é async */
    if (strcmp(nome, "resume") == 0)
        return formatar("(await rbChamar(%s, 'resume'%s%s))", alvo, args ? ", " : "", args ? args : "");
    /* (issue 12 e 17) callback.call(v) -> callback(v): lambda e proc já são funções
     * do JS. Só quando o alvo é um nome simples; em qualquer outra expressão
     * (@callback.call(v)) o rbChamar resolve: rbMetodos.call chama a função e um
     * objeto com método call também vale. */
    if (strcmp(nome, "call") == 0 && eh_nome_simples(alvo))
        return gerar_chamada_callback(alvo, args);
    /* issue 29: com private/protected no programa, a chamada com objeto confere a visibilidade
     * (rbChamarEx(this, ...): o this é quem chama; self.x e as chamadas sem objeto passam direto) */
    const char *chamar = (usa_visibilidade && strcmp(alvo, "this") != 0) ? "rbChamarEx(this, " : "rbChamar(";
    char *r = args ? formatar("%s%s, '%s', %s)", chamar, alvo, nome, args)
                   : formatar("%s%s, '%s')", chamar, alvo, nome);
    return metodo_async(nome) ? esperar(r) : r;   /* (issue 19) def async */
}
/* (issue 29) métodos que mudam a string no lugar: o JS não muda strings, então o resultado
 * volta para a variável: s.upcase! vira s = rbMutar(s, 'upcase!') */
static int muda_texto(const char *nome) {
    static const char *nomes[] = { "upcase!", "downcase!", "capitalize!", "swapcase!", "reverse!",
        "strip!", "lstrip!", "rstrip!", "chomp!", "chop!", "squeeze!", "gsub!", "sub!", "succ!",
        "next!", "tr!", "delete!", "concat", "prepend", "replace", "insert", "clear", NULL };
    for (int i = 0; nomes[i]; i++) if (strcmp(nome, nomes[i]) == 0) return 1;
    return 0;
}

/* alvo.nome(args) e alvo&.nome(args): depois de &. o nome vem com \001 na frente e a chamada
 * só acontece se o alvo não for nil (o resultado é nil nesse caso) */
char *gerar_chamada_metodo(const char *alvo, const char *nome, const char *args) {
    if (nome[0] == '\001') {
        char *interno = chamada_metodo_normal("rb$s", nome + 1, args);
        char *r = formatar("rbSeguro(%s, (rb$s) => %s)", alvo, interno);
        free(interno);
        return r;
    }
    if (muda_texto(nome) && alvo_regravavel(alvo))
        return formatar("(%s = rbMutar(%s, '%s'%s%s))", alvo, alvo, nome, args ? ", " : "", args ? args : "");
    return chamada_metodo_normal(alvo, nome, args);
}

/* Chamada de função sem objeto: format(...), foo(1, 2)... (definida na issue 11) */
char *gerar_chamada_funcao(const char *nome, const char *args);

/* (issue 26) 1 se o texto JS tem um await que é dele mesmo: o await de dentro de uma
 * função async que já está no texto (o bloco de um Thread.new, de um parent.async)
 * não conta, porque pertence àquela função. Cuida de strings e de ${ } nos
 * template literals, para não confundir texto do programa com código. */
static const char *varrer_await(const char *p, int *achou, int dentro_chave) {
    while (*p) {
        char c = *p;
        if (c == '\'' || c == '"') {
            p++;
            while (*p && *p != c) p += (*p == '\\' && p[1]) ? 2 : 1;
            if (*p) p++;
        } else if (c == '`') {
            p++;
            while (*p && *p != '`') {
                if (*p == '\\' && p[1]) p += 2;
                else if (p[0] == '$' && p[1] == '{') p = varrer_await(p + 2, achou, 1);
                else p++;
            }
            if (*p) p++;
        } else if (c == '/' && p[1] == '/') {
            while (*p && *p != '\n') p++;
        } else if (c == '{') {
            p = varrer_await(p + 1, achou, 1);
        } else if (c == '}') {
            p++;
            if (dentro_chave) return p;
        } else if (isalpha((unsigned char)c) || c == '_' || c == '$') {
            const char *ini = p;
            while (isalnum((unsigned char)*p) || *p == '_' || *p == '$') p++;
            size_t n = (size_t)(p - ini);
            int depois_de_ponto = (ini[-1] == '.');
            if (n == 5 && !depois_de_ponto && strncmp(ini, "await", 5) == 0) {
                *achou = 1;
            } else if (n == 5 && !depois_de_ponto && strncmp(ini, "async", 5) == 0) {
                /* função async aninhada: pula até o fim do corpo dela */
                while (*p && *p != '{') {
                    if (*p == '\'' || *p == '"' || *p == '`') {
                        char q = *p++;
                        while (*p && *p != q) p += (*p == '\\' && p[1]) ? 2 : 1;
                        if (*p) p++;
                    } else p++;
                }
                if (*p == '{') { int ignorado = 0; p = varrer_await(p + 1, &ignorado, 1); }
            }
        } else {
            p++;
        }
    }
    return p;
}

static int await_proprio(const char *js) {
    int achou = 0;
    char *t = formatar(" %s", js);   /* o espaço garante que ini[-1] existe */
    varrer_await(t + 1, &achou, 0);
    free(t);
    return achou;
}

/* quais métodos do Ruby têm versão que espera o bloco, uma volta de cada vez (rbBlocoAsync) */
static int iterador_async(const char *nome) {
    static const char *nomes[] = { "each", "times", "map", "collect", "each_with_index",
                                   "select", "filter", "reject", "upto", "downto", NULL };
    for (int i = 0; nomes[i]; i++) if (strcmp(nome, nomes[i]) == 0) return 1;
    return 0;
}

/* alvo.nome(args) do ... end com await dentro do bloco: o bloco vira async e o
 * runtime espera cada volta antes da próxima */
static char *gerar_bloco_async(const char *alvo, const char *nome, const char *args, const char *bloco) {
    char *fn = funcao_async(bloco);
    char *r = formatar("(await rbBlocoAsync(%s, '%s', %s%s%s))", alvo, nome, fn, args ? ", " : "", args ? args : "");
    free(fn);
    return r;
}

/* alvo.nome do ... end  e  alvo.nome { ... }   (bloco já gerado como function)
 * each vira rbCada; Hash.new { |h, k| ... } vira rbHashComPadrao (issue 9) */
static char *chamada_bloco_normal(
    const char *alvo,
    const char *nome,
    const char *args,
    const char *bloco
) {
    if (strcmp(nome, "each") == 0 && !await_proprio(bloco))
        return formatar("rbCada(%s, %s)", alvo, bloco);

    /* (issue 12) Proc.new do |v| ... end */
    if (strcmp(alvo, "Proc") == 0 && strcmp(nome, "new") == 0)
        return gerar_proc(bloco);

    /* (issue 18) Fiber.new do |v| ... end */
    if (strcmp(alvo, "Fiber") == 0 && strcmp(nome, "new") == 0)
        return gerar_fiber(bloco);

    /* (issue 19) Thread.new(a) do |x| ... end */
    if (strcmp(alvo, "Thread") == 0 && strcmp(nome, "new") == 0)
        return gerar_thread(args, bloco);

    /* (issue 22) Ractor.new(a) do |x| ... end */
    if (strcmp(alvo, "Ractor") == 0 && strcmp(nome, "new") == 0)
        return gerar_ractor(args, bloco);

    /* (issue 21) parent.async do |tarefa| ... end */
    if (usou_async && strcmp(nome, "async") == 0 && !args)
        return gerar_tarefa(alvo, bloco);

    /* (issue 20) mutex.synchronize do ... end */
    if (strcmp(nome, "synchronize") == 0 && !args)
        return gerar_synchronize(alvo, bloco);

    if (strcmp(alvo, "Hash") == 0 && strcmp(nome, "new") == 0)
        return formatar("rbHashComPadrao(%s)", bloco);

    /* (issue 26) each, times, map... com sleep, join ou wait dentro do bloco */
    if (iterador_async(nome) && await_proprio(bloco))
        return gerar_bloco_async(alvo, nome, args, bloco);

    const char *chamar = (usa_visibilidade && strcmp(alvo, "this") != 0) ? "rbChamarEx(this, " : "rbChamar(";
    char *r = args ? formatar("%s%s, '%s', %s, %s)", chamar, alvo, nome, args, bloco)
                   : formatar("%s%s, '%s', %s)", chamar, alvo, nome, bloco);
    return metodo_async(nome) ? esperar(r) : r;   /* (issue 19) def async */
}

/* alvo.nome { } e alvo&.nome { }  (issue 29: o &. só chama se o alvo não for nil) */
char *gerar_chamada_bloco(const char *alvo, const char *nome, const char *args, const char *bloco) {
    if (nome[0] == '\001') {
        char *interno = chamada_bloco_normal("rb$s", nome + 1, args, bloco);
        char *r = formatar("rbSeguro(%s, (rb$s) => %s)", alvo, interno);
        free(interno);
        return r;
    }
    return chamada_bloco_normal(alvo, nome, args, bloco);
}

/* ---- Issue 11: métodos e parâmetros ---- */

/* O que o def vira no JS:
 *   def soma(a, b = 2, *resto)        ->  function soma(a, b = 2, ...resto) { ... }
 *   def preco(valor, moeda: "R$")     ->  function preco(...rb$args) { ... }
 * Com argumentos nomeados a função recebe tudo em rb$args: o hash do final
 * (preco(10, moeda: "USD")) é separado dos posicionais e cada nome vira uma
 * variável (let moeda = rbKw(...)). */

/* tipos de parâmetro (primeiro argumento de gerar_parametro) */
enum { PARAM_POS, PARAM_PADRAO, PARAM_SPLAT, PARAM_KW, PARAM_KW_PADRAO, PARAM_KWSPLAT,
       PARAM_BLOCO   /* (issue 12) &bloco */ };

typedef struct {
    char  *nome;                 /* nome do método no Ruby */
    char **pos;   int n_pos;     /* posicionais, já em JS: "a", "b = 2", "...resto" */
    char **kw;    int n_kw;      /* nomes (Ruby) dos argumentos nomeados */
    char **kw_js;                /* o mesmo nome, em JS */
    char **kw_padrao;            /* valor padrão em JS, ou NULL se é obrigatório */
    char  *kw_resto;             /* nome do **opcoes, ou NULL */
    int    n_obrigatorios;       /* posicionais sem valor padrão */
    int    retorno_nao_local;    /* tem return dentro de um bloco (each, map...) */
    char  *declaracoes_fora;      /* let pendentes que existiam antes do def */
    /* (issue 12) o bloco do método: o chamador o passa como ÚLTIMO argumento */
    int    usa_bloco;             /* tem &bloco, yield ou block_given? */
    char  *nome_bloco;            /* nome do &bloco, ou rb$bloco se só há yield */
    char  *splat;                 /* nome do *resto (JS), ou NULL */
    /* (issue 13) def direto no corpo de uma classe */
    int    em_classe;             /* método da classe (e não uma função solta) */
    int    estatico;              /* def self.nome */
    char  *singleton;             /* (issue 29) def objeto.nome: o objeto, ou NULL */
} Metodo;

#define MAX_METODOS 32
static Metodo pilha_metodos[MAX_METODOS];
static int topo_metodos = -1;

/* métodos já definidos com def: o nome sozinho (sem parênteses) é chamada */
static char **metodos_definidos = NULL;
static int n_metodos_definidos = 0;

/* (issue 12) a última chamada sem parênteses gerada foi uma declaração de classe
 * (def_delegators, extend Forwardable): vira Trecho de declaração, como o def */
static int chamada_declara = 0;

/* nome de método no JS: par? vira par$q e salvar! vira salvar$b */
static char *nome_chamavel(const char *nome) {
    size_t n = strlen(nome);
    if (n > 0 && (nome[n - 1] == '?' || nome[n - 1] == '!')) {
        char *base = strdup(nome);
        base[n - 1] = '\0';
        char *js = nome_js(base);
        char *r = formatar("%s$%c", js, nome[n - 1] == '?' ? 'q' : 'b');
        free(base); free(js);
        return r;
    }
    return nome_js(nome);
}

/* if/while dentro de um def ou bloco: os let das variáveis criadas lá dentro
 * ficam no começo daquela função e não vão para fora dela */
char *separar_declaracoes(void) {
    char *salvo = declaracoes;
    declaracoes = NULL;
    return salvo;
}

char *restaurar_declaracoes(char *salvo) {
    char *minhas = declaracoes ? declaracoes : strdup("");
    declaracoes = salvo;
    return minhas;
}

/* abre o escopo do método. Um def direto no corpo de uma classe (issue 13) é
 * método dela; ele não entra em metodos_definidos, que guarda só as funções soltas:
 * dentro de uma classe, nome sem objeto é chamada de método de self. */
static char *singleton_pendente = NULL;   /* def obj.nome: o obj, até o abrir_metodo (issue 29) */
static void abrir_metodo(const char *nome, int estatico) {
    if (topo_metodos + 1 >= MAX_METODOS) {
        fprintf(stderr, "erro: def aninhado demais (máximo %d)\n", MAX_METODOS);
        exit(1);
    }
    Metodo *m = &pilha_metodos[++topo_metodos];
    memset(m, 0, sizeof *m);
    m->nome = strdup(nome);
    m->em_classe = classe_atual >= 0 && topo_metodos == 0;
    m->estatico = (estatico || em_singleton) && m->em_classe;
    m->singleton = singleton_pendente;      /* issue 29 */
    singleton_pendente = NULL;
    if (!m->em_classe && !m->singleton && !lista_tem(metodos_definidos, n_metodos_definidos, nome))
        lista_add(&metodos_definidos, &n_metodos_definidos, nome);
    abrir_escopo(ESCOPO_METODO);          /* o def não enxerga as variáveis de fora */
    empilhar_contexto(CONTEXTO_METODO);
    m->declaracoes_fora = separar_declaracoes();
}

/* chamado logo depois de "def nome" */
void iniciar_metodo(const char *nome) {
    abrir_metodo(nome, 0);
}

/* (issue 29) chamado logo depois de "def objeto.nome" */
void iniciar_metodo_singleton(const char *objeto, const char *nome) {
    singleton_pendente = nome_js(objeto);
    abrir_metodo(nome, 0);
}

/* (issue 13) chamado logo depois de "def self.nome" */
void iniciar_metodo_classe(const char *nome) {
    abrir_metodo(nome, 1);
}

/* (issue 13) estamos dentro de um método de classe (de instância ou static)? */
static int em_metodo_de_classe(void) {
    return topo_metodos >= 0 && pilha_metodos[topo_metodos].em_classe;
}

/* um parâmetro do def (tipo: PARAM_*; padrao só nos tipos com valor padrão) */
void gerar_parametro(int tipo, const char *nome, const char *padrao) {
    Metodo *m = &pilha_metodos[topo_metodos];
    char *js = nome_js(nome), *t;
    switch (tipo) {
        case PARAM_POS:
            lista_add(&m->pos, &m->n_pos, js);
            m->n_obrigatorios++;
            break;
        case PARAM_PADRAO:
            t = formatar("%s = %s", js, padrao);
            lista_add(&m->pos, &m->n_pos, t);
            free(t);
            break;
        case PARAM_SPLAT:
            t = formatar("...%s", js);
            lista_add(&m->pos, &m->n_pos, t);
            free(t);
            m->splat = strdup(js);
            break;
        case PARAM_BLOCO:   /* fica fora de pos: gerar_metodo o põe no fim da assinatura */
            free(m->nome_bloco);
            m->nome_bloco = strdup(js);
            m->usa_bloco = 1;
            break;
        case PARAM_KW:
        case PARAM_KW_PADRAO:
            m->kw = realloc(m->kw, sizeof(char *) * (size_t)(m->n_kw + 1));
            m->kw_js = realloc(m->kw_js, sizeof(char *) * (size_t)(m->n_kw + 1));
            m->kw_padrao = realloc(m->kw_padrao, sizeof(char *) * (size_t)(m->n_kw + 1));
            m->kw[m->n_kw] = strdup(nome);
            m->kw_js[m->n_kw] = strdup(js);
            m->kw_padrao[m->n_kw] = tipo == PARAM_KW_PADRAO ? strdup(padrao) : NULL;
            m->n_kw++;
            break;
        case PARAM_KWSPLAT:
            m->kw_resto = strdup(js);
            break;
    }
    declarar_variavel(nome);              /* o parâmetro existe dentro do método */
    free(js);
}

/* (issue 17) def registrar(evento, &callback): o callback é um parâmetro como os
 * outros, mas fica no fim da assinatura (gerar_metodo) porque o chamador passa o
 * bloco (do ... end, { }) ou o proc (&meu_proc) como ÚLTIMO argumento. Dentro do
 * método ele é uma variável: callback.call(x) e "unless callback" funcionam. */
void gerar_parametro_bloco(const char *nome) {
    gerar_parametro(PARAM_BLOCO, nome, NULL);
}

/* "a", "b" -> "'a', 'b'" (lista de nomes de argumentos nomeados, em JS) */
static char *nomes_kw(const Metodo *m) {
    char *r = strdup("");
    for (int i = 0; i < m->n_kw; i++) {
        char *novo = formatar("%s%s'%s'", r, i > 0 ? ", " : "", m->kw[i]);
        free(r);
        r = novo;
    }
    return r;
}

/* a linha de baixo de cada parâmetro nomeado e o "let [a, b] = rb$args" */
static char *prologo_nomeados(const Metodo *m) {
    char *r = formatar("const rb$kw = rbSepararKw(rb$args, %d);\n", m->n_obrigatorios);
    char *lista = nomes_kw(m), *t;
    if (m->n_pos > 0) {
        char *pos = strdup("");
        for (int i = 0; i < m->n_pos; i++) {
            char *novo = formatar("%s%s%s", pos, i > 0 ? ", " : "", m->pos[i]);
            free(pos);
            pos = novo;
        }
        t = formatar("%slet [%s] = rb$args;\n", r, pos);
        free(r); free(pos);
        r = t;
    }
    if (!m->kw_resto) {   /* sem **opcoes, argumento nomeado desconhecido é erro */
        t = formatar("%srbKwVerificar(rb$kw, [%s]);\n", r, lista);
        free(r);
        r = t;
    }
    for (int i = 0; i < m->n_kw; i++) {
        if (m->kw_padrao[i])
            t = formatar("%slet %s = rbKw(rb$kw, '%s', () => %s);\n", r, m->kw_js[i], m->kw[i], m->kw_padrao[i]);
        else
            t = formatar("%slet %s = rbKwObrigatorio(rb$kw, '%s');\n", r, m->kw_js[i], m->kw[i]);
        free(r);
        r = t;
    }
    if (m->kw_resto) {
        t = formatar("%slet %s = rbKwResto(rb$kw, [%s]);\n", r, m->kw_resto, lista);
        free(r);
        r = t;
    }
    free(lista);
    return r;
}

/* (issue 13) o texto final de um método de classe; ficam na seção da issue 13 */
char *gerar_construtor(const char *assinatura, const char *corpo);
char *gerar_metodo_instancia(const char *nome, const char *assinatura, const char *corpo);
char *gerar_metodo_classe(const char *nome, const char *assinatura, const char *corpo);

/* def nome(parametros) corpo end  ->  function nome(...) { ... }
 * Dentro de uma classe (issue 13) vira método dela: nome(...) { ... },
 * static nome(...) { ... } (def self.nome) ou constructor(...) { ... } (initialize).
 * Fecha o escopo aberto por iniciar_metodo. A última instrução do corpo vira
 * return (retorno implícito); o construtor não devolve valor. */
char *gerar_metodo(Trecho *corpo) {
    Metodo *m = &pilha_metodos[topo_metodos];
    int construtor = m->em_classe && !m->estatico && strcmp(m->nome, "initialize") == 0;
    char *js = nome_chamavel(m->nome);
    char *locais = restaurar_declaracoes(m->declaracoes_fora);
    char *texto = construtor ? como_comandos(corpo) : aplicar_retorno_implicito(corpo);
    liberar_trecho(corpo);

    char *assinatura, *prologo;
    if (m->n_kw == 0 && !m->kw_resto) {
        assinatura = strdup("");
        for (int i = 0; i < m->n_pos; i++) {
            char *novo = formatar("%s%s%s", assinatura, i > 0 ? ", " : "", m->pos[i]);
            free(assinatura);
            assinatura = novo;
        }
        prologo = strdup("");
    } else {
        assinatura = strdup("...rb$args");
        prologo = prologo_nomeados(m);
    }

    /* (issue 12) o bloco (&bloco, yield, block_given?) chega como último argumento.
     * Sem * nem argumentos nomeados é só mais um parâmetro no fim da assinatura.
     * Com eles o último argumento iria para a lista do * (ou do rb$args): então o
     * bloco é retirado do fim dela, se for uma função.
     * Limite: com valor padrão (b = 2) o bloco ocuparia o lugar do b se o
     * chamador omitir esse argumento. */
    if (m->usa_bloco) {
        char *novo;
        if (m->n_kw == 0 && !m->kw_resto && !m->splat) {
            novo = formatar("%s%s%s", assinatura, *assinatura ? ", " : "", m->nome_bloco);
            free(assinatura);
            assinatura = novo;
        } else {
            const char *lista = (m->n_kw == 0 && !m->kw_resto) ? m->splat : "rb$args";
            char *tirar = formatar("const %s = typeof %s[%s.length - 1] === 'function' ? %s.pop() : undefined;\n",
                                   m->nome_bloco, lista, lista, lista);
            novo = juntar(tirar, prologo);
            free(tirar); free(prologo);
            prologo = novo;
        }
    }

    char *miolo = juntar(locais, texto);
    if (m->retorno_nao_local) {     /* return dentro de each/map: sai por exceção */
        char *ind = indentar(miolo);
        char *tc = formatar("try {\n%s} catch (rb$e) {\n  if (rb$e instanceof RbRetorno) return rb$e.valor;\n  throw rb$e;\n}\n", ind);
        free(ind); free(miolo);
        miolo = tc;
    }
    char *todo = juntar(prologo, miolo);
    /* (issue 19) corpo que espera (sleep, value...): o método vira async; o
     * construtor não pode ser async */
    char *asinc = construtor ? strdup("") : marcar_funcao_async(m->nome, todo);
    char *r;
    if (m->singleton) {      /* issue 29: def objeto.nome -> objeto['nome'] = function (...) { ... } */
        char *indentado = indentar(todo);
        r = formatar("%s['%s'] = %sfunction (%s) {\n%s};\n", m->singleton, m->nome, asinc, assinatura, indentado);
        free(indentado);
        free(m->singleton);
    } else if (!m->em_classe) {
        char *indentado = indentar(todo);
        r = formatar("%sfunction %s(%s) {\n%s}\n", asinc, js, assinatura, indentado);
        free(indentado);
    } else if (construtor) {
        r = gerar_construtor(assinatura, todo);
    } else if (m->estatico) {
        r = gerar_metodo_classe(m->nome, assinatura, todo);
        if (*asinc) {   /* static nome(...) -> static async nome(...) */
            char *a = formatar("static %s%s", asinc, r + strlen("static "));
            free(r);
            r = a;
        }
    } else {
        r = gerar_metodo_instancia(m->nome, assinatura, todo);
        if (*asinc) {
            char *a = juntar(asinc, r);
            free(r);
            r = a;
        }
    }
    free(asinc);

    free(js); free(locais); free(texto); free(assinatura); free(prologo);
    free(miolo); free(todo);
    lista_limpar(&m->pos, &m->n_pos);
    for (int i = 0; i < m->n_kw; i++) { free(m->kw[i]); free(m->kw_js[i]); free(m->kw_padrao[i]); }
    free(m->kw); free(m->kw_js); free(m->kw_padrao); free(m->kw_resto); free(m->nome);
    free(m->nome_bloco); free(m->splat);
    topo_metodos--;
    fechar_escopo();
    desempilhar_contexto();
    return r;
}

/* o return está dentro de um bloco (each, map...) do método atual? */
static int dentro_de_bloco_do_metodo(void) {
    for (int i = topo_contextos; i >= 0; i--) {
        /* (issue 12) o return de uma lambda volta só da lambda, como o de um def */
        if (pilha_contextos[i].tipo == CONTEXTO_METODO ||
            pilha_contextos[i].tipo == CONTEXTO_LAMBDA) return 0;
        if (pilha_contextos[i].tipo == CONTEXTO_BLOCO) return 1;
    }
    return 0;
}

/* return, return x. Dentro de um bloco (each, map...) o return tem que sair do
 * método e não só do bloco: vira throw, que o gerar_metodo captura. */
char *gerar_retorno(const char *expr) {
    if (dentro_de_bloco_do_metodo() && topo_metodos >= 0) {
        pilha_metodos[topo_metodos].retorno_nao_local = 1;
        return formatar("throw new RbRetorno(%s);", expr ? expr : "null");
    }
    return formatar("return %s;", expr ? expr : "null");
}

/* (issue 12) definidas na seção da issue 12, mais abaixo */
static char *gerar_block_given(void);
static char *gerar_referencia_metodo(const char *args);
char *gerar_delegacao(const char *args);

/* (issue 13) nome(args) sem objeto. Dentro de um método de classe é chamada de
 * método de self (saldo -> rbChamar(this, 'saldo')), a não ser que o nome seja uma
 * função solta do programa (def fora de classe); fora de classe é chamada de função. */
static char *chamada_de_funcao(const char *nome, const char *args) {
    char *r;
    if (em_metodo_de_classe() && !lista_tem(metodos_definidos, n_metodos_definidos, nome)) {
        r = formatar("rbChamar(this, '%s'%s%s)", nome, args && *args ? ", " : "", args ? args : "");
    } else {
        char *js = nome_chamavel(nome);
        r = formatar("%s(%s)", js, args ? args : "");
        free(js);
    }
    return metodo_async(nome) ? esperar(r) : r;   /* (issue 19) def async */
}

/* chamada de função sem objeto: nome(args), e também nome args (sem parênteses).
 * Métodos do usuário têm prioridade sobre os embutidos. */
char *gerar_chamada_funcao(const char *nome, const char *args) {
    chamada_declara = 0;   /* só as chamadas de classe abaixo ligam de novo (issue 12) */
    if (!lista_tem(metodos_definidos, n_metodos_definidos, nome)) {
        /* (issue 12) */
        if (strcmp(nome, "block_given?") == 0)
            return gerar_block_given();
        if (strcmp(nome, "method") == 0 && args) {
            char *a = tirar_parenteses(args), *r = gerar_referencia_metodo(a);
            free(a);
            return r;
        }
        if (strcmp(nome, "extend") == 0 && args) {
            char *a = tirar_parenteses(args);
            int forwardable = strcmp(a, "Forwardable") == 0;
            free(a);
            if (forwardable) {
                chamada_declara = 1;   /* extend Forwardable: não há o que gerar */
                return strdup("");
            }
        }
        if (strcmp(nome, "def_delegators") == 0 && args)
            return gerar_delegacao(args);
        if (strcmp(nome, "format") == 0 || strcmp(nome, "sprintf") == 0)
            return formatar("rbFormat(%s)", args ? args : "");
        if (strcmp(nome, "gets") == 0)
            return strdup("rbGets()");
        if (strcmp(nome, "sleep") == 0)   /* issue 19 */
            return gerar_sleep(args);
        if (strcmp(nome, "raise") == 0)
            return formatar("rbRaise(%s)", args ? args : (nivel_resgate > 0 ? "rb$erro" : ""));
    }
    return chamada_de_funcao(nome, args);
}

char *gerar_chamada(const char *nome, const char *args) {
    return gerar_chamada_funcao(nome, args);
}

/* (issue 12) nome { ... } e nome(args) do ... end: chamada de função com bloco.
 * lambda e proc criam a função; qualquer outro nome recebe o bloco como último
 * argumento (é assim que o def recebe o bloco do yield) */
char *gerar_chamada_funcao_bloco(const char *nome, const char *args, const char *bloco) {
    if (!lista_tem(metodos_definidos, n_metodos_definidos, nome)) {
        if (strcmp(nome, "lambda") == 0) return gerar_lambda(bloco);
        if (strcmp(nome, "proc") == 0)   return gerar_proc(bloco);
        if (strcmp(nome, "loop") == 0 && !args) return gerar_loop(bloco);   /* issue 18 */
    }
    char *com_bloco = formatar("%s%s%s", args ? args : "", args ? ", " : "", bloco);
    char *r = chamada_de_funcao(nome, com_bloco);
    free(com_bloco);
    return r;
}

/* um nome sozinho: variável se já foi declarada; senão é chamada de método
 * sem parênteses e sem argumentos (saudar, gets) */
char *gerar_uso_identificador(const char *nome) {
    if (variavel_declarada(nome)) return nome_js(nome);
    return gerar_chamada_funcao(nome, NULL);
}

/* instrução que só declara (def): o código já está pronto em "texto" */
Trecho *trecho_declaracao(char *texto) {
    Trecho *t = novo_trecho(texto, strdup("null"));
    t->retorno = formatar("%sreturn null;\n", texto);
    return t;
}

/* instrução que desvia o fluxo (return): vale como comando, não como valor */
Trecho *trecho_fluxo(char *comando) {
    return novo_trecho(formatar("%s\n", comando), comando);
}

/* ---- Issue 12: blocos, lambdas e procs ----
 *
 * Um bloco é uma função do JS. Quem chama passa o bloco como ÚLTIMO argumento
 * (lista.map { }, executar(3) { }, executar(&bloco) viram o mesmo), e o def que
 * usa yield, block_given? ou &bloco o recebe como último parâmetro (gerar_metodo).
 *
 *   ->(x) { x * 2 }       ->  (x) => { return rbMultiplicar(x, 2); }
 *   lambda do |x| ... end ->  (x) => { ... }      Proc.new { |v| ... }  ->  idem
 *   yield a, b            ->  rb$bloco(a, b)       (ou o nome do &bloco)
 *   block_given?          ->  (rb$bloco != null)
 *   regra.call(v)         ->  regra(v)             (gerar_chamada_metodo)
 *   map(&:strip)          ->  map(rbBlocoSimbolo(rbSimbolo('strip')))
 *   method(:pagar)        ->  pagar                (a própria função)
 *   require "x"           ->  comentário           (o Node já traz o que precisa)
 *   def_delegators        ->  um método de classe por nome (veja gerar_delegacao) */

/* ->(x) { }, ->(x) do ... end e lambda do ... end. gerar_bloco já devolve uma
 * função de seta, que mantém o this de fora como a lambda mantém o self; então
 * a lambda é o próprio bloco (funcao = bloco já gerado). */
char *gerar_lambda(const char *funcao) {
    /* (issue 20) uma lambda com sleep ou synchronize dentro espera: vira async */
    return strstr(funcao, "await ") ? funcao_async(funcao) : strdup(funcao);
}

/* Proc.new { |v| } e proc { |v| }: no JS não há diferença para tratar, como a
 * lambda exige a quantidade certa de argumentos no Ruby e o JS não exige */
char *gerar_proc(const char *funcao) {
    return gerar_lambda(funcao);
}

/* o bloco do def em que estamos; marca que ele usa bloco (NULL fora de um def) */
static Metodo *metodo_com_bloco(void) {
    if (topo_metodos < 0) return NULL;
    Metodo *m = &pilha_metodos[topo_metodos];
    m->usa_bloco = 1;
    if (!m->nome_bloco) m->nome_bloco = strdup("rb$bloco");
    return m;
}

/* (issue 17) chama um callback, que no JS é uma função: callback.call(x) e
 * yield x viram callback(x). É o único lugar que monta essa chamada. */
char *gerar_chamada_callback(const char *callback, const char *args) {
    char *r = formatar("%s(%s)", callback, args ? args : "");
    return lambda_async(callback) ? esperar(r) : r;   /* (issue 20) lambda async */
}

/* yield, yield x, yield(x, y)  ->  rb$bloco(x, y). Devolve o valor do bloco. */
char *gerar_yield(const char *args) {
    Metodo *m = metodo_com_bloco();
    if (!m) {   /* o Ruby também recusa: Invalid yield */
        fprintf(stderr, "erro na linha %d: yield fora de um método\n", yylineno);
        exit(1);
    }
    return gerar_chamada_callback(m->nome_bloco, args);
}

/* block_given? -> o bloco foi passado? Fora de um def o Ruby responde false. */
static char *gerar_block_given(void) {
    Metodo *m = metodo_com_bloco();
    if (!m) return strdup("false");
    return formatar("(%s != null)", m->nome_bloco);
}

/* &:strip -> rbBlocoSimbolo(rbSimbolo('strip'))   (vira uma função que chama o método)
 * &bloco e &method(:pagar) já são funções e seguem como estão. */
char *gerar_passagem_bloco(const char *expr) {
    if (strncmp(expr, "rbSimbolo(", 10) == 0)
        return formatar("rbBlocoSimbolo(%s)", expr);
    return strdup(expr);
}

/* method(:pagar) -> pagar quando pagar é um def deste programa; puts, print e p
 * são os do runtime; o resto vira rbMetodo(this, :nome), para o método de self
 * dentro de uma classe (issue 13) */
static char *gerar_referencia_metodo(const char *args) {
    const char *marca = "rbSimbolo('";
    if (strncmp(args, marca, strlen(marca)) == 0) {
        const char *ini = args + strlen(marca), *fim = strchr(ini, '\'');
        if (fim && fim[1] == ')' && fim[2] == '\0') {
            char *nome = malloc((size_t)(fim - ini) + 1);
            memcpy(nome, ini, (size_t)(fim - ini));
            nome[fim - ini] = '\0';
            char *r = NULL;
            if (lista_tem(metodos_definidos, n_metodos_definidos, nome)) r = nome_chamavel(nome);
            else if (strcmp(nome, "puts") == 0)  r = strdup("rbPuts");
            else if (strcmp(nome, "print") == 0) r = strdup("rbPrint");
            else if (strcmp(nome, "p") == 0)     r = strdup("rbP");
            free(nome);
            if (r) return r;
        }
    }
    return formatar("rbMetodo(this, %s)", args);
}

/* require "forwardable": o Node não precisa disso, então só fica um comentário no
 * JS. O nome vem de um texto qualquer: só letras, números e / _ . - entram, para
 * que ele nunca feche o comentário. */
char *gerar_require(const char *biblioteca) {
    char *nome = malloc(strlen(biblioteca) + 1), *w = nome;
    for (const char *p = biblioteca; *p; p++)
        if (isalnum((unsigned char)*p) || *p == '/' || *p == '_' || *p == '.' || *p == '-') *w++ = *p;
    *w = '\0';
    if (strcmp(nome, "async") == 0) usou_async = 1;   /* issue 21 */
    char *r = formatar("/* require %s */\n", nome);
    free(nome);
    return r;
}

/* def_delegators :@processador, :pagar, :total_recebido
 * gera um método de classe por nome, que repassa a chamada ao objeto de destino:
 *     pagar(...rb$args) {
 *       return rbChamar(this._processador, 'pagar', ...rb$args);
 *     }
 * @x é this._x (a convenção das classes, issue 13); sem @ o destino é um método
 * de self. O texto são métodos soltos: só vale dentro do corpo de uma classe.
 * "args" vem pronto da gramática ("rbSimbolo('a'), rbSimbolo('b')"): os nomes
 * são lidos de volta dos rbSimbolo. */
char *gerar_delegacao(const char *args) {
    const char *marca = "rbSimbolo('";
    char *r = strdup(""), *alvo = NULL;
    int n = 0;
    for (const char *p = args; (p = strstr(p, marca)) != NULL; ) {
        p += strlen(marca);
        const char *fim = strchr(p, '\'');
        if (!fim) break;
        char *nome = malloc((size_t)(fim - p) + 1);
        memcpy(nome, p, (size_t)(fim - p));
        nome[fim - p] = '\0';
        if (n++ == 0) {   /* o primeiro símbolo é o destino */
            alvo = nome[0] == '@' ? formatar("this._%s", nome + 1) : formatar("rbChamar(this, '%s')", nome);
        } else {
            char *js = nome_chamavel(nome);
            char *novo = formatar("%s%s%s(...rb$args) {\n  return rbChamar(%s, '%s', ...rb$args);\n}\n",
                                  r, *r ? "\n" : "", js, alvo, nome);
            free(js); free(r);
            r = novo;
        }
        free(nome);
        p = fim;
    }
    if (n < 2) {
        fprintf(stderr, "erro na linha %d: def_delegators precisa do destino e de ao menos um método\n", yylineno);
        exit(1);
    }
    free(alvo);
    chamada_declara = 1;
    return r;
}

/* (issue 26) def_delegators e def_delegator no corpo da classe. "nomes" vem separado por
 * vírgula ("@processador,pagar,total_recebido"): o destino e os métodos. */
char *gerar_delegacao_membro(const char *macro, const char *nomes) {
    if (strcmp(macro, "def_delegators") == 0) {
        char *args = strdup("");
        const char *p = nomes;
        while (*p) {
            const char *fim = strchr(p, ',');
            size_t n = fim ? (size_t)(fim - p) : strlen(p);
            char *novo = formatar("%s%srbSimbolo('%.*s')", args, *args ? ", " : "", (int)n, p);
            free(args);
            args = novo;
            p = fim ? fim + 1 : p + n;
        }
        char *r = gerar_delegacao(args);
        chamada_declara = 0;   /* aqui quem declara é o corpo da classe, e não a instrução */
        free(args);
        return r;
    }
    /* def_delegator :@alvo, :metodo, :apelido  (o apelido é opcional) */
    char *copia = strdup(nomes);
    char *alvo = copia, *metodo = NULL, *apelido = NULL;
    char *v = strchr(copia, ',');
    if (v) { *v = '\0'; metodo = v + 1; v = strchr(metodo, ','); if (v) { *v = '\0'; apelido = v + 1; } }
    if (!metodo) {
        fprintf(stderr, "erro na linha %d: def_delegator precisa do destino e do método\n", yylineno);
        exit(1);
    }
    char *destino = alvo[0] == '@' ? formatar("this._%s", alvo + 1) : formatar("rbChamar(this, '%s')", alvo);
    char *js = nome_chamavel(apelido ? apelido : metodo);
    char *r = formatar("%s(...rb$args) {\n  return rbChamar(%s, '%s', ...rb$args);\n}\n", js, destino, metodo);
    free(js); free(destino); free(copia);
    return r;
}

/* (issue 26) extend Forwardable no corpo da classe: o JS não precisa de nada */
char *gerar_extend_membro(const char *macro, const char *modulo) {
    if (strcmp(modulo, "Forwardable") == 0 && (strcmp(macro, "extend") == 0 || strcmp(macro, "include") == 0))
        return strdup("");
    Classe *c = classe_corrente();
    if (c && (strcmp(macro, "include") == 0 || strcmp(macro, "extend") == 0)) {
        /* issue 29: depois da declaração da classe, o runtime copia os métodos do módulo */
        char *alvo = strcmp(modulo, "self") == 0 ? strdup(c->nome) : nome_js(modulo);
        char *l = formatar("%s(%s, %s);\n", strcmp(macro, "include") == 0 ? "rbIncluirModulo" : "rbExtender", c->nome, alvo);
        anexar(&c->pos, l);
        free(l); free(alvo);
        return strdup("");
    }
    fprintf(stderr, "erro na linha %d: '%s %s' não é suportado no corpo da classe\n", yylineno, macro, modulo);
    return NULL;
}

/* instrução que é uma chamada sem parênteses: def_delegators e extend Forwardable
 * são declarações de classe (como o def); o resto é uma expressão comum */
Trecho *trecho_chamada(char *texto) {
    if (chamada_declara) {
        chamada_declara = 0;
        return trecho_declaracao(texto);
    }
    return trecho_expressao(texto);
}

/* ---- Issue 13: classes e objetos ----
 *
 *   class Conta < Base            class Conta extends Base {
 *     LIMITE = 3                    static LIMITE = 3;
 *     attr_reader :saldo, :moeda    saldo() { return this._saldo; }
 *                                   moeda() { return this._moeda; }
 *     def initialize(s)             constructor(s) { super(); this._saldo = s; }
 *       @saldo = s
 *     end
 *     def dobro                     dobro() { return rbMultiplicar(rbChamar(this, 'saldo'), 2); }
 *       saldo * 2
 *     end
 *     def self.criar                static criar() { return new Conta(Conta.LIMITE); }
 *       Conta.new(LIMITE)
 *     end
 *   end                           }
 *
 * Convenções (valem para a gramática inteira):
 *   - obj.nome e obj.nome() são sempre CHAMADA DE MÉTODO (rbChamar). Por isso o
 *     attr_reader gera métodos, e não getters: nome() { return this._nome; }.
 *   - @x é this._x (gerar_var_instancia). O _ evita esconder o método do attr_reader.
 *   - self é this; self.saldo é rbChamar(this, 'saldo'); self.class vem de rbMetodos.
 *   - Constante da classe é static e, nos métodos, Classe.NOME (constante_da_classe).
 *   - Dentro de um método, nome sem objeto e sem variável local é método de self.
 *   - Classe dentro de classe e class reaberta não são aceitas.
 * Cada método da classe sai de gerar_metodo (issue 11), que chama gerar_construtor,
 * gerar_metodo_instancia ou gerar_metodo_classe. */

/* nome do método no corpo da classe: saldo, ou 'vazio?' quando o nome não é um
 * identificador do JS (o chamador usa o mesmo nome em rbChamar(obj, 'vazio?')) */
static char *nome_metodo_classe(const char *nome) {
    int simples = (isalpha((unsigned char)nome[0]) || nome[0] == '_');
    for (const char *p = nome; simples && *p; p++)
        if (!isalnum((unsigned char)*p) && *p != '_') simples = 0;
    return simples ? strdup(nome) : formatar("'%s'", nome);
}

/* "cabecalho {\n  corpo...\n}\n", ou "cabecalho {}\n" se o corpo é vazio */
static char *bloco_membro(const char *cabecalho, const char *corpo) {
    if (!*corpo) return formatar("%s {}\n", cabecalho);
    char *ind = indentar(corpo);
    char *r = formatar("%s {\n%s}\n", cabecalho, ind);
    free(ind);
    return r;
}

/* o texto [l, fim) contém txt? */
static int linha_tem(const char *l, const char *fim, const char *txt) {
    size_t n = strlen(txt);
    for (const char *p = l; p + n <= fim; p++)
        if (strncmp(p, txt, n) == 0) return 1;
    return 0;
}

/* (issue 16) No JS o this só existe depois do super(): o "super(...);" do corpo do
 * construtor sobe para antes da primeira instrução que usa this, mesmo que no Ruby
 * ele venha depois de @x = ... Só mexe numa linha inteira "super(...);" no nível do
 * corpo; um super com argumento de várias linhas fica onde está.
 * Devolve NULL se o corpo não tem essa linha. */
static char *super_antes_do_this(const char *corpo) {
    const char *s_ini = NULL, *s_fim = NULL;
    for (const char *l = corpo; *l && !s_ini; ) {
        const char *fim = strchr(l, '\n');
        fim = fim ? fim + 1 : l + strlen(l);
        if (strncmp(l, "super(", 6) == 0 && fim - l >= 9 && strncmp(fim - 3, ");\n", 3) == 0) {
            s_ini = l; s_fim = fim;
        }
        l = fim;
    }
    if (!s_ini) return NULL;

    /* ins = começo da instrução (linha sem recuo) que contém o primeiro this */
    const char *topo = corpo, *ins = NULL;
    for (const char *l = corpo; l < s_ini && !ins; ) {
        const char *fim = strchr(l, '\n');
        fim = fim ? fim + 1 : l + strlen(l);
        if (*l != ' ' && *l != '}' && *l != ')' && *l != ']') topo = l;
        if (linha_tem(l, fim, "this")) ins = topo;
        l = fim;
    }
    if (!ins) return strdup(corpo);
    return formatar("%.*s%.*s%.*s%s", (int)(ins - corpo), corpo, (int)(s_fim - s_ini), s_ini,
                    (int)(s_ini - ins), ins, s_fim);
}

/* def initialize(a, b = 0) -> constructor(a, b = 0) { ... }
 * Numa subclasse o JS exige super() antes de usar this: o super(...) do corpo sobe
 * (super_antes_do_this) e, se o corpo não chama super, um super() é posto no começo. */
char *gerar_construtor(const char *assinatura, const char *corpo) {
    int derivada = classe_atual >= 0 && classes[classe_atual].base != NULL;
    char *c = super_antes_do_this(corpo);
    if (!c) c = (derivada && !strstr(corpo, "super(")) ? juntar("super();\n", corpo) : strdup(corpo);
    char *cabecalho = formatar("constructor(%s)", assinatura);
    char *r = bloco_membro(cabecalho, c);
    free(c); free(cabecalho);
    return r;
}

/* def nome(a) -> nome(a) { ... } */
char *gerar_metodo_instancia(const char *nome, const char *assinatura, const char *corpo) {
    char *js = nome_metodo_classe(nome);
    char *cabecalho = formatar("%s(%s)", js, assinatura);
    char *r = bloco_membro(cabecalho, corpo);
    free(js); free(cabecalho);
    /* issue 29: private/protected e module_function */
    if (classe_atual >= 0) {
        Classe *c = &classes[classe_atual];
        if (strcmp(nome, "initialize") != 0) marcar_visibilidade(c, nome, c->modo);
        free(ultimo_def_nome);
        ultimo_def_nome = strdup(nome);
        if (c->module_function) {
            char *dois = formatar("%s\nstatic %s", r, r);
            free(r);
            r = dois;
        }
    }
    return r;
}

/* def self.nome(a) -> static nome(a) { ... } */
char *gerar_metodo_classe(const char *nome, const char *assinatura, const char *corpo) {
    char *js = nome_metodo_classe(nome);
    char *cabecalho = formatar("static %s(%s)", js, assinatura);
    char *r = bloco_membro(cabecalho, corpo);
    free(js); free(cabecalho);
    return r;
}

/* chamado pelo cabeçalho "class Nome [< Base]", antes do corpo: assim o nome da
 * classe e as constantes já são conhecidos quando os métodos são lidos */
static int reaberturas = 0;

static int classe_embutida_reabrivel(const char *nome) {
    static const char *nomes[] = {"String", "Integer", "Float", "Numeric", "Array", "Hash", "Symbol",
        "NilClass", "TrueClass", "FalseClass", "Object", "Range", "Kernel", "Proc", NULL};
    for (int i = 0; nomes[i]; i++) if (strcmp(nome, nomes[i]) == 0) return 1;
    return 0;
}

static void iniciar_tipo(const char *nome, const char *base, int modulo) {
    if (topo_metodos >= 0) {
        fprintf(stderr, "erro na linha %d: class dentro de def não é suportada\n", yylineno);
        exit(1);
    }
    if (n_classes >= MAX_CLASSES) {
        fprintf(stderr, "erro: classes demais (máximo %d)\n", MAX_CLASSES);
        exit(1);
    }
    Classe *antes = achar_classe(nome);
    Classe *c = &classes[n_classes];
    memset(c, 0, sizeof *c);
    c->nome = strdup(nome);
    c->base = base ? strdup(base) : (antes && antes->base ? strdup(antes->base) : NULL);
    c->modulo = modulo;
    c->pai = classe_atual;
    if (antes) {              /* class Foo ... end de novo: os métodos entram na classe que já existe */
        c->reaberta = 1;
        c->js_nome = formatar("%s$r%d", nome, ++reaberturas);
    } else if (classe_embutida_reabrivel(nome)) {   /* class String ... end */
        c->reaberta = 2;
        c->js_nome = formatar("%s$r%d", nome, ++reaberturas);
    }
    classe_atual = n_classes++;
}

/* chamado pelo cabeçalho "class Nome [< Base]", antes do corpo: assim o nome da
 * classe e as constantes já são conhecidos quando os métodos são lidos */
void iniciar_classe(const char *nome, const char *base) { iniciar_tipo(nome, base, 0); }
void iniciar_modulo(const char *nome) { iniciar_tipo(nome, NULL, 1); }

/* LIMITE = 3 no corpo da classe -> static LIMITE = 3; */
char *gerar_constante_classe(const char *nome, const char *expr) {
    Classe *c = &classes[classe_atual];
    if (!lista_tem(c->constantes, c->n_constantes, nome))
        lista_add(&c->constantes, &c->n_constantes, nome);
    return formatar("static %s = %s;\n", nome, expr);
}

/* attr_reader :a, :b -> um método por nome: a() { return this._a; }
 * attr_writer :a -> 'a='(v) { this._a = v; return v; }; attr_accessor faz os dois.
 * "nomes" vem separado por vírgula ("a,b"). Também: private :a, :b (e protected, public),
 * alias_method :novo, :velho, define_method e as macros que não mudam nada aqui
 * (private_constant...). Devolve NULL (e avisa) para outra macro. */
char *gerar_attr_reader(const char *macro, const char *nomes) {
    if (strcmp(macro, "def_delegators") == 0 || strcmp(macro, "def_delegator") == 0)
        return gerar_delegacao_membro(macro, nomes);   /* issue 26 */
    Classe *c = classe_corrente();
    int leitor = strcmp(macro, "attr_reader") == 0 || strcmp(macro, "attr_accessor") == 0 || strcmp(macro, "attr") == 0;
    int escritor = strcmp(macro, "attr_writer") == 0 || strcmp(macro, "attr_accessor") == 0;
    int modo = strcmp(macro, "private") == 0 ? 1 : strcmp(macro, "protected") == 0 ? 2 : strcmp(macro, "public") == 0 ? 0 : -1;

    if (modo >= 0 && c) {
        char *copia = strdup(nomes), *save = NULL;
        for (char *n = strtok_r(copia, ",", &save); n; n = strtok_r(NULL, ",", &save))
            marcar_visibilidade(c, n, modo);
        free(copia);
        return strdup("");
    }
    if (strcmp(macro, "private_constant") == 0 || strcmp(macro, "public_constant") == 0 ||
        strcmp(macro, "private_class_method") == 0 || strcmp(macro, "public_class_method") == 0 ||
        strcmp(macro, "module_function") == 0 || strcmp(macro, "attr_internal") == 0)
        return strdup("");
    if (strcmp(macro, "alias_method") == 0 && c) {
        char *copia = strdup(nomes), *v = strchr(copia, ',');
        if (v) {
            *v = '\0';
            char *l = formatar("rbAlias(%s, '%s', '%s');\n", c->nome, copia, v + 1);
            anexar(&c->pos, l);
            free(l);
        }
        free(copia);
        return strdup("");
    }
    if (!leitor && !escritor) {
        fprintf(stderr, "erro na linha %d: '%s' não é suportado no corpo da classe\n", yylineno, macro);
        return NULL;
    }
    const char *estatico = em_singleton ? "static " : "";
    char *copia = strdup(nomes), *save = NULL, *r = strdup("");
    for (char *n = strtok_r(copia, ",", &save); n; n = strtok_r(NULL, ",", &save)) {
        if (leitor) {
            char *js = nome_metodo_classe(n);
            char *m = formatar("%s%s%s() {\n  return this._%s;\n}\n", *r ? "\n" : "", estatico, js, n);
            char *t = juntar(r, m);
            if (c && !em_singleton) marcar_visibilidade(c, n, c->modo);
            free(js); free(m); free(r);
            r = t;
        }
        if (escritor) {
            char *setter = formatar("%s=", n);
            char *js = nome_metodo_classe(setter);
            char *m = formatar("%s%s%s(v) {\n  this._%s = v;\n  return v;\n}\n", *r ? "\n" : "", estatico, js, n);
            char *t = juntar(r, m);
            if (c && !em_singleton) marcar_visibilidade(c, setter, c->modo);
            free(setter); free(js); free(m); free(r);
            r = t;
        }
    }
    free(copia);
    return r;
}

/* private, protected, public e module_function sozinhos numa linha: valem para os def seguintes */
char *gerar_modo_classe(const char *nome) {
    Classe *c = classe_corrente();
    if (c && strcmp(nome, "private") == 0)  { c->modo = 1; c->module_function = 0; return strdup(""); }
    if (c && strcmp(nome, "protected") == 0) { c->modo = 2; c->module_function = 0; return strdup(""); }
    if (c && strcmp(nome, "public") == 0)   { c->modo = 0; c->module_function = 0; return strdup(""); }
    if (c && strcmp(nome, "module_function") == 0) { c->module_function = 1; return strdup(""); }
    fprintf(stderr, "erro na linha %d: '%s' não é suportado no corpo da classe\n", yylineno, nome);
    return NULL;
}

/* private def nome ... end: só esse método muda de visibilidade */
char *aplicar_visibilidade_def(const char *macro, char *texto) {
    Classe *c = classe_corrente();
    int modo = strcmp(macro, "private") == 0 ? 1 : strcmp(macro, "protected") == 0 ? 2 : strcmp(macro, "public") == 0 ? 0 : -1;
    if (modo >= 0 && c && ultimo_def_nome) { marcar_visibilidade(c, ultimo_def_nome, modo); return texto; }
    if (strcmp(macro, "module_function") == 0 || strcmp(macro, "private_class_method") == 0) return texto;
    fprintf(stderr, "erro na linha %d: '%s def' não é suportado no corpo da classe\n", yylineno, macro);
    free(texto);
    return NULL;
}

/* alias novo velho */
char *gerar_alias(const char *macro, const char *novo, const char *velho) {
    Classe *c = classe_corrente();
    if (strcmp(macro, "alias") != 0 || !c) {
        fprintf(stderr, "erro na linha %d: '%s' não é suportado no corpo da classe\n", yylineno, macro);
        return NULL;
    }
    char *l = formatar("rbAlias(%s, '%s', '%s');\n", c->nome, novo, velho);
    anexar(&c->pos, l);
    free(l);
    return strdup("");
}

/* define_method(:nome) { |x| ... }: o bloco vira function (e não seta) para que o this seja o objeto */
char *gerar_define_method(const char *macro, const char *nomes, const char *bloco) {
    Classe *c = classe_corrente();
    if (strcmp(macro, "define_method") != 0 || !c) {
        fprintf(stderr, "erro na linha %d: '%s' com bloco não é suportado no corpo da classe\n", yylineno, macro);
        return NULL;
    }
    const char *fim = strstr(bloco, ") => {");
    if (bloco[0] != '(' || !fim) { fprintf(stderr, "erro na linha %d: define_method com bloco inválido\n", yylineno); return NULL; }
    char *fn = formatar("function (%.*s) {%s", (int)(fim - bloco - 1), bloco + 1, fim + strlen(") => {"));
    char *l = formatar("rbDefinirMetodo(%s, '%s', %s);\n", c->nome, nomes, fn);
    anexar(&c->pos, l);
    free(l); free(fn);
    return strdup("");
}

/* class << self ... end: os def e attr_* de dentro são da classe (static) */
void entrar_singleton(void) { em_singleton = 1; }
void sair_singleton(void) { em_singleton = 0; }

/* junta os membros do corpo da classe, com uma linha em branco entre eles */
char *juntar_membro(const char *corpo, const char *membro) {
    if (!*corpo) return strdup(membro);
    return formatar("%s\n%s", corpo, membro);
}

/* fecha a classe. Ela continua registrada em classes (nome, superclasse e
 * constantes): uma subclasse declarada depois ainda enxerga as constantes. */
/* fecha a classe. Ela continua registrada em classes (nome, superclasse e
 * constantes): uma subclasse declarada depois ainda enxerga as constantes.
 * Issue 29: depois da declaração saem include, extend, alias...; uma classe aninhada
 * sai antes da externa e vira Externa.Nome; uma classe reaberta vira uma classe
 * temporária cujos métodos o runtime copia para a original (rbReabrir). */
char *gerar_classe(const char *corpo_dado) {
    Classe *c = &classes[classe_atual];
    char *corpo = strdup(corpo_dado);
    if (c->n_privados || c->n_protegidos) {
        char *itens = strdup("");
        for (int i = 0; i < c->n_privados; i++) {
            char *t = formatar("%s'%s': 'private', ", itens, c->privados[i]); free(itens); itens = t;
        }
        for (int i = 0; i < c->n_protegidos; i++) {
            char *t = formatar("%s'%s': 'protected', ", itens, c->protegidos[i]); free(itens); itens = t;
        }
        char *vis = formatar("static rbVisibilidade = { %s};\n", itens);
        char *novo = *corpo ? formatar("%s\n%s", corpo, vis) : strdup(vis);
        free(itens); free(vis); free(corpo);
        corpo = novo;
    }
    const char *nome_js = c->js_nome ? c->js_nome : c->nome;
    char *cabecalho = (c->base && !c->reaberta) ? formatar("class %s extends %s", nome_js, c->base)
                                                 : formatar("class %s", nome_js);
    char *texto = strdup(c->aninhadas ? c->aninhadas : "");
    char *classe_js = bloco_membro(cabecalho, corpo);
    anexar(&texto, classe_js);
    if (c->reaberta == 1) {
        char *l = formatar("rbReabrir(%s, %s);\n", c->nome, nome_js);
        anexar(&texto, l); free(l);
    } else if (c->reaberta == 2) {
        char *l = formatar("rbReabrirBuiltin('%s', %s);\n", c->nome, nome_js);
        anexar(&texto, l); free(l);
    }
    if (c->pos) anexar(&texto, c->pos);
    free(cabecalho); free(classe_js); free(corpo);

    int pai = c->pai;
    classe_atual = pai;
    if (pai >= 0) {
        Classe *p = &classes[pai];
        anexar(&p->aninhadas, texto);
        char *l = formatar("%s.%s = %s;\n", p->nome, c->nome, nome_js);
        anexar(&p->pos, l);
        free(l); free(texto);
        return strdup("");
    }
    return texto;
}

/* Classe.new(a, b) -> new Classe(a, b). Um alvo que não é um nome simples
 * (self.class.new(x)) vai entre parênteses: new (alvo)(x) */
char *gerar_new(const char *classe, const char *args) {
    if (!eh_nome_simples(classe))
        return formatar("new (%s)(%s)", classe, args ? args : "");
    return formatar("new %s(%s)", classe, args ? args : "");
}

/* ---- Issue 16: super e exceções personalizadas ----
 *
 *   class SaldoErro < StandardError          class SaldoErro extends StandardError {
 *     def initialize(saldo)                    constructor(saldo) {
 *       @saldo = saldo                           super(`Saldo ${rbToS(saldo)} insuficiente`);
 *       super("Saldo #{saldo} insuficiente")     this._saldo = saldo;
 *     end                                      }
 *   end                                      }
 *
 * Uma classe de erro é uma classe comum (gerar_classe) que herda de StandardError
 * do runtime: a hierarquia, .message (mensagem padrão = nome da classe) e
 * .ancestors saem de lá; aqui só falta o super. */

/* "b = 2" -> "b" (o parâmetro com valor padrão, como o Ruby repassa no super) */
static char *nome_do_parametro(const char *p) {
    const char *igual = strstr(p, " = ");
    return igual ? formatar("%.*s", (int)(igual - p), p) : strdup(p);
}

/* super(a, b) / super() / super (args NULL: repassa os parâmetros do método).
 *   no initialize     super(a, b)                (gerar_construtor leva para o topo)
 *   em outro método   super.nome(a, b)           (def nome, def self.nome) */
char *gerar_super(const char *args) {
    if (topo_metodos < 0 || !pilha_metodos[topo_metodos].em_classe) {
        fprintf(stderr, "erro na linha %d: super só vale dentro de um método de classe\n", yylineno);
        exit(1);
    }
    Metodo *m = &pilha_metodos[topo_metodos];
    char *a;
    if (args) a = strdup(args);
    else if (m->n_kw > 0 || m->kw_resto) a = strdup("...rb$args");   /* o método recebe tudo em rb$args */
    else {
        a = strdup("");
        for (int i = 0; i < m->n_pos; i++) {
            char *n = nome_do_parametro(m->pos[i]);
            char *t = formatar("%s%s%s", a, i > 0 ? ", " : "", n);
            free(n); free(a);
            a = t;
        }
    }
    int construtor = !m->estatico && strcmp(m->nome, "initialize") == 0;
    char *r;
    if (construtor) r = formatar("super(%s)", a);
    else {
        size_t nn = strlen(m->nome);
        if (nn > 0 && (m->nome[nn - 1] == '?' || m->nome[nn - 1] == '!'))
            r = formatar("super['%s'](%s)", m->nome, a);   /* issue 29: o def usa o nome 'par?' entre aspas */
        else {
            char *js = nome_chamavel(m->nome);
            r = formatar("super.%s(%s)", js, a);
            free(js);
        }
    }
    free(a);
    return r;
}

/* ---- Issue 14: Herança e sobrecarga ---- */

/* Recebe o nome da classe pai e devolve uma cópia. */
char *gerar_heranca(const char *base) {
    return base ? strdup(base) : NULL;
}

/* Converte o símbolo do operador para o nome usado no JavaScript. */
char *nome_operador(const char *nome) {
    static const char *tabela[][2] = {
        {"+", "op_mais"}, {"-", "op_menos"}, {"==", "op_igual"}, {"*", "op_vezes"}, {"/", "op_dividido"},
        {"%", "op_resto"}, {"**", "op_potencia"}, {"<", "op_menor"}, {">", "op_maior"},
        {"<=", "op_menor_igual"}, {">=", "op_maior_igual"}, {"<=>", "op_comparar"},
        {"[]", "op_indice"}, {"[]=", "op_indice_atrib"}, {"<<", "op_inserir"}, {"-@", "op_negar"},
        {"+@", "op_positivo"}, {"!", "op_nao"}, {"===", "op_igual_triplo"}, {"!=", "op_diferente"},
        {"&", "op_e"}, {"|", "op_ou"}, {"^", "op_ou_exclusivo"}, {"~", "op_complemento"},
        {">>", "op_deslocar_direita"}, {NULL, NULL}
    };
    for (int i = 0; tabela[i][0]; i++)
        if (strcmp(nome, tabela[i][0]) == 0) return strdup(tabela[i][1]);
    return strdup(nome);
}

/* Prepara o nome do método que será gerado para o operador. */
char *gerar_operador(const char *nome) {
    return nome_operador(nome);
}

/* ---- Issue 15 e 26: tratamento de exceção ----
 * begin/rescue/else/ensure/end, e também rescue/else/ensure direto no corpo de um def.
 *
 * A "cabeça" de um rescue (rescue A, B => e) viaja como o texto "A,B\1e": as classes,
 * um byte 1 e a variável (qualquer das duas pode ser vazia).
 *
 * Cada parte guarda duas formas: a normal (como_comandos) e a "retorno", em que a
 * última instrução de cada ramo devolve o valor (o def ou bloco que termina em
 * begin/rescue devolve o valor do ramo que rodou, como no Ruby). */

char *montar_cabeca(const char *classes, const char *variavel) {
    return formatar("%s\x01%s", classes ? classes : "", variavel ? variavel : "");
}

static char *cabeca_classes(const char *cabeca) {
    const char *sep = strchr(cabeca, '\x01');
    size_t n = (size_t)(sep - cabeca);
    char *r = malloc(n + 1);
    memcpy(r, cabeca, n);
    r[n] = '\0';
    return r;
}

static char *cabeca_variavel(const char *cabeca) {
    return strdup(strchr(cabeca, '\x01') + 1);
}

/* ao começar o corpo do rescue: a variável (=> erro) passa a existir, para que erro.message
 * não vire uma chamada de método; nivel_resgate liga o raise sozinho (relançar) */
static int resgate_declarou[64];

void entrar_resgate(const char *cabeca) {
    char *variavel = cabeca_variavel(cabeca);
    int nova = 0;
    if (*variavel && !variavel_declarada(variavel)) {
        declarar_variavel(variavel);
        nova = 1;
    }
    if (nivel_resgate >= 0 && nivel_resgate < 64) resgate_declarou[nivel_resgate] = nova;
    nivel_resgate++;
    free(variavel);
}

void sair_resgate(const char *cabeca) {
    nivel_resgate--;
    if (nivel_resgate >= 0 && nivel_resgate < 64 && resgate_declarou[nivel_resgate]) {
        char *variavel = cabeca_variavel(cabeca);
        remover_variavel(variavel);   /* o let dela é do bloco do catch */
        free(variavel);
    }
}

/* rb$erro instanceof A || rb$erro instanceof B; sem classe, qualquer erro */
static char *condicao_classes(const char *classes) {
    if (!*classes) return strdup("true");
    char *r = strdup("");
    const char *p = classes;
    int primeira = 1;
    while (*p) {
        const char *fim = strchr(p, ',');
        size_t n = fim ? (size_t)(fim - p) : strlen(p);
        char *nome = malloc(n + 1);
        memcpy(nome, p, n);
        nome[n] = '\0';
        char *js = gerar_variavel(nome);
        char *item = formatar("rb$erro instanceof %s", js);
        char *novo = formatar("%s%s%s", r, primeira ? "" : " || ", item);
        free(r); free(js); free(item); free(nome);
        r = novo;
        primeira = 0;
        p = fim ? fim + 1 : p + n;
    }
    return r;
}

static char *montar_resgate(const char *texto, const char *classes, const char *variavel) {
    char *ind = indentar(texto);
    char *condicao = condicao_classes(classes);
    char *js;

    if (*variavel) {
        char *v = nome_js(variavel);
        js = formatar(
            "if (!rb$capturado && (%s)) {\n"
            "rb$capturado = true;\n"
            "let %s = rb$erro;\n"
            "%s}\n",
            condicao, v, ind
        );
        free(v);
    } else {
        js = formatar(
            "if (!rb$capturado && (%s)) {\n"
            "rb$capturado = true;\n"
            "%s}\n",
            condicao, ind
        );
    }

    free(condicao);
    free(ind);
    return js;
}

Trecho *gerar_resgate(Trecho *corpo, const char *cabeca) {
    char *classes = cabeca_classes(cabeca);
    char *variavel = cabeca_variavel(cabeca);
    char *texto = como_comandos(corpo);
    char *texto_retorno = aplicar_retorno_implicito(corpo);

    Trecho *resultado = novo_trecho(montar_resgate(texto, classes, variavel), strdup("null"));
    resultado->retorno = montar_resgate(texto_retorno, classes, variavel);

    free(classes);
    free(variavel);
    free(texto);
    free(texto_retorno);
    liberar_trecho(corpo);
    return resultado;
}

/* o texto da forma "retorno" de uma parte (ou a normal, se ela não tem) */
static char *texto_retorno_de(const Trecho *t) {
    return t->retorno ? strdup(t->retorno) : como_comandos(t);
}

/* rescue A ... rescue B ...: uma lista só, nas duas formas */
Trecho *juntar_resgates(Trecho *a, Trecho *b) {
    if (!a) return b;
    char *c1 = como_comandos(a), *c2 = como_comandos(b);
    char *r1 = texto_retorno_de(a), *r2 = texto_retorno_de(b);
    Trecho *novo = novo_trecho(juntar(c1, c2), strdup("null"));
    novo->retorno = juntar(r1, r2);
    free(c1); free(c2); free(r1); free(r2);
    liberar_trecho(a);
    liberar_trecho(b);
    return novo;
}

Trecho *gerar_garantia(Trecho *corpo) {
    char *texto = como_comandos(corpo);

    liberar_trecho(corpo);

    return novo_trecho(texto, strdup("null"));
}

/* o JS do begin; as partes são textos de comandos (resg, alt e gar podem ser NULL) */
static char *montar_tratamento(const char *corpo, const char *resg, const char *alt, const char *gar) {
    char *ind = indentar(corpo);
    char *js = formatar(
        "{\n"
        "let rb$semErro = false;\n"
        "try {\n"
        "%s"
        "rb$semErro = true;\n"
        "}",
        ind
    );
    free(ind);

    if (resg) {
        char *ind_resgates = indentar(resg);
        char *novo = formatar(
            " catch (rb$erro) {\n"
            "let rb$capturado = false;\n"
            "%s"
            "if (!rb$capturado) throw rb$erro;\n"
            "}\n",
            ind_resgates
        );
        char *combinado = juntar(js, novo);
        free(js); free(ind_resgates); free(novo);
        js = combinado;
    } else {
        char *novo = juntar(js, " catch (rb$erro) { throw rb$erro; }\n");
        free(js);
        js = novo;
    }

    if (alt) {
        char *ind_alternativa = indentar(alt);
        char *novo = formatar(
            "if (rb$semErro) {\n"
            "%s"
            "}\n",
            ind_alternativa
        );
        char *combinado = juntar(js, novo);
        free(js); free(ind_alternativa); free(novo);
        js = combinado;
    }

    /* issue 29: retry no rescue repete o corpo e os rescue (o ensure roda só no fim) */
    if (usou_retry) {
        char *fechado = juntar(js, "\n}\n");
        char *ind_js = indentar(fechado);
        int id = ++n_tentar;
        char *laco = formatar(
            "rbTentar%d: for (;;) {\n"
            "  try {\n%s    break rbTentar%d;\n"
            "  } catch (rb$tentar) {\n"
            "    if (rb$tentar === rbRetry) continue rbTentar%d;\n"
            "    throw rb$tentar;\n"
            "  }\n"
            "}\n", id, ind_js, id, id);
        free(js); free(fechado); free(ind_js);
        js = formatar("{\n%s", laco);   /* o "\n}\n" que vem a seguir fecha este bloco */
        free(laco);
    }

    if (gar) {
        char *ind_garantia = indentar(gar);
        char *js_fechado = juntar(js, "\n}\n");
        char *ind_js = indentar(js_fechado);
        char *envolvido = formatar(
            "try {\n%s} finally {\n%s}\n",
            ind_js,
            ind_garantia
        );
        free(js); free(ind_garantia); free(js_fechado); free(ind_js);
        js = envolvido;
    } else {
        char *fechado = juntar(js, "\n}\n");
        free(js);
        js = fechado;
    }

    return js;
}

Trecho *gerar_tratamento(Trecho *corpo, Trecho *resgates,
                         Trecho *alternativa, Trecho *garantia) {
    /* com else, o valor do begin é o do else; sem ele, o do corpo */
    char *c = como_comandos(corpo);
    char *c_retorno = alternativa ? como_comandos(corpo) : aplicar_retorno_implicito(corpo);
    char *r = resgates ? como_comandos(resgates) : NULL;
    char *r_retorno = resgates ? texto_retorno_de(resgates) : NULL;
    char *a = alternativa ? como_comandos(alternativa) : NULL;
    char *a_retorno = alternativa ? aplicar_retorno_implicito(alternativa) : NULL;
    char *g = garantia ? como_comandos(garantia) : NULL;

    char *comando = montar_tratamento(c, r, a, g);
    char *com_valor = montar_tratamento(c_retorno, r_retorno, a_retorno, g);
    usou_retry = 0;
    char *retorno = juntar(com_valor, "return null;\n");

    free(c); free(c_retorno); free(r); free(r_retorno); free(a); free(a_retorno); free(g); free(com_valor);
    liberar_trecho(corpo);
    liberar_trecho(resgates);
    liberar_trecho(alternativa);
    liberar_trecho(garantia);

    Trecho *resultado = novo_trecho(comando, strdup("null"));
    resultado->retorno = retorno;
    resultado->eh_begin = !resgates && !alternativa && !garantia;   /* issue 29 */

    return resultado;
}

/* rescue/else/ensure direto no def: o corpo do método vira o begin. As variáveis criadas
 * no corpo (let x = ... na margem) passam a ser declaradas antes do try, para valerem
 * também no rescue, no else e no ensure */
static char *tirar_lets(char *texto, char ***nomes, int *n) {
    char *saida = malloc(strlen(texto) + 1);
    size_t o = 0;
    const char *p = texto;

    while (*p) {
        const char *fim = strchr(p, '\n');
        size_t tam = fim ? (size_t)(fim - p + 1) : strlen(p);
        int tratada = 0;

        if (strncmp(p, "let ", 4) == 0) {
            const char *q = p + 4;
            size_t k = 0;
            while (isalnum((unsigned char)q[k]) || q[k] == '_' || q[k] == '$') k++;
            if (k > 0 && strncmp(q + k, " = ", 3) == 0) {          /* let x = valor; */
                char *nome = malloc(k + 1);
                memcpy(nome, q, k);
                nome[k] = '\0';
                if (!lista_tem(*nomes, *n, nome)) lista_add(nomes, n, nome);
                free(nome);
                memcpy(saida + o, q, tam - 4);                     /* a linha sem o "let " */
                o += tam - 4;
                tratada = 1;
            } else if (k > 0 && (q[k] == ',' || q[k] == ';')) {    /* let a, b; */
                const char *s = q;
                int ok = 1;
                char **novos = NULL;
                int n_novos = 0;
                while (ok) {
                    size_t m = 0;
                    while (isalnum((unsigned char)s[m]) || s[m] == '_' || s[m] == '$') m++;
                    if (m == 0) { ok = 0; break; }
                    char *nome = malloc(m + 1);
                    memcpy(nome, s, m);
                    nome[m] = '\0';
                    lista_add(&novos, &n_novos, nome);
                    free(nome);
                    s += m;
                    if (s[0] == ',' && s[1] == ' ') { s += 2; continue; }
                    if (s[0] == ';' && (s[1] == '\n' || s[1] == '\0')) break;
                    ok = 0;
                }
                if (ok) {
                    for (int i = 0; i < n_novos; i++)
                        if (!lista_tem(*nomes, *n, novos[i])) lista_add(nomes, n, novos[i]);
                    tratada = 1;                                   /* a linha some */
                }
                lista_limpar(&novos, &n_novos);
            }
        }

        if (!tratada) {
            memcpy(saida + o, p, tam);
            o += tam;
        }
        p += tam;
    }

    saida[o] = '\0';
    free(texto);
    return saida;
}

Trecho *corpo_do_metodo(Trecho *corpo, Trecho *resgates, Trecho *alternativa, Trecho *garantia) {
    if (!resgates && !alternativa && !garantia) return corpo;

    char **nomes = NULL;
    int n = 0;
    corpo->antes = tirar_lets(corpo->antes, &nomes, &n);
    corpo->comando = tirar_lets(corpo->comando, &nomes, &n);
    if (corpo->retorno) corpo->retorno = tirar_lets(corpo->retorno, &nomes, &n);

    Trecho *t = gerar_tratamento(corpo, resgates, alternativa, garantia);

    if (n > 0) {
        char *lista = strdup("");
        for (int i = 0; i < n; i++) {
            char *novo = formatar("%s%s%s", lista, i > 0 ? ", " : "", nomes[i]);
            free(lista);
            lista = novo;
        }
        char *decl = formatar("let %s;\n", lista);
        char *c = juntar(decl, t->comando);
        char *r = juntar(decl, t->retorno);
        free(t->comando); free(t->retorno);
        t->comando = c;
        t->retorno = r;
        free(decl); free(lista);
    }
    lista_limpar(&nomes, &n);
    return t;
}


Trecho *gerar_raise(const char *args) {
    /* raise sozinho, dentro de um rescue, relança a exceção capturada (issue 26) */
    char *chamada = formatar("rbRaise(%s)", args ? args : (nivel_resgate > 0 ? "rb$erro" : ""));
    return trecho_expressao(chamada);
}

/* ---- Issue 18: Fibers ----
 *
 *   Fiber.new do |id| ... end   ->  new RbFiber(async (id) => { ... })
 *   Fiber.yield x               ->  (await RbFiber.yield(x))
 *   fiber.resume(v)             ->  (await rbChamar(fiber, 'resume', v))
 *   loop do ... end             ->  rbLoop(() => { ... })
 *                                   (await rbLoopAsync(async () => { ... }))  se o bloco usa await
 *
 * O Fiber é do runtime (RbFiber) e roda sobre async/await: o corpo do Fiber é uma
 * função async, e resume e Fiber.yield esperam (await). O await vale no nível
 * principal do programa, dentro de def, lambda, loop do e dos blocos de each, times,
 * map... (veja o limite na issue 19). */

/* o bloco já gerado é uma função de seta: (x) => { } vira async (x) => { } */
static char *funcao_async(const char *bloco) {
    return juntar("async ", bloco);
}

/* Fiber.new do |a| ... end (bloco já gerado) */
char *gerar_fiber(const char *bloco) {
    char *corpo = funcao_async(bloco);
    char *r = formatar("new RbFiber(%s)", corpo);
    free(corpo);
    return r;
}

/* Fiber.yield, Fiber.yield x: devolve o valor do próximo resume (args NULL = nenhum) */
char *gerar_fiber_yield(const char *args) {
    return formatar("(await RbFiber.yield(%s))", args ? args : "");
}

/* loop do ... end (bloco já gerado): repete até um break. O break do bloco é um
 * throw que o rbLoop captura. Se o bloco espera (fiber.resume), a função vira async
 * e o próprio loop é esperado. */
char *gerar_loop(const char *bloco) {
    if (!strstr(bloco, "await ")) return formatar("rbLoop(%s)", bloco);
    char *corpo = funcao_async(bloco);
    char *r = formatar("(await rbLoopAsync(%s))", corpo);
    free(corpo);
    return r;
}

/* ---- Issue 19: Threads ----
 *
 *   Thread.new(n) do |x| ... end    ->  new RbThread(async (x) => { ... }, n)
 *   thread.value                    ->  (await rbChamar(thread, 'value'))
 *   threads.map(&:value)            ->  (await Promise.all(rbChamar(threads, 'map', ...)))
 *   sleep 0.1                       ->  (await rbSleep(0.1))
 *   Process::CLOCK_MONOTONIC        ->  Process.CLOCK_MONOTONIC   (gerar_escopo_constante)
 *   Process.clock_gettime(x)        ->  rbChamar(Process, 'clock_gettime', x)  (o Process é do runtime)
 *
 * Quem espera usa await, e o await só vale dentro de uma função async. Por isso:
 *   - o bloco do Thread.new vira async se usa await (gerar_thread);
 *   - um def cujo corpo usa await vira async (marcar_funcao_async) e as chamadas
 *     a ele, feitas depois da definição, levam await (esperar). Como a chamada
 *     leva await, o def que chama também vira async: vale em cadeia.
 * Blocos de each, times, map, collect, each_with_index, select, filter, reject, upto e
 * downto que esperam algo viram async, e o runtime espera cada volta antes da
 * próxima (rbBlocoAsync, issue 26). Limite: o await dentro do bloco de qualquer outro
 * método, como um def seu que faz yield, gera JS inválido. */

/* Thread.new(args) do |x| ... end (bloco já gerado) */
char *gerar_thread(const char *args, const char *bloco) {
    usou_thread = 1;
    char *fn = strstr(bloco, "await ") ? funcao_async(bloco) : strdup(bloco);
    char *r = formatar("new RbThread(%s%s%s)", fn, args ? ", " : "", args ? args : "");
    free(fn);
    return r;
}

/* thread.value, ou threads.map(&:value) quando lista é 1: espera o resultado.
 * (A chamada vem pronta de gerar_chamada_metodo; aqui só entra o await.) */
char *gerar_value(const char *alvo, int lista) {
    if (lista) {
        char *r = formatar("(await Promise.all(rbChamar(%s, 'map', rbBlocoSimbolo(rbSimbolo('value')))))", alvo);
        return r;
    }
    return formatar("(await rbChamar(%s, 'value'))", alvo);
}

/* sleep 0.1 -> (await rbSleep(0.1)). sleep sem argumento (dorme para sempre no
 * Ruby) não é suportado: vira rbSleep(0). */
char *gerar_sleep(const char *args) {
    return formatar("(await rbSleep(%s))", args && *args ? args : "0");
}

/* Process::CLOCK_MONOTONIC e Conta::LIMITE -> Process.CLOCK_MONOTONIC, Conta.LIMITE
 * (a constante da classe é static: issue 13) */
char *gerar_escopo_constante(const char *escopo, const char *nome) {
    return formatar("%s.%s", escopo, nome);
}

/* O def (ou método de classe) cujo corpo espera vira async: devolve o prefixo
 * "async " ou "". Registra o nome para que as chamadas seguintes levem await. */
char *marcar_funcao_async(const char *nome, const char *corpo) {
    if (!strstr(corpo, "await ")) return strdup("");
    if (!metodo_async(nome)) lista_add(&metodos_async, &n_metodos_async, nome);
    return strdup("async ");
}

/* ---- Issue 20: Mutex ----
 *
 *   Mutex.new                          ->  new RbMutex()
 *   mutex.synchronize do ... end       ->  (await rbChamar(mutex, 'synchronize', async () => { ... }))
 *   lambda do ... sleep ... end        ->  async () => { ... }   (gerar_lambda)
 *   tentar.call                        ->  (await tentar())      (lambda_async)
 *
 * O Mutex é do runtime (RbMutex): quem chega depois espera numa fila, então o
 * synchronize é async e sempre leva await. O bloco dele vira async se espera
 * alguma coisa. Bloco sem parâmetros é bloco comum: sai () => { ... }.
 * Mesmo limite da issue 19: o await vale no nível principal, dentro de um def, de
 * uma lambda, do bloco de um Thread e dos blocos de each, times, map... */

char *gerar_mutex(void) {
    return strdup("new RbMutex()");
}

/* alvo.synchronize { ... } (bloco já gerado). Vai por rbChamar porque o alvo
 * pode ser qualquer objeto com um método synchronize. */
char *gerar_synchronize(const char *alvo, const char *bloco) {
    char *fn = strstr(bloco, "await ") ? funcao_async(bloco) : strdup(bloco);
    char *r = formatar("(await rbChamar(%s, 'synchronize', %s))", alvo, fn);
    free(fn);
    return r;
}

/* ---- Issue 21: Async ----
 *
 *   Async do |parent| ... end        ->  (await rbAsync(async (parent) => { ... }))
 *   parent.async do |tarefa| ... end ->  rbChamar(parent, 'async', async (tarefa) => { ... })
 *   parent.sleep(0.1)                ->  (await rbChamar(parent, 'sleep', 0.1))
 *   tarefa.wait                      ->  (await rbChamar(tarefa, 'wait'))
 *   tarefas.map(&:wait)              ->  (await Promise.all(rbChamar(tarefas, 'map', ...)))
 *   3.times do |i| ... end           ->  rbChamar(3, 'times', (i) => { ... })   (rbVezes)
 *
 * A tarefa é do runtime (RbTarefa), sobre async/await: o Async espera todas as
 * tarefas filhas terminarem, como o do Ruby, então ele leva await. Só vale depois
 * de require "async" (usou_async). Mesmo limite da issue 19: o await vale no nível
 * principal, dentro de um def, de uma lambda, do bloco de uma tarefa e dos blocos
 * de each, times, map... */

/* Async do |parent| ... end (bloco já gerado). O bloco sempre vira async. */
char *gerar_async(const char *bloco) {
    char *fn = funcao_async(bloco);
    char *r = formatar("(await rbAsync(%s))", fn);
    free(fn);
    return r;
}

/* alvo.async do |tarefa| ... end: tarefa filha, que começa na hora. O bloco vira
 * async se espera alguma coisa. */
char *gerar_tarefa(const char *alvo, const char *bloco) {
    char *fn = strstr(bloco, "await ") ? funcao_async(bloco) : strdup(bloco);
    char *r = formatar("rbChamar(%s, 'async', %s)", alvo, fn);
    free(fn);
    return r;
}

/* tarefa.wait, ou tarefas.map(&:wait) quando lista é 1: espera o resultado.
 * (tarefas.each(&:wait) sai igual ao map: o valor dele quase nunca é usado.) */
char *gerar_wait(const char *alvo, int lista) {
    if (lista)
        return formatar("(await Promise.all(rbChamar(%s, 'map', rbBlocoSimbolo(rbSimbolo('wait')))))", alvo);
    return formatar("(await rbChamar(%s, 'wait'))", alvo);
}

/* Constante com bloco: Async do |parent| ... end. Qualquer outra constante
 * seguida de bloco é chamada de função comum. */
char *gerar_constante_com_bloco(const char *nome, const char *bloco) {
    if (strcmp(nome, "Async") == 0) return gerar_async(bloco);
    return gerar_chamada_funcao_bloco(nome, NULL, bloco);
}

/* ---- Issue 22: Ractors ----
 *
 *   Ractor.new(n) do |x| ... end   ->  new RbRactor((x) => { ... }, n)
 *   ractor.value                   ->  (await rbChamar(ractor, 'value'))
 *   ractors.map(&:value)           ->  (await Promise.all(rbChamar(ractors, 'map', ...)))
 *
 * É o mesmo caminho do Thread (issue 19): o Ractor começa a rodar na criação e o
 * value espera o resultado. O bloco vira async se usa await (um sleep dentro
 * dele). Os argumentos entram no bloco como parâmetros; como no Ruby, o
 * RbRactor recebe uma cópia deles. O value (Ruby 3.5 ou mais novo) é tratado
 * como o value do Thread: gerar_chamada_metodo já espera quando usou_thread. */

/* Ractor.new(args) do |x| ... end (bloco já gerado; args NULL = sem argumentos) */
char *gerar_ractor(const char *args, const char *bloco) {
    usou_thread = 1;   /* faz o .value esperar (gerar_value) */
    char *fn = strstr(bloco, "await ") ? funcao_async(bloco) : strdup(bloco);
    char *r = formatar("new RbRactor(%s%s%s)", fn, args ? ", " : "", args ? args : "");
    free(fn);
    return r;
}

/* ---- Issue 23: Referências e escopos ----
 *
 *   $total = 0          ->  $total = 0;      (let $total = null; no começo do programa)
 *   $stdin.gets || ""   ->  rbStdin.gets()...  ($stdin é do runtime)
 *   @@total             ->  Conta._total     (a propriedade static da classe)
 *   @@total = 0         ->  static _total = 0;       (no corpo da classe)
 *
 * Variável de classe: o nome da classe vem de classe_atual (iniciar_classe). O _
 * é obrigatório, como em @x: um def self.total vira o método static total() e
 * um static total esconderia esse método. A variável fica na classe em que
 * nasceu (a atual ou uma superclasse), porque no Ruby as subclasses
 * compartilham a mesma @@total.
 * Referências: array e hash já são objetos do JS, então b = a continua sendo a
 * mesma lista nas duas variáveis; b = outra coisa só troca a variável. */

/* $nome -> $nome. $stdin é o rbStdin do runtime. */
char *gerar_global(const char *nome) {
    if (strcmp(nome, "$stdin") == 0) return strdup("rbStdin");
    if (strcmp(nome, "$stdout") == 0 || strcmp(nome, "$stderr") == 0) return strdup(nome);   /* issue 29 */
    if (!lista_tem(globais, n_globais, nome)) lista_add(&globais, &n_globais, nome);
    return strdup(nome);
}

/* a classe dona de @@nome: a atual ou a primeira superclasse que já a tem; se
 * ninguém tem, nasce na atual */
static Classe *dono_var_classe(const char *nome) {
    if (classe_atual < 0) {
        fprintf(stderr, "erro na linha %d: variável de classe %s fora de uma classe\n", yylineno, nome);
        exit(1);
    }
    const char *n = nome + 2;
    Classe *c = &classes[classe_atual];
    for (int i = 0; c && i < MAX_CLASSES; i++) {
        if (lista_tem(c->vars, c->n_vars, n)) return c;
        c = c->base ? achar_classe(c->base) : NULL;
    }
    c = &classes[classe_atual];
    lista_add(&c->vars, &c->n_vars, n);
    return c;
}

/* @@total -> Conta._total */
char *gerar_var_classe(const char *nome) {
    return formatar("%s._%s", dono_var_classe(nome)->nome, nome + 2);
}

/* @@total = 0 no corpo da classe -> static _total = 0; Se a variável é de uma
 * superclasse, o valor vai para a dela, num bloco static. */
char *gerar_var_classe_membro(const char *nome, const char *expr) {
    Classe *dono = dono_var_classe(nome);
    if (dono == &classes[classe_atual])
        return formatar("static _%s = %s;\n", nome + 2, expr);
    return formatar("static {\n  %s._%s = %s;\n}\n", dono->nome, nome + 2, expr);
}

%}

/* A gramática tem 48 conflitos shift/reduce conhecidos. Todos são resolvidos com o
 * padrão do Bison (shift), que é o que o Ruby faz, e não mudam o resultado dos testes:
 *   - 30: depois de "{", o que vem pode ser um par de hash ({ a => 1 }) ou o corpo de
 *     um bloco ({ puts 1 }); é o mesmo conflito repetido para cada token que começa
 *     uma expressão (parametros_bloco vazio contra o início de um par);
 *   - 14: um "do" ou "{" depois de uma chamada pertence à chamada mais próxima
 *     (chamada_encadeada, chamada_funcao e primario);
 *   - 3: "{" logo depois de "a:", "1.." ou "1..." (par e intervalo sem o valor final);
 *   - 1: "def f a = 5" (valor padrão do parâmetro contra o "def f(x) = expr").
 * Com %expect o Bison só avisa se o número mudar: então um conflito novo aparece. */
%expect 48

%union {
  char *str;
  struct Trecho *trecho;   /* issue 7: instrução como comando e como valor */
}


/* ==================== 2. TOKENS ==================== */

/* Issue 1: Estrutura executável */
%token FIMDELINHA FIMARQUIVO ERRO_LEXICO ABRE_PAR FECHA_PAR VIRGULA

/* Issue 2: Strings e saída */
%token <str> STRING STRING_MEIO
%token PUTS PRINT P STRING_INICIO INTERP_INICIO INTERP_FIM STRING_FIM

/* Issue 3: Aritmética */
%token <str> NUMERO_INTEIRO NUMERO_DECIMAL
%token MAIS MENOS VEZES DIVIDIDO RESTO ELEVADO

/* Issue 4: Variáveis e atribuições */
%token <str> IDENTIFICADOR CONSTANTE IDENTIFICADOR_CMD   /* IDENTIFICADOR_CMD: nome depois de ponto com argumento sem parênteses (issue 29) */
%token IGUAL MAIS_IGUAL MENOS_IGUAL

/* Issue 5: Tipos e valores */
%token <str> SIMBOLO
%token VERDADEIRO FALSO NIL PONTO

/* Issue 6: Operadores relacionais e lógicos */
%token IGUAL_IGUAL DIFERENTE MAIOR MENOR MAIOR_IGUAL MENOR_IGUAL E_LOGICO OU_LOGICO NAO_LOGICO

/* Issue 7: Condicionais */
%token IF ELSIF ELSE UNLESS CASE WHEN THEN END INTERROGACAO DOIS_PONTOS

/* Issue 8: Repetições */
%token WHILE UNTIL FOR IN DO BREAK NEXT REDO RETRY BARRA

/* Issue 9: Arrays e hashes */
%token <str> ROTULO LISTA_PALAVRAS
%token ABRE_COL FECHA_COL ABRE_CHAVE FECHA_CHAVE INSERE

/* Issue 10: Ranges e iteração */
%token PONTO_PONTO TRES_PONTOS

/* Issue 11: Métodos e parâmetros */
%token DEF RETURN

/* Issue 12: Blocos, lambdas e procs */
%token SETA E_COMERCIAL YIELD REQUIRE

/* Issue 18: Fibers (o léxico devolve "Fiber.yield" inteiro) */
%token FIBER_YIELD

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

/* Issue 29: o que faltava na sintaxe */
%token VEZES_IGUAL DIVIDIDO_IGUAL ELEVADO_IGUAL RESTO_IGUAL OU_IGUAL E_IGUAL
%token COMPARA TRIPLO_IGUAL DESLOCA_D CIRCUNFLEXO TIL E_BIN
%token AND_PAL OR_PAL NOT_PAL
%token <str> LISTA_SIMBOLOS
%token RESCUE_MOD
%token MODULE
%token <str> OPERADOR_METODO

/* Precedência (do mais fraco ao mais forte), igual à do Ruby: os lógicos são os
 * mais fracos, == e != vêm abaixo de < > <= >= e o ! é o mais forte de todos
 * (!a == b é (!a) == b). */

/* Conflito de `puts (1 + 2) * 3`: depois de `puts ( expressao` e com ) na
 * frente, o ) tanto fecha a chamada puts(...) quanto o agrupamento (...).
 * Resolvido por precedência a favor do agrupamento, que é o que o Ruby faz.
 * Para puts(1) o resultado é o mesmo, só sai um par de parênteses a mais. */
/* (issue 12) "yield" sozinho é o valor do bloco; "yield [a, b]", "yield -1" e
 * "yield *args" são yield com argumento. Esta precedência é a mais baixa de todas
 * (menor que a de [ - * **) para o conflito terminar em shift, como no Ruby. */
%precedence YIELD_SOZINHO     /* só para %prec (não vem do léxico) */
%precedence ARGUMENTO_UNICO   /* só para %prec (não vem do léxico) */
%precedence FECHA_PAR

/* issue 29: and, or e not são os mais fracos; x rescue y logo acima deles */
%left  AND_PAL OR_PAL
%right NOT_PAL
%nonassoc RESCUE_MOD
%right INTERROGACAO DOIS_PONTOS
%nonassoc PONTO_PONTO TRES_PONTOS
%left  OU_LOGICO
%left  E_LOGICO
%nonassoc IGUAL_IGUAL DIFERENTE COMPARA TRIPLO_IGUAL
%left  MAIOR MENOR MAIOR_IGUAL MENOR_IGUAL
%left  BARRA CIRCUNFLEXO   /* a | b e a ^ b */
%left  E_BIN               /* a & b */
%left  INSERE DESLOCA_D   /* a << b: abaixo de + - e acima das comparações, como no Ruby */
%left  MAIS MENOS
%left  VEZES DIVIDIDO RESTO
%precedence UMENOS  /* só para %prec do menos unário (não vem do léxico):
                        abaixo de ** e acima de * / %, como no Ruby: -2 ** 2 = -4 */
%right ELEVADO
%right NAO_LOGICO TIL
/* (issue 11) "x - 1", "x [0]" e "x * y" com x variável são conta e índice, e não
 * chamada sem parênteses com argumento -1, [0] ou *y: o nome sozinho vence */
%precedence ABRE_COL
%precedence IDENTIFICADOR_SOZINHO

%start programa

%type <str> comandos comando
%type <str> saida nome_saida argumentos expressoes string partes_string
%type <str> vetor hash pares par indexacao
%type <str> expressao primario
%type <str> atribuicao alvo
%type <str> literal chamada_encadeada chamada_funcao
%type <str> expressao_relacional expressao_logica
%type <str> valor lista_when ternario intervalo parametros_bloco bloco repeticao
%type <str> definicao_metodo cabecalho_metodo parametros parametro chamada_sem_parenteses chamada_cmd
%type <str> lambda parametros_lambda nomes_lambda argumento_bloco requisicao   /* issue 12 */
%type <str> classe corpo_classe membro_classe metodo_classe lista_simbolos   /* issue 13 */
%type <str> parametro_bloco_nomeado                                          /* issue 17 */
%type <str> constante_com_escopo                                             /* issue 19 */
%type <str> chamada_super                                                    /* issue 16 */
%type <str> heranca nome_metodo inicio_def inicio_def_self   /* issue 14 */
%type <str> variavel              /* issue 23 */
%type <trecho> corpo_lambda   /* issue 12 */
%type <trecho> instrucao modificador condicional senao senao_final retorno
%type <trecho> tratamento lancamento resgates resgate garantia alternativa
%type <str> cabeca_resgate lista_classes   /* issue 26 */
%type <str> op_composto alvo_m lista_alvos param_bloco lista_param_bloco   /* issue 29 */
%type <trecho> atribuicao_multipla instrucao_fluxo                      /* issue 29 */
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
          | definicao_metodo { $$ = trecho_declaracao($1); }   /* issue 11 */
          | retorno { $$ = $1; }                                /* issue 11 */
          | chamada_sem_parenteses { $$ = trecho_chamada($1); }     /* issue 11 e 12 */
          | requisicao { $$ = trecho_declaracao($1); }              /* issue 12 */
          | classe { $$ = trecho_declaracao($1); }                  /* issue 13 */
          | tratamento { $$ = $1; }
          | lancamento { $$ = $1; }
          | atribuicao_multipla { $$ = $1; }                        /* issue 29 */
          /* issue 29: x or return, ok and break, valido or raise "erro" */
          | expressao OR_PAL instrucao_fluxo
              { $$ = gerar_unless($1, $3, NULL); free($1); }
          | expressao AND_PAL instrucao_fluxo
              { $$ = gerar_if($1, $3, NULL); free($1); }
          ;

instrucao_fluxo : retorno | controle | lancamento ;

/* ---- Issue 2: Strings e saída ----
 * regras: saida, string, partes_string, argumentos */

saida    : nome_saida
             { $$ = gerar_saida($1, NULL); free($1); }
         | nome_saida argumentos
             { $$ = gerar_saida($1, $2); free($1); free($2); }
         | nome_saida chamada_cmd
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
           /* issue 11: f(**opcoes) passa o hash como argumentos nomeados */
           | ELEVADO expressao
               { $$ = $2; }
           | expressoes VIRGULA ELEVADO expressao
               { $$ = formatar("%s, %s", $1, $4); free($1); free($4); }
           /* issue 12: map(&:strip), each(&bloco), foo(1, &bloco) */
           | argumento_bloco
           | expressoes VIRGULA argumento_bloco
               { $$ = formatar("%s, %s", $1, $3); free($1); free($3); }
           ;

/* issue 12: &:strip, &bloco, &method(:pagar). O bloco segue como último argumento. */
argumento_bloco : E_COMERCIAL expressao
                    { $$ = gerar_passagem_bloco($2); free($2); }
                ;

/* issue 11: *lista espalha os elementos (f(*numeros), [*a, 1]); no JS é ...lista */
expressoes : expressao %prec ARGUMENTO_UNICO
           | VEZES expressao
               { $$ = formatar("...%s", $2); free($2); }
           | expressoes VIRGULA expressao
               { $$ = formatar("%s, %s", $1, $3); free($1); free($3); }
           | expressoes VIRGULA VEZES expressao
               { $$ = formatar("%s, ...%s", $1, $4); free($1); free($4); }
           ;

string   : STRING
             { char *t = escapar_texto($1);
               $$ = gerar_string(t); free(t); free($1); }
         | STRING_INICIO partes_string STRING_FIM
             { $$ = gerar_string($2); free($2); }
         | string STRING   /* issue 26: "a" "b" */
             { char *t = escapar_texto($2), *s = gerar_string(t);
               $$ = juntar_literais($1, s); free(t); free(s); free($1); free($2); }
         | string STRING_INICIO partes_string STRING_FIM
             { char *s = gerar_string($3);
               $$ = juntar_literais($1, s); free(s); free($1); free($3); }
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
          /* issue 29 */
          | expressao COMPARA expressao
              { $$ = formatar("rbComparar(%s, %s)", $1, $3); free($1); free($3); }
          | expressao TRIPLO_IGUAL expressao
              { char *a = classe_embutida($1);
                $$ = formatar("rbIgualTriplo(%s, %s)", a, $3); free(a); free($1); free($3); }
          | expressao CIRCUNFLEXO expressao
              { $$ = formatar("rbOuExclusivo(%s, %s)", $1, $3); free($1); free($3); }
          | expressao BARRA expressao
              { $$ = formatar("rbOu(%s, %s)", $1, $3); free($1); free($3); }
          | expressao E_BIN expressao
              { $$ = formatar("rbE(%s, %s)", $1, $3); free($1); free($3); }
          | expressao DESLOCA_D expressao
              { $$ = formatar("rbDeslocarDireita(%s, %s)", $1, $3); free($1); free($3); }
          | TIL expressao %prec NAO_LOGICO
              { $$ = formatar("rbComplemento(%s)", $2); free($2); }
          | expressao AND_PAL expressao
              { $$ = gerar_logico("&&", $1, $3); free($1); free($3); }
          | expressao OR_PAL expressao
              { $$ = gerar_logico("||", $1, $3); free($1); free($3); }
          | NOT_PAL expressao
              { $$ = gerar_negacao($2); free($2); }
          | expressao RESCUE_MOD expressao
              { $$ = formatar("rbResgatar(() => %s, () => %s)", $1, $3); free($1); free($3); }
          | expressao_relacional   /* issue 6 */
          | expressao_logica       /* issue 6 */
          | ternario               /* issue 7 */
          | intervalo              /* issue 10 */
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
          | IDENTIFICADOR %prec IDENTIFICADOR_SOZINHO
              { $$ = gerar_uso_identificador($1); free($1); }
          | CONSTANTE ABRE_PAR expressao FECHA_PAR
              {
                  if (strcmp($1, "Float") == 0)
                      $$ = formatar("rbConverterFloat(%s)", $3);
                  else if (strcmp($1, "Integer") == 0)
                      $$ = formatar("rbConverterInteger(%s)", $3);
                  else if (strcmp($1, "String") == 0)
                      $$ = formatar("rbToS(%s)", $3);
                  else if (strcmp($1, "Array") == 0)
                      $$ = formatar("rbConverterArray(%s)", $3);
                  else {
                      char *nome = gerar_variavel($1);
                      $$ = formatar("%s(%s)", nome, $3);
                      free(nome);
                  }
                  free($1);
                  free($3);
              }
          | CONSTANTE ABRE_PAR expressao VIRGULA expressao FECHA_PAR
              {
                  if (strcmp($1, "Integer") == 0)
                      $$ = formatar("rbConverterInteger(%s, %s)", $3, $5);
                  else {
                      char *nome = gerar_variavel($1);
                      $$ = formatar("%s(%s, %s)", nome, $3, $5);
                      free(nome);
                  }
                  free($1); free($3); free($5);
              }
          | CONSTANTE
              { $$ = gerar_variavel($1); free($1); }
          | chamada_funcao     /* issue 11: primario, para aceitar format(...).tr(...) */
          | chamada_encadeada  /* issue 29: primario, para aceitar a.b[0], a.b.c = 1 e (a.b).c */
          | literal            /* issue 5 */
          | vetor              /* issue 9 */
          | hash               /* issue 9 */
          | indexacao          /* issue 9 */
          | ABRE_PAR condicional FECHA_PAR   /* issue 7 */
              { char *v = valor_de($2); $$ = gerar_agrupamento(v); free(v); }
          | lambda             /* issue 12 */
          | VAR_INSTANCIA      /* issue 13: @x */
              { $$ = gerar_var_instancia($1); free($1); }
          | variavel           /* issue 23: $x e @@x */
          | SELF               /* issue 13: self é this */
              { $$ = strdup("this"); }
          /* issue 12: yield, yield() e yield(x, y). Com argumentos sem parênteses
           * (yield x) é a chamada_sem_parenteses. */
          | YIELD %prec YIELD_SOZINHO
              { $$ = gerar_yield(NULL); }
          | YIELD ABRE_PAR FECHA_PAR
              { $$ = gerar_yield(NULL); }
          | YIELD ABRE_PAR argumentos FECHA_PAR
              { $$ = gerar_yield($3); free($3); }
          | chamada_super      /* issue 16 */
          | constante_com_escopo   /* issue 19: Process::CLOCK_MONOTONIC */
          /* issue 18: Fiber.yield, Fiber.yield() e Fiber.yield(x), como o yield. Com
           * argumento sem parênteses (Fiber.yield x) é a chamada_sem_parenteses. */
          | FIBER_YIELD %prec YIELD_SOZINHO
              { $$ = gerar_fiber_yield(NULL); }
          | FIBER_YIELD ABRE_PAR FECHA_PAR
              { $$ = gerar_fiber_yield(NULL); }
          | FIBER_YIELD ABRE_PAR argumentos FECHA_PAR
              { $$ = gerar_fiber_yield($3); free($3); }
          ;

/* ---- Issue 4: Variáveis e atribuições ----
 * regras: atribuicao, alvo
 * (o uso de uma variável numa expressão é IDENTIFICADOR/CONSTANTE em primario) */

atribuicao : alvo IGUAL valor
               { $$ = gerar_atribuicao($1, $3); free($1); free($3); }
           /* issue 29: += -= *= /= %= **= ||= &&= */
           | alvo op_composto valor
               { $$ = gerar_atribuicao_composta($1, $2, $3); free($1); free($3); }
           /* issue 9: lista[i] = v, hash[k] = v, hash[k] += 1 */
           | primario ABRE_COL expressao FECHA_COL IGUAL valor
               { $$ = gerar_atribuicao_indice($1, $3, "=", $6); free($1); free($3); free($6); }
           | primario ABRE_COL expressao FECHA_COL op_composto valor
               { $$ = gerar_atribuicao_indice($1, $3, $5, $6); free($1); free($3); free($6); }
           /* issue 29: objeto.nome = v e objeto.nome += 1 chamam o método nome= */
           | primario PONTO IDENTIFICADOR IGUAL valor
               { $$ = gerar_atribuicao_attr($1, $3, "=", $5); free($1); free($3); free($5); }
           | primario PONTO IDENTIFICADOR op_composto valor
               { $$ = gerar_atribuicao_attr($1, $3, $4, $5); free($1); free($3); free($5); }
           ;

op_composto : MAIS_IGUAL     { $$ = "+"; }
            | MENOS_IGUAL    { $$ = "-"; }
            | VEZES_IGUAL    { $$ = "*"; }
            | DIVIDIDO_IGUAL { $$ = "/"; }
            | RESTO_IGUAL    { $$ = "%"; }
            | ELEVADO_IGUAL  { $$ = "**"; }
            | OU_IGUAL       { $$ = "||"; }
            | E_IGUAL        { $$ = "&&"; }
            ;

/* issue 29: a, b = b, a   a, *resto = lista   x, y = ponto   a[i], a[j] = a[j], a[i] */
atribuicao_multipla
    : lista_alvos IGUAL valor
        { $$ = gerar_atribuicao_multipla($1, $3, 1); free($1); free($3); }
    | lista_alvos IGUAL expressao VIRGULA expressoes
        { char *r = formatar("%s, %s", $3, $5);
          $$ = gerar_atribuicao_multipla($1, r, 0); free(r); free($1); free($3); free($5); }
    ;

lista_alvos
    : alvo_m VIRGULA alvo_m
        { $$ = formatar("%s\3%s", $1, $3); free($1); free($3); }
    | alvo_m VIRGULA VEZES alvo_m
        { $$ = formatar("%s\3*%s", $1, $4); free($1); free($4); }
    | VEZES alvo_m VIRGULA alvo_m
        { $$ = formatar("*%s\3%s", $2, $4); free($2); free($4); }
    | lista_alvos VIRGULA alvo_m
        { $$ = formatar("%s\3%s", $1, $3); free($1); free($3); }
    | lista_alvos VIRGULA VEZES alvo_m
        { $$ = formatar("%s\3*%s", $1, $4); free($1); free($4); }
    ;

/* cada alvo vira um texto: V nome | I objeto \2 indice | A objeto \2 nome */
alvo_m
    : IDENTIFICADOR   { $$ = formatar("V%s", $1); free($1); }
    | VAR_INSTANCIA   { $$ = formatar("V%s", $1); free($1); }
    | VAR_GLOBAL      { $$ = formatar("V%s", $1); free($1); }
    | VAR_CLASSE      { $$ = formatar("V%s", $1); free($1); }
    | primario ABRE_COL expressao FECHA_COL
        { $$ = formatar("I%s\2%s", $1, $3); free($1); free($3); }
    | primario PONTO IDENTIFICADOR
        { $$ = formatar("A%s\2%s", $1, $3); free($1); free($3); }
    ;

/* o que pode ficar à direita do = (issue 7: if e case também têm valor) */
valor      : expressao
           | condicional
               { $$ = valor_de($1); }
           | chamada_sem_parenteses   /* issue 11: x = somar 1, 2 */
           ;

/* o que pode ficar à esquerda do = (as issues 9 e 13 acrescentam x[i] e @x) */
alvo       : IDENTIFICADOR
           | CONSTANTE
           | VAR_INSTANCIA   /* issue 13: @x = ..., @x += ... (gerar_atribuicao vê o @) */
           | VAR_GLOBAL      /* issue 23: $x = ... (gerar_atribuicao vê o $ e o @@) */
           | VAR_CLASSE      /* issue 23: @@x = ..., @@x += ... */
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
    | CASE { abrir_bloco_js(); entrar_case(1); } expressao fim_opcional casos END
        { $$ = gerar_case($3, $5); free($3); sair_case();
          guardar_declaracoes(fechar_bloco_js()); }
    /* issue 29: case sem valor: cada when é uma condição */
    | CASE FIMDELINHA { abrir_bloco_js(); entrar_case(0); } casos END
        { $$ = $4; sair_case();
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
             /* issue 29: x += 1 while cond, begin ... end until cond */
             | instrucao WHILE expressao
                 { $$ = gerar_laco_modificador($1, 0, $3); free($3); }
             | instrucao UNTIL expressao
                 { $$ = gerar_laco_modificador($1, 1, $3); free($3); }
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
                  /* issue 11: sem isso o x do corpo seria chamada x(). Issue 29: no Ruby a variável do
                   * for continua valendo depois do laço: o let sai antes dele (como em x = ... dentro de um if) */
                  char *js_for = nome_js($2);
                  int var_nova = !variavel_declarada($2);
                  declarar_variavel($2);
                  abrir_bloco_js();
                  if (var_nova) lista_add(&escopos[topo].pendentes, &escopos[topo].n_pendentes, js_for);
                  free(js_for);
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
         | BREAK expressao { char *t = gerar_break_valor($2); free($2); $$ = trecho_expressao(t); }
         | NEXT expressao  { char *t = gerar_next_valor($2); free($2); $$ = trecho_expressao(t); }
         | REDO  { $$ = trecho_expressao(gerar_redo()); }
         | RETRY { usou_retry = 1; $$ = trecho_fluxo(strdup("throw rbRetry;")); }
         ;

parametros_bloco : /* vazio */ { $$ = strdup(""); }
                 | BARRA lista_param_bloco BARRA { $$ = $2; }
                 ;

/* issue 29: |a|, |a, b|, |a, (b, c)|, |*resto|, |primeiro, *resto| */
lista_param_bloco : param_bloco
                  | lista_param_bloco VIRGULA param_bloco
                      { $$ = formatar("%s, %s", $1, $3); free($1); free($3); }
                  ;

param_bloco : IDENTIFICADOR
                { $$ = nome_js($1); free($1); }
            | VEZES IDENTIFICADOR
                { char *n = nome_js($2); $$ = formatar("...%s", n); free(n); free($2); }
            | ABRE_PAR lista_param_bloco FECHA_PAR
                { $$ = formatar("[%s]", $2); free($2); }
            ;

bloco : DO parametros_bloco
        {
            empilhar_contexto(CONTEXTO_BLOCO);
            abrir_escopo(ESCOPO_BLOCO);
            declarar_parametros_bloco($2);
            $<str>$ = separar_declaracoes();   /* issue 11 */
        }
        corpo END
        {
            char *locais = restaurar_declaracoes($<str>3);
            $$ = gerar_bloco($2, $4, locais);
            free(locais);
            free($2);
            fechar_escopo();
            desempilhar_contexto();
        }
      | ABRE_CHAVE parametros_bloco
        {
            empilhar_contexto(CONTEXTO_BLOCO);
            abrir_escopo(ESCOPO_BLOCO);
            declarar_parametros_bloco($2);
            $<str>$ = separar_declaracoes();   /* issue 11 */
        }
        corpo FECHA_CHAVE
        {
            char *locais = restaurar_declaracoes($<str>3);
            $$ = gerar_bloco($2, $4, locais);
            free(locais);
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
      | LISTA_SIMBOLOS    /* issue 29: %i[a b c] */
          { $$ = gerar_lista_simbolos($1); free($1); }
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
          /* issue 29: "abc"[1, 2] e lista[0, 3] */
          | primario ABRE_COL expressao VIRGULA expressao FECHA_COL
              { $$ = formatar("rbIndice(%s, %s, %s)", $1, $3, $5); free($1); free($3); free($5); }
          ;

/* ---- Issue 10: Ranges e iteração ----
 * regras: intervalo, chamada_encadeada */

/* (adiantado pela issue 7, para "when 1..5") */
intervalo : expressao PONTO_PONTO expressao
              { $$ = gerar_intervalo($1, $3, 0); free($1); free($3); }
          | expressao TRES_PONTOS expressao
              { $$ = gerar_intervalo($1, $3, 1); free($1); free($3); }
          /* issue 29: (1..), (..5), lista[2..], lista[..2] */
          | expressao PONTO_PONTO
              { $$ = gerar_intervalo($1, "null", 0); free($1); }
          | expressao TRES_PONTOS
              { $$ = gerar_intervalo($1, "null", 1); free($1); }
          | PONTO_PONTO expressao
              { $$ = gerar_intervalo("null", $2, 0); free($2); }
          | TRES_PONTOS expressao
              { $$ = gerar_intervalo("null", $2, 1); free($2); }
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

    /* issue 12: função com bloco (lambda do ... end, executar(3) { |x| ... }) */
    | IDENTIFICADOR bloco
        { $$ = gerar_chamada_funcao_bloco($1, NULL, $2);
          free($1); free($2); }

    | IDENTIFICADOR ABRE_PAR FECHA_PAR bloco
        { $$ = gerar_chamada_funcao_bloco($1, NULL, $4);
          free($1); free($4); }

    /* issue 21: Async do |parent| ... end */
    | CONSTANTE bloco
        { $$ = gerar_constante_com_bloco($1, $2);
          free($1); free($2); }

    | IDENTIFICADOR ABRE_PAR argumentos FECHA_PAR bloco
        { $$ = gerar_chamada_funcao_bloco($1, $3, $5);
          free($1); free($3); free($5); }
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

    /* issue 29: lista.(1) é lista.call(1) */
    | primario PONTO ABRE_PAR FECHA_PAR
        { $$ = gerar_chamada_metodo($1, "call", NULL); free($1); }

    | primario PONTO ABRE_PAR argumentos FECHA_PAR
        { $$ = gerar_chamada_metodo($1, "call", $4); free($1); free($4); }
    ;


/* ---- Issue 11: Métodos e parâmetros ----
 * regras: definicao_metodo, parametros, parametro, retorno,
 *   chamada_sem_parenteses */
/* def nome(a, b) ... end. O iniciar_metodo (logo depois do nome) abre o escopo
 * antes dos parâmetros, que já podem aparecer em valores padrão. A quebra de
 * linha depois do cabeçalho faz parte da regra (assim "def nome" e "def nome(a)"
 * não se confundem com uma instrução que começa em "("). */

/* o início do def é um símbolo só, para o def normal e o def de uma linha dividirem a mesma ação (issue 29) */
inicio_def
    : DEF nome_metodo
        { iniciar_metodo($2); $$ = $2; }
    ;

definicao_metodo
    : inicio_def cabecalho_metodo FIMDELINHA corpo resgates alternativa garantia END
        { $$ = gerar_metodo(corpo_do_metodo($4, $5, $6, $7)); free($1); }

    /* issue 29: def f(x) = expr */
    | inicio_def cabecalho_metodo IGUAL expressao
        { $$ = gerar_metodo(corpo_do_metodo(trecho_expressao($4), NULL, NULL, NULL)); free($1); }
    | inicio_def cabecalho_metodo IGUAL atribuicao   /* def initialize(v) = @v = v */
        { $$ = gerar_metodo(corpo_do_metodo(trecho_atribuicao($4), NULL, NULL, NULL)); free($1); }
    | inicio_def cabecalho_metodo IGUAL lancamento   /* def f = raise("x") */
        { $$ = gerar_metodo(corpo_do_metodo($4, NULL, NULL, NULL)); free($1); }

    /* issue 29: def objeto.nome (método só desse objeto) */
    | DEF IDENTIFICADOR PONTO IDENTIFICADOR
        { iniciar_metodo_singleton($2, $4); }
      cabecalho_metodo FIMDELINHA corpo resgates alternativa garantia END
        { $$ = gerar_metodo(corpo_do_metodo($8, $9, $10, $11)); free($2); free($4); }

    /* issue 29: def self.nome(x) = expr */
    | inicio_def_self cabecalho_metodo IGUAL expressao
        { $$ = gerar_metodo(corpo_do_metodo(trecho_expressao($4), NULL, NULL, NULL)); free($1); }

    /* Métodos de classe: def self.nome */
    | inicio_def_self cabecalho_metodo FIMDELINHA corpo resgates alternativa garantia END
        { $$ = gerar_metodo(corpo_do_metodo($4, $5, $6, $7)); free($1); }
    ;

/* o início de def self.nome é um símbolo só, para o def normal e o de uma linha dividirem a ação */
inicio_def_self
    : DEF SELF PONTO IDENTIFICADOR
        { iniciar_metodo_classe($4); $$ = $4; }
    ;
    
cabecalho_metodo
    : /* vazio */
        { $$ = NULL; }
    | ABRE_PAR FECHA_PAR
        { $$ = NULL; }
    | ABRE_PAR parametros FECHA_PAR
        { $$ = NULL; }
    | parametros          /* issue 29: def f a, b  (sem parênteses) */
        { $$ = NULL; }
    ;

parametros : parametro
           | parametros VIRGULA parametro
           ;

/* a              obrigatório           b = 2        valor padrão
 * *resto         o resto numa lista    **opcoes     o resto dos nomeados
 * nome:          nomeado obrigatório   moeda: "R$"  nomeado com valor padrão */
parametro : IDENTIFICADOR
              { gerar_parametro(PARAM_POS, $1, NULL); free($1); $$ = NULL; }
          | IDENTIFICADOR IGUAL expressao
              { gerar_parametro(PARAM_PADRAO, $1, $3); free($1); free($3); $$ = NULL; }
          | VEZES IDENTIFICADOR
              { gerar_parametro(PARAM_SPLAT, $2, NULL); free($2); $$ = NULL; }
          | ROTULO
              { gerar_parametro(PARAM_KW, $1, NULL); free($1); $$ = NULL; }
          | ROTULO expressao
              { gerar_parametro(PARAM_KW_PADRAO, $1, $2); free($1); free($2); $$ = NULL; }
          | ELEVADO IDENTIFICADOR
              { gerar_parametro(PARAM_KWSPLAT, $2, NULL); free($2); $$ = NULL; }
          /* issue 12 e 17: def executar(&bloco) */
          | parametro_bloco_nomeado
          ;

/* return, return x e return x, y (devolve um vetor) */
retorno : RETURN
            { $$ = trecho_fluxo(gerar_retorno(NULL)); }
        | RETURN expressao
            { $$ = trecho_fluxo(gerar_retorno($2)); free($2); }
        | RETURN expressao VIRGULA expressoes
            { char *v = formatar("[%s, %s]", $2, $4);
              $$ = trecho_fluxo(gerar_retorno(v)); free(v); free($2); free($4); }
        ;

/* chamada sem parênteses: attr_reader :a, :b   raise X, "msg"   def_delegators :@x, :y
 * (nome seguido de argumentos; um nome sozinho é gerar_uso_identificador) */
chamada_sem_parenteses
    : IDENTIFICADOR argumentos
        { $$ = gerar_chamada($1, $2); free($1); free($2); }
    /* issue 12: yield x, yield x, y, yield [a, b] */
    | YIELD argumentos
        { $$ = gerar_yield($2); free($2); }
    /* issue 16: super "msg" e super a, b */
    | SUPER argumentos
        { $$ = gerar_super($2); free($2); }
    /* issue 18: Fiber.yield "x" e status = Fiber.yield valor */
    | FIBER_YIELD argumentos
        { $$ = gerar_fiber_yield($2); free($2); }
    /* issue 12: executar(3) { |x| ... } e executar(3) do ... end no começo de uma
     * instrução. Como em puts (1 + 2) * 3, o (3) é lido como agrupamento e vira o
     * argumento; o bloco vem depois dele. */
    | IDENTIFICADOR argumentos bloco
        { $$ = gerar_chamada_funcao_bloco($1, $2, $3);
          free($1); free($2); free($3); }
    | chamada_cmd
    ;

/* issue 29: $stdout.puts "a", lista.push 3, h.fetch :a, 0. Vale como instrução, depois de = e
 * como argumento de puts, print e p (puts lista.join ", "); em outros lugares use parênteses. */
chamada_cmd
    : primario PONTO IDENTIFICADOR_CMD argumentos
        { $$ = gerar_chamada_metodo($1, $3, $4);
          free($1); free($3); free($4); }
    | primario PONTO IDENTIFICADOR_CMD argumentos bloco
        { $$ = gerar_chamada_bloco($1, $3, $4, $5);
          free($1); free($3); free($4); free($5); }
    ;

/* ---- Issue 12: Blocos, lambdas e procs ----
 * regras: lambda, argumento_bloco
 * (argumento_bloco, yield e o &bloco do def ficam junto de argumentos, primario e
 * parametro; a chamada com bloco de uma função e Proc.new, em chamada_funcao e
 * gerar_chamada_bloco) */

/* ->(x) { x * 2 }, ->(a, b) do ... end, -> { 42 }. Os parâmetros vêm antes do
 * corpo, então o escopo abre depois deles (como na regra bloco). */
lambda : SETA parametros_lambda
         {
             empilhar_contexto(CONTEXTO_LAMBDA);
             abrir_escopo(ESCOPO_BLOCO);
             declarar_parametros_bloco($2);
             $<str>$ = separar_declaracoes();
         }
         corpo_lambda
         {
             char *locais = restaurar_declaracoes($<str>3);
             char *funcao = gerar_bloco($2, $4, locais);
             $$ = gerar_lambda(funcao);
             free(funcao);
             free(locais);
             free($2);
             fechar_escopo();
             desempilhar_contexto();
         }
       ;

parametros_lambda : /* vazio */
                      { $$ = strdup(""); }
                  | ABRE_PAR FECHA_PAR
                      { $$ = strdup(""); }
                  | ABRE_PAR nomes_lambda FECHA_PAR
                      { $$ = $2; }
                  ;

nomes_lambda : IDENTIFICADOR
                 { $$ = nome_js($1); free($1); }
             | nomes_lambda VIRGULA IDENTIFICADOR
                 { char *n = nome_js($3);
                   $$ = formatar("%s, %s", $1, n); free(n); free($1); free($3); }
             ;

corpo_lambda : ABRE_CHAVE corpo FECHA_CHAVE
                 { $$ = $2; }
             | DO corpo END
                 { $$ = $2; }
             ;

/* require "forwardable" (a biblioteca vem como texto: string) */
requisicao : REQUIRE expressao
               { $$ = gerar_require($2); free($2); }
           ;

/* ---- Issue 13: Classes e objetos ----
 * regras: classe, corpo_classe, metodo_classe
 * O cabeçalho é reduzido antes do corpo (iniciar_classe): assim o nome da classe e
 * as constantes já são conhecidos quando os métodos são lidos. O def do corpo é
 * o mesmo definicao_metodo da issue 11 (gerar_metodo sabe que está numa classe);
 * def self.nome também é dele. @x e self são primario (mais acima). */

classe : cabecalho_classe corpo_classe END
           { $$ = gerar_classe($2); free($2); }
       ;

/* class Conta, class Poupanca < Conta e class Erro < StandardError; end
 * (o ; é um FIMDELINHA no léxico) */
cabecalho_classe
    : CLASS CONSTANTE heranca FIMDELINHA
        {
            iniciar_classe($2, $3);
            free($2);
            free($3);
        }
    /* issue 29: module Nome */
    | MODULE CONSTANTE FIMDELINHA
        {
            iniciar_modulo($2);
            free($2);
        }
    ;

heranca
    : /* sem herança */
        { $$ = NULL; }

    | MENOR CONSTANTE
        {
            $$ = gerar_heranca($2);
            free($2);
        }
    ;

corpo_classe : /* vazio */
                 { $$ = strdup(""); }
             | corpo_classe FIMDELINHA
             | corpo_classe membro_classe FIMDELINHA
                 { $$ = juntar_membro($1, $2); free($1); free($2); }
             ;

/* O que vale no corpo da classe: método (def e def self.), constante e attr_reader.
 * "metodo_classe" é o definicao_metodo da issue 11. */
membro_classe : metodo_classe
              | CONSTANTE IGUAL expressao
                  { $$ = gerar_constante_classe($1, $3); free($1); free($3); }
              | VAR_CLASSE IGUAL expressao   /* issue 23: @@total = 0 */
                  { $$ = gerar_var_classe_membro($1, $3); free($1); free($3); }
              | IDENTIFICADOR lista_simbolos
                  { $$ = gerar_attr_reader($1, $2); free($1); free($2);
                    if (!$$) YYABORT; }
              | IDENTIFICADOR ABRE_PAR lista_simbolos FECHA_PAR
                  { $$ = gerar_attr_reader($1, $3); free($1); free($3);
                    if (!$$) YYABORT; }
              | IDENTIFICADOR CONSTANTE   /* issue 26: extend Forwardable; issue 29: include Comparable */
                  { $$ = gerar_extend_membro($1, $2); free($1); free($2);
                    if (!$$) YYABORT; }
              /* issue 29 */
              | IDENTIFICADOR SELF    /* extend self */
                  { $$ = gerar_extend_membro($1, "self"); free($1);
                    if (!$$) YYABORT; }
              | IDENTIFICADOR         /* private, protected, public, module_function */
                  { $$ = gerar_modo_classe($1); free($1);
                    if (!$$) YYABORT; }
              | IDENTIFICADOR definicao_metodo   /* private def nome ... end */
                  { $$ = aplicar_visibilidade_def($1, $2); free($1);
                    if (!$$) YYABORT; }
              | IDENTIFICADOR IDENTIFICADOR IDENTIFICADOR   /* alias novo velho */
                  { $$ = gerar_alias($1, $2, $3); free($1); free($2); free($3);
                    if (!$$) YYABORT; }
              | IDENTIFICADOR SIMBOLO SIMBOLO               /* alias :novo :velho */
                  { $$ = gerar_alias($1, $2, $3); free($1); free($2); free($3);
                    if (!$$) YYABORT; }
              | IDENTIFICADOR ABRE_PAR lista_simbolos FECHA_PAR bloco   /* define_method(:nome) { } */
                  { $$ = gerar_define_method($1, $3, $5); free($1); free($3); free($5);
                    if (!$$) YYABORT; }
              | IDENTIFICADOR lista_simbolos bloco                      /* define_method :nome do ... end */
                  { $$ = gerar_define_method($1, $2, $3); free($1); free($2); free($3);
                    if (!$$) YYABORT; }
              | VAR_INSTANCIA IGUAL expressao   /* @n = 5 no corpo da classe: variável da classe */
                  { $$ = formatar("static _%s = %s;\n", $1 + 1, $3); free($1); free($3); }
              | classe          /* classe ou módulo dentro de classe ou módulo */
              | CLASS INSERE SELF FIMDELINHA { entrar_singleton(); } corpo_classe END
                  { $$ = $6; sair_singleton(); }
              ;

metodo_classe : definicao_metodo
              ;

/* os nomes dos símbolos separados por vírgula: :a, :b -> "a,b" */
lista_simbolos : SIMBOLO
               | lista_simbolos VIRGULA SIMBOLO
                   { $$ = formatar("%s,%s", $1, $3); free($1); free($3); }
               ;

/* ---- Issue 14: Herança e sobrecarga ----
 * regras: heranca, nome_metodo */
nome_metodo
    : IDENTIFICADOR
        { $$ = $1; }

    /* issue 29: def <=>(o), def [](i), def -@ ... (o léxico entrega o texto do operador) */
    | OPERADOR_METODO
        { $$ = gerar_operador($1); free($1); }

    | MAIS
        { $$ = gerar_operador("+"); }

    | MENOS
        { $$ = gerar_operador("-"); }

    | IGUAL_IGUAL
        { $$ = gerar_operador("=="); }
    ;


/* ---- Issue 15: Tratamento de exceções ----
 * regras: tratamento, resgates, resgate, garantia, lancamento */

lancamento
    : RAISE
        { $$ = gerar_raise(NULL); }

    | RAISE expressao
        { $$ = gerar_raise($2); free($2); }

    | RAISE expressao VIRGULA expressao
        {
            char *args = formatar("%s, %s", $2, $4);
            $$ = gerar_raise(args);
            free(args);
            free($2);
            free($4);
        }

    /* raise(ArgumentError, "msg") */
    | RAISE ABRE_PAR expressao VIRGULA expressao FECHA_PAR
        {
            char *args = formatar("%s, %s", $3, $5);
            $$ = gerar_raise(args);
            free(args);
            free($3);
            free($5);
        }
    ;

    /* abrir_bloco_js / fechar_bloco_js: as variáveis criadas dentro do begin valem no
     * else e depois do end, como no Ruby (issue 26) */
    tratamento
        : BEGIN_BLOCO FIMDELINHA { abrir_bloco_js(); } corpo resgates alternativa garantia END
            {
                $$ = gerar_tratamento($4, $5, $6, $7);
                guardar_declaracoes(fechar_bloco_js());
            }
        ;

    /* rescue, rescue A, rescue A, B, rescue => e, rescue A => e, rescue A, B => e, em
     * qualquer cláusula (issue 26) */
    resgates
        : /* vazio */
            { $$ = NULL; }
        | resgates resgate
            { $$ = juntar_resgates($1, $2); }
        ;

    resgate
        : cabeca_resgate FIMDELINHA { entrar_resgate($1); } corpo
            {
                $$ = gerar_resgate($4, $1);
                sair_resgate($1);
                free($1);
            }
        ;

    cabeca_resgate
        : RESCUE
            { $$ = montar_cabeca(NULL, NULL); }
        | RESCUE lista_classes
            { $$ = montar_cabeca($2, NULL); free($2); }
        | RESCUE SETA_HASH IDENTIFICADOR
            { $$ = montar_cabeca(NULL, $3); free($3); }
        | RESCUE lista_classes SETA_HASH IDENTIFICADOR
            { $$ = montar_cabeca($2, $4); free($2); free($4); }
        ;

    lista_classes
        : CONSTANTE
            { $$ = $1; }
        | lista_classes VIRGULA CONSTANTE
            { $$ = formatar("%s,%s", $1, $3); free($1); free($3); }
        ;

    alternativa
        : /* vazio */
            { $$ = NULL; }
        | ELSE FIMDELINHA corpo
            { $$ = $3; }
        ;

    garantia
        : /* vazio */
            { $$ = NULL; }
        | ENSURE FIMDELINHA corpo
            { $$ = gerar_garantia($3); }
        ;

/* ---- Issue 16: Exceções personalizadas ----
 * regras: chamada_super
 * (super com argumentos sem parênteses fica em chamada_sem_parenteses)
 * Como o yield: super sozinho repassa os parâmetros do método; super() não passa nada.
 * Uma classe de erro (class Erro < StandardError) é a classe comum da issue 13. */

chamada_super
    : SUPER %prec YIELD_SOZINHO
        { $$ = gerar_super(NULL); }
    | SUPER ABRE_PAR FECHA_PAR
        { $$ = gerar_super(""); }
    | SUPER ABRE_PAR argumentos FECHA_PAR
        { $$ = gerar_super($3); free($3); }
    ;

/* ---- Issue 17: Eventos e callbacks ----
 * regras: parametro_bloco_nomeado
 * O resto já existe desde a issue 12: &callback na chamada (argumento_bloco),
 * bloco depois da chamada com parênteses (chamada_encadeada) e -> (x) do ... end
 * (lambda). Aqui ficam só o parâmetro &callback do def e a chamada do callback
 * (gerar_chamada_callback). */

parametro_bloco_nomeado
    : E_COMERCIAL IDENTIFICADOR
        { gerar_parametro_bloco($2); free($2); $$ = NULL; }
    ;

/* ---- Issue 18: Fibers ----
 * Sem regra própria: Fiber.new do ... end, fiber.resume e loop do ... end são
 * chamada e bloco comuns (gerar_chamada_bloco, gerar_chamada_metodo e
 * gerar_chamada_funcao_bloco chamam gerar_fiber, o await do resume e gerar_loop).
 * A única exceção é o Fiber.yield: ele precisa do token FIBER_YIELD (léxico) para
 * aceitar argumento sem parênteses, como o yield (primario e chamada_sem_parenteses). */

/* ---- Issue 19: Threads ----
 * regras: constante_com_escopo
 * Thread.new(a) do ... end, thread.value, threads.map(&:value), sleep e
 * Process.clock_gettime(...) são chamada e bloco comuns (gerar_chamada_bloco,
 * gerar_chamada_metodo e gerar_chamada_funcao chamam gerar_thread, gerar_value e
 * gerar_sleep). A única regra nova é a constante com escopo (A::B). */

constante_com_escopo
    : CONSTANTE DOIS_PONTOS_DUPLO CONSTANTE
        { $$ = gerar_escopo_constante($1, $3); free($1); free($3); }
    | constante_com_escopo DOIS_PONTOS_DUPLO CONSTANTE
        { char *r = gerar_escopo_constante($1, $3); free($1); free($3); $$ = r; }
    ;

/* ---- Issue 20: Mutex ----
 * Sem regra nova: Mutex.new e mutex.synchronize do ... end são chamada e bloco
 * comuns (gerar_chamada_metodo e gerar_chamada_bloco chamam gerar_mutex e
 * gerar_synchronize); a lambda e o bloco sem parâmetros também. */

/* ---- Issue 21: Async ----
 * Reutiliza chamada e bloco: Async do ... end é só uma constante seguida de bloco
 * (CONSTANTE bloco, em chamada_funcao); parent.async, parent.sleep e wait são
 * chamadas de método comuns (gerar_chamada_bloco e gerar_chamada_metodo chamam
 * gerar_tarefa e gerar_wait). */

/* ---- Issue 22: Ractors ----
 * Sem regra nova: Ractor.new(a) do |x| ... end e ractor.value são chamada e bloco
 * comuns (gerar_chamada_bloco chama gerar_ractor; o value é o do Thread). */

/* ---- Issue 23: Referências e escopos ----
 * $x e @@x como valor (e, em alvo, como destino do =). No corpo da classe, @@x = 0
 * é um membro (membro_classe). */

variavel : VAR_GLOBAL
             { $$ = gerar_global($1); free($1); }
         | VAR_CLASSE
             { $$ = gerar_var_classe($1); free($1); }
         ;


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
    /* issue 29: private ou protected no programa liga a conferência de visibilidade nas chamadas */
    { char linha[4096];
      while (fgets(linha, sizeof linha, yyin))
          if (strstr(linha, "private") || strstr(linha, "protected")) { usa_visibilidade = 1; break; }
      rewind(yyin); }
    int codigo = yyparse();
    fclose(yyin);
    fclose(saida);
    return codigo;
}

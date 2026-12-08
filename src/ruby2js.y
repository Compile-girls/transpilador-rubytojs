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

/* Issue 4 */
char *gerar_atribuicao(void) { return NULL; }
char *gerar_atribuicao_composta(void) { return NULL; }
char *declarar_variavel(void) { return NULL; }
char *variavel_declarada(void) { return NULL; }
char *abrir_escopo(void) { return NULL; }
char *fechar_escopo(void) { return NULL; }

/* Issue 5 */
char *gerar_booleano(void) { return NULL; }
char *gerar_nil(void) { return NULL; }
char *gerar_simbolo(void) { return NULL; }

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
char *gerar_bloco(void) { return NULL; }

/* Issue 9 */
char *gerar_vetor(void) { return NULL; }
char *gerar_hash(void) { return NULL; }
char *gerar_par(void) { return NULL; }
char *gerar_indexacao(void) { return NULL; }
char *gerar_atribuicao_indice(void) { return NULL; }
char *gerar_insercao(void) { return NULL; }

/* Issue 10 */
char *gerar_intervalo(void) { return NULL; }
char *gerar_chamada_metodo(void) { return NULL; }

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

%left  MAIS MENOS
%left  VEZES DIVIDIDO RESTO
%precedence UMENOS  /* só para %prec do menos unário (não vem do léxico):
                        abaixo de ** e acima de * / %, como no Ruby: -2 ** 2 = -4 */
%right ELEVADO

%start programa

%type <str> comandos comando
%type <str> saida nome_saida argumentos string partes_string
%type <str> expressao primario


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

/* Por enquanto só a linha em branco. As outras issues acrescentam aqui
 * as suas alternativas (ex.: comando : expressao FIMDELINHA). */
comando  : FIMDELINHA
             { $$ = strdup(""); }
         | saida FIMDELINHA
             { $$ = formatar("%s;\n", $1); free($1); }
         | expressao FIMDELINHA
             { $$ = formatar("%s;\n", $1); free($1); }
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
          ;

/* ---- Issue 4: Variáveis e atribuições ----
 * regras: atribuicao, alvo */

/* ---- Issue 5: Tipos e valores ----
 * regras: literal */

/* ---- Issue 6: Operadores relacionais e lógicos ----
 * regras: expressao_logica, expressao_relacional */

/* ---- Issue 7: Condicionais ----
 * regras: condicional, senao, casos, ternario, modificador */

/* ---- Issue 8: Repetições ----
 * regras: repeticao, controle, bloco, parametros_bloco */

/* ---- Issue 9: Arrays e hashes ----
 * regras: vetor, hash, pares, par, indexacao, chamada */

/* ---- Issue 10: Ranges e iteração ----
 * regras: intervalo, chamada_encadeada */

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

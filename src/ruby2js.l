/* ruby2js.l: analisador léxico Flex do transpilador Ruby -> JavaScript
 *
 * Seções do arquivo (procure por "Issue N" para achar a de cada issue):
 *   1. PROLOGUE   includes e estado do analisador
 *   2. OPÇÕES     estados e padrões com nome
 *   3. REGRAS     uma seção por issue, na ordem das issues
 *
 * Regras novas entram ACIMA da REGRA FINAL (a última do arquivo).
 * Métodos como join e map não são tokens: devolva IDENTIFICADOR.
 *
 * Compilar: bison -d ruby2js.y && flex ruby2js.l
 */

%{
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "ruby2js.tab.h"   /* tokens e yylval, gerado por: bison -d ruby2js.y */

/* ---- estado do analisador (issue 1) ---- */
static int ultimo = 0;        /* último token devolvido (0 = nenhum ainda) */
static int fim_enviado = 0;   /* FIMARQUIVO já foi devolvido? */
int aninhamento = 0;          /* profundidade de ( [ { abertos */
static int chaves_abertas = 0; /* chaves usadas por blocos: permitem FIMDELINHA */
static int ternarios = 0;     /* "?" ainda sem o ":" (issue 7) */

/* pilha das { abertas: 1 = bloco, 0 = hash (issue 9). Serve para o } saber se
 * fecha um bloco (chaves_abertas--) ou um hash */
#define MAX_CHAVES 256
static char pilha_chaves[MAX_CHAVES];
static int  topo_chaves = 0;

#define DEVOLVE(t) do { ultimo = (t); return (t); } while (0)

/* depois do nome que vem após um ponto, volta ao estado anterior (issue 5) */
#define SAI_METODO() do { if (YY_START == METODO) yy_pop_state(); } while (0)

/* ---- strings (issue 2) ---- */

/* pedaço de texto dentro de "..." (escapes já resolvidos) */
#define TEXTO(s) do { yylval.str = strdup(s); DEVOLVE(STRING_MEIO); } while (0)

/* conteúdo de 'texto': tira as aspas e trata só \\ e \' */
static char *texto_aspas_simples(const char *t, int n) {
    char *r = malloc((size_t)n), *w = r;
    for (int i = 1; i < n - 1; i++) {
        if (t[i] == '\\' && (t[i + 1] == '\\' || t[i + 1] == '\'')) i++;
        *w++ = t[i];
    }
    *w = '\0';
    return r;
}

/* ---- números (issue 3) ---- */

/* texto de um inteiro ou decimal sem os sublinhados: 15_000 -> 15000.
 * Inteiro com zero à esquerda é octal em Ruby (010 = 8) e o JS em modo
 * estrito não aceita esse formato; por isso sai em decimal. Devolve NULL
 * se o octal tem dígito 8 ou 9 (erro de sintaxe no Ruby). */
static char *texto_numero(const char *t, int decimal) {
    char *r = malloc(strlen(t) + 1), *w = r;
    for (; *t; t++) if (*t != '_') *w++ = *t;
    *w = '\0';
    if (!decimal && r[0] == '0' && r[1] != '\0') {
        char *fim;
        long v = strtol(r, &fim, 8);
        int valido = (*fim == '\0');    /* ler antes do free: fim aponta para r */
        free(r);
        if (!valido) return NULL;
        char buf[32];
        snprintf(buf, sizeof buf, "%ld", v);
        return strdup(buf);
    }
    return r;
}

/* 1 se o token termina um valor: um "-" logo depois é subtração (issue 5) */
static int termina_valor(int t) {
    switch (t) {
        case NUMERO_INTEIRO: case NUMERO_DECIMAL: case STRING: case STRING_FIM:
        case SIMBOLO: case VERDADEIRO: case FALSO: case NIL:
        case IDENTIFICADOR: case CONSTANTE: case VAR_INSTANCIA: case VAR_GLOBAL:
        case VAR_CLASSE: case SELF: case END: case LISTA_PALAVRAS:
        case FECHA_PAR: case FECHA_COL: case FECHA_CHAVE:
            return 1;
        default:
            return 0;
    }
}

/* "x ? a :b" é ternário no Ruby, e não o símbolo :b: com um "?" aberto, um ":"
 * colado depois de um valor fecha o ternário (issue 7) */
static int dois_pontos_do_ternario(void) {
    if (ternarios == 0 || !termina_valor(ultimo)) return 0;
    ternarios--;
    return 1;
}

/* conteúdo de %w[...] ou %w(...): tira o "%w" e o par de delimitadores (issue 9) */
static char *texto_palavras(const char *t, int n) {
    char *r = malloc((size_t)n);
    memcpy(r, t + 3, (size_t)(n - 4));
    r[n - 4] = '\0';
    return r;
}

/* Depois destes tokens a quebra de linha NÃO termina o comando */
static int continua_linha(int t) {
    switch (t) {
        case VIRGULA: case IGUAL: case MAIS_IGUAL: case MENOS_IGUAL:
        case MAIS: case MENOS: case VEZES: case DIVIDIDO: case RESTO: case ELEVADO:
        case IGUAL_IGUAL: case DIFERENTE: case MAIOR: case MENOR:
        case MAIOR_IGUAL: case MENOR_IGUAL: case E_LOGICO: case OU_LOGICO:
        case NAO_LOGICO: case PONTO: case INSERE: case SETA_HASH:
        case INTERROGACAO: case DOIS_PONTOS:
            return 1;
        default:
            return 0;
    }
}
%}

%option noyywrap nounput noinput noyy_top_state yylineno stack

/* estados: ESTADO_STRING dentro de "...", INTERP dentro de #{ }, METODO depois de "."
 * ESTADO_STRING e INTERP se empilham (yy_push_state / yy_pop_state): uma string pode
 * ter #{ } e, dentro dele, outra string, e assim por diante. */
%x ESTADO_STRING
%x INTERP
%x METODO

/* padrões com nome */
DIGITO      [0-9]
INTEIRO     {DIGITO}+(_{DIGITO}+)*
DECIMAL     {INTEIRO}\.{INTEIRO}([eE][-+]?{DIGITO}+)?
MINUSCULA   [a-z_]
MAIUSCULA   [A-Z]
IDENT_CHAR  [A-Za-z0-9_]
ESPACO      [ \t]

%%

  /* ---- Issue 1: Estrutura executável ----
   * tokens: FIMDELINHA, FIMARQUIVO, ERRO_LEXICO, ABRE_PAR, FECHA_PAR, VIRGULA */

[ \t\r]+       { /* espaços e tabs: ignorados */ }

\\\r?\n        { /* barra no fim da linha: o comando continua na próxima */ }

#[^\n]*        { /* comentário até o fim da linha: ignorado */ }

\n             {
                 /* só vira FIMDELINHA quando termina um comando: ignorada
                  * dentro de ( [ {, no começo do arquivo, em linhas vazias
                  * e depois de operador, vírgula ou = */
                 if (aninhamento > chaves_abertas || ultimo == 0 || ultimo == FIMDELINHA
                     || continua_linha(ultimo)) {
                     /* ignora */
                 } else {
                     DEVOLVE(FIMDELINHA);
                 }
               }

"("            { aninhamento++; DEVOLVE(ABRE_PAR); }
")"            { if (aninhamento > 0) aninhamento--; DEVOLVE(FECHA_PAR); }
<INITIAL,INTERP>"," { DEVOLVE(VIRGULA); }

  /* (issue 13) ; separa comandos na mesma linha: class Erro < StandardError; end.
   * Vale como uma quebra de linha, mas não se repete nem abre o arquivo. */
";"            { if (ultimo != 0 && ultimo != FIMDELINHA) DEVOLVE(FIMDELINHA); }

<INITIAL,METODO><<EOF>> {
                 /* fecha o último comando (se faltou \n) e devolve
                  * FIMARQUIVO uma única vez; depois encerra (0) */
                 if (fim_enviado) yyterminate();
                 if (ultimo != 0 && ultimo != FIMDELINHA) DEVOLVE(FIMDELINHA);
                 fim_enviado = 1;
                 DEVOLVE(FIMARQUIVO);
               }

  /* ---- Issue 2: Strings e saída ----
   * tokens: PUTS, PRINT, P, STRING, STRING_INICIO, INTERP_INICIO,
   *   INTERP_FIM, STRING_MEIO, STRING_FIM */

"puts"         { DEVOLVE(PUTS); }
"print"        { DEVOLVE(PRINT); }
"p"            { DEVOLVE(P); }

  /* 'aspas simples': uma peça só, sem interpolação */
<INITIAL,INTERP>'([^'\\]|\\(.|\n))*' {
                 yylval.str = texto_aspas_simples(yytext, yyleng);
                 DEVOLVE(STRING);
               }

  /* "aspas duplas": STRING_INICIO, pedaços de texto e #{ }, STRING_FIM */
<INITIAL,INTERP>\" { yy_push_state(ESTADO_STRING); DEVOLVE(STRING_INICIO); }

<ESTADO_STRING>\"        { yy_pop_state(); DEVOLVE(STRING_FIM); }
<ESTADO_STRING>"#{"      { yy_push_state(INTERP); DEVOLVE(INTERP_INICIO); }
<ESTADO_STRING>\\n       { TEXTO("\n"); }
<ESTADO_STRING>\\t       { TEXTO("\t"); }
<ESTADO_STRING>\\\\      { TEXTO("\\"); }
<ESTADO_STRING>\\\"      { TEXTO("\""); }
<ESTADO_STRING>\\#       { TEXTO("#"); }
<ESTADO_STRING>\\\r?\n   { /* \ no fim da linha: junta com a próxima */ }
<ESTADO_STRING>\\(.|\n)  { TEXTO(yytext + 1); /* escape desconhecido: só o caractere */ }
<ESTADO_STRING>#         { TEXTO("#"); /* cerquilha que não abre interpolação */ }
<ESTADO_STRING>[^"\\#]+  { TEXTO(yytext); /* texto comum; bytes UTF-8 (>127) entram aqui */ }

  /* dentro de #{ }: espaços e quebras ignorados; } volta para a string */
<INTERP>[ \t\r\n]+ { /* ignorado */ }
<INTERP>"}"       { yy_pop_state(); DEVOLVE(INTERP_FIM); }

<ESTADO_STRING,INTERP><<EOF>> {
                 fprintf(stderr, "erro léxico na linha %d: string não terminada\n", yylineno);
                 BEGIN(INITIAL);
                 yylval.str = strdup("");
                 DEVOLVE(ERRO_LEXICO);
               }

  /* ---- Issue 3: Aritmética ----
   * tokens: NUMERO_INTEIRO, NUMERO_DECIMAL, MAIS, MENOS, VEZES, DIVIDIDO,
   *   RESTO, ELEVADO
   * Valem também dentro de #{ } (estado INTERP). O Flex escolhe o casamento
   * mais longo: 15_000 é um número só e 2**3 vira 2, ELEVADO, 3 (** vence *).
   * O menos NÃO faz parte do número: -5 chega como MENOS, NUMERO_INTEIRO e o
   * menos unário é resolvido na gramática (única exceção: -5.class, issue 5). */

  /* decimal: dígitos dos dois lados do ponto (0.5, 200.0). 5. e .5 não são
   * decimais: 5.times é INTEIRO, PONTO, ... */
<INITIAL,INTERP>{DECIMAL} {
                 yylval.str = texto_numero(yytext, 1);
                 DEVOLVE(NUMERO_DECIMAL);
               }

<INITIAL,INTERP>{INTEIRO} {
                 char *n = texto_numero(yytext, 0);
                 if (!n) {
                     fprintf(stderr, "erro léxico na linha %d: número octal inválido '%s'\n",
                             yylineno, yytext);
                     yylval.str = strdup(yytext);
                     DEVOLVE(ERRO_LEXICO);
                 }
                 yylval.str = n;
                 DEVOLVE(NUMERO_INTEIRO);
               }

<INITIAL,INTERP>"+"    { DEVOLVE(MAIS); }
<INITIAL,INTERP>"-"    { DEVOLVE(MENOS); }
<INITIAL,INTERP>"**"   { DEVOLVE(ELEVADO); }
<INITIAL,INTERP>"*"    { DEVOLVE(VEZES); }
<INITIAL,INTERP>"/"    { DEVOLVE(DIVIDIDO); }
<INITIAL,INTERP>"%"    { DEVOLVE(RESTO); }

  /* parênteses de agrupamento dentro de #{ }: ex. "#{(10 + 5) * 2}" */
<INTERP>"("    { aninhamento++; DEVOLVE(ABRE_PAR); }
<INTERP>")"    { if (aninhamento > 0) aninhamento--; DEVOLVE(FECHA_PAR); }

  /* ---- Issue 4: Variáveis e atribuições ----
   * tokens: IDENTIFICADOR, CONSTANTE, IGUAL, MAIS_IGUAL, MENOS_IGUAL
   * Os operadores ficam aqui. As regras de IDENTIFICADOR e CONSTANTE ficam lá
   * embaixo, logo acima da REGRA FINAL (veja o motivo no comentário de lá).
   * O Flex escolhe o casamento mais longo: += vence + e = sozinhos. */

<INITIAL,INTERP>"+="   { DEVOLVE(MAIS_IGUAL); }
<INITIAL,INTERP>"-="   { DEVOLVE(MENOS_IGUAL); }
<INITIAL,INTERP>"="    { DEVOLVE(IGUAL); }

  /* ---- Issue 5: Tipos e valores ----
   * tokens: VERDADEIRO, FALSO, NIL, SIMBOLO, PONTO */

<INITIAL,INTERP>"true"  { DEVOLVE(VERDADEIRO); }
<INITIAL,INTERP>"false" { DEVOLVE(FALSO); }
<INITIAL,INTERP>"nil"   { DEVOLVE(NIL); }

  /* símbolo: :nome, :@nome, :ligado?, :salvar!  (o texto vai sem o ":") */
<INITIAL,INTERP>":"@?[A-Za-z_]{IDENT_CHAR}*[?!]? {
                 if (dois_pontos_do_ternario()) { yyless(1); DEVOLVE(DOIS_PONTOS); }
                 yylval.str = strdup(yytext + 1);
                 DEVOLVE(SIMBOLO);
               }

  /* o PONTO entra no estado METODO: o nome depois do ponto é sempre
   * IDENTIFICADOR, mesmo se for palavra reservada (valor.class, Fiber.yield).
   * METODO é exclusivo (%x): só valem lá as regras marcadas com <METODO>,
   * então nenhuma palavra reservada (puts, p...) é reconhecida depois do ponto. */
<INITIAL,INTERP>"."     { yy_push_state(METODO); DEVOLVE(PONTO); }

<METODO>[ \t\r\n]+      { /* espaço ou quebra de linha depois do ponto */ }

  /* -5.class é (-5).class no Ruby: colado no número e antes de um método, o
   * menos faz parte do literal. Só quando é unário: depois de um valor (x-5.class)
   * continua sendo subtração. Sem o ponto nada muda: -2 ** 2 continua -4. */
<INITIAL,INTERP>"-"({DECIMAL}|{INTEIRO})/"."[A-Za-z_] {
                 if (termina_valor(ultimo)) {
                     yyless(1);          /* devolve o número para ser lido depois */
                     DEVOLVE(MENOS);
                 }
                 int decimal = strchr(yytext, '.') != NULL;
                 char *n = texto_numero(yytext + 1, decimal);
                 if (!n) {
                     fprintf(stderr, "erro léxico na linha %d: número octal inválido '%s'\n",
                             yylineno, yytext);
                     yylval.str = strdup(yytext);
                     DEVOLVE(ERRO_LEXICO);
                 }
                 yylval.str = malloc(strlen(n) + 2);
                 sprintf(yylval.str, "-%s", n);
                 free(n);
                 DEVOLVE(decimal ? NUMERO_DECIMAL : NUMERO_INTEIRO);
               }

  /* ---- Issue 6: Operadores relacionais e lógicos ----
   * tokens: IGUAL_IGUAL, DIFERENTE, MAIOR, MENOR, MAIOR_IGUAL,
   *   MENOR_IGUAL, E_LOGICO, OU_LOGICO, NAO_LOGICO
   * O Flex escolhe o casamento mais longo: == vence =, != vence !, <= vence <. */

<INITIAL,INTERP>"=="   { DEVOLVE(IGUAL_IGUAL); }
<INITIAL,INTERP>"!="   { DEVOLVE(DIFERENTE); }
<INITIAL,INTERP>">="   { DEVOLVE(MAIOR_IGUAL); }
<INITIAL,INTERP>"<="   { DEVOLVE(MENOR_IGUAL); }
<INITIAL,INTERP>">"    { DEVOLVE(MAIOR); }
<INITIAL,INTERP>"<"    { DEVOLVE(MENOR); }
<INITIAL,INTERP>"&&"   { DEVOLVE(E_LOGICO); }
<INITIAL,INTERP>"||"   { DEVOLVE(OU_LOGICO); }
<INITIAL,INTERP>"!"    { DEVOLVE(NAO_LOGICO); }

  /* em a.size!=0 e :a!=:b o ! é do !=, não do nome. O trecho depois da / só é
   * espiado, mas conta para o casamento mais longo. */
<METODO>{MINUSCULA}{IDENT_CHAR}*/"!=" {
                 SAI_METODO();
                 yylval.str = strdup(yytext);
                 DEVOLVE(IDENTIFICADOR);
               }
<INITIAL,INTERP>":"@?[A-Za-z_]{IDENT_CHAR}*/"!=" {
                 if (dois_pontos_do_ternario()) { yyless(1); DEVOLVE(DOIS_PONTOS); }
                 yylval.str = strdup(yytext + 1);
                 DEVOLVE(SIMBOLO);
               }

  /* ---- Issue 7: Condicionais ----
   * tokens: IF, ELSIF, ELSE, UNLESS, CASE, WHEN, THEN, END, INTERROGACAO,
   *   DOIS_PONTOS */

<INITIAL,INTERP>"if"     { DEVOLVE(IF); }
<INITIAL,INTERP>"elsif"  { DEVOLVE(ELSIF); }
<INITIAL,INTERP>"else"   { DEVOLVE(ELSE); }
<INITIAL,INTERP>"unless" { DEVOLVE(UNLESS); }
<INITIAL,INTERP>"case"   { DEVOLVE(CASE); }
<INITIAL,INTERP>"when"   { DEVOLVE(WHEN); }
<INITIAL,INTERP>"then"   { DEVOLVE(THEN); }
<INITIAL,INTERP>"end" { DEVOLVE(END); }

  /* ternário. O ? de um nome (x.empty?) é lido pelas regras de IDENTIFICADOR,
   * que casam com mais letras, e o : de um símbolo pelas regras de SIMBOLO. */
<INITIAL,INTERP>"?"      { ternarios++; DEVOLVE(INTERROGACAO); }
<INITIAL,INTERP>":"      { if (ternarios > 0) ternarios--; DEVOLVE(DOIS_PONTOS); }

  /* ---- Issue 8: Repetições ----
   * tokens: WHILE, UNTIL, FOR, IN, DO, BREAK, NEXT, REDO, BARRA */
<INITIAL,INTERP>"while"  { DEVOLVE(WHILE); }
<INITIAL,INTERP>"until"  { DEVOLVE(UNTIL); }
<INITIAL,INTERP>"for"    { DEVOLVE(FOR); }
<INITIAL,INTERP>"in"     { DEVOLVE(IN); }
<INITIAL,INTERP>"do"     { DEVOLVE(DO); }
<INITIAL,INTERP>"break"  { DEVOLVE(BREAK); }
<INITIAL,INTERP>"next"   { DEVOLVE(NEXT); }
<INITIAL,INTERP>"redo"   { DEVOLVE(REDO); }
<INITIAL,INTERP>"|"      { DEVOLVE(BARRA); }

  /* (as chaves { } da issue 8 ficam na issue 9, junto com o hash) */

  /* ---- Issue 9: Arrays e hashes ----
   * tokens: ABRE_COL, FECHA_COL, ABRE_CHAVE, FECHA_CHAVE, ROTULO, INSERE,
   *   LISTA_PALAVRAS (e SETA_HASH, adiantado da issue 15, para "a" => 1) */

  /* [ ] contam em aninhamento: a quebra de linha dentro deles não termina o comando */
<INITIAL,INTERP>"["      { aninhamento++; DEVOLVE(ABRE_COL); }
<INITIAL,INTERP>"]"      { if (aninhamento > 0) aninhamento--; DEVOLVE(FECHA_COL); }

  /* { depois de um valor (x.each {, foo() {) ou de -> abre um BLOCO; em qualquer outro
   * lugar (= , ( [ << e começo de comando) abre um HASH. Os dois usam o mesmo
   * token; a gramática sabe qual é pela posição. Só o bloco entra em
   * chaves_abertas: dentro dele a quebra de linha ainda termina o comando, e
   * dentro do hash não (hash multilinha). */
<INITIAL,INTERP>"{" {
                 /* (issue 12) depois de -> (-> { x }) também é bloco, e não hash */
                 int bloco = termina_valor(ultimo) || ultimo == SETA;
                 if (topo_chaves < MAX_CHAVES) pilha_chaves[topo_chaves++] = (char)bloco;
                 aninhamento++;
                 if (bloco) chaves_abertas++;
                 DEVOLVE(ABRE_CHAVE);
               }
<INITIAL,INTERP>"}" {
                 int bloco = topo_chaves > 0 && pilha_chaves[--topo_chaves];
                 if (aninhamento > 0) aninhamento--;
                 if (bloco && chaves_abertas > 0) chaves_abertas--;
                 DEVOLVE(FECHA_CHAVE);
               }

  /* lista << x (o << vence < e <= por ser mais longo) */
<INITIAL,INTERP>"<<"     { DEVOLVE(INSERE); }

  /* "chave" => valor (a regra é da issue 15, adiantada: o => vence o = e o >) */
<INITIAL,INTERP>"=>"     { DEVOLVE(SETA_HASH); }

  /* rótulo de hash e de argumento nomeado: "nome:" colado no nome e NÃO seguido de
   * outro ":" (Foo::Bar não é rótulo). Vale também para "produto:," (sem valor).
   * Vence as palavras reservadas por ser mais longo (if: 1). O texto vai sem o ":".
   * Num ternário escreva espaço antes do ":" (a ? b : c), senão b: vira rótulo. */
<INITIAL,INTERP>[A-Za-z_]{IDENT_CHAR}*[?!]?":"/[^:] {
                 yylval.str = strdup(yytext);
                 yylval.str[yyleng - 1] = '\0';
                 DEVOLVE(ROTULO);
               }

  /* %w[a b c] e %w(a b c): lista de palavras. Depois de um valor o % é resto
   * (x %w[1]): devolve o % e lê o resto de novo. O texto vai sem %w e sem os
   * delimitadores; a gramática separa as palavras. */
<INITIAL,INTERP>"%w"(\[[^\]]*\]|\([^)]*\)) {
                 if (termina_valor(ultimo)) { yyless(1); DEVOLVE(RESTO); }
                 yylval.str = texto_palavras(yytext, yyleng);
                 DEVOLVE(LISTA_PALAVRAS);
               }

  /* ---- Issue 10: Ranges e iteração ----
   * tokens: PONTO_PONTO, TRES_PONTOS */

  /* (adiantado pela issue 7, para "when 1..5") */
<INITIAL,INTERP>".."     { DEVOLVE(PONTO_PONTO); }
<INITIAL,INTERP>"..."    { DEVOLVE(TRES_PONTOS); }

  /* ---- Issue 11: Métodos e parâmetros ----
   * tokens: DEF, RETURN */

  /* depois do def entra no estado METODO (como depois de um ponto): o nome do
   * método é sempre IDENTIFICADOR e pode terminar em ? ou ! (def par?(n)).
   * O estado termina sozinho quando o nome é lido (SAI_METODO). */
<INITIAL,INTERP>"def"     { yy_push_state(METODO); DEVOLVE(DEF); }
<INITIAL,INTERP>"return"  { DEVOLVE(RETURN); }

  /* chamada em cadeia que continua na linha de baixo:
   *     lista
   *       .map { ... }
   * Uma quebra de linha seguida de espaços (ou linhas em branco) e de um .nome
   * não termina o comando. O .. de um intervalo não conta (depois do ponto tem
   * que vir uma letra). */
\n/([ \t\r\n]|#[^\n]*)*\.[A-Za-z_]   { /* o comando continua na próxima linha */ }

  /* ---- Issue 12: Blocos, lambdas e procs ----
   * tokens: SETA, E_COMERCIAL, YIELD, REQUIRE */

  /* ->(x) { ... }: o -> vence o - por ser mais longo (e o -= nunca casa aqui) */
<INITIAL,INTERP>"->"     { DEVOLVE(SETA); }

  /* &:strip, &bloco, &method(:pagar). O && (issue 6) vence por ser mais longo,
   * então o & sozinho só chega aqui antes de um argumento: map(&:strip) */
<INITIAL,INTERP>"&"      { DEVOLVE(E_COMERCIAL); }

  /* yield e require são palavras reservadas. Depois de um ponto (Fiber.yield) o
   * estado METODO não enxerga estas regras e o nome sai como IDENTIFICADOR. Num
   * nome mais longo (yielded) o casamento mais longo da regra de IDENTIFICADOR vence. */
<INITIAL,INTERP>"yield"   { DEVOLVE(YIELD); }
<INITIAL,INTERP>"require" { DEVOLVE(REQUIRE); }

  /* ---- Issue 13: Classes e objetos ----
   * tokens: CLASS, SELF, VAR_INSTANCIA
   * Depois de um ponto (obj.class, obj.self) o estado METODO não enxerga estas
   * regras, e o nome sai como IDENTIFICADOR. */

<INITIAL,INTERP>"class"  { DEVOLVE(CLASS); }
<INITIAL,INTERP>"self"   { DEVOLVE(SELF); }

  /* def self.criar: o def entra no estado METODO e o self vira SELF só quando vem
   * um ponto logo depois (def self.x); o ponto é lido a seguir, como em obj.x */
<METODO>"self"/"."       { SAI_METODO(); DEVOLVE(SELF); }

  /* @nome: o texto vai COM o @ (gerar_atribuicao usa o @ para saber que é uma
   * variável de instância). :@nome, como símbolo, é lido pela regra de SIMBOLO. */
<INITIAL,INTERP>"@"[A-Za-z_]{IDENT_CHAR}* {
                 yylval.str = strdup(yytext);
                 DEVOLVE(VAR_INSTANCIA);
               }

  /* ---- Issue 15: Tratamento de exceções ----
   * Palavras reservadas para tratamento de exceções. */

<INITIAL,INTERP>"begin"  { DEVOLVE(BEGIN_BLOCO); }
<INITIAL,INTERP>"rescue" { DEVOLVE(RESCUE); }
<INITIAL,INTERP>"ensure" { DEVOLVE(ENSURE); }
<INITIAL,INTERP>"raise"  { DEVOLVE(RAISE); }

  /* ---- Issue 16: Exceções personalizadas ----
   * tokens: SUPER
   * Palavra reservada como yield. Depois de um ponto (obj.super) o estado METODO
   * não enxerga esta regra e o nome sai como IDENTIFICADOR; num nome mais longo
   * (superclasse) o casamento mais longo da regra de IDENTIFICADOR vence. */
<INITIAL,INTERP>"super"  { DEVOLVE(SUPER); }

  /* ---- Issue 18: Fibers ----
   * tokens: FIBER_YIELD
   * "Fiber.yield" vira um token só (o yield depois do ponto não é o YIELD do bloco).
   * O que vem depois não pode ser letra, dígito, _ ? ou ! (Fiber.yielded é outro nome).
   * Fiber.new e fiber.resume não precisam de token: são chamadas de método comuns. */
<INITIAL,INTERP>"Fiber"[ \t]*"."[ \t]*"yield"/[^A-Za-z0-9_?!] { DEVOLVE(FIBER_YIELD); }

  /* ---- Issue 19: Threads ----
   * tokens: DOIS_PONTOS_DUPLO
   * :: (Process::CLOCK_MONOTONIC, Conta::LIMITE). Vence o : de uma letra por ser mais
   * longo; o símbolo (:nome) não casa aqui porque depois do primeiro : vem outro :. */
<INITIAL,INTERP>"::"  { DEVOLVE(DOIS_PONTOS_DUPLO); }

  /* ---- Issue 23: Referências e escopos ----
   * tokens: VAR_GLOBAL, VAR_CLASSE
   * $nome e @@nome: o texto vai COM o prefixo ($ ou @@), que gerar_atribuicao e
   * gerar_global/gerar_var_classe usam para saber de qual tipo é. O @ simples
   * (VAR_INSTANCIA) exige uma letra depois, então não confunde com @@. */
<INITIAL,INTERP>"$"[A-Za-z_]{IDENT_CHAR}* {
                 yylval.str = strdup(yytext);
                 DEVOLVE(VAR_GLOBAL);
               }
<INITIAL,INTERP>"@@"[A-Za-z_]{IDENT_CHAR}* {
                 yylval.str = strdup(yytext);
                 DEVOLVE(VAR_CLASSE);
               }

  /* ---- Issue 4: IDENTIFICADOR e CONSTANTE ----
   * Ficam aqui embaixo DE PROPÓSITO. Palavras reservadas (if, def, end, true...)
   * também casam com o padrão de identificador, e num empate de tamanho o Flex
   * usa a regra que aparece primeiro. Como as regras das issues 5 a 23 ficam
   * ACIMA deste ponto, elas vencem o empate e só o que não for palavra reservada
   * chega aqui. Não mova estas regras para cima.
   *
   * IDENTIFICADOR: começa com minúscula ou _ (nomes de variáveis e métodos).
   * CONSTANTE:     começa com maiúscula (PI, Pessoa, StandardError).
   * empty? e block_given? são IDENTIFICADOR: o ? faz parte do nome. São regras
   * próprias (e não um ? genérico) para não atrapalhar o ternário da issue 7.
   * Depois de um ponto (estado METODO) não há ternário possível, então ali
   * qualquer nome pode terminar em ? ou ! (lista.include?(x), lista.sort!). */


  /* Issue 14: operadores usados como nomes de métodos */
<METODO>"+" {
    SAI_METODO();
    DEVOLVE(MAIS);
}

<METODO>"-" {
    SAI_METODO();
    DEVOLVE(MENOS);
}

<METODO>"==" {
    SAI_METODO();
    DEVOLVE(IGUAL_IGUAL);
}


<METODO>{MINUSCULA}{IDENT_CHAR}*[?!]   { SAI_METODO(); yylval.str = strdup(yytext); DEVOLVE(IDENTIFICADOR); }

  /* (issue 11) par?(4) e salvar!(x): o ? ou ! colado no nome faz parte dele, como
   * no Ruby. Não vale se vier um = depois, para a.size!=0 continuar sendo !=.
   * Num ternário escreva espaço antes do ? (x ? a : b). */
<INITIAL,INTERP>{MINUSCULA}{IDENT_CHAR}*[?!]/[^=] {
                 yylval.str = strdup(yytext);
                 DEVOLVE(IDENTIFICADOR);
               }
<INITIAL,INTERP,METODO>"empty?"        { SAI_METODO(); yylval.str = strdup(yytext); DEVOLVE(IDENTIFICADOR); }
<INITIAL,INTERP,METODO>"block_given?"  { SAI_METODO(); yylval.str = strdup(yytext); DEVOLVE(IDENTIFICADOR); }

<INITIAL,INTERP,METODO>{MINUSCULA}{IDENT_CHAR}* {
                 SAI_METODO();
                 yylval.str = strdup(yytext);
                 DEVOLVE(IDENTIFICADOR);
               }

<INITIAL,INTERP,METODO>{MAIUSCULA}{IDENT_CHAR}* {
                 SAI_METODO();
                 yylval.str = strdup(yytext);
                 DEVOLVE(CONSTANTE);
               }

  /* ---- REGRA FINAL (issue 1): deixe SEMPRE por último ----
   * Num empate de tamanho o Flex usa a regra que aparece primeiro; se esta
   * viesse antes, venceria os tokens de um caractere (+, -, *, ...). */

<INITIAL,METODO,INTERP>. {
                 fprintf(stderr, "erro léxico na linha %d: caractere inesperado '%s'\n",
                         yylineno, yytext);
                 yylval.str = strdup(yytext);
                 DEVOLVE(ERRO_LEXICO);
               }

%%

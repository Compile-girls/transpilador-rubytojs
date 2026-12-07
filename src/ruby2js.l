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

#define DEVOLVE(t) do { ultimo = (t); return (t); } while (0)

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

/* Depois destes tokens a quebra de linha NÃO termina o comando */
static int continua_linha(int t) {
    switch (t) {
        case VIRGULA: case IGUAL: case MAIS_IGUAL: case MENOS_IGUAL:
        case MAIS: case MENOS: case VEZES: case DIVIDIDO: case RESTO: case ELEVADO:
        case IGUAL_IGUAL: case DIFERENTE: case MAIOR: case MENOR:
        case MAIOR_IGUAL: case MENOR_IGUAL: case E_LOGICO: case OU_LOGICO:
        case PONTO: case INSERE: case SETA_HASH:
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
%s METODO

/* padrões com nome */
DIGITO      [0-9]
INTEIRO     {DIGITO}+(_{DIGITO}+)*
DECIMAL     {INTEIRO}\.{INTEIRO}([eE][-+]?{DIGITO}+)?
MINUSCULA   [a-z_]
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
                 if (aninhamento > 0 || ultimo == 0 || ultimo == FIMDELINHA
                     || continua_linha(ultimo)) {
                     /* ignora */
                 } else {
                     DEVOLVE(FIMDELINHA);
                 }
               }

"("            { aninhamento++; DEVOLVE(ABRE_PAR); }
")"            { if (aninhamento > 0) aninhamento--; DEVOLVE(FECHA_PAR); }
","            { DEVOLVE(VIRGULA); }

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
   *   RESTO, ELEVADO */

  /* ---- Issue 4: Variáveis e atribuições ----
   * tokens: IDENTIFICADOR, CONSTANTE, IGUAL, MAIS_IGUAL, MENOS_IGUAL */

  /* ---- Issue 5: Tipos e valores ----
   * tokens: VERDADEIRO, FALSO, NIL, SIMBOLO, PONTO */

  /* ---- Issue 6: Operadores relacionais e lógicos ----
   * tokens: IGUAL_IGUAL, DIFERENTE, MAIOR, MENOR, MAIOR_IGUAL,
   *   MENOR_IGUAL, E_LOGICO, OU_LOGICO, NAO_LOGICO */

  /* ---- Issue 7: Condicionais ----
   * tokens: IF, ELSIF, ELSE, UNLESS, CASE, WHEN, THEN, END, INTERROGACAO,
   *   DOIS_PONTOS */

  /* ---- Issue 8: Repetições ----
   * tokens: WHILE, UNTIL, FOR, IN, DO, BREAK, NEXT, REDO, BARRA */

  /* ---- Issue 9: Arrays e hashes ----
   * tokens: ABRE_COL, FECHA_COL, ABRE_CHAVE, FECHA_CHAVE, ROTULO, INSERE,
   *   LISTA_PALAVRAS */

  /* ---- Issue 10: Ranges e iteração ----
   * tokens: PONTO_PONTO, TRES_PONTOS */

  /* ---- Issue 11: Métodos e parâmetros ----
   * tokens: DEF, RETURN */

  /* ---- Issue 12: Blocos, lambdas e procs ----
   * tokens: SETA, E_COMERCIAL, YIELD, REQUIRE */

  /* ---- Issue 13: Classes e objetos ----
   * tokens: CLASS, SELF, VAR_INSTANCIA */

  /* ---- Issue 15: Tratamento de exceções ----
   * tokens: BEGIN_BLOCO, RESCUE, ENSURE, RAISE, SETA_HASH */

  /* ---- Issue 16: Exceções personalizadas ----
   * tokens: SUPER */

  /* ---- Issue 19: Threads ----
   * tokens: DOIS_PONTOS_DUPLO */

  /* ---- Issue 23: Referências e escopos ----
   * tokens: VAR_GLOBAL, VAR_CLASSE */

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

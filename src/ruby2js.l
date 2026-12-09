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

/* depois do nome que vem após um ponto, volta ao estado anterior (issue 13) */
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

/* ---- chaves { } (issue 9) ----
 * O mesmo { abre um hash ou um bloco; o token é ABRE_CHAVE nos dois casos
 * (a gramática sabe pela posição). O léxico só precisa saber qual é para
 * tratar a quebra de linha:
 *   hash  { a: 1,\n b: 2 }   a quebra é ignorada (como dentro de ( e [ )
 *   bloco { |x| puts x }     a quebra separa comandos, e antes do } sai um
 *                            FIMDELINHA para fechar o último comando
 * É hash quando vem depois de = , ( [ << => rótulo | ou no começo do comando;
 * depois de chamada ou ) é bloco. Uma pilha guarda o tipo de cada { aberto. */
#define MAX_CHAVES 256
static char tipos_chave[MAX_CHAVES];   /* 'h' = hash, 'b' = bloco */
static int n_chaves = 0;

static int chave_abre_hash(int t) {
    switch (t) {
        case 0: case FIMDELINHA: case IGUAL: case MAIS_IGUAL: case MENOS_IGUAL:
        case VIRGULA: case ABRE_PAR: case ABRE_COL: case ABRE_CHAVE: case INSERE:
        case SETA_HASH: case ROTULO: case BARRA:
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

  /* ; separa comandos na mesma linha: class Erro < StandardError; end */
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
   * menos unário é resolvido na gramática. */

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

  /* (adiantado pela issue 13) o PONTO entra no estado METODO: o nome depois
   * do ponto é sempre IDENTIFICADOR, mesmo se for palavra reservada
   * (obj.class). As regras de IDENTIFICADOR e CONSTANTE saem do estado. */
<INITIAL,INTERP>"."   { yy_push_state(METODO); DEVOLVE(PONTO); }

  /* (adiantado pela issue 13, para attr_reader :a, :b) :nome -> SIMBOLO "nome" */
<INITIAL,INTERP>":"[A-Za-z_]{IDENT_CHAR}*[?!]? {
                 yylval.str = strdup(yytext + 1);
                 DEVOLVE(SIMBOLO);
               }

  /* ---- Issue 6: Operadores relacionais e lógicos ----
   * tokens: IGUAL_IGUAL, DIFERENTE, MAIOR, MENOR, MAIOR_IGUAL,
   *   MENOR_IGUAL, E_LOGICO, OU_LOGICO, NAO_LOGICO */

  /* (adiantado pela issue 13, para class X < Y) */
<INITIAL,INTERP>"<"   { DEVOLVE(MENOR); }

  /* ---- Issue 7: Condicionais ----
   * tokens: IF, ELSIF, ELSE, UNLESS, CASE, WHEN, THEN, END, INTERROGACAO,
   *   DOIS_PONTOS */

  /* (adiantado pela issue 13, para fechar class e def) */
<INITIAL,INTERP>"end" { DEVOLVE(END); }

  /* ---- Issue 8: Repetições ----
   * tokens: WHILE, UNTIL, FOR, IN, DO, BREAK, NEXT, REDO, BARRA */

  /* (adiantado pela issue 9, para ["a", "b"].each do |x| ... end) */
<INITIAL>"do"  { DEVOLVE(DO); }
<INITIAL>"|"   { DEVOLVE(BARRA); }

  /* ---- Issue 9: Arrays e hashes ----
   * tokens: ABRE_COL, FECHA_COL, ABRE_CHAVE, FECHA_CHAVE, ROTULO, INSERE,
   *   LISTA_PALAVRAS
   * Dentro de [ ] e de um hash a quebra de linha é ignorada (aninhamento). */

<INITIAL,INTERP>"["  { aninhamento++; DEVOLVE(ABRE_COL); }
<INITIAL,INTERP>"]"  { if (aninhamento > 0) aninhamento--; DEVOLVE(FECHA_COL); }

  /* { e }: hash ou bloco (veja chave_abre_hash lá em cima). Só fora de #{ }:
   * dentro da interpolação o } fecha a interpolação (issue 2). */
<INITIAL>"{"   {
                 if (n_chaves >= MAX_CHAVES) {
                     fprintf(stderr, "erro léxico na linha %d: chaves aninhadas demais\n", yylineno);
                     exit(1);
                 }
                 char tipo = chave_abre_hash(ultimo) ? 'h' : 'b';
                 tipos_chave[n_chaves++] = tipo;
                 if (tipo == 'h') aninhamento++;
                 DEVOLVE(ABRE_CHAVE);
               }
<INITIAL>"}"   {
                 char tipo = n_chaves > 0 ? tipos_chave[--n_chaves] : 'h';
                 if (tipo == 'b') {
                     /* fecha o último comando do bloco: { |x| puts x } */
                     if (ultimo != FIMDELINHA && ultimo != ABRE_CHAVE && ultimo != BARRA) {
                         n_chaves++;        /* o } volta a ser lido depois */
                         yyless(0);
                         DEVOLVE(FIMDELINHA);
                     }
                 } else if (aninhamento > 0) {
                     aninhamento--;
                 }
                 DEVOLVE(FECHA_CHAVE);
               }

  /* << (o Flex prefere o casamento mais longo: << vence <) */
<INITIAL,INTERP>"<<" { DEVOLVE(INSERE); }

  /* rótulo de hash ou de argumento nomeado: nome: -> ROTULO "nome".
   * O : não pode ser seguido de outro : (A::B é da issue 19).
   * Sem valor (produto:,) a gramática usa a variável de mesmo nome. */
<INITIAL>[A-Za-z_]{IDENT_CHAR}*[?!]?":"/[^:] {
                 yylval.str = strndup(yytext, (size_t)yyleng - 1);
                 DEVOLVE(ROTULO);
               }

  /* %w[a b c] ou %w(a b c): o texto entre os delimitadores vai inteiro e a
   * gramática separa as palavras */
<INITIAL>"%w["[^\]]*"]" |
<INITIAL>"%w("[^)]*")"  {
                 yylval.str = strndup(yytext + 3, (size_t)yyleng - 4);
                 DEVOLVE(LISTA_PALAVRAS);
               }

  /* ---- Issue 10: Ranges e iteração ----
   * tokens: PONTO_PONTO, TRES_PONTOS */

  /* ---- Issue 11: Métodos e parâmetros ----
   * tokens: DEF, RETURN */

  /* (adiantado pela issue 13, para os métodos das classes) */
<INITIAL,INTERP>"def" { DEVOLVE(DEF); }

  /* ---- Issue 12: Blocos, lambdas e procs ----
   * tokens: SETA, E_COMERCIAL, YIELD, REQUIRE */

  /* ---- Issue 13: Classes e objetos ----
   * tokens: CLASS, SELF, VAR_INSTANCIA
   * As palavras reservadas não valem no estado METODO: obj.class é IDENTIFICADOR. */

<INITIAL,INTERP>"class" { DEVOLVE(CLASS); }
<INITIAL,INTERP>"self"  { DEVOLVE(SELF); }

  /* @nome: o texto vai com o @ (gerar_atribuicao usa o @ para saber que é
   * variável de instância) */
<INITIAL,INTERP>"@"[A-Za-z_]{IDENT_CHAR}* {
                 yylval.str = strdup(yytext);
                 DEVOLVE(VAR_INSTANCIA);
               }

  /* ---- Issue 15: Tratamento de exceções ----
   * tokens: BEGIN_BLOCO, RESCUE, ENSURE, RAISE, SETA_HASH */

  /* (adiantado pela issue 9, para { "chave" => valor }) */
<INITIAL,INTERP>"=>" { DEVOLVE(SETA_HASH); }

  /* ---- Issue 16: Exceções personalizadas ----
   * tokens: SUPER */

  /* ---- Issue 19: Threads ----
   * tokens: DOIS_PONTOS_DUPLO */

  /* ---- Issue 23: Referências e escopos ----
   * tokens: VAR_GLOBAL, VAR_CLASSE */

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

<METODO>{MINUSCULA}{IDENT_CHAR}*[?!] { SAI_METODO(); yylval.str = strdup(yytext); DEVOLVE(IDENTIFICADOR); }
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

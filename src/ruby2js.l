/* ======================================================================
 * ruby2js.l — analisador léxico Flex do transpilador Ruby -> JavaScript
 *
 * COMO USAR ESTE ARQUIVO
 *   - Cada issue tem um bloco na seção de regras (depois do segundo %%)
 *     com seus tokens e os casos léxicos a cobrir. Marque [ ] como [x].
 *   - Os 88 tokens vêm do ruby2js.y (ruby2js.tab.h gerado pelo Bison).
 *   - Métodos (join, map, upcase...) NÃO são tokens: devolva
 *     IDENTIFICADOR e deixe o gerador decidir pelo nome.
 *   - REGRA GERAL (topo do MAPA.md): cada token aceita todas as formas
 *     válidas, não só as dos exemplos.
 *
 * ESTADO DO ESQUELETO: não validado com o Flex. Ainda não há regras de
 * reconhecimento; a primeira (issue 1) deve incluir a regra final que
 * devolve ERRO_LEXICO para qualquer caractere desconhecido.
 * ====================================================================== */

%{
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "ruby2js.tab.h"   /* tokens e yylval (gerado por: bison -d ruby2js.y) */
%}

%option noyywrap nounput noinput yylineno

/* ---------------------------------------------------------------------
 * ESTADOS (start conditions)
 *   STRING   dentro de "...": texto, escapes e #{ (issue 2)
 *   INTERP   dentro de #{ ... }: lê expressões normais até } (issue 2)
 *   METODO   logo depois de PONTO: palavra reservada vira IDENTIFICADOR
 *            (valor.class, Fiber.yield) (issue 5)
 * --------------------------------------------------------------------- */
%x STRING
%x INTERP
%s METODO

/* ---------------------------------------------------------------------
 * PADRÕES COM NOME (reaproveitados pelas regras)
 * --------------------------------------------------------------------- */
DIGITO      [0-9]
INTEIRO     {DIGITO}+(_{DIGITO}+)*
DECIMAL     {INTEIRO}\.{INTEIRO}([eE][-+]?{DIGITO}+)?
MINUSCULA   [a-z_]
IDENT_CHAR  [A-Za-z0-9_]
ESPACO      [ \t]

%%

  /* ====================================================================
   * REGRAS — escreva as regras de cada issue no bloco dela.
   * Ordem importa: palavras reservadas antes de IDENTIFICADOR, operadores
   * longos (**, ==, <=, ..., ::) antes dos curtos.
   * ==================================================================== */

  /* ======================================================================
   * DIA 1 · ISSUE 1 · Aretuza · Estrutura executável
   * Tokens: FIMDELINHA, FIMARQUIVO, ERRO_LEXICO, ABRE_PAR, FECHA_PAR,
   *   VIRGULA
   *
   * Léxico a cobrir:
   *   [ ] comentário # vai até o fim da linha; espaços e tabs ignorados
   *   [ ] FIMDELINHA só quando a linha termina um comando (ignore a quebra
   *       dentro de ( [ { e depois de operador, vírgula ou =)
   *   [ ] última regra: qualquer outro caractere devolve ERRO_LEXICO
   *
   * Tokens (marque quando devolvidos pelo Flex):
   *   [ ] FIMDELINHA
   *   [ ] FIMARQUIVO
   *   [ ] ERRO_LEXICO
   *   [ ] ABRE_PAR
   *   [ ] FECHA_PAR
   *   [ ] VIRGULA
   * ====================================================================== */

  /* ======================================================================
   * DIA 1 · ISSUE 2 · Ana · Strings e saída
   * Tokens: PUTS, PRINT, P, STRING, STRING_INICIO, INTERP_INICIO,
   *   INTERP_FIM, STRING_MEIO, STRING_FIM
   *
   * Léxico a cobrir:
   *   [ ] "..." abre o estado STRING; 'aspas simples' não interpolam
   *   [ ] dentro de STRING: \n \t \\ \" \#, ## antes de #{ e \ no fim da
   *       linha (junta duas linhas)
   *   [ ] #{ abre INTERP_INICIO, } devolve INTERP_FIM; aspas dentro de #{ }
   *       valem
   *   [ ] UTF-8: bytes acima de 127 fazem parte do texto
   *
   * Tokens (marque quando devolvidos pelo Flex):
   *   [ ] PUTS
   *   [ ] PRINT
   *   [ ] P
   *   [ ] STRING
   *   [ ] STRING_INICIO
   *   [ ] INTERP_INICIO
   *   [ ] INTERP_FIM
   *   [ ] STRING_MEIO
   *   [ ] STRING_FIM
   * ====================================================================== */

  /* ======================================================================
   * DIA 1 · ISSUE 3 · Clara · Aritmética
   * Tokens: NUMERO_INTEIRO, NUMERO_DECIMAL, MAIS, MENOS, VEZES, DIVIDIDO,
   *   RESTO, ELEVADO
   *
   * Léxico a cobrir:
   *   [ ] 15_000 (inteiro com sublinhado) e 2**3 sem espaços
   *   [ ] decimal exige dígitos dos dois lados do ponto (0.5, 200.0)
   *
   * Tokens (marque quando devolvidos pelo Flex):
   *   [ ] NUMERO_INTEIRO
   *   [ ] NUMERO_DECIMAL
   *   [ ] MAIS
   *   [ ] MENOS
   *   [ ] VEZES
   *   [ ] DIVIDIDO
   *   [ ] RESTO
   *   [ ] ELEVADO
   * ====================================================================== */

  /* ======================================================================
   * DIA 1 · ISSUE 4 · Sthefanny · Variáveis e atribuições
   * Tokens: IDENTIFICADOR, CONSTANTE, IGUAL, MAIS_IGUAL, MENOS_IGUAL
   *
   * Léxico a cobrir:
   *   [ ] empty? e block_given? são IDENTIFICADOR (terminam em ? ou !)
   *   [ ] CONSTANTE começa com maiúscula; IDENTIFICADOR com minúscula ou _
   *
   * Tokens (marque quando devolvidos pelo Flex):
   *   [ ] IDENTIFICADOR
   *   [ ] CONSTANTE
   *   [ ] IGUAL
   *   [ ] MAIS_IGUAL
   *   [ ] MENOS_IGUAL
   * ====================================================================== */

  /* ======================================================================
   * DIA 2 · ISSUE 5 · Ana · Tipos e valores
   * Tokens: VERDADEIRO, FALSO, NIL, SIMBOLO, PONTO
   *
   * Léxico a cobrir:
   *   [ ] :@processador é SIMBOLO; símbolos com _, ? e !
   *   [ ] estado METODO depois de PONTO: valor.class e Fiber.yield saem como
   *       IDENTIFICADOR
   *
   * Tokens (marque quando devolvidos pelo Flex):
   *   [ ] VERDADEIRO
   *   [ ] FALSO
   *   [ ] NIL
   *   [ ] SIMBOLO
   *   [ ] PONTO
   * ====================================================================== */

  /* ======================================================================
   * DIA 2 · ISSUE 6 · Clara · Operadores relacionais e lógicos
   * Tokens: IGUAL_IGUAL, DIFERENTE, MAIOR, MENOR, MAIOR_IGUAL, MENOR_IGUAL,
   *   E_LOGICO, OU_LOGICO, NAO_LOGICO
   *
   * Tokens (marque quando devolvidos pelo Flex):
   *   [ ] IGUAL_IGUAL
   *   [ ] DIFERENTE
   *   [ ] MAIOR
   *   [ ] MENOR
   *   [ ] MAIOR_IGUAL
   *   [ ] MENOR_IGUAL
   *   [ ] E_LOGICO
   *   [ ] OU_LOGICO
   *   [ ] NAO_LOGICO
   * ====================================================================== */

  /* ======================================================================
   * DIA 2 · ISSUE 7 · Sthefanny · Condicionais
   * Tokens: IF, ELSIF, ELSE, UNLESS, CASE, WHEN, THEN, END, INTERROGACAO,
   *   DOIS_PONTOS
   *
   * Léxico a cobrir:
   *   [ ] INTERROGACAO e DOIS_PONTOS do ternário não podem se confundir com
   *       ? de nome e : de símbolo
   *
   * Tokens (marque quando devolvidos pelo Flex):
   *   [ ] IF
   *   [ ] ELSIF
   *   [ ] ELSE
   *   [ ] UNLESS
   *   [ ] CASE
   *   [ ] WHEN
   *   [ ] THEN
   *   [ ] END
   *   [ ] INTERROGACAO
   *   [ ] DOIS_PONTOS
   * ====================================================================== */

  /* ======================================================================
   * DIA 2 · ISSUE 8 · Aretuza · Repetições
   * Tokens: WHILE, UNTIL, FOR, IN, DO, BREAK, NEXT, REDO, BARRA
   *
   * Tokens (marque quando devolvidos pelo Flex):
   *   [ ] WHILE
   *   [ ] UNTIL
   *   [ ] FOR
   *   [ ] IN
   *   [ ] DO
   *   [ ] BREAK
   *   [ ] NEXT
   *   [ ] REDO
   *   [ ] BARRA
   * ====================================================================== */

  /* ======================================================================
   * DIA 3 · ISSUE 9 · Ana · Arrays e hashes
   * Tokens: ABRE_COL, FECHA_COL, ABRE_CHAVE, FECHA_CHAVE, ROTULO, INSERE,
   *   LISTA_PALAVRAS
   *
   * Léxico a cobrir:
   *   [ ] produto:, (rótulo sem valor) e rótulo antes de valor em hash e em
   *       argumento nomeado
   *   [ ] %w[a b c] vira LISTA_PALAVRAS; << vira INSERE
   *   [ ] { depois de = , ( [ << é hash; depois de chamada ou ) é bloco
   *       (ponto 8 das decisões; combinar com Aretuza)
   *
   * Tokens (marque quando devolvidos pelo Flex):
   *   [ ] ABRE_COL
   *   [ ] FECHA_COL
   *   [ ] ABRE_CHAVE
   *   [ ] FECHA_CHAVE
   *   [ ] ROTULO
   *   [ ] INSERE
   *   [ ] LISTA_PALAVRAS
   * ====================================================================== */

  /* ======================================================================
   * DIA 3 · ISSUE 10 · Clara · Ranges e iteração
   * Tokens: PONTO_PONTO, TRES_PONTOS
   *
   * Léxico a cobrir:
   *   [ ] .. e ... antes de PONTO; 1..5 não pode ler 1. como decimal
   *
   * Tokens (marque quando devolvidos pelo Flex):
   *   [ ] PONTO_PONTO
   *   [ ] TRES_PONTOS
   * ====================================================================== */

  /* ======================================================================
   * DIA 3 · ISSUE 11 · Sthefanny · Métodos e parâmetros
   * Tokens: DEF, RETURN
   *
   * Tokens (marque quando devolvidos pelo Flex):
   *   [ ] DEF
   *   [ ] RETURN
   * ====================================================================== */

  /* ======================================================================
   * DIA 3 · ISSUE 12 · Aretuza · Blocos, lambdas e procs
   * Tokens: SETA, E_COMERCIAL, YIELD, REQUIRE
   *
   * Tokens (marque quando devolvidos pelo Flex):
   *   [ ] SETA
   *   [ ] E_COMERCIAL
   *   [ ] YIELD
   *   [ ] REQUIRE
   * ====================================================================== */

  /* ======================================================================
   * DIA 4 · ISSUE 13 · Ana · Classes e objetos
   * Tokens: CLASS, SELF, VAR_INSTANCIA
   *
   * Tokens (marque quando devolvidos pelo Flex):
   *   [ ] CLASS
   *   [ ] SELF
   *   [ ] VAR_INSTANCIA
   * ====================================================================== */

  /* ======================================================================
   * DIA 4 · ISSUE 14 · Clara · Herança e sobrecarga
   * Tokens: nenhum novo
   * ====================================================================== */

  /* ======================================================================
   * DIA 4 · ISSUE 15 · Sthefanny · Tratamento de exceções
   * Tokens: BEGIN_BLOCO, RESCUE, ENSURE, RAISE, SETA_HASH
   *
   * Léxico a cobrir:
   *   [ ] => vira SETA_HASH (rescue Classe => e)
   *
   * Tokens (marque quando devolvidos pelo Flex):
   *   [ ] BEGIN_BLOCO
   *   [ ] RESCUE
   *   [ ] ENSURE
   *   [ ] RAISE
   *   [ ] SETA_HASH
   * ====================================================================== */

  /* ======================================================================
   * DIA 4 · ISSUE 16 · Aretuza · Exceções personalizadas
   * Tokens: SUPER
   *
   * Tokens (marque quando devolvidos pelo Flex):
   *   [ ] SUPER
   * ====================================================================== */

  /* ======================================================================
   * DIA 5 · ISSUE 17 · Ana · Eventos e callbacks
   * Tokens: nenhum novo
   * ====================================================================== */

  /* ======================================================================
   * DIA 5 · ISSUE 18 · Clara · Fibers
   * Tokens: nenhum novo
   * ====================================================================== */

  /* ======================================================================
   * DIA 5 · ISSUE 19 · Sthefanny · Threads
   * Tokens: DOIS_PONTOS_DUPLO
   *
   * Léxico a cobrir:
   *   [ ] :: vira DOIS_PONTOS_DUPLO (Process::CLOCK_MONOTONIC)
   *
   * Tokens (marque quando devolvidos pelo Flex):
   *   [ ] DOIS_PONTOS_DUPLO
   * ====================================================================== */

  /* ======================================================================
   * DIA 5 · ISSUE 20 · Aretuza · Mutex
   * Tokens: nenhum novo
   * ====================================================================== */

  /* ======================================================================
   * DIA 6 · ISSUE 21 · Ana · Async
   * Tokens: nenhum novo
   * ====================================================================== */

  /* ======================================================================
   * DIA 6 · ISSUE 22 · Clara · Ractors
   * Tokens: nenhum novo
   * ====================================================================== */

  /* ======================================================================
   * DIA 6 · ISSUE 23 · Sthefanny · Referências e escopos
   * Tokens: VAR_GLOBAL, VAR_CLASSE
   *
   * Tokens (marque quando devolvidos pelo Flex):
   *   [ ] VAR_GLOBAL
   *   [ ] VAR_CLASSE
   * ====================================================================== */

  /* ======================================================================
   * DIA 6 · ISSUE 24 · Aretuza · Integração do runtime
   * Tokens: nenhum novo
   * ====================================================================== */

  /* Issues 25 a 28 (Dia 7): sem tokens novos. Testar, corrigir e documentar. */

%%

/* Epílogo: yywrap já está desativado por %option noyywrap. */

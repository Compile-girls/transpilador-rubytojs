/* ======================================================================
 * ruby2js.y — gramática Bison do transpilador Ruby -> JavaScript
 *
 * COMO USAR ESTE ARQUIVO
 *   1. Cada issue tem um bloco com: dia, responsável, tokens, regras do
 *      Bison, funções e a lista "Cobrir". Marque [ ] como [x] ao concluir.
 *   2. Os 88 tokens já estão declarados (seção %token). Não crie token novo:
 *      as variações de cada issue reutilizam os mesmos tokens e regras.
 *   3. REGRA GERAL (topo do MAPA.md): cada regra aceita TODAS as formas
 *      válidas do seu token, não só as dos 18 exemplos. Itens [VARIAÇÕES]
 *      listam essas outras formas; escreva um teste mínimo para cada uma.
 *   4. Ordem de merge: Dia 1 Aretuza, Ana, Clara, Sthefanny; depois Ana,
 *      Clara, Sthefanny, Aretuza.
 *   5. Métodos como join, map ou upcase NÃO são tokens: o Flex devolve
 *      IDENTIFICADOR e gerar_chamada_metodo decide pelo nome, consultando a
 *      tabela única do runtime (rbMetodos, ver ruby_runtime.js).
 *
 * ESTADO DO ESQUELETO
 *   Este arquivo ainda NÃO compila: o Bison exige ao menos uma regra e a
 *   primeira (programa) é da issue 1. Nada aqui foi validado com o Bison.
 *   Funções em C: só as 4 da issue 1 têm corpo; as demais são stubs
 *   (assinatura provisória, devolvem NULL) para cada issue substituir.
 *
 * ARQUIVOS: ruby2js.l (Flex)  ruby2js.y (Bison)  ruby_runtime.js (runtime)
 * ====================================================================== */

%{
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdarg.h>

extern int yylex(void);
extern int yylineno;
extern FILE *yyin;
void yyerror(const char *mensagem);

/* Arquivo de saída (.js). Aberto em main(), usado por emitir_programa. */
static FILE *saida = NULL;

/* ---- Funções de apoio da issue 1 (implementadas no epílogo) ---- */
char *formatar(const char *formato, ...);   /* sprintf que devolve malloc */
char *juntar(const char *a, const char *b); /* a + b em novo malloc       */
char *indentar(const char *texto);          /* 2 espaços por linha        */
void  emitir_programa(const char *corpo);   /* cabeçalho + async + corpo  */

/* ---- Protótipos das demais funções (stubs no epílogo) ---- */
char *gerar_saida(void); /* issue 2, Ana: assinatura provisória */
char *gerar_string(void); /* issue 2, Ana: assinatura provisória */
char *gerar_interpolacao(void); /* issue 2, Ana: assinatura provisória */
char *gerar_numero(void); /* issue 3, Clara: assinatura provisória */
char *gerar_binario(void); /* issue 3, Clara: assinatura provisória */
char *gerar_unario(void); /* issue 3, Clara: assinatura provisória */
char *gerar_agrupamento(void); /* issue 3, Clara: assinatura provisória */
char *gerar_atribuicao(void); /* issue 4, Sthefanny: assinatura provisória */
char *gerar_atribuicao_composta(void); /* issue 4, Sthefanny: assinatura provisória */
char *declarar_variavel(void); /* issue 4, Sthefanny: assinatura provisória */
char *variavel_declarada(void); /* issue 4, Sthefanny: assinatura provisória */
char *abrir_escopo(void); /* issue 4, Sthefanny: assinatura provisória */
char *fechar_escopo(void); /* issue 4, Sthefanny: assinatura provisória */
char *gerar_booleano(void); /* issue 5, Ana: assinatura provisória */
char *gerar_nil(void); /* issue 5, Ana: assinatura provisória */
char *gerar_simbolo(void); /* issue 5, Ana: assinatura provisória */
char *gerar_comparacao(void); /* issue 6, Clara: assinatura provisória */
char *gerar_logico(void); /* issue 6, Clara: assinatura provisória */
char *gerar_negacao(void); /* issue 6, Clara: assinatura provisória */
char *gerar_if(void); /* issue 7, Sthefanny: assinatura provisória */
char *gerar_unless(void); /* issue 7, Sthefanny: assinatura provisória */
char *gerar_case(void); /* issue 7, Sthefanny: assinatura provisória */
char *gerar_ternario(void); /* issue 7, Sthefanny: assinatura provisória */
char *gerar_modificador(void); /* issue 7, Sthefanny: assinatura provisória */
char *gerar_while(void); /* issue 8, Aretuza: assinatura provisória */
char *gerar_until(void); /* issue 8, Aretuza: assinatura provisória */
char *gerar_for(void); /* issue 8, Aretuza: assinatura provisória */
char *gerar_break(void); /* issue 8, Aretuza: assinatura provisória */
char *gerar_next(void); /* issue 8, Aretuza: assinatura provisória */
char *gerar_redo(void); /* issue 8, Aretuza: assinatura provisória */
char *gerar_bloco(void); /* issue 8, Aretuza: assinatura provisória */
char *gerar_vetor(void); /* issue 9, Ana: assinatura provisória */
char *gerar_hash(void); /* issue 9, Ana: assinatura provisória */
char *gerar_par(void); /* issue 9, Ana: assinatura provisória */
char *gerar_indexacao(void); /* issue 9, Ana: assinatura provisória */
char *gerar_atribuicao_indice(void); /* issue 9, Ana: assinatura provisória */
char *gerar_insercao(void); /* issue 9, Ana: assinatura provisória */
char *gerar_intervalo(void); /* issue 10, Clara: assinatura provisória */
char *gerar_chamada_metodo(void); /* issue 10, Clara: assinatura provisória */
char *gerar_metodo(void); /* issue 11, Sthefanny: assinatura provisória */
char *gerar_parametro(void); /* issue 11, Sthefanny: assinatura provisória */
char *gerar_chamada(void); /* issue 11, Sthefanny: assinatura provisória */
char *gerar_retorno(void); /* issue 11, Sthefanny: assinatura provisória */
char *aplicar_retorno_implicito(void); /* issue 11, Sthefanny: assinatura provisória */
char *gerar_lambda(void); /* issue 12, Aretuza: assinatura provisória */
char *gerar_proc(void); /* issue 12, Aretuza: assinatura provisória */
char *gerar_yield(void); /* issue 12, Aretuza: assinatura provisória */
char *gerar_passagem_bloco(void); /* issue 12, Aretuza: assinatura provisória */
char *gerar_require(void); /* issue 12, Aretuza: assinatura provisória */
char *gerar_delegacao(void); /* issue 12, Aretuza: assinatura provisória */
char *gerar_classe(void); /* issue 13, Ana: assinatura provisória */
char *gerar_construtor(void); /* issue 13, Ana: assinatura provisória */
char *gerar_metodo_instancia(void); /* issue 13, Ana: assinatura provisória */
char *gerar_metodo_classe(void); /* issue 13, Ana: assinatura provisória */
char *gerar_new(void); /* issue 13, Ana: assinatura provisória */
char *gerar_attr_reader(void); /* issue 13, Ana: assinatura provisória */
char *gerar_var_instancia(void); /* issue 13, Ana: assinatura provisória */
char *gerar_heranca(void); /* issue 14, Clara: assinatura provisória */
char *gerar_operador(void); /* issue 14, Clara: assinatura provisória */
char *nome_operador(void); /* issue 14, Clara: assinatura provisória */
char *gerar_tratamento(void); /* issue 15, Sthefanny: assinatura provisória */
char *gerar_resgate(void); /* issue 15, Sthefanny: assinatura provisória */
char *gerar_garantia(void); /* issue 15, Sthefanny: assinatura provisória */
char *gerar_raise(void); /* issue 15, Sthefanny: assinatura provisória */
char *gerar_classe_erro(void); /* issue 16, Aretuza: assinatura provisória */
char *gerar_super(void); /* issue 16, Aretuza: assinatura provisória */
char *gerar_parametro_bloco(void); /* issue 17, Ana: assinatura provisória */
char *gerar_chamada_callback(void); /* issue 17, Ana: assinatura provisória */
char *gerar_fiber(void); /* issue 18, Clara: assinatura provisória */
char *gerar_fiber_yield(void); /* issue 18, Clara: assinatura provisória */
char *gerar_loop(void); /* issue 18, Clara: assinatura provisória */
char *gerar_thread(void); /* issue 19, Sthefanny: assinatura provisória */
char *gerar_value(void); /* issue 19, Sthefanny: assinatura provisória */
char *gerar_sleep(void); /* issue 19, Sthefanny: assinatura provisória */
char *gerar_escopo_constante(void); /* issue 19, Sthefanny: assinatura provisória */
char *marcar_funcao_async(void); /* issue 19, Sthefanny: assinatura provisória */
char *gerar_mutex(void); /* issue 20, Aretuza: assinatura provisória */
char *gerar_synchronize(void); /* issue 20, Aretuza: assinatura provisória */
char *gerar_async(void); /* issue 21, Ana: assinatura provisória */
char *gerar_tarefa(void); /* issue 21, Ana: assinatura provisória */
char *gerar_wait(void); /* issue 21, Ana: assinatura provisória */
char *gerar_ractor(void); /* issue 22, Clara: assinatura provisória */
char *gerar_global(void); /* issue 23, Sthefanny: assinatura provisória */
char *gerar_var_classe(void); /* issue 23, Sthefanny: assinatura provisória */
%}

/* Valor semântico: texto do token ou código JavaScript já gerado. */
%union {
  char *str;
}

/* ======================================================================
 * TOKENS — 88 no total, agrupados por dia, issue e responsável.
 * Os que carregam texto do Ruby (nome, número, string) usam <str>.
 * ====================================================================== */

/* Dia 1, issue 1 (Aretuza): Estrutura executável */
%token FIMDELINHA FIMARQUIVO ERRO_LEXICO ABRE_PAR FECHA_PAR VIRGULA

/* Dia 1, issue 2 (Ana): Strings e saída */
%token <str> STRING STRING_MEIO
%token PUTS PRINT P STRING_INICIO INTERP_INICIO INTERP_FIM STRING_FIM

/* Dia 1, issue 3 (Clara): Aritmética */
%token <str> NUMERO_INTEIRO NUMERO_DECIMAL
%token MAIS MENOS VEZES DIVIDIDO RESTO ELEVADO

/* Dia 1, issue 4 (Sthefanny): Variáveis e atribuições */
%token <str> IDENTIFICADOR CONSTANTE
%token IGUAL MAIS_IGUAL MENOS_IGUAL

/* Dia 2, issue 5 (Ana): Tipos e valores */
%token <str> SIMBOLO
%token VERDADEIRO FALSO NIL PONTO

/* Dia 2, issue 6 (Clara): Operadores relacionais e lógicos */
%token IGUAL_IGUAL DIFERENTE MAIOR MENOR MAIOR_IGUAL MENOR_IGUAL E_LOGICO OU_LOGICO NAO_LOGICO

/* Dia 2, issue 7 (Sthefanny): Condicionais */
%token IF ELSIF ELSE UNLESS CASE WHEN THEN END INTERROGACAO DOIS_PONTOS

/* Dia 2, issue 8 (Aretuza): Repetições */
%token WHILE UNTIL FOR IN DO BREAK NEXT REDO BARRA

/* Dia 3, issue 9 (Ana): Arrays e hashes */
%token <str> ROTULO LISTA_PALAVRAS
%token ABRE_COL FECHA_COL ABRE_CHAVE FECHA_CHAVE INSERE

/* Dia 3, issue 10 (Clara): Ranges e iteração */
%token PONTO_PONTO TRES_PONTOS

/* Dia 3, issue 11 (Sthefanny): Métodos e parâmetros */
%token DEF RETURN

/* Dia 3, issue 12 (Aretuza): Blocos, lambdas e procs */
%token SETA E_COMERCIAL YIELD REQUIRE

/* Dia 4, issue 13 (Ana): Classes e objetos */
%token <str> VAR_INSTANCIA
%token CLASS SELF

/* Dia 4, issue 15 (Sthefanny): Tratamento de exceções */
%token BEGIN_BLOCO RESCUE ENSURE RAISE SETA_HASH

/* Dia 4, issue 16 (Aretuza): Exceções personalizadas */
%token SUPER

/* Dia 5, issue 19 (Sthefanny): Threads */
%token DOIS_PONTOS_DUPLO

/* Dia 6, issue 23 (Sthefanny): Referências e escopos */
%token <str> VAR_GLOBAL VAR_CLASSE

/* ======================================================================
 * PRECEDÊNCIA (do mais fraco para o mais forte) — proposta, ainda comentada
 * Issue 3 (Clara) e issue 6 (Clara) completam e ativam estas linhas.
 *   [ ] %left  OU_LOGICO
 *   [ ] %left  E_LOGICO
 *   [ ] %right NAO_LOGICO
 *   [ ] %nonassoc IGUAL_IGUAL DIFERENTE MAIOR MENOR MAIOR_IGUAL MENOR_IGUAL
 *   [ ] %left  MAIS MENOS
 *   [ ] %left  VEZES DIVIDIDO RESTO
 *   [ ] %right ELEVADO            (2**3**2 agrupa à direita)
 *   [ ] menos unário com precedência própria (%prec)
 * ====================================================================== */

%start programa

%%

/* ======================================================================
 * REGRAS DO BISON — escreva as produções de cada issue no bloco dela.
 * Os blocos abaixo só listam o que falta; a primeira regra é programa.
 * ====================================================================== */

/* ======================================================================
 * DIA 1 · ISSUE 1 · Aretuza · Estrutura executável
 * Exemplos que dependem desta issue: todos
 * Tokens: FIMDELINHA, FIMARQUIVO, ERRO_LEXICO, ABRE_PAR, FECHA_PAR,
 *   VIRGULA
 * Regras do Bison: programa, comandos, comando
 * Funções: formatar, juntar, indentar, emitir_programa
 *
 * Cobrir:
 *   [ ] comentários #; espaços; linhas vazias; quebra de linha ignorada dentro
 *       de ( [ { e depois de operador, vírgula ou =
 *   [ ] [NOVO] emitir_programa grava o cabeçalho do .js (carrega
 *       ../src/ruby_runtime.js) e embrulha o programa em (async () => { ...
 *       })(), ver ponto 7 das decisões
 *   [ ] [VARIAÇÕES] mesmas regras e tokens, outras formas (regra geral no
 *       topo): arquivo vazio; arquivo só com comentários; sem quebra de linha
 *       no fim; CRLF; várias linhas vazias seguidas; comentário no fim de uma
 *       linha de código; # dentro de string não é comentário
 * ====================================================================== */
/* [ ] regras: programa, comandos, comando */
/* [ ] PRIMEIRA REGRA: programa (ela define o símbolo inicial) */

/* ======================================================================
 * DIA 1 · ISSUE 2 · Ana · Strings e saída
 * Exemplos que dependem desta issue: ola_mundo
 * Tokens: PUTS, PRINT, P, STRING, STRING_INICIO, INTERP_INICIO,
 *   INTERP_FIM, STRING_MEIO, STRING_FIM
 * Regras do Bison: saida, string, partes_string, argumentos
 * Funções: gerar_saida, gerar_string, gerar_interpolacao
 * Runtime: rbPuts, rbPrint, rbP, rbToS
 *
 * Cobrir:
 *   [ ] puts sem argumento; puts(...) com parênteses; escapes \n; ## antes de
 *       #{ ; aspas dentro de #{ }; strings em duas linhas unidas por \ no fim;
 *       UTF-8
 *   [ ] [NOVO] strings com aspas simples ('%.2f', ', ', 'Sim')
 *   [ ] [VARIAÇÕES] mesmas regras e tokens, outras formas (regra geral no
 *       topo): string vazia "" e ''; interpolação com expressão qualquer (a +
 *       b, chamada de método, ternário, indexação, outra string); interpolação
 *       como a string inteira ("#{x}"); várias interpolações coladas;
 *       puts/print/p com vários argumentos; puts de nil, de array e de número;
 *       escapes \t \" \\ \#; aspas simples só aceitam \' e \\ e não interpolam
 * ====================================================================== */
/* [ ] regras: saida, string, partes_string, argumentos */

/* ======================================================================
 * DIA 1 · ISSUE 3 · Clara · Aritmética
 * Exemplos que dependem desta issue: expressoes_e_operadores
 * Tokens: NUMERO_INTEIRO, NUMERO_DECIMAL, MAIS, MENOS, VEZES, DIVIDIDO,
 *   RESTO, ELEVADO
 * Regras do Bison: expressao, primario
 * Funções: gerar_numero, gerar_binario, gerar_unario, gerar_agrupamento
 * Runtime: rbFloat, rbDividir, rbResto
 *
 * Cobrir:
 *   [ ] precedência; menos unário; divisão inteira x decimal; Float precisa
 *       imprimir como 200.0
 *   [ ] [NOVO] % com string à esquerda é formatação: '%.2f' % saldo (rbResto
 *       chama rbFormat, da issue 10)
 *   [ ] [NOVO] 23 sem espaços
 *   [ ] [VARIAÇÕES] mesmas regras e tokens, outras formas (regra geral no
 *       topo): float com float; int com float nas duas ordens; divisão e resto
 *       com negativos (Ruby arredonda para baixo: -7 / 2 = -4 e -7 % 3 = 2) e
 *       com zero (int / 0 e int % 0 lançam ZeroDivisionError; float / 0.0 dá
 *       Infinity);  associativo à direita, 2  -1, -2  2; menos duplo e unário
 *       antes de parêntese; parênteses aninhados; decimal sem parte inteira
 *       não existe (0.5); 1_000_000; números grandes
 * ====================================================================== */
/* [ ] regras: expressao, primario */

/* ======================================================================
 * DIA 1 · ISSUE 4 · Sthefanny · Variáveis e atribuições
 * Exemplos que dependem desta issue: ola_mundo, tipagem_dinamica
 * Tokens: IDENTIFICADOR, CONSTANTE, IGUAL, MAIS_IGUAL, MENOS_IGUAL
 * Regras do Bison: atribuicao, alvo
 * Funções: gerar_atribuicao, gerar_atribuicao_composta, declarar_variavel,
 *   variavel_declarada, abrir_escopo, fechar_escopo
 *
 * Cobrir:
 *   [ ] let só na primeira vez; constantes viram const
 *   [ ] [NOVO] bloco (do |x| ... end) enxerga as variáveis de fora e não pode
 *       redeclarar com let; def não enxerga as de fora
 *   [ ] [NOVO] variável criada dentro de if/while/begin e usada depois
 *       (situacao em condicionais.rb, nota em tratamento_de_excecoes.rb): let
 *       dentro de { } não vale fora do bloco, ver ponto 5 das decisões
 *   [ ] [VARIAÇÕES] mesmas regras e tokens, outras formas (regra geral no
 *       topo): atribuição encadeada (a = b = 0); reatribuição com tipo
 *       diferente; x += e x -= com expressão completa à direita; atribuição
 *       como valor de outra expressão; nomes com _ e dígitos; constante usada
 *       antes e depois de reatribuir; mesmo nome em def e fora (escopos
 *       independentes); variável criada só em um ramo
 * ====================================================================== */
/* [ ] regras: atribuicao, alvo */

/* ======================================================================
 * DIA 2 · ISSUE 5 · Ana · Tipos e valores
 * Exemplos que dependem desta issue: tipos_de_dados, tipagem_dinamica
 * Tokens: VERDADEIRO, FALSO, NIL, SIMBOLO, PONTO
 * Regras do Bison: literal
 * Funções: gerar_booleano, gerar_nil, gerar_simbolo
 * Métodos Ruby (linhas da tabela rbMetodos): class, inspect
 * Runtime: RbSimbolo, rbSimbolo, rbInspect, rbClasse
 *
 * Cobrir:
 *   [ ] .class e .inspect (primeira chamada com ponto)
 *   [ ] [NOVO] Integer x Float em .class: 150 vira Integer, 150.75 e 200.00
 *       viram Float (depende da decisão 1)
 *   [ ] [VARIAÇÕES] mesmas regras e tokens, outras formas (regra geral no
 *       topo): true/false/nil em qualquer posição de expressão; símbolos com
 *       _, ? e !; .class e .inspect em nil, true, false, int, float, string,
 *       símbolo, array, hash e range; .inspect de string com aspas e escapes,
 *       de array aninhado e de hash; método em literal (3.class, nil.inspect);
 *       encadeamento x.class.inspect
 * ====================================================================== */
/* [ ] regras: literal */

/* ======================================================================
 * DIA 2 · ISSUE 6 · Clara · Operadores relacionais e lógicos
 * Exemplos que dependem desta issue: expressoes_e_operadores, condicionais
 * Tokens: IGUAL_IGUAL, DIFERENTE, MAIOR, MENOR, MAIOR_IGUAL, MENOR_IGUAL,
 *   E_LOGICO, OU_LOGICO, NAO_LOGICO
 * Regras do Bison: expressao_logica, expressao_relacional
 * Funções: gerar_comparacao, gerar_logico, gerar_negacao
 * Runtime: rbVerdadeiro, rbIgual
 *
 * Cobrir:
 *   [ ] 0 e "" são verdadeiros no Ruby; || usado como valor padrão; and/or/not
 *       não aparecem nos exemplos
 *   [ ] [NOVO] ($stdin.gets || "").strip: || devolve o valor, não true/false
 *   [ ] [VARIAÇÕES] mesmas regras e tokens, outras formas (regra geral no
 *       topo): comparação de int com float; == e != entre strings, arrays, nil
 *       e tipos diferentes; encadeamento a < b && b < c; precedência de !
 *       sobre && e de && sobre ||; ! duplo e !(a == b); && e || devolvem um
 *       dos operandos; curto-circuito (o lado direito não é avaliado);
 *       comparação de strings com < e >
 * ====================================================================== */
/* [ ] regras: expressao_logica, expressao_relacional */

/* ======================================================================
 * DIA 2 · ISSUE 7 · Sthefanny · Condicionais
 * Exemplos que dependem desta issue: condicionais
 * Tokens: IF, ELSIF, ELSE, UNLESS, CASE, WHEN, THEN, END, INTERROGACAO,
 *   DOIS_PONTOS
 * Regras do Bison: condicional, senao, casos, ternario, modificador
 * Funções: gerar_if, gerar_unless, gerar_case, gerar_ternario,
 *   gerar_modificador
 * Runtime: rbCasa
 *
 * Cobrir:
 *   [ ] if/unless no fim da linha; if e case usados como valor (x = if ...
 *       end); when com range
 *   [ ] [NOVO] when com then na mesma linha e else no case; unless sem else
 *   [ ] [NOVO] if/else como valor precisa virar expressão JS (ternário ou
 *       função imediata)
 *   [ ] [VARIAÇÕES] mesmas regras e tokens, outras formas (regra geral no
 *       topo): if sem else; if com vários elsif e sem else; if aninhado;
 *       unless com else; modificador com condição composta; if, unless e case
 *       como valor em atribuição, argumento, retorno implícito, interpolação e
 *       dentro de ternário; valor nil quando nenhum ramo roda; case sem else;
 *       when com vários valores (when 1, 2), string, símbolo e range; case sem
 *       expressão; ternário aninhado; corpo de ramo vazio
 * ====================================================================== */
/* [ ] regras: condicional, senao, casos, ternario, modificador */

/* ======================================================================
 * DIA 2 · ISSUE 8 · Aretuza · Repetições
 * Exemplos que dependem desta issue: repeticao_e_controle_de_fluxo
 * Tokens: WHILE, UNTIL, FOR, IN, DO, BREAK, NEXT, REDO, BARRA
 * Regras do Bison: repeticao, controle, bloco, parametros_bloco
 * Funções: gerar_while, gerar_until, gerar_for, gerar_break, gerar_next,
 *   gerar_redo, gerar_bloco
 *
 * Cobrir:
 *   [ ] next dentro de each (vira return no callback, não continue); break
 *       dentro de each; redo
 *   [ ] [MOVIDO] bloco do |x| ... end e { |x| ... } básico: o each do Dia 2 já
 *       precisa dele (antes estava na issue 12, Dia 3)
 *   [ ] [NOVO] each usa rbCada (issue 10, Dia 3): combinar com a Clara ou
 *       emitir um forEach/for-of provisório
 *   [ ] [VARIAÇÕES] mesmas regras e tokens, outras formas (regra geral no
 *       topo): while/until com corpo vazio e com condição composta; for sobre
 *       range e sobre array; laços aninhados com break/next só no interno;
 *       each em array vazio; bloco com 0, 1 e 2 parâmetros; { } numa linha e
 *       do/end em várias; blocos aninhados; bloco alterando variável de fora;
 *       break com valor; redo
 *
 * Ajuste: BARRA, regras bloco/parametros_bloco e gerar_bloco vieram da
 * issue 12: o each do Dia 2 não funciona sem bloco.
 * ====================================================================== */
/* [ ] regras: repeticao, controle, bloco, parametros_bloco */

/* ======================================================================
 * DIA 3 · ISSUE 9 · Ana · Arrays e hashes
 * Exemplos que dependem desta issue: colecoes_e_ranges
 * Tokens: ABRE_COL, FECHA_COL, ABRE_CHAVE, FECHA_CHAVE, ROTULO, INSERE,
 *   LISTA_PALAVRAS
 * Regras do Bison: vetor, hash, pares, par, indexacao, chamada
 * Funções: gerar_vetor, gerar_hash, gerar_par, gerar_indexacao,
 *   gerar_atribuicao_indice, gerar_insercao
 * Métodos Ruby (linhas da tabela rbMetodos): first, size, length, join,
 *   dup, include?, delete, take, Hash.new(0)
 * Runtime: RbHash, rbIndice, rbDefinirIndice, rbPrimeiro, rbTamanho,
 *   rbJuntar, rbInserir, rbIncluir, rbRemover, rbDup, rbTomar
 *
 * Cobrir:
 *   [ ] first size length join dup include? delete take; Hash.new(0); hash[x]
 *       += 1
 *   [ ] [NOVO] hash vazio {} (tratamento_de_excecoes.rb) e hash multilinha
 *       depois de << (estudantes << { ... })
 *   [ ] [NOVO] { depois de = , ( [ << é hash; { depois de chamada ou ) é
 *       bloco, ver ponto 8 das decisões (combinar com Aretuza)
 *   [ ] [NOVO] array que começa a linha e recebe método: ["a", "b"].each do
 *       |x|
 *   [ ] [VARIAÇÕES] mesmas regras e tokens, outras formas (regra geral no
 *       topo): array vazio; aninhado; com expressões; vírgula final; em várias
 *       linhas; índice negativo e fora do limite (nil); a[i] = x e a[i] += 1;
 *       hash com chave símbolo, string e inteiro; hash aninhado; chave
 *       inexistente (nil); valor padrão com Hash.new(0); %w[] vazio e com
 *       vários itens; << encadeado; first/size/take/delete em array vazio;
 *       take maior que o tamanho; include? em array e em hash
 * ====================================================================== */
/* [ ] regras: vetor, hash, pares, par, indexacao, chamada */

/* ======================================================================
 * DIA 3 · ISSUE 10 · Clara · Ranges e iteração
 * Exemplos que dependem desta issue: colecoes_e_ranges,
 *   repeticao_e_controle_de_fluxo
 * Tokens: PONTO_PONTO, TRES_PONTOS
 * Regras do Bison: intervalo, chamada_encadeada
 * Funções: gerar_intervalo, gerar_chamada_metodo
 * Métodos Ruby (linhas da tabela rbMetodos): each, map, select, reject,
 *   count, sum, shift, empty?, cover?, between?, max, format
 * Runtime: RbRange, rbCobre, rbEntre, rbVazio, rbCada, rbMapear,
 *   rbSelecionar, rbRejeitar, rbContar, rbSomar, rbShift, rbFormat, rbMax
 *
 * Cobrir:
 *   [ ] each map select reject count sum shift empty? cover? between?;
 *       format("%.2f", v) e '%.2f' % v
 *   [ ] [NOVO] max (rbMax): [valor - cupom, 0].max
 *   [ ] [NOVO] chamada de método sobre parênteses e literais: (a || "").strip,
 *       [x, 0].max, (1..n).map, 3.times
 *   [ ] [NOVO] rbCada, rbMapear, rbSelecionar e rbContar aceitam Hash (|chave,
 *       valor|) e Range; count funciona sem argumento, com argumento
 *       (count(true)) e com bloco; sum com bloco
 *   [ ] [NOVO] gerar_chamada_metodo consulta UMA tabela nome Ruby -> runtime;
 *       cada issue acrescenta as suas linhas (ponto 9 das decisões)
 *   [ ] [VARIAÇÕES] mesmas regras e tokens, outras formas (regra geral no
 *       topo): range inclusivo e exclusivo, com variáveis e expressões nos
 *       extremos, com negativos e decrescente (vazio);
 *       each/map/select/reject/count/sum em array vazio, hash e range; count
 *       sem argumento, com argumento e com bloco; sum de floats e de vazio
 *       (0); max de array vazio (nil); format com %d, %s, %05.1f e %%; vários
 *       argumentos e '%.2f' % [a, b]; shift em array vazio; empty? em string,
 *       array e hash; cover?/between? nos limites; encadeamento longo e
 *       chamada com ponto no começo da linha
 * ====================================================================== */
/* [ ] regras: intervalo, chamada_encadeada */

/* ======================================================================
 * DIA 3 · ISSUE 11 · Sthefanny · Métodos e parâmetros
 * Exemplos que dependem desta issue: metodos_e_parametros
 * Tokens: DEF, RETURN
 * Regras do Bison: definicao_metodo, parametros, parametro, retorno,
 *   chamada_sem_parenteses
 * Funções: gerar_metodo, gerar_parametro, gerar_chamada, gerar_retorno,
 *   aplicar_retorno_implicito
 * Métodos Ruby (linhas da tabela rbMetodos): gets, chomp, strip, split,
 *   to_i, to_f, downcase, upcase, tr
 * Runtime: rbGets, rbChomp, rbStrip, rbSplit, rbParaI, rbParaF,
 *   rbDowncase, rbUpcase, rbTr
 *
 * Cobrir:
 *   [ ] parâmetro padrão; nomeados (nome:, moeda: "R$"); *args e splat na
 *       chamada (reutilizam VEZES); kwargs (reutiliza ELEVADO); retorno
 *       implícito; chamada em várias linhas; linha começando com .metodo; gets
 *       chomp strip split to_i to_f downcase; $stdin.gets (com a issue 23)
 *   [ ] [NOVO] chamada SEM parênteses: attr_reader :a, :b / raise X, "msg" /
 *       def_delegators :@x, :y / puts formatar(x) (regra
 *       chamada_sem_parenteses, reutilizada pelas issues 12, 13 e 15)
 *   [ ] [NOVO] retorno implícito também em bloco, lambda e quando a última
 *       expressão é if/else (usado pelas issues 12 e 20)
 *   [ ] [NOVO] tr (rbTr): format(...).tr('.', ',')
 *   [ ] [NOVO] def que usa sleep/value/wait vira async (flag da issue 19)
 *   [ ] [VARIAÇÕES] mesmas regras e tokens, outras formas (regra geral no
 *       topo): def sem parâmetros, com e sem parênteses; chamada sem
 *       argumentos e sem parênteses (metodo) x variável de mesmo nome; um,
 *       vários e opcionais; padrão que usa parâmetro anterior ou expressão;
 *       nomeados obrigatórios e opcionais misturados; *args vazio e splat no
 *       meio; return explícito em vários pontos e return sem valor; método
 *       vazio devolve nil; retorno implícito com if/else e com case; recursão;
 *       nomes com ? e !; gets em EOF (nil); split com e sem argumento;
 *       to_i/to_f em "12abc", "abc" e ""; chomp sem quebra de linha; strip só
 *       com espaços
 * ====================================================================== */
/* [ ] regras: definicao_metodo, parametros, parametro, retorno, chamada_sem_parenteses */

/* ======================================================================
 * DIA 3 · ISSUE 12 · Aretuza · Blocos, lambdas e procs
 * Exemplos que dependem desta issue: lambdas_procs_e_delegacao
 * Tokens: SETA, E_COMERCIAL, YIELD, REQUIRE
 * Regras do Bison: lambda, argumento_bloco
 * Funções: gerar_lambda, gerar_proc, gerar_yield, gerar_passagem_bloco,
 *   gerar_require, gerar_delegacao
 * Métodos Ruby (linhas da tabela rbMetodos): call, block_given?, method,
 *   Proc.new, lambda, extend Forwardable, def_delegators
 * Runtime: rbBlocoSimbolo, rbMetodo, rbHashComPadrao
 *
 * Cobrir:
 *   [ ] &:strip; Proc.new; .call; block_given?; method(:pagar); extend
 *       Forwardable; def_delegators; require "forwardable"; Hash.new { } com
 *       bloco (o bloco { |x| } e do |x| em si ficou na issue 8)
 *   [ ] [NOVO] ->(x) { ... } e ->(x) do ... end; lambda do ... end; Proc.new
 *       do |v| ... end
 *   [ ] [NOVO] .call vira chamada direta (regra.call(v) -> regra(v))
 *   [ ] [NOVO] bloco com dois parâmetros: Hash.new { |hash, usuario|
 *       hash[usuario] = [] }
 *   [ ] [NOVO] gerar_delegacao: def_delegators :@processador, :pagar,
 *       :total_recebido gera métodos que repassam
 *   [ ] [VARIAÇÕES] mesmas regras e tokens, outras formas (regra geral no
 *       topo): lambda sem parâmetros, com vários e com padrão; ->(x) { } e
 *       ->(x) do end; chamada por .call, .() e []; lambda que devolve lambda;
 *       closure que captura variável de fora; yield sem valor e com vários
 *       valores; block_given? falso; &:sym com métodos diferentes; &bloco
 *       repassado a outro método; method(:x) com vários argumentos; require
 *       com aspas simples e duplas; def_delegators com um e vários métodos
 *
 * Ajuste: BARRA, regras bloco/parametros_bloco e gerar_bloco foram para a
 * issue 8 (Dia 2). Aqui ficam lambda, proc, yield, &, require e delegação.
 * ====================================================================== */
/* [ ] regras: lambda, argumento_bloco */

/* ======================================================================
 * DIA 4 · ISSUE 13 · Ana · Classes e objetos
 * Exemplos que dependem desta issue: variaveis_e_referencias
 * Tokens: CLASS, SELF, VAR_INSTANCIA
 * Regras do Bison: classe, corpo_classe, metodo_classe
 * Funções: gerar_classe, gerar_construtor, gerar_metodo_instancia,
 *   gerar_metodo_classe, gerar_new, gerar_attr_reader, gerar_var_instancia
 * Métodos Ruby (linhas da tabela rbMetodos): initialize, new, def
 *   self.metodo, attr_reader
 *
 * Cobrir:
 *   [ ] initialize; new; def self.metodo; attr_reader com vários símbolos
 *   [ ] [NOVO] gerar_var_instancia (@x = ...) veio da issue 23: a primeira
 *       classe já precisa dela
 *   [ ] [NOVO] constante dentro de classe (LIMITE_EMPRESTIMOS = 3): static e
 *       referenciada como Classe.CONST dentro dos métodos
 *   [ ] [NOVO] classe vazia: class X < Y seguida de end
 *   [ ] [NOVO] self.saldo e self.moeda viram this; convenção de getter x
 *       método e this._nome, ver ponto 6 das decisões
 *   [ ] [VARIAÇÕES] mesmas regras e tokens, outras formas (regra geral no
 *       topo): classe sem initialize e classe vazia; initialize sem
 *       parâmetros, com padrão e com nomeados; método que chama outro método
 *       sem self; variável de instância nunca atribuída (nil); attr_reader com
 *       um e com vários símbolos; constante usada em métodos de instância e de
 *       classe; def self. chamando outro def self.; new com e sem parênteses;
 *       várias instâncias independentes; método que devolve self; == entre
 *       objetos compara identidade
 *
 * Ajuste: gerar_var_instancia veio da issue 23 (@nome = nome aparece no
 * primeiro initialize).
 * ====================================================================== */
/* [ ] regras: classe, corpo_classe, metodo_classe */

/* ======================================================================
 * DIA 4 · ISSUE 14 · Clara · Herança e sobrecarga
 * Exemplos que dependem desta issue: sobrecarga_de_operadores
 * Regras do Bison: heranca, nome_metodo
 * Funções: gerar_heranca, gerar_operador, nome_operador
 * Métodos Ruby (linhas da tabela rbMetodos): to_s
 * Runtime: rbSomarOp, rbSubtrairOp
 *
 * Cobrir:
 *   [ ] class A < B; def +, def -, def ==; to_s chamado na interpolação.
 *       Reutiliza MENOR, MAIS, MENOS, IGUAL_IGUAL
 *   [ ] [NOVO] a + b e a - b com objetos passam por rbSomarOp/rbSubtrairOp:
 *       gerar_binario (issue 3) e gerar_comparacao (issue 6) precisam desse
 *       caminho, ambos da Clara
 *   [ ] [NOVO] rbToS (issue 2) chama to_s do objeto quando existir
 *   [ ] [VARIAÇÕES] mesmas regras e tokens, outras formas (regra geral no
 *       topo): herança de vários níveis; subclasse sem initialize; método
 *       sobrescrito; operadores +, -, ==, <, >, *, / (nome_operador cobre
 *       todos os tokens de operador); != derivado de ==; operando da direita
 *       de outro tipo; to_s sobrescrito usado em interpolação, puts e join
 * ====================================================================== */
/* [ ] regras: heranca, nome_metodo */

/* ======================================================================
 * DIA 4 · ISSUE 15 · Sthefanny · Tratamento de exceções
 * Exemplos que dependem desta issue: tratamento_de_excecoes
 * Tokens: BEGIN_BLOCO, RESCUE, ENSURE, RAISE, SETA_HASH
 * Regras do Bison: tratamento, resgates, resgate, garantia, lancamento
 * Funções: gerar_tratamento, gerar_resgate, gerar_garantia, gerar_raise
 * Métodos Ruby (linhas da tabela rbMetodos): Float(), raise, message
 * Runtime: ArgumentError, RbTypeError, rbConverterFloat, RuntimeError
 *
 * Cobrir:
 *   [ ] rescue/ensure direto no def (sem begin); else; rescue Classe => e;
 *       raise sozinho; raise Classe, "msg"; raise "msg" if x; Float(x)
 *   [ ] [NOVO] raise Classe.new(args); raise "msg" sem classe lança
 *       RuntimeError (sobrecarga_de_operadores.rb)
 *   [ ] [NOVO] raise sozinho dentro do rescue relança a exceção capturada (use
 *       uma variável gerada se não houver => e)
 *   [ ] [NOVO] vários rescue em sequência: específico primeiro, geral por
 *       último (instanceof em cadeia); else do try
 *   [ ] [VARIAÇÕES] mesmas regras e tokens, outras formas (regra geral no
 *       topo): begin sem rescue (só ensure); rescue sem classe; rescue com
 *       várias classes (A, B => e); rescue aninhado; else sem rescue; ensure
 *       com return; begin como valor; raise de classe sem mensagem e com
 *       mensagem não string; mensagens de erros nativos (ZeroDivisionError,
 *       TypeError, ArgumentError); Float() com "abc", "" e " 3.5 "; rescue
 *       dentro de laço com next/break
 *
 * Ajuste: RuntimeError entrou no runtime desta issue.
 * ====================================================================== */
/* [ ] regras: tratamento, resgates, resgate, garantia, lancamento */

/* ======================================================================
 * DIA 4 · ISSUE 16 · Aretuza · Exceções personalizadas
 * Exemplos que dependem desta issue: excecoes_proprias
 * Tokens: SUPER
 * Regras do Bison: chamada_super
 * Funções: gerar_classe_erro, gerar_super
 * Métodos Ruby (linhas da tabela rbMetodos): message, ancestors, take
 * Runtime: StandardError, rbAncestrais
 *
 * Cobrir:
 *   [ ] hierarquia de erros; .message; .ancestors.take(3)
 *   [ ] [NOVO] no Ruby o super(...) vem depois de @x = ...; em JavaScript this
 *       só existe depois do super, então emita o super como primeira linha do
 *       construtor
 *   [ ] [NOVO] mensagem com aspas simples dentro de interpolação: "O livro
 *       '#{titulo}' não está disponível."
 *   [ ] [VARIAÇÕES] mesmas regras e tokens, outras formas (regra geral no
 *       topo): classe de erro sem corpo; initialize com super sem argumentos,
 *       com argumentos e com super() vazio; super sem parênteses repassa os
 *       argumentos; super em método comum, não só no construtor; hierarquia de
 *       3 níveis; rescue pela superclasse pega a subclasse; message padrão é o
 *       nome da classe; ancestors de classe sem herança; take maior que o
 *       tamanho
 * ====================================================================== */
/* [ ] regras: chamada_super */

/* ======================================================================
 * DIA 5 · ISSUE 17 · Ana · Eventos e callbacks
 * Exemplos que dependem desta issue: eventos_e_callbacks
 * Regras do Bison: parametro_bloco_nomeado
 * Funções: gerar_parametro_bloco, gerar_chamada_callback
 * Métodos Ruby (linhas da tabela rbMetodos): call
 *
 * Cobrir:
 *   [ ] def registrar(evento, &callback); &variavel na chamada; -> (x) do ...
 *       end. Reutiliza E_COMERCIAL
 *   [ ] [NOVO] raise ArgumentError, "..." unless callback (modificador depois
 *       de raise)
 *   [ ] [NOVO] bloco depois de chamada com parênteses e com &proc:
 *       central.registrar(:confirmado) do |p| ... end
 *   [ ] [VARIAÇÕES] mesmas regras e tokens, outras formas (regra geral no
 *       topo): &callback ausente (nil); vários callbacks para o mesmo evento;
 *       callback com 0, 1 e 2 argumentos; chamada por .call e por (); bloco
 *       do/end e { }; proc em variável passada com &; evento sem callbacks;
 *       unless callback com mensagem composta
 * ====================================================================== */
/* [ ] regras: parametro_bloco_nomeado */

/* ======================================================================
 * DIA 5 · ISSUE 18 · Clara · Fibers
 * Exemplos que dependem desta issue: fibers_e_corrotinas
 * Regras do Bison: (reutiliza chamada e bloco)
 * Funções: gerar_fiber, gerar_fiber_yield, gerar_loop
 * Métodos Ruby (linhas da tabela rbMetodos): Fiber.new, Fiber.yield,
 *   resume, loop, require 'fiber'
 * Runtime: RbFiber
 *
 * Cobrir:
 *   [ ] Fiber.new; Fiber.yield (aceitar YIELD depois de PONTO); resume com e
 *       sem valor; loop do; require "fiber"
 *   [ ] [NOVO] status = Fiber.yield "x": o yield devolve o valor do próximo
 *       resume
 *   [ ] [NOVO] Fiber.new do |pedido_id|: o argumento do primeiro resume entra
 *       como parâmetro; o valor final do bloco ("Concluído") é o retorno do
 *       último resume
 *   [ ] [VARIAÇÕES] mesmas regras e tokens, outras formas (regra geral no
 *       topo): Fiber sem Fiber.yield; Fiber.yield com vários valores; resume
 *       com argumento nas chamadas seguintes; resume depois de terminar
 *       (FiberError); vários fibers intercalados; loop do com break e break
 *       com valor
 *
 * Ajuste: Se a issue 5 fizer o estado METODO no Flex, o YIELD depois de
 * PONTO já sai como IDENTIFICADOR.
 * ====================================================================== */
/* [ ] regras: (reutiliza chamada e bloco) */

/* ======================================================================
 * DIA 5 · ISSUE 19 · Sthefanny · Threads
 * Exemplos que dependem desta issue: threads_e_concorrencia
 * Tokens: DOIS_PONTOS_DUPLO
 * Regras do Bison: constante_com_escopo
 * Funções: gerar_thread, gerar_value, gerar_sleep, gerar_escopo_constante,
 *   marcar_funcao_async
 * Métodos Ruby (linhas da tabela rbMetodos): Thread.new, value, sleep,
 *   Process.clock_gettime
 * Runtime: RbThread, rbSleep, rbRelogio
 *
 * Cobrir:
 *   [ ] Thread.new(arg); map(&:value); sleep;
 *       Process.clock_gettime(Process::CLOCK_MONOTONIC)
 *   [ ] [NOVO] marcar_funcao_async veio da issue 21: Thread e sleep (Dia 5) já
 *       exigem async/await
 *   [ ] [NOVO] threads.map(&:value) vira Promise.all; def que usa sleep/value
 *       vira async e as chamadas levam await
 *   [ ] [VARIAÇÕES] mesmas regras e tokens, outras formas (regra geral no
 *       topo): Thread.new sem argumento e com vários; value de thread que
 *       devolve nil; threads em array com map(&:value); sleep com inteiro e
 *       decimal; sleep fora de thread; diferença de Process.clock_gettime;
 *       thread dentro de def; def que chama outra def async (a flag se
 *       propaga)
 *
 * Ajuste: marcar_funcao_async veio da issue 21 (Thread e sleep aparecem no
 * Dia 5).
 * ====================================================================== */
/* [ ] regras: constante_com_escopo */

/* ======================================================================
 * DIA 5 · ISSUE 20 · Aretuza · Mutex
 * Exemplos que dependem desta issue: mutex_e_sincronizacao
 * Regras do Bison: (reutiliza chamada e bloco)
 * Funções: gerar_mutex, gerar_synchronize
 * Métodos Ruby (linhas da tabela rbMetodos): Mutex.new, synchronize,
 *   count(true), lambda do, (1..n).map
 * Runtime: RbMutex
 *
 * Cobrir:
 *   [ ] Mutex.new; synchronize; lambda do ... end; (1..n).map; count(true)
 *   [ ] [NOVO] bloco sem parâmetros: (1..n).map do ... end e Thread.new do ...
 *       end
 *   [ ] [NOVO] lambda cujo valor é um if/else (true/false); vagas -= 1 dentro
 *       do bloco altera a variável de fora
 *   [ ] [NOVO] def com parâmetros nomeados obrigatórios (vagas_iniciais:,
 *       usar_mutex:) e chamada em várias linhas
 *   [ ] [VARIAÇÕES] mesmas regras e tokens, outras formas (regra geral no
 *       topo): synchronize sem threads e devolvendo o valor do bloco; mutex
 *       compartilhado por várias threads; lambda sem parâmetros chamada várias
 *       vezes; contador alterado com e sem mutex; nomeados com valor padrão;
 *       chamada em várias linhas com vírgula final; count(true) em array vazio
 * ====================================================================== */
/* [ ] regras: (reutiliza chamada e bloco) */

/* ======================================================================
 * DIA 6 · ISSUE 21 · Ana · Async
 * Exemplos que dependem desta issue: programacao_assincrona_e_ractors
 * Regras do Bison: (reutiliza chamada e bloco)
 * Funções: gerar_async, gerar_tarefa, gerar_wait
 * Métodos Ruby (linhas da tabela rbMetodos): Async do |parent|,
 *   parent.async, parent.sleep, wait, times
 * Runtime: RbTarefa, rbAsync, rbVezes
 *
 * Cobrir:
 *   [ ] require "async"; Async do |parent|; parent.async; parent.sleep; wait;
 *       3.times
 *   [ ] [VARIAÇÕES] mesmas regras e tokens, outras formas (regra geral no
 *       topo): Async sem usar parent; parent.async aninhado; wait em tarefa
 *       sem retorno e com retorno; 3.times com e sem |i| e times com 0; sleep
 *       decimal; Async dentro de def; tarefas terminam pelo tempo, não pela
 *       ordem de criação
 *
 * Ajuste: marcar_funcao_async foi para a issue 19; aqui só se reutiliza.
 * ====================================================================== */
/* [ ] regras: (reutiliza chamada e bloco) */

/* ======================================================================
 * DIA 6 · ISSUE 22 · Clara · Ractors
 * Exemplos que dependem desta issue: programacao_assincrona_e_ractors
 * Regras do Bison: (reutiliza chamada e bloco)
 * Funções: gerar_ractor
 * Métodos Ruby (linhas da tabela rbMetodos): Ractor.new, value
 * Runtime: RbRactor
 *
 * Cobrir:
 *   [ ] Ractor.new(arg); value (precisa de Ruby 3.5 ou mais novo)
 *   [ ] [VARIAÇÕES] mesmas regras e tokens, outras formas (regra geral no
 *       topo): Ractor.new sem argumento e com vários; value que devolve array,
 *       hash ou nil; vários ractors em array; Ractor dentro de def; bloco usa
 *       só os argumentos recebidos
 * ====================================================================== */
/* [ ] regras: (reutiliza chamada e bloco) */

/* ======================================================================
 * DIA 6 · ISSUE 23 · Sthefanny · Referências e escopos
 * Exemplos que dependem desta issue: variaveis_e_referencias
 * Tokens: VAR_GLOBAL, VAR_CLASSE
 * Regras do Bison: variavel
 * Funções: gerar_global, gerar_var_classe
 * Métodos Ruby (linhas da tabela rbMetodos): gets
 * Runtime: rbStdin
 *
 * Cobrir:
 *   [ ] arrays compartilhados por referência; reatribuição; $stdin
 *   [ ] [NOVO] @@total += 1 dentro de instância e de def self.: static da
 *       classe atual (gerar_classe guarda o nome da classe corrente)
 *   [ ] [NOVO] $stdin.gets || "" (condicionais.rb): se quiser fechar
 *       condicionais antes, antecipe VAR_GLOBAL e rbStdin para a issue 11
 *   [ ] [VARIAÇÕES] mesmas regras e tokens, outras formas (regra geral no
 *       topo): $stdin.gets em EOF (nil); global lida e atribuída em def e
 *       fora; global nunca atribuída (nil); @@var em vários métodos, em def
 *       self. e compartilhada com subclasses; @@var += 1 com valor inicial;
 *       mutar array por método x reatribuir; dois nomes para o mesmo array;
 *       dup separa; array passado a método e mutado lá dentro
 *
 * Ajuste: gerar_var_instancia foi para a issue 13.
 * ====================================================================== */
/* [ ] regras: variavel */

/* ======================================================================
 * DIA 6 · ISSUE 24 · Aretuza · Integração do runtime
 * Exemplos que dependem desta issue: todos
 * Regras do Bison: (nenhuma regra nova)
 * Runtime: module.exports
 *
 * Cobrir:
 *   [ ] revisar e exportar todas as funções do runtime; testar recursos
 *       combinados
 * ====================================================================== */

/* Issues 25 a 28 (Dia 7, validação): sem tokens, regras ou funções novas.
 * [ ] testar   [ ] corrigir   [ ] documentar */

%%

/* ======================================================================
 * EPÍLOGO — código C.
 * Parte A: issue 1 (Aretuza), implementada.
 * Parte B: stubs das demais funções, na ordem das issues.
 * ====================================================================== */

/* ---------- Parte A: issue 1 ---------- */

void yyerror(const char *mensagem) {
    fprintf(stderr, "erro de sintaxe na linha %d: %s\n", yylineno, mensagem);
}

/* [ ] formatar: como sprintf, mas devolve texto alocado (use free depois) */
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

/* [ ] juntar: concatena dois textos em um novo (aceita NULL como vazio) */
char *juntar(const char *a, const char *b) {
    if (!a) a = "";
    if (!b) b = "";
    char *r = malloc(strlen(a) + strlen(b) + 1);
    strcpy(r, a);
    strcat(r, b);
    return r;
}

/* [ ] indentar: põe 2 espaços no começo de cada linha não vazia */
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

/* [ ] emitir_programa: grava o .js. O programa roda dentro de uma função
 *     async porque CommonJS não tem await no topo (ponto 7 das decisões). */
void emitir_programa(const char *corpo) {
    fprintf(saida, "'use strict';\n");
    fprintf(saida, "Object.assign(globalThis, require('../src/ruby_runtime.js'));\n\n");
    fprintf(saida, "(async () => {\n%s})();\n", corpo ? corpo : "");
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

/* ---------- Parte B: stubs (substitua o corpo e ajuste a assinatura) ---------- */

/* Dia 1, issue 2 (Ana): Strings e saída */
/* [ ] gerar_saida */
char *gerar_saida(void) { return NULL; }
/* [ ] gerar_string */
char *gerar_string(void) { return NULL; }
/* [ ] gerar_interpolacao */
char *gerar_interpolacao(void) { return NULL; }

/* Dia 1, issue 3 (Clara): Aritmética */
/* [ ] gerar_numero */
char *gerar_numero(void) { return NULL; }
/* [ ] gerar_binario */
char *gerar_binario(void) { return NULL; }
/* [ ] gerar_unario */
char *gerar_unario(void) { return NULL; }
/* [ ] gerar_agrupamento */
char *gerar_agrupamento(void) { return NULL; }

/* Dia 1, issue 4 (Sthefanny): Variáveis e atribuições */
/* [ ] gerar_atribuicao */
char *gerar_atribuicao(void) { return NULL; }
/* [ ] gerar_atribuicao_composta */
char *gerar_atribuicao_composta(void) { return NULL; }
/* [ ] declarar_variavel */
char *declarar_variavel(void) { return NULL; }
/* [ ] variavel_declarada */
char *variavel_declarada(void) { return NULL; }
/* [ ] abrir_escopo */
char *abrir_escopo(void) { return NULL; }
/* [ ] fechar_escopo */
char *fechar_escopo(void) { return NULL; }

/* Dia 2, issue 5 (Ana): Tipos e valores */
/* [ ] gerar_booleano */
char *gerar_booleano(void) { return NULL; }
/* [ ] gerar_nil */
char *gerar_nil(void) { return NULL; }
/* [ ] gerar_simbolo */
char *gerar_simbolo(void) { return NULL; }

/* Dia 2, issue 6 (Clara): Operadores relacionais e lógicos */
/* [ ] gerar_comparacao */
char *gerar_comparacao(void) { return NULL; }
/* [ ] gerar_logico */
char *gerar_logico(void) { return NULL; }
/* [ ] gerar_negacao */
char *gerar_negacao(void) { return NULL; }

/* Dia 2, issue 7 (Sthefanny): Condicionais */
/* [ ] gerar_if */
char *gerar_if(void) { return NULL; }
/* [ ] gerar_unless */
char *gerar_unless(void) { return NULL; }
/* [ ] gerar_case */
char *gerar_case(void) { return NULL; }
/* [ ] gerar_ternario */
char *gerar_ternario(void) { return NULL; }
/* [ ] gerar_modificador */
char *gerar_modificador(void) { return NULL; }

/* Dia 2, issue 8 (Aretuza): Repetições */
/* [ ] gerar_while */
char *gerar_while(void) { return NULL; }
/* [ ] gerar_until */
char *gerar_until(void) { return NULL; }
/* [ ] gerar_for */
char *gerar_for(void) { return NULL; }
/* [ ] gerar_break */
char *gerar_break(void) { return NULL; }
/* [ ] gerar_next */
char *gerar_next(void) { return NULL; }
/* [ ] gerar_redo */
char *gerar_redo(void) { return NULL; }
/* [ ] gerar_bloco */
char *gerar_bloco(void) { return NULL; }

/* Dia 3, issue 9 (Ana): Arrays e hashes */
/* [ ] gerar_vetor */
char *gerar_vetor(void) { return NULL; }
/* [ ] gerar_hash */
char *gerar_hash(void) { return NULL; }
/* [ ] gerar_par */
char *gerar_par(void) { return NULL; }
/* [ ] gerar_indexacao */
char *gerar_indexacao(void) { return NULL; }
/* [ ] gerar_atribuicao_indice */
char *gerar_atribuicao_indice(void) { return NULL; }
/* [ ] gerar_insercao */
char *gerar_insercao(void) { return NULL; }

/* Dia 3, issue 10 (Clara): Ranges e iteração */
/* [ ] gerar_intervalo */
char *gerar_intervalo(void) { return NULL; }
/* [ ] gerar_chamada_metodo */
char *gerar_chamada_metodo(void) { return NULL; }

/* Dia 3, issue 11 (Sthefanny): Métodos e parâmetros */
/* [ ] gerar_metodo */
char *gerar_metodo(void) { return NULL; }
/* [ ] gerar_parametro */
char *gerar_parametro(void) { return NULL; }
/* [ ] gerar_chamada */
char *gerar_chamada(void) { return NULL; }
/* [ ] gerar_retorno */
char *gerar_retorno(void) { return NULL; }
/* [ ] aplicar_retorno_implicito */
char *aplicar_retorno_implicito(void) { return NULL; }

/* Dia 3, issue 12 (Aretuza): Blocos, lambdas e procs */
/* [ ] gerar_lambda */
char *gerar_lambda(void) { return NULL; }
/* [ ] gerar_proc */
char *gerar_proc(void) { return NULL; }
/* [ ] gerar_yield */
char *gerar_yield(void) { return NULL; }
/* [ ] gerar_passagem_bloco */
char *gerar_passagem_bloco(void) { return NULL; }
/* [ ] gerar_require */
char *gerar_require(void) { return NULL; }
/* [ ] gerar_delegacao */
char *gerar_delegacao(void) { return NULL; }

/* Dia 4, issue 13 (Ana): Classes e objetos */
/* [ ] gerar_classe */
char *gerar_classe(void) { return NULL; }
/* [ ] gerar_construtor */
char *gerar_construtor(void) { return NULL; }
/* [ ] gerar_metodo_instancia */
char *gerar_metodo_instancia(void) { return NULL; }
/* [ ] gerar_metodo_classe */
char *gerar_metodo_classe(void) { return NULL; }
/* [ ] gerar_new */
char *gerar_new(void) { return NULL; }
/* [ ] gerar_attr_reader */
char *gerar_attr_reader(void) { return NULL; }
/* [ ] gerar_var_instancia */
char *gerar_var_instancia(void) { return NULL; }

/* Dia 4, issue 14 (Clara): Herança e sobrecarga */
/* [ ] gerar_heranca */
char *gerar_heranca(void) { return NULL; }
/* [ ] gerar_operador */
char *gerar_operador(void) { return NULL; }
/* [ ] nome_operador */
char *nome_operador(void) { return NULL; }

/* Dia 4, issue 15 (Sthefanny): Tratamento de exceções */
/* [ ] gerar_tratamento */
char *gerar_tratamento(void) { return NULL; }
/* [ ] gerar_resgate */
char *gerar_resgate(void) { return NULL; }
/* [ ] gerar_garantia */
char *gerar_garantia(void) { return NULL; }
/* [ ] gerar_raise */
char *gerar_raise(void) { return NULL; }

/* Dia 4, issue 16 (Aretuza): Exceções personalizadas */
/* [ ] gerar_classe_erro */
char *gerar_classe_erro(void) { return NULL; }
/* [ ] gerar_super */
char *gerar_super(void) { return NULL; }

/* Dia 5, issue 17 (Ana): Eventos e callbacks */
/* [ ] gerar_parametro_bloco */
char *gerar_parametro_bloco(void) { return NULL; }
/* [ ] gerar_chamada_callback */
char *gerar_chamada_callback(void) { return NULL; }

/* Dia 5, issue 18 (Clara): Fibers */
/* [ ] gerar_fiber */
char *gerar_fiber(void) { return NULL; }
/* [ ] gerar_fiber_yield */
char *gerar_fiber_yield(void) { return NULL; }
/* [ ] gerar_loop */
char *gerar_loop(void) { return NULL; }

/* Dia 5, issue 19 (Sthefanny): Threads */
/* [ ] gerar_thread */
char *gerar_thread(void) { return NULL; }
/* [ ] gerar_value */
char *gerar_value(void) { return NULL; }
/* [ ] gerar_sleep */
char *gerar_sleep(void) { return NULL; }
/* [ ] gerar_escopo_constante */
char *gerar_escopo_constante(void) { return NULL; }
/* [ ] marcar_funcao_async */
char *marcar_funcao_async(void) { return NULL; }

/* Dia 5, issue 20 (Aretuza): Mutex */
/* [ ] gerar_mutex */
char *gerar_mutex(void) { return NULL; }
/* [ ] gerar_synchronize */
char *gerar_synchronize(void) { return NULL; }

/* Dia 6, issue 21 (Ana): Async */
/* [ ] gerar_async */
char *gerar_async(void) { return NULL; }
/* [ ] gerar_tarefa */
char *gerar_tarefa(void) { return NULL; }
/* [ ] gerar_wait */
char *gerar_wait(void) { return NULL; }

/* Dia 6, issue 22 (Clara): Ractors */
/* [ ] gerar_ractor */
char *gerar_ractor(void) { return NULL; }

/* Dia 6, issue 23 (Sthefanny): Referências e escopos */
/* [ ] gerar_global */
char *gerar_global(void) { return NULL; }
/* [ ] gerar_var_classe */
char *gerar_var_classe(void) { return NULL; }

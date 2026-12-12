# Relatório da Issue 25: teste dos 18 exemplos

## Como foi feito

- Transpilador compilado da `main` no commit `b48e793` (merge do PR #56), com Flex 2.6.4, Bison 3.8.2 e gcc.
- Cada `.rb` de `exemplos-origem` passou por `ruby2js` e foi executado no Node 22. A saída (stdout) foi comparada com a do Ruby.
- Ruby usado como referência: 3.0.2 e 3.3.6. Nos 17 exemplos que o Ruby consegue executar, as duas versões deram a mesma saída, e o 3.3.6 deu o mesmo resultado em 3 execuções seguidas (com o terminal em UTF-8, como no Windows).
- Entrada padrão: `metodos_e_parametros` recebeu `Caneta`, `2.5`, `4`, (Enter para o desconto padrão), `Pix` e `Lapis, Borracha`. `condicionais` rodou sem entrada, como o próprio arquivo prevê.
- Os arquivos originais estão com quebra de linha CRLF. Conferi que o transpilador se comporta igual com CRLF e com LF.
- Só testei no Linux, não no Windows.

## Resultado: 12 de 18 passam inteiros

### Passam inteiros (a saída bate com a do Ruby, linha a linha)

1. `colecoes_e_ranges`
2. `condicionais`
3. `eventos_e_callbacks`
4. `expressoes_e_operadores`
5. `fibers_e_corrotinas`
6. `metodos_e_parametros`
7. `mutex_e_sincronizacao`
8. `ola_mundo`
9. `sobrecarga_de_operadores`
10. `tipagem_dinamica`
11. `tipos_de_dados`
12. `variaveis_e_referencias`

### Falham (6)

| Exemplo | Como falha | Falhas abaixo |
|---|---|---|
| `excecoes_proprias` | erro de sintaxe no transpilador | 1, 2, 3, 4 |
| `lambdas_procs_e_delegacao` | erro de sintaxe no transpilador | 7, 8 |
| `repeticao_e_controle_de_fluxo` | erro de sintaxe no transpilador | 9 |
| `threads_e_concorrencia` | erro de sintaxe no transpilador | 9, 11 |
| `tratamento_de_excecoes` | o JS quebra na execução (`ReferenceError`, depois `RbTypeError`) | 5, 6 |
| `programacao_assincrona_e_ractors` | o JS gerado é inválido (`SyntaxError`) | 10 |

Para separar as causas, copiei cada exemplo e contornei a falha, uma por vez (só nas cópias, o repositório não foi tocado):

- `lambdas_procs_e_delegacao`: com as falhas 7 e 8 contornadas, a saída fica igual à do Ruby.
- `repeticao_e_controle_de_fluxo`: com a falha 9 contornada, a saída fica igual à do Ruby.
- `threads_e_concorrencia`: com a falha 9 contornada, a única diferença que sobra é a ordem das linhas (falha 11).
- `tratamento_de_excecoes`: com a falha 5 contornada, o programa só quebra na falha 6, e o resto da diferença é consequência dela.
- `excecoes_proprias`: não consegui confirmar a saída completa, porque a falha 3 faz o programa parar no meio mesmo com as outras contornadas.
- `programacao_assincrona_e_ractors`: com a falha 10 contornada, a saída é a esperada pela leitura do código, mas não pude comparar com o Ruby (ver "Limites desta verificação").

## Limites desta verificação

- `programacao_assincrona_e_ractors` não rodou no Ruby: a gem `async` não está instalada e não consegui instalá-la neste ambiente.
- O exemplo usa `Ractor#value`, que só existe no Ruby 3.5 ou mais novo (nas versões 3.0 e 3.3 dá `NoMethodError`). O exemplo `24_ractors` do repositório já avisa disso.
- Por isso o resultado desse exemplo vem da leitura do código, e não de uma comparação com o Ruby. Vale rodar o original no Ruby de vocês para confirmar a saída esperada.

---

# Issues para abrir

Cada bloco abaixo pode ser colado direto numa issue nova do GitHub.

## Falha 1: `rescue` e `ensure` direto no corpo do `def` dão erro de sintaxe

**Descrição:** o transpilador só aceita tratamento de exceção dentro de `begin ... end`. Em Ruby, um `def` pode ter `rescue` e `ensure` sem `begin`.

**Como reproduzir:**
```ruby
def f
  puts 1
ensure
  puts 2
end
f
```
O mesmo erro acontece com `rescue StandardError` no lugar do `ensure`.

**Esperado (Ruby):** imprime `1` e `2`.
**Obtido:** `erro de sintaxe na linha 3: syntax error`.
**Exemplo afetado:** `excecoes_proprias` (linhas 93–101 e 107–118).

## Falha 2: formas de `rescue` que não são aceitas

**Descrição:** a gramática (`resgates`, em `ruby2js.y`) só aceita `rescue Classe => variavel` na primeira cláusula. Ficam de fora:

- [ ] `rescue Classe => variavel` a partir da segunda cláusula
- [ ] `rescue => variavel` (sem classe)
- [ ] `rescue ClasseA, ClasseB => variavel` (várias classes)

**Como reproduzir:**
```ruby
begin
  puts 1
rescue ArgumentError => e
  puts 2
rescue TypeError => e
  puts 3
end
```
Os outros dois casos são `rescue => e` e `rescue ArgumentError, TypeError => e`, cada um num `begin` parecido.

**Esperado (Ruby):** imprime `1`.
**Obtido:** `erro de sintaxe na linha 5: syntax error` (linha 3 nos outros dois casos).
**Exemplo afetado:** `excecoes_proprias` (linhas 109–116, quatro cláusulas `rescue X => erro`).

## Falha 3: `raise` sem argumentos não relança a exceção

**Descrição:** o `raise` sozinho, dentro de um `rescue`, deveria relançar a exceção capturada.

- Com `rescue Classe => e`, o gerador escreve `rbRaise;` (sem chamar a função), então nada acontece e a exceção é engolida.
- Sem `=> e`, escreve `rbRaise()` e o runtime lança `RuntimeError: No current exception to reraise`.

**Como reproduzir:**
```ruby
class A
  def f
    begin
      raise ArgumentError, "x"
    rescue ArgumentError => e
      puts "r"
      raise
    end
  end
end
begin
  A.new.f
rescue ArgumentError => z
  puts z.message
end
```

**Esperado (Ruby):** imprime `r` e depois `x`.
**Obtido:** imprime só `r`.
**Exemplo afetado:** `excecoes_proprias` (linha 98).

## Falha 4: variável do `rescue` não é reconhecida em método de classe

**Descrição:** dentro de um método de classe, `erro.message` vira `rbChamar(this, 'erro')`, como se `erro` fosse um método. Fora de classes (no programa principal e em `def` soltos) funciona.

**Como reproduzir:**
```ruby
class A
  def f
    begin
      raise "x"
    rescue StandardError => erro
      puts erro.message
    end
  end
end
A.new.f
```

**Esperado (Ruby):** imprime `x`.
**Obtido:** `StandardError: undefined method 'erro' for #<A>`.
**Exemplo afetado:** `excecoes_proprias` (linha 97, `erro.titulo` dentro de uma interpolação).

## Falha 5: variável criada dentro do `begin` não existe no `else` nem depois do `end`

**Descrição:** o gerador declara a variável com `let` dentro do `try`, então ela some fora dele. Em Ruby, uma variável criada no `begin` vale até o fim do método ou do programa.

**Como reproduzir:**
```ruby
begin
  nota = 5
rescue ArgumentError
  puts "e"
else
  puts nota
end
```
Também falha com `puts nota` depois do `end`, e com `ensure` no lugar do `rescue`.

**Esperado (Ruby):** imprime `5`.
**Obtido:** `ReferenceError: nota is not defined`.
**Exemplo afetado:** `tratamento_de_excecoes` (linhas 52–68).

## Falha 6: `rescue TypeError` não captura os erros de tipo do runtime

**Descrição:** o runtime lança `RbTypeError`, mas o `rescue TypeError` vira `instanceof TypeError` (o `TypeError` do JavaScript), então não captura. Além disso, `e.class` imprime `RbTypeError` em vez de `TypeError`.

**Como reproduzir:**
```ruby
begin
  Float(nil)
rescue TypeError
  puts "tipo"
end
```

**Esperado (Ruby):** imprime `tipo`.
**Obtido:** `RbTypeError: can't convert nil into Float`, sem ser capturado.
**Exemplo afetado:** `tratamento_de_excecoes` (linha 62, para o registro com nota `nil`).

## Falha 7: `extend Forwardable` e `def_delegators` dentro de `class` não são aceitos

**Descrição:** a Issue 12 gera a delegação (`teste_delegacao.rb`), mas o corpo da classe não aceita `extend Forwardable` (erro de sintaxe) nem `def_delegators` (`'def_delegators' não é suportado no corpo da classe (só attr_reader)`).

**Como reproduzir:**
```ruby
require "forwardable"
class P
  def pagar
    "ok"
  end
end
class L
  extend Forwardable
  def initialize
    @p = P.new
  end
  def_delegators :@p, :pagar
end
puts L.new.pagar
```

**Esperado (Ruby):** imprime `ok`.
**Obtido:** `erro de sintaxe na linha 8: syntax error`.
**Exemplo afetado:** `lambdas_procs_e_delegacao` (linhas 43 e 47).

## Falha 8: `objeto.method(:nome)` não funciona

**Descrição:** `method(:nome)` sem receptor funciona, mas com receptor (`obj.method(:nome)`) o gerador escreve `rbChamar(obj, 'method', ...)` e o runtime não conhece `method`.

**Como reproduzir:**
```ruby
class A
  def f(x)
    x + 1
  end
end
m = A.new.method(:f)
puts m.call(1)
```

**Esperado (Ruby):** imprime `2`.
**Obtido:** `StandardError: undefined method 'method' for #<A>`.
**Exemplo afetado:** `lambdas_procs_e_delegacao` (linha 76).

## Falha 9: strings literais vizinhas e continuação de linha com `\`

**Descrição:** o transpilador não aceita dois literais de string lado a lado (que o Ruby junta em um só), nem com `\` no fim da linha.

**Como reproduzir:**
```ruby
puts "ab" "cd"
```
```ruby
puts "a" \
  "b"
```

**Esperado (Ruby):** imprime `abcd` e `ab`.
**Obtido:** `erro de sintaxe na linha 1: syntax error` (linha 2 no segundo caso).
**Exemplos afetados:** `repeticao_e_controle_de_fluxo` (linhas 47–48 e 121–122) e `threads_e_concorrencia` (linhas 76–77).

## Falha 10: `await` dentro de bloco de `times`, `each` ou `map` gera JS inválido

**Descrição:** quando o bloco de um iterador contém `sleep`, `value` ou `wait`, o gerador escreve `await` dentro de uma função que não é `async`, e o Node recusa o arquivo (`SyntaxError`). A limitação aparece em vários contextos.

**Como reproduzir:**
```ruby
3.times do |i|
  sleep(0.01)
  puts i
end
```
```ruby
require "async"
Async do |parent|
  a = parent.async do
    3.times do |e|
      puts e
      parent.sleep(0.2)
    end
    "fim"
  end
  puts a.wait
end
```
```ruby
ts = [Ractor.new { 1 }, Ractor.new { 2 }]
ts.each { |t| puts t.value }
```

**Esperado (Ruby):** o primeiro imprime `0`, `1`, `2`. Os outros dois dependem da gem `async` e do Ruby 3.5, mas o JS gerado deveria ser válido nos três casos.
**Obtido:** `SyntaxError: Unexpected identifier 'rbSleep'` (e `'rbChamar'` nos outros dois).
**Exemplo afetado:** `programacao_assincrona_e_ractors` (linhas 31–33, 40–42 e 71–73).

## Falha 11: `Thread.new` roda o corpo na criação, e o Ruby só depois

**Descrição:** o `RbThread` executa o corpo no construtor (o comentário do runtime diz "Thread começa a rodar na criação"). No Ruby, a thread principal continua primeiro e a nova thread só avança quando a principal bloqueia (`value`, `join`, `sleep`). Por isso a ordem das linhas na saída muda.

**Como reproduzir:**
```ruby
t = Thread.new do
  puts "a"
  1
end
puts "b"
puts t.value
```

**Esperado (Ruby 3.0.2 e 3.3.6; o 3.3.6 repetiu o resultado em 5 execuções):** `b`, `a`, `1`.
**Obtido:** `a`, `b`, `1`.
**Exemplo afetado:** `threads_e_concorrencia` (no Ruby, as linhas `[Vendas] Iniciando processamento...` saem depois de `Todas as tarefas foram iniciadas`; no Node, antes).

## Falha 12 (extra): `Thread#join` não existe

**Descrição:** achei ao testar a falha 11. Nenhum dos 18 exemplos usa `join`, mas é um uso muito comum. `rbChamar(t, 'join')` cai no `join` de Array e quebra.

**Como reproduzir:**
```ruby
Thread.new { puts "a" }.join
puts "fim"
```
O mesmo acontece com `t.join` e com `threads.each(&:join)`.

**Esperado (Ruby):** imprime `a` e `fim`.
**Obtido:** imprime `a` e depois `TypeError: a.flat is not a function`.
**Exemplo afetado:** nenhum dos 18.

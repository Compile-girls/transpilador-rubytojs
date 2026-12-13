# transpilador-rubytojs

Transpilador de Ruby para JavaScript feito com Flex e Bison, para a disciplina de Compiladores. Ele lê um arquivo `.rb` e gera um `.js` que roda no Node.js. O `.js` usa o runtime `src/ruby_runtime.js`, que reproduz o comportamento do Ruby (impressão de `Float`, `nil` e hashes, exceções, threads, fibers...).

Os 18 programas de exemplo da disciplina foram transpilados para JavaScript e executados com sucesso no Node.js por meio de um executor próprio. O relatório do teste está em [tests/relatorio-issue-25.md](tests/relatorio-issue-25.md). O transpilador **não cobre todo o Ruby**: veja [Limitações conhecidas](#limitações-conhecidas).

## Requisitos

- `flex`, `bison` e `gcc` (testado com Flex 2.6.4, Bison 3.8.2 e gcc no Linux)
- Node.js 18 ou superior (testado com a versão 22)
- Ruby é opcional: só serve para comparar a saída nos testes

Só foi testado no Linux. No Windows, rode os mesmos comandos num terminal que tenha as três ferramentas (como WSL ou MSYS2).

## Como compilar

```bash
cd src
bison -d ruby2js.y
flex ruby2js.l
gcc ruby2js.tab.c lex.yy.c -o ruby2js
```

Isso gera o executável `src/ruby2js`. A compilação não mostra avisos. A gramática declara `%expect 48`: são 48 conflitos shift/reduce conhecidos (explicados em `src/ruby2js.y`). Se você mexer na gramática e o número mudar, o Bison dá erro e mostra quantos encontrou.

## Como usar

```bash
cd src
mkdir -p ../build
./ruby2js ../tests/exemplos/01_puts_basico.rb ../build/01_puts_basico.js
node ../build/01_puts_basico.js
```

O uso é `ruby2js entrada.rb saida.js`.

- **Onde salvar o `.js`:** o arquivo gerado carrega o runtime com `require('../src/ruby_runtime.js')`. Por isso ele precisa ficar numa pasta ao lado de `src/`, como `build/`. Em outro lugar o Node não encontra o runtime.
- **Entrada do programa:** o `gets` lê da entrada padrão, então use `node ../build/programa.js < entrada.txt`.
- **Erros:** se o Ruby tiver algo que o transpilador não entende, ele mostra `erro de sintaxe na linha N`, devolve código de saída 1 e deixa o `.js` vazio. Uso errado ou arquivo que não existe devolve código 2.

Exemplo. Este programa Ruby:

```ruby
def saudacao(nome)
  "Olá, #{nome}!"
end

puts saudacao("Clara")
[1, 2, 3].each do |n|
  puts n * 2
end
```

vira este JavaScript:

```javascript
'use strict';
Object.assign(globalThis, require('../src/ruby_runtime.js'));

(async () => {
  function saudacao(nome) {
    return `Olá, ${rbToS(nome)}!`;
  }
  rbPuts(saudacao(`Clara`));
  rbCada([1, 2, 3], (n) => {
    return rbPuts(rbMultiplicar(n, 2));
  });
})();
```

## Testes

Execute os comandos a partir da pasta raiz do projeto (`transpilador-rubytojs`):

```bash
bash tests/run_exemplos.sh          # compila e testa os 50 exemplos de desenvolvimento
bash tests/run_origem.sh            # compila e executa os 18 exemplos originais da disciplina
bash tests/run_origem.sh --comparar # compara as saídas Ruby e JavaScript dos 18 exemplos
node tests/runtime_smoke.js         # executa os testes do runtime
```

Os 50 exemplos de `tests/exemplos/` foram desenvolvidos para testar diferentes funcionalidades e casos do transpilador. O `run_exemplos.sh` transpila cada arquivo Ruby, executa o JavaScript gerado no Node.js e compara sua saída com o arquivo `.out` correspondente. Quando o Ruby está instalado, também tenta comparar a saída do programa original com a saída gerada. Essa comparação depende de o ambiente Ruby conseguir executar cada exemplo.

Os 18 arquivos de `tests/origem/` correspondem aos exemplos originais da disciplina, utilizados para verificar o funcionamento do transpilador com esses programas. O `run_origem.sh` transpila e executa os arquivos no Node.js, utilizando as entradas predefinidas de `tests/entradas/origem/` quando disponíveis. Para responder diretamente pelo terminal, use:

```bash
bash tests/run_origem.sh --interativo
```

Para executar apenas um exemplo, informe seu nome após `--arquivo`, sem a extensão `.rb`:

```bash
bash tests/run_origem.sh --arquivo condicionais
```

A opção `--comparar` executa o programa Ruby original e o JavaScript gerado com a mesma entrada, verifica se ambos terminam sem erro e compara suas saídas padrão. Também pode ser combinada com `--arquivo` para comparar somente um exemplo:

```bash
bash tests/run_origem.sh --comparar --arquivo condicionais
```

### Dependências específicas dos exemplos Ruby

Alguns exemplos dependem de recursos que não estão disponíveis em todas as versões do Ruby ou de bibliotecas externas:

- `13_arrays_hashes` utiliza a sintaxe abreviada de rótulos de hash (`{ a:, b: }`), que exige Ruby 3.1 ou superior.
- `23_async` utiliza a gem `async`, que pode ser instalada com `gem install async`.
- `24_ractors` utiliza `Ractor#value`, disponível a partir do Ruby 3.5.
- O exemplo original `programacao_assincrona_e_ractors` também utiliza a gem `async` e `Ractor#value`. Para executá-lo integralmente no Ruby, é necessário instalar a gem e utilizar Ruby 3.5 ou superior.

O Ruby é opcional para compilar e executar o JavaScript gerado. Essas dependências são necessárias somente quando se deseja executar os programas Ruby originais para comparação. A versão Ruby 4.0.10 foi utilizada especificamente na rodada de comparação que validou o exemplo original com Ractors, não sendo um requisito geral do projeto.

Os testes gerais registrados no projeto utilizaram Ruby 3.0.2 e Ruby 3.3.6 como versões de referência para os exemplos compatíveis com esses ambientes. Na rodada de comparação dos 18 exemplos originais, realizada em 12 de dezembro de 2026, foram obtidas 18 saídas equivalentes, sem diferenças e sem casos não comparáveis, utilizando Ruby 4.0.10 e Node.js 26.14.0.

### Observação sobre quebras de linha

Se o repositório estiver com quebra de linha CRLF (checkout no Windows), o `run_exemplos.sh` pode não funcionar. Nesse caso, execute os testes em uma cópia com finais de linha LF ou utilize um ambiente Linux, como o WSL.

Para executar o script em uma cópia temporária convertida para LF, utilize:

```bash
T=$(mktemp -d) && cp -r src tests "$T/" && find "$T" -type f \( -name '*.rb' -o -name '*.out' -o -name '*.in' -o -name '*.sh' -o -name '*.y' -o -name '*.l' -o -name '*.js' \) -exec sed -i 's/\r$//' {} + && bash "$T/tests/run_exemplos.sh"; rm -rf "$T"
```

## Recursos do Ruby suportados

Tudo abaixo foi testado e dá a mesma saída que o Ruby 3.0.2 (os testes 39 a 49 comparam mais de 550 linhas de saída com o Ruby). As exceções são o `async` e o `Ractor`, conferidos contra a saída esperada, porque a gem `async` e o `Ractor#value` não estavam disponíveis no Ruby usado nos testes.

**Saída e entrada**
- `puts`, `print`, `p`, `pp`, `printf`, `putc` e `warn`, com vários argumentos; `puts` de array e de `nil`.
- `$stdout.puts`, `$stdout.print`, `$stdout.write`, `$stdout << x`, `STDOUT` e `$stderr`.
- Interpolação `#{...}` com qualquer expressão; aspas simples e duplas; escapes (`\n`, `\t`, `\\`, `\"`); `%w[...]` e `%i[...]`; literais vizinhos (`"a" "b"`) e `\` no fim da linha.
- `format`, `sprintf` e `"%d" % x` com `%d %f %s %x %o %b %e`, largura, precisão, `-`, `+` e `0`.
- `gets`, com `.chomp`, `.to_i` e `.to_f`; `exit` e `abort`.
- `require` e `require_relative` são aceitos e ignorados.

**Tipos e operadores**
- Integer (sem limite de tamanho: `2 ** 100` e `12345678901234567890 * 98765432109876543210` dão o resultado exato), Float (imprime `200.0` como o Ruby, `Float::INFINITY`, `NaN`), String, Symbol, `nil`, `true`/`false`, Array, Hash e Range (também abertos: `(1..)`, `lista[-2..]`).
- Literais `1_000`, `1e3`, `0xff`, `0b101` e `0o17`.
- `+ - * / % **`, com divisão inteira e resto como no Ruby (`-7 / 2` dá `-4`); `== != < > <= >= <=> ===`; `& | ^ ~ >>`; `&&`, `||`, `!`, `and`, `or` e `not`; navegação segura `&.`.
- Atribuição composta `+= -= *= /= %= **= ||= &&=`, também em atributo (`obj.x += 1`); atribuição múltipla (`a, b = b, a`, `a, *resto = lista`, `x[0], x[1] = x[1], x[0]`).
- `Math` (`sqrt`, `hypot`, `log`, `sin`, `cbrt`, `PI`...), `Integer("42")`, `Integer("ff", 16)`, `Float("1.5")`, `String(42)`, `Array(x)`, `rand`.

**Variáveis e escopo**
- Variáveis locais, globais (`$x`), constantes, de instância (`@x`) e de classe (`@@x`).
- O `def` não enxerga as variáveis de fora; blocos e lambdas enxergam (closures).

**Controle de fluxo**
- `if`/`elsif`/`else`, `unless`/`else`, ternário, `if`, `unless`, `while` e `until` no fim da linha (`x += 1 while x < 5`, `begin ... end while`).
- `case`/`when` com valores, vários valores, faixas, classes e lambdas (`when ->(n) { n.even? }`); `case` sem valor.
- `while`, `until`, `for ... in` (com ou sem `do`), `loop do`, `break`, `next` e `redo`; `break valor` e `next valor` em blocos (`x = loop do break 5 end`); `=begin`/`=end`.
- `a or return`, `x = Integer("z") rescue -1`.

**Métodos, blocos e lambdas**
- `def` com valor padrão, `*resto`, argumentos nomeados (`k:`, `k: 1`, `**opcoes`) e `&bloco`; `def f(x) = expr` (também `def initialize(v) = @v = v`, `def self.zero = new(0)` e `def f = raise("x")`); `def f a, b` (sem parênteses); `yield` e `block_given?`; retorno implícito e `return a, b`; recursão; nomes com `?` e `!`; `method(:nome)` para métodos seus.
- Chamada com objeto e sem parênteses: `lista.push 3`, `$stdout.puts "a"`, `h.fetch :a, 0`, `puts lista.join ", "`.
- `->(x) { }`, `lambda`, `proc`, `Proc.new`, `.call`, `.()`, `l[1]` e composição com `>>`; `map(&:to_s)`, `reduce(:+)`.
- Parâmetros de bloco com `|a, (b, c)|` e `|primeiro, *resto|`.

**Classes e módulos**
- `class`, `initialize`, `attr_reader`, `attr_writer`, `attr_accessor`, métodos setter (`def x=(v)`), herança (`<`) e `super` (com e sem argumentos), métodos de classe (`def self.x`), constantes (`A::K`), classes e módulos dentro de classes e módulos, `to_s` (usado por `puts` e pela interpolação), `obj.class`, `.superclass` e `.ancestors` (com os módulos).
- `module`, `include`, `extend`, `extend self`, `module_function`, o gancho `self.included(base)` e `Comparable` (a partir de `<=>`, com `between?` e `clamp`); `include Enumerable` numa classe que define `each`.
- `private`, `protected` e `public` (sozinhos, com `:nome` ou antes de um `def`) com o erro `NoMethodError` de verdade na chamada com objeto.
- `alias`, `alias_method`, `define_method`, `class << self`, `def objeto.metodo`, variável de instância no corpo da classe (`@n = 0`), reabrir uma classe sua ou do Ruby (`class String`, `class Integer`, `class Array`...).
- Sobrecarga de `+ - * / % ** == < > <= >= <=> [] []= << -@ & | ^ ~ >>` e de `===` (usado pelo `when`).
- `method_missing`, `respond_to_missing?` e `respond_to?`; `extend Forwardable` com `def_delegators` e `def_delegator`.

**Exceções**
- `begin`/`rescue`/`else`/`ensure`, também direto no corpo do `def`; vários `rescue`; `rescue A, B => e`; `retry`.
- `raise` com texto, com classe, com classe e mensagem e com `Classe.new(msg)`; `raise` sozinho dentro do `rescue`; `catch`/`throw`.
- Classes de erro próprias (`class MeuErro < StandardError`), `e.message` e `e.class`; `StandardError`, `RuntimeError`, `ArgumentError`, `TypeError`, `ZeroDivisionError`, `NoMethodError`, `NameError`, `KeyError`, `IndexError`, `RangeError`, `FrozenError` e `NotImplementedError`. `e.backtrace` devolve uma lista vazia.

**Coleções e strings**
- Array, Hash, Range e String têm quase todos os métodos do dia a dia: `map`, `select`, `reject`, `inject`/`reduce`, `sum`, `min`/`max` (também `min(2)`), `min_by`/`max_by`, `sort`, `sort_by`, `group_by`, `partition`, `tally`, `zip`, `flatten`, `uniq`, `compact`, `rotate`, `take_while`, `each_slice`, `each_cons`, `each_with_object`, `flat_map`, `filter_map`, `chunk_while`, `slice_when`, `cycle`, `combination`, `permutation`, `product`, `transpose`, `dig`, `fetch`, `merge`, `transform_values`, `transform_keys`, `to_h`, `invert`, `slice`, `except`, `center`, `ljust`, `rjust`, `gsub` e `sub` (com texto, não com regex), `tr`, `delete`, `squeeze`, `count`, `index`, `chars`, `lines`, `succ`, `ord`, `capitalize`, `swapcase`, `start_with?`, `end_with?`, `delete_prefix`, `delete_suffix` e muitos outros. Os testes 42, 43 e 44 mostram os que foram conferidos.
- Quem espera um bloco e não o recebe (`cycle`, `each_char`, `each_slice(2).to_a`, `reverse_each.to_a`, `each_with_index.map`) devolve a lista, como o enumerador do Ruby.
- `(1..Float::INFINITY).lazy.map { }.select { }.first(3)`: `lazy` com `map`, `select`, `reject`, `take_while`, `take`, `first`, `to_a` e `force`.
- Os métodos com `!` em strings (`upcase!`, `<<`, `concat`, `insert`, `replace`, `clear`...) funcionam quando o texto está numa variável: `s << "b"` muda `s`.

**Concorrência**
- Fiber: `Fiber.new`, `resume` e `Fiber.yield`.
- Thread: `Thread.new(args) { }`, `value`, `join` (também `threads.each(&:join)` e `threads.map(&:value)`), `sleep` e `Process.clock_gettime(Process::CLOCK_MONOTONIC)`. A thread principal segue até a primeira espera antes de a nova thread começar, que é o que o Ruby costuma fazer.
- Mutex: `Mutex.new` e `synchronize`.
- Gem `async`: `require "async"`, `Async do |parent|`, `parent.async`, `parent.sleep` e `tarefa.wait`.
- Ractor: `Ractor.new(args) { |x| }` e `value`.
- Quem espera (`sleep`, `join`, `value`, `wait`, `synchronize`) vira `async` no JavaScript sozinho: `def`, lambdas, blocos de thread e blocos de `each`, `times`, `map`, `each_with_index`, `select`, `filter`, `reject`, `upto` e `downto`.

## Limitações conhecidas

Esta lista foi montada rodando trechos de Ruby no transpilador e comparando com o Ruby. Ela não é completa: o que não aparece em "Recursos suportados" deve ser tratado como não suportado.

### 1. Sintaxe que o transpilador não entende

O transpilador mostra a linha do erro (`erro de sintaxe na linha N`, `erro léxico` ou `erro na linha N` com o motivo), devolve código de saída 1 e deixa o `.js` vazio.

- **Regex:** literais `/.../`, `=~`, `when /regex/`, `scan`, `match` e `gsub`/`split` com regex.
- **Textos e símbolos:** heredoc (`<<~`); `:"a b"`; `?a`; `{ "a": 1 }`.
- **Pattern matching:** `case`/`in`.
- **Atribuição e expressões:** `a = *1..3` (o `[*1..3]` funciona); `c ? a = 1 : b = 2` (atribuição dentro do ternário); `x = p(5)` (o `p` com valor devolvido só vale como instrução); `r = while ... end` (o `while` não devolve valor); `|i; x|` (variável local de bloco).
- **Chamada sem parênteses:** uma chamada de função sem objeto dentro de outra (`puts g 1, 2`); a com objeto (`lista.push 3`) vale como instrução, depois de `=` e dentro de `puts`, `print` e `p`, mas em outros lugares (dentro de uma lista ou de um argumento de método) use parênteses.
- **Corpo da classe:** só valem declarações (`def`, `attr_*`, `include`, `extend`, `alias`, `define_method`, `private`, `@n = 0`, classes aninhadas). Um `puts`, um `if` ou um `each` solto no corpo da classe (inclusive `define_method` dentro de um `each`) dá erro de sintaxe. `private_class_method` e `private_constant` são aceitos mas não fazem nada.
- **Operadores:** `+x` (mais unário) dá erro de sintaxe; `-x` funciona.

### 2. Compila, mas dá erro ao rodar

O `.js` é gerado, mas o Node para com `undefined method 'x' for ...` ou `ReferenceError`, porque o runtime não tem o método:

- **Classes que não existem:** `Struct`, `Set`, `Queue`, `ConditionVariable`, `Time`, `File`, `Rational` e `Complex` (`2 ** -1` dá `0.5` em vez de `1/2`).
- **Concorrência:** `Thread.current`, `Thread#alive?` e `Ractor#take`.
- **Funções do Ruby:** `method(:+)` de operador embutido (`5.method(:+)`), `defined?`, `__method__`, `at_exit`, `binding` e `caller`.
- **Variável que não existe** vira uma chamada de método: `puts fooo` só falha ao rodar, não ao transpilar.
- O que não aparece em "Recursos suportados", como `scan`, `unpack`, `encoding` e `ObjectSpace`.

### 3. Roda, mas o resultado é diferente do Ruby

- **Strings sem identidade:** são valores do JavaScript. `s << "b"` e os métodos com `!` mudam só a variável que está à esquerda: um método que recebe a string e a muda (`def mut(s) s << "!" end`) não altera a variável de quem chamou, e duas strings iguais são sempre `equal?`. Também não dá para congelar uma string (`"a".freeze.frozen?` dá `false`).
- **Arrays como chave de hash:** `{ [1, 2] => "a" }[[1, 2]]` dá `nil`, porque a chave é comparada por identidade.
- **`x = a or b`:** o transpilador lê como `x = (a or b)`; o Ruby lê como `(x = a) or b`.
- **`super` e módulos:** o `super` de um método de classe pula o método do módulo incluído (a ordem `Q`, `M`, `P` vira `Q`, `P`), e `super` dentro de um método de módulo dá erro ao rodar.
- **`begin ... end while`** com `break` ou `next` dentro do corpo.
- **`private` e `protected`:** só são conferidos quando o programa tem essas palavras, e só na chamada com objeto (`obj.metodo`); uma chamada sem objeto (`metodo`) nunca é bloqueada.
- **Mensagens de erro:** o texto do `NoMethodError` de um método privado ou protegido não é igual ao do Ruby (`protected method 'v' called for an ...`).
- **`!obj` numa classe com `def !`:** o `!` continua sendo o do JavaScript (sempre `false` para um objeto), então o `def !` não é chamado.
- **Números:** `rand` não segue a sequência do Ruby (nem com `srand`); `format("%.2f", x)` em empates decimais como `2.675` pode diferir do Ruby na última casa.
- **Ordem de `sort_by`** com chaves iguais pode diferir do Ruby; `respond_to?` em tipos embutidos é aproximado.
- **`e.backtrace`** devolve uma lista vazia.
- **Reabrir classes:** reabrir uma classe para acrescentar ou trocar métodos funciona, mas o `super` dentro de um método de uma classe reaberta dá erro ao rodar e trocar o `initialize` na reabertura não tem efeito.
- **Await em outros blocos:** o bloco que espera algo (`sleep`, `join`) só funciona em `each`, `times`, `map`, `each_with_index`, `select`, `filter`, `reject`, `upto`, `downto`, `loop`, `Thread.new` e `parent.async`. Num bloco passado a um `def` seu com `yield`, o JavaScript gerado é inválido.
- **Threads:** são cooperativas (`async`/`await`): só trocam de uma para outra quando esperam (`sleep`, `join`, `value`, `synchronize`). Código que só calcula não é intercalado, e a ordem da saída de threads que não esperam pode diferir da do Ruby.

## Estrutura

- `src/ruby2js.l`: léxico (Flex)
- `src/ruby2js.y`: gramática (Bison) e geração do JavaScript
- `src/ruby_runtime.js`: runtime usado pelo JavaScript gerado
- `tests/exemplos/`: 50 programas Ruby de teste criados durante o desenvolvimento, com a saída esperada (`.out`) e a entrada (`.in`), quando há
- `tests/run_exemplos.sh`: roda os 50 programas de `tests/exemplos`
- `tests/origem/`: 18 programas originais desenvolvidos anteriormente para a disciplina
- `tests/run_origem.sh`: roda os 18 programas de `tests/origem`
- `tests/entradas/origem/`: entradas predefinidas para os programas originais que solicitam dados
- `tests/testes_avulsos/`: testes pontuais realizados durante o desenvolvimento
- `tests/runtime_smoke.js`: testes do runtime
- `tests/relatorio-issue-25.md`: relatório dos testes dos 18 exemplos originais da disciplina

## Licença

MIT, veja [LICENSE](LICENSE).

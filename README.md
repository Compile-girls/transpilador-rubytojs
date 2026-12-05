# transpilador-rubytojs
Transpilador de Ruby para JavaScript feito com Flex e Bison.

## Requisitos
- flex, bison e gcc
- Node.js 18 ou superior

## Compilar
```bash
cd src
bison -d ruby2js.y
flex ruby2js.l
gcc ruby2js.tab.c lex.yy.c -o ruby2js
```

## Usar
```bash
./ruby2js ../examples/exemplo.rb ../build/exemplo.js
node ../build/exemplo.js
```

## Estrutura
- `src/`: léxico (`.l`), gramática (`.y`) e runtime em JavaScript
- `tests/`: testes do runtime (`node tests/runtime_smoke.js`)
- `examples/`: programas Ruby de exemplo

## Estado
Em desenvolvimento.

## Licença
MIT, veja [LICENSE](LICENSE).

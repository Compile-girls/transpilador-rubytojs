// Teste de fumaça do ruby_runtime.js: node testes/runtime_smoke.js
// Uma verificação por item do runtime e por variação do MAPA (Dias 1 a 6).
'use strict';
const assert = require('assert');
const rt = require('../src/ruby_runtime.js');
const { RbFloat, rbFloat, rbDividir, rbResto, rbToS, rbInspect, rbClasse, rbSimbolo, RbHash,
  RbRange, rbFormat, rbIgual, rbVerdadeiro } = rt;

let ok = 0;
function t(nome, fn) {
  try { const r = fn(); if (r && r.then) return r.then(() => { ok++; }, (e) => falha(nome, e)); ok++; }
  catch (e) { falha(nome, e); }
}
function falha(nome, e) { console.error('FALHOU:', nome, '->', e.message); process.exitCode = 1; }
const s = (x) => rbToS(x);

// issue 3
t('float imprime 200.0', () => assert.strictEqual(s(rbFloat(200)), '200.0'));
t('divisão inteira arredonda para baixo', () => assert.strictEqual(rbDividir(-7, 2), -4));
t('divisão por zero (int)', () => assert.throws(() => rbDividir(1, 0), /divided by 0/));
t('float / 0 = Infinity', () => assert.strictEqual(s(rbDividir(rbFloat(1), 0)), 'Infinity'));
t('resto com negativos', () => { assert.strictEqual(rbResto(-7, 3), 2); assert.strictEqual(rbResto(7, -3), -2); });
t("'%.2f' % x", () => assert.strictEqual(rbResto('%.2f', 3.14159), '3.14'));
t('resto de Float (fmod, sinal do divisor)', () => { assert.strictEqual(s(rbResto(1, rbFloat(0.1))), '0.09999999999999995'); assert.strictEqual(s(rbResto(rbFloat(7.5), 2)), '1.5'); assert.strictEqual(s(rbResto(rbFloat(-7.5), 2)), '0.5'); assert.strictEqual(s(rbResto(10, rbFloat(3))), '1.0'); });
t('divisão: Integer x Float', () => { assert.strictEqual(rbDividir(17, 5), 3); assert.strictEqual(s(rbDividir(17, rbFloat(5))), '3.4'); assert.strictEqual(s(rbDividir(6, rbFloat(2))), '3.0'); });
t('multiplicar: Integer x Float', () => { assert.strictEqual(rt.rbMultiplicar(3, 4), 12); assert.strictEqual(s(rt.rbMultiplicar(3, rbFloat(1.5))), '4.5'); assert.strictEqual(s(rt.rbMultiplicar(rbFloat(2), 3)), '6.0'); });
t('multiplicar: String * Integer', () => { assert.strictEqual(rt.rbMultiplicar('-', 3), '---'); assert.strictEqual(rt.rbMultiplicar('ab', 0), ''); assert.throws(() => rt.rbMultiplicar('a', -1), /negative argument/); assert.throws(() => rt.rbMultiplicar(1, 'a'), /String can't be coerced into Integer/); });
t('potência', () => { assert.strictEqual(rt.rbPotencia(2, 10), 1024); assert.strictEqual(rt.rbPotencia(2, rt.rbPotencia(3, 2)), 512); assert.strictEqual(s(rt.rbPotencia(2, rbFloat(3))), '8.0'); assert.strictEqual(s(rt.rbPotencia(rbFloat(2), 3)), '8.0'); assert.strictEqual(s(rt.rbPotencia(2, -1)), '0.5'); });
t('menos unário mantém o tipo', () => { assert.strictEqual(rt.rbNegar(5), -5); assert.strictEqual(s(rt.rbNegar(rbFloat(200))), '-200.0'); assert.strictEqual(s(rt.rbNegar(rt.rbNegar(rbFloat(2.5)))), '2.5'); assert.throws(() => rt.rbNegar(null), /undefined method '-@'/); });
t('+ e - com Float (rbSomarOp, rbSubtrairOp)', () => { assert.strictEqual(s(rt.rbSomarOp(rbFloat(2.5), rbFloat(2.5))), '5.0'); assert.strictEqual(s(rt.rbSubtrairOp(rbFloat(5), 5)), '0.0'); assert.strictEqual(rt.rbSomarOp(2, 3), 5); });
// issue 5
t('class', () => { assert.strictEqual(s(rbClasse(150)), 'Integer'); assert.strictEqual(s(rbClasse(rbFloat(150.75))), 'Float'); assert.strictEqual(s(rbClasse(null)), 'NilClass'); });
t('inspect', () => {
  assert.strictEqual(
    rbInspect(['a', rbSimbolo('b'), null]),
    '["a", :b, nil]'
  );

  assert.strictEqual(
    rbInspect(RbHash.de([[rbSimbolo('a'), 1], ['k', 2]])),
    '{:a=>1, "k"=>2}'
  );
});
t('class de uma classe é Class', () => assert.strictEqual(s(rbClasse(rbClasse(1))), 'Class'));
t('inspect escapa #{ como o Ruby', () => { assert.strictEqual(rbInspect('#{x} # só'), '"\\#{x} # só"'); });
// issue 6
t('0 e "" são verdadeiros', () => { assert(rbVerdadeiro(0)); assert(rbVerdadeiro('')); assert(!rbVerdadeiro(null)); });
t('igualdade', () => { assert(rbIgual(1, rbFloat(1))); assert(rbIgual([1, 2], [1, 2])); assert(!rbIgual(null, false)); });
// issue 7
t('rbCasa', () => { assert(rt.rbCasa(new RbRange(1, 5), 3)); assert(!rt.rbCasa(new RbRange(1, 5), 9)); assert(rt.rbCasa(rbClasse(1), 4)); assert(rt.rbCasa('a', 'a')); assert(!rt.rbCasa(1, 2)); class K {} assert(rt.rbCasa(K, new K())); });
t('range de números não casa com string', () => assert(!rt.rbCasa(new RbRange(1, 10), '5')));
// issue 9
t('hash com padrão e +=', () => { const h = new RbHash(0); rt.rbDefinirIndice(h, 'a', rt.rbIndice(h, 'a') + 1); assert.strictEqual(rt.rbIndice(h, 'a'), 1); });
t('índice negativo e fora do limite', () => { assert.strictEqual(rt.rbIndice([1, 2, 3], -1), 3); assert.strictEqual(rt.rbIndice([1], 5), null); });
t('delete, include?, take, join', () => { const a = [1, 2, 3]; assert.strictEqual(rt.rbRemover(a, 2), 2); assert.strictEqual(rt.rbRemover(a, 9), null); assert(rt.rbIncluir(a, 3)); assert.deepStrictEqual(rt.rbTomar(a, 10), [1, 3]); assert.strictEqual(rt.rbJuntar(['a', 'b'], ', '), 'a, b'); });
// issue 10
t('range', () => { const r = new RbRange(1, 5, true); assert.deepStrictEqual(r.toArray(), [1, 2, 3, 4]); assert(!rt.rbCobre(r, 5)); assert(rt.rbEntre(5, 1, 5)); assert(rt.rbVazio(new RbRange(5, 1))); });
t('cada/mapear em hash e range', () => { assert.deepStrictEqual(rt.rbMapear(new RbRange(1, 3), (x) => x * 2), [2, 4, 6]); assert.deepStrictEqual(rt.rbMapear(RbHash.de([['a', 1]]), (k, v) => k + v), ['a1']); });
t('count sem arg, com arg e com bloco', () => { const a = [true, false, true]; assert.strictEqual(rt.rbContar(a), 3); assert.strictEqual(rt.rbContar(a, true), 2); assert.strictEqual(rt.rbContar(a, (x) => x), 2); });
t('sum de vazio, de floats; max de vazio', () => { assert.strictEqual(rt.rbSomar([]), 0); assert.strictEqual(s(rt.rbSomar([rbFloat(1), 2])), '3.0'); assert.strictEqual(rt.rbMax([]), null); assert.strictEqual(rt.rbMax([3, 9, 2]), 9); });
t('select em hash devolve hash', () => assert(rt.rbSelecionar(RbHash.de([['a', 1], ['b', 2]]), (k, v) => v > 1) instanceof RbHash));
t('format', () => { assert.strictEqual(rbFormat('%.2f', 2), '2.00'); assert.strictEqual(rbFormat('%05.1f|%d|%s|%%', 3.14159, 7.9, 'x'), '003.1|7|x|%'); assert.strictEqual(rbFormat('%-4s|%4s', 'a', 'b'), 'a   |   b'); });
t('shift em vazio', () => assert.strictEqual(rt.rbShift([]), null));
// issue 11
t('strings', () => { assert.strictEqual(rt.rbChomp('ab\n'), 'ab'); assert.deepStrictEqual(rt.rbSplit(' a  b '), ['a', 'b']); assert.deepStrictEqual(rt.rbSplit('a,b,,', ','), ['a', 'b']); assert.strictEqual(rt.rbParaI('12abc'), 12); assert.strictEqual(rt.rbParaI('abc'), 0); assert.strictEqual(s(rt.rbParaF('3.5x')), '3.5'); assert.strictEqual(rt.rbTr('1.50', '.', ','), '1,50'); });
// issue 12
t('rbChamar e &:sym', () => { assert.deepStrictEqual([' a ', 'b '].map(rt.rbBlocoSimbolo('strip')), ['a', 'b']); assert.strictEqual(rt.rbChamar([1, 2], 'size'), 2); });
t('first(n) e bloco sem retorno (issue 9)', () => { assert.deepStrictEqual(rt.rbPrimeiro([1, 2, 3], 2), [1, 2]); assert.strictEqual(rt.rbPrimeiro([]), null); const h = rt.rbHashComPadrao((hh, k) => { hh.set(k, []); }); rt.rbIndice(h, 'x').push(1); assert.deepStrictEqual(rt.rbIndice(h, 'x'), [1]); });
t('hash com bloco', () => { const h = rt.rbHashComPadrao((hh, k) => hh.set(k, [])); rt.rbIndice(h, 'x').push(1); assert.deepStrictEqual(rt.rbIndice(h, 'x'), [1]); });
t('hash com bloco de dois parâmetros guarda o valor criado', () => { const h = rt.rbHashComPadrao((hash, usuario) => rt.rbDefinirIndice(hash, usuario, [])); rt.rbInserir(rt.rbIndice(h, 'ana'), 1); rt.rbInserir(rt.rbIndice(h, 'ana'), 2); assert.deepStrictEqual(rt.rbIndice(h, 'ana'), [1, 2]); assert.strictEqual(rt.rbTamanho(h), 1); });
t('&:sym com argumentos extras e por nome', () => { assert.deepStrictEqual(['a', 'b'].map(rt.rbBlocoSimbolo(rbSimbolo('upcase'))), ['A', 'B']); assert.strictEqual(rt.rbBlocoSimbolo('size')([1, 2, 3]), 3); });
t('call: função, lambda e via rbChamar', () => { const dobro = (x) => x * 2; assert.strictEqual(rt.rbChamar(dobro, 'call', 4), 8); assert.strictEqual(rt.rbMetodos.call(dobro, 5), 10); });
t('method(:x): método de objeto, função e erro', () => { class K { dobro(x) { return x * 2; } } const f = rt.rbMetodo(new K(), rbSimbolo('dobro')); assert.strictEqual(f(4), 8); const g = (x) => x; assert.strictEqual(rt.rbMetodo(null, g), g); assert.throws(() => rt.rbMetodo(new K(), rbSimbolo('nada')), /undefined method 'nada'/); assert.throws(() => rt.rbMetodo(null, 'x'), /undefined method 'x' for nil/); });
// issue 13
t('classe do usuário: o método static vem antes da tabela rbMetodos', () => { class Conta { static first() { return 'static'; } static abrir() { return new Conta(); } } assert.strictEqual(rt.rbChamar(Conta, 'first'), 'static'); assert(rt.rbChamar(Conta, 'abrir') instanceof Conta); assert.strictEqual(rt.rbChamar(Conta, 'class').name, 'Class'); });
t('Conta.class é Class; o objeto e a lambda têm a sua classe', () => { class Conta {} assert.strictEqual(s(rbClasse(Conta)), 'Class'); assert.strictEqual(s(Conta), 'Conta'); assert.strictEqual(s(rbClasse(new Conta())), 'Conta'); assert.strictEqual(s(rbClasse((x) => x)), 'Proc'); });
t('métodos de instância, to_s e subclasse de erro', () => { class A { constructor() { this._x = 1; } x() { return this._x; } to_s() { return 'A' + this._x; } } assert.strictEqual(rt.rbChamar(new A(), 'x'), 1); assert.strictEqual(s(new A()), 'A1'); class Erro extends rt.StandardError {} const e = new Erro('falhou'); assert.strictEqual(e.message, 'falhou'); assert.strictEqual(s(rbClasse(e)), 'Erro'); });
// issue 14
t('operadores', () => { class V { constructor(x) { this.x = x; } op_mais(o) { return new V(this.x + o.x); } } assert.strictEqual(rt.rbSomarOp(new V(1), new V(2)).x, 3); assert.strictEqual(rt.rbSomarOp(1, 2), 3); assert.throws(() => rt.rbSomarOp('a', 1), /implicit conversion/); });
// issues 15 e 16
t('Float() e erros', () => { assert.strictEqual(s(rt.rbConverterFloat('3.5')), '3.5'); assert.throws(() => rt.rbConverterFloat('abc'), /invalid value for Float/); assert.throws(() => rt.rbConverterFloat(null), (e) => e.name === 'TypeError'); assert.strictEqual(new rt.RuntimeError('x').message, 'x'); assert.strictEqual(new rt.StandardError().message, 'StandardError'); });
t('ancestors', () => { class MeuErro extends rt.StandardError {} assert.deepStrictEqual(rt.rbAncestrais(MeuErro).slice(0, 3).map(s), ['MeuErro', 'StandardError', 'Exception']); });

(async () => {
  // issue 18
  await t('fiber', async () => {
    const f = new rt.RbFiber(async (id) => { const st = await rt.RbFiber.yield('a' + id); return 'fim:' + st; });
    assert.strictEqual(await f.resume(1), 'a1');
    assert.strictEqual(await f.resume('ok'), 'fim:ok');
    await assert.rejects(() => f.resume(), /dead fiber/);
    assert.strictEqual(rt.rbChamar(f, 'alive?'), false);
  });
  await t('loop do: sincrono e com await', async () => {
    let n = 0;
    assert.strictEqual(rt.rbLoop(() => { n++; if (n === 3) throw rt.rbBreak; }), null);
    assert.strictEqual(n, 3);
    const f = new rt.RbFiber(async () => { await rt.RbFiber.yield(1); await rt.RbFiber.yield(2); return 3; });
    const vistos = [];
    await rt.rbLoopAsync(async () => { vistos.push(await f.resume()); if (!rt.rbChamar(f, 'alive?')) throw rt.rbBreak; });
    assert.deepStrictEqual(vistos, [1, 2, 3]);
  });
  // issue 19
  await t('thread, value, sleep e Process', async () => {
    const th = new rt.RbThread(async (n) => { await rt.rbSleep(0.01); return n * 2; }, 21);
    assert.strictEqual(await rt.rbChamar(th, 'value'), 42);
    const lista = [1, 2].map((n) => new rt.RbThread(async () => n + 1));
    const valores = await Promise.all(rt.rbChamar(lista, 'map', rt.rbBlocoSimbolo(rt.rbSimbolo('value'))));
    assert.deepStrictEqual(valores, [2, 3]);
    assert.strictEqual(typeof rt.rbChamar(rt.Process, 'clock_gettime', rt.Process.CLOCK_MONOTONIC), 'number');
  });
  // issues 19 a 22
  await t('thread/sleep', async () => { const t0 = rt.rbRelogio(); const ths = [0.05, 0.05].map((d) => new rt.RbThread(async () => { await rt.rbSleep(d); return d; })); const v = await Promise.all(ths.map((x) => x.value())); assert.deepStrictEqual(v, [0.05, 0.05]); assert(rt.rbRelogio() - t0 < 0.09); });
  await t('mutex serializa', async () => { const m = new rt.RbMutex(); let c = 0; await Promise.all([1, 2, 3].map(() => m.synchronize(async () => { const v = c; await rt.rbSleep(0.005); c = v + 1; }))); assert.strictEqual(c, 3); });
  await t('mutex devolve o valor do bloco (nil se não há)', async () => { const m = new rt.RbMutex(); assert.strictEqual(await m.synchronize(() => 7), 7); assert.strictEqual(await m.synchronize(() => {}), null); await assert.rejects(() => m.synchronize(() => { throw new Error('x'); }), /x/); assert.strictEqual(await m.synchronize(() => 1), 1); });
  await t('async/tarefas', async () => { const ordem = []; await rt.rbAsync(async (p) => { p.async(async (t) => { await t.sleep(0.04); ordem.push('lenta'); }); const r = p.async(async (t) => { await t.sleep(0.01); ordem.push('rapida'); return 7; }); assert.strictEqual(await r.wait(), 7); }); assert.deepStrictEqual(ordem, ['rapida', 'lenta']); });
  await t('ractor', async () => assert.strictEqual(await new rt.RbRactor((a) => a * 2, 4).value(), 8));
  await t('ractor copia os argumentos (Array e Hash)', async () => { const l = [1, [2]]; const h = RbHash.de([['a', [1]]]); const r = new rt.RbRactor((x, y) => { x.push(9); x[1].push(9); y.get('a').push(9); return x.length; }, l, h); assert.strictEqual(await r.value(), 3); assert.deepStrictEqual(l, [1, [2]]); assert.deepStrictEqual(h.get('a'), [1]); });
  await t('equal? (identidade) e $stdin', () => { const a = [1]; assert.strictEqual(rt.rbChamar(a, 'equal?', a), true); assert.strictEqual(rt.rbChamar(a, 'equal?', [1]), false); assert.strictEqual(typeof rt.rbStdin.gets, 'function'); });
  await t('times', () => { assert.strictEqual(rt.rbVezes(3, (i) => i), 3); assert.deepStrictEqual(rt.rbChamar(3, 'times'), [0, 1, 2]); });
  await t('async: wait devolve o valor; o Async espera as filhas', async () => { const ordem = []; await rt.rbAsync(async (p) => { const a = p.async(async () => { await p.sleep(0.02); ordem.push('a'); return 5; }); p.async(async (t) => { await t.sleep(0.04); ordem.push('b'); }); assert.strictEqual(await rt.rbChamar(a, 'wait'), 5); ordem.push('esperou'); }); assert.deepStrictEqual(ordem, ['a', 'esperou', 'b']); });
  // issue 2 (saída)
  const antes = process.stdout.write.bind(process.stdout); let buf = '';
  process.stdout.write = (x) => { buf += x; return true; };
  rt.rbPuts(); rt.rbPuts('a', [1, [2]], null); rt.rbPrint('x', 1); rt.rbP('s', rbFloat(2));
  process.stdout.write = antes;
  t('puts/print/p', () => assert.strictEqual(buf, '\na\n1\n2\n\nx1"s"\n2.0\n'));
  // issue 29: classes, módulos e visibilidade
  t('private e protected com objeto explícito', () => {
    class Conta { saldo() { return 1; } segredo() { return 2; } interno() { return 3; } }
    Conta.rbVisibilidade = { segredo: 'protected', interno: 'private' };
    const a = new Conta(), b = new Conta();
    assert.strictEqual(rt.rbChamarEx(a, b, 'segredo'), 2);          // protected: de dentro da classe
    assert.throws(() => rt.rbChamarEx({}, b, 'segredo'), rt.NoMethodError);
    assert.throws(() => rt.rbChamarEx(a, b, 'interno'), rt.NoMethodError);
    assert.strictEqual(rt.rbChamarEx(a, a, 'interno'), 3);
    assert.strictEqual(rt.rbChamarEx(null, b, 'saldo'), 1);
    assert.strictEqual(rt.rbChamar(b, 'respond_to?', rt.rbSimbolo('interno')), false);
  });
  t('include, extend, alias e define_method', () => {
    class Mod { oi() { return 'oi'; } }
    class Cls { }
    rt.rbIncluirModulo(Cls, Mod);
    assert.strictEqual(new Cls().oi(), 'oi');
    assert.strictEqual(rt.rbChamar(Cls, 'include?', Mod), true);
    rt.rbAlias(Cls, 'ola', 'oi'); assert.strictEqual(new Cls().ola(), 'oi');
    rt.rbDefinirMetodo(Cls, 'dobro', function (x) { return x * 2; }); assert.strictEqual(new Cls().dobro(4), 8);
    const o = rt.rbExtender({}, Mod); assert.strictEqual(o.oi(), 'oi');
  });
  t('Comparable a partir de <=>', () => {
    class V { constructor(n) { this.n = n; } op_comparar(o) { return this.n < o.n ? -1 : this.n > o.n ? 1 : 0; } }
    rt.rbIncluirModulo(V, rt.Comparable);
    assert.strictEqual(rt.rbMaior(new V(2), new V(1)), true);
    assert.strictEqual(rt.rbIgual(new V(2), new V(2)), true);
    assert.strictEqual(rt.rbChamar(new V(5), 'between?', new V(1), new V(9)), true);
  });
  t('classe embutida reaberta', () => {
    class Tmp { gritar() { return this.toUpperCase() + '!'; } }
    rt.rbReabrirBuiltin('String', Tmp);
    assert.strictEqual(rt.rbChamar('oi', 'gritar'), 'OI!');
  });
  t('lazy, break com valor e rand', () => {
    const l = rt.rbChamar(new rt.RbRange(1, new RbFloat(Infinity)), 'lazy');
    assert.deepStrictEqual(l.map((x) => x * 2).select((x) => x % 3 === 0).first(2), [6, 12]);
    assert.strictEqual(rt.rbCada([1, 2, 3], (x) => { if (x === 2) throw rt.rbBreakCom(20); }), 20);
    assert.ok(rt.rand(10) < 10);
  });
  // exports: tudo que o MAPA lista existe
  const lista = 'rbPuts rbPrint rbP rbToS RbFloat rbFloat rbDividir rbResto rbMultiplicar rbPotencia rbNegar RbSimbolo rbSimbolo rbInspect rbClasse rbVerdadeiro rbIgual rbCasa RbHash rbIndice rbDefinirIndice rbPrimeiro rbTamanho rbJuntar rbInserir rbIncluir rbRemover rbDup rbTomar RbRange rbCobre rbEntre rbVazio rbCada rbMapear rbSelecionar rbRejeitar rbContar rbSomar rbShift rbFormat rbMax rbGets rbChomp rbStrip rbSplit rbParaI rbParaF rbDowncase rbUpcase rbTr rbBlocoSimbolo rbMetodo rbHashComPadrao rbSomarOp rbSubtrairOp ArgumentError RbTypeError rbConverterFloat RuntimeError StandardError rbAncestrais RbFiber rbLoop rbLoopAsync RbThread rbSleep rbRelogio Process RbMutex RbTarefa rbAsync rbVezes rbBlocoAsync RbRactor rbStdin FiberError RbClasse RbRetorno ZeroDivisionError rbBreak rbChamar rbClasseNomeada rbKw rbKwObrigatorio rbKwResto rbKwVerificar rbMetodos rbRaise rbRedo rbSepararKw rbChamarEx rbIncluirModulo rbExtender rbAlias rbDefinirMetodo rbReabrir rbReabrirBuiltin rbBreakCom RbLazy rand srand printf putc pp exit abort rbSeguro rbResgatar rbDesempacotar rbAtribuirAttr rbMutar rbBig NoMethodError'.split(' ');
  t('exports completos', () => { const falta = lista.filter((n) => !(n in rt)); assert.deepStrictEqual(falta, []); });
  console.log(process.exitCode ? 'COM FALHAS' : 'OK: ' + ok + ' verificações');
})();

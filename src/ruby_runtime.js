'use strict';
// ruby_runtime.js: funções e classes usadas pelo JavaScript gerado
//
// Seções por issue (procure por "Issue N"). Cada item é uma função rbXxx
// ou classe RbXxx. Métodos chamados por nome entram na tabela rbMetodos.
//
// Testar: node tests/runtime_smoke.js

const fs = require('fs');

// ---- Base comum (antes de tudo: as outras seções dependem destas classes) ----
// Valores: nil=null, Integer=number, Float=RbFloat, Symbol=RbSimbolo,
// Hash=RbHash, Range=RbRange, Array=Array, String=string.

// Tabela única nome Ruby -> função do runtime.
// Cada issue acrescenta só as suas linhas com Object.assign(rbMetodos, {...}).
const rbMetodos = {};

class StandardError extends Error {
  constructor(mensagem) {
    const nome = new.target.rubyName || new.target.name;
    super(mensagem === undefined || mensagem === null ? nome : String(mensagem));
    this.name = nome;
  }
}
class ZeroDivisionError extends StandardError {}
class FiberError extends StandardError {}

// Objeto que representa uma classe embutida (resultado de .class)
class RbClasse {
  constructor(nome) { this.name = nome; }
  to_s() { return this.name; }
  inspect() { return this.name; }
}
const _classes = {};
function rbClasseNomeada(nome) {
  if (!_classes[nome]) _classes[nome] = new RbClasse(nome);
  return _classes[nome];
}

const _ehFloat = (x) => x instanceof RbFloat;
const _ehNumero = (x) => typeof x === 'number' || typeof x === 'bigint' || x instanceof RbFloat;
const _n = (x) => (x instanceof RbFloat ? x.v : x);

// ---- Issue 2: Strings e saída ----
function rbToS(v) {
  if (v === null || v === undefined) return '';
  if (typeof v === 'string') return v;
  if (v instanceof RbFloat) return v.toString();
  if (v instanceof RbSimbolo) return v.nome;
  if (v instanceof RbClasse) return v.name;
  if (typeof v === 'function') return v.rubyName || v.name;
  if (Array.isArray(v) || v instanceof RbHash || v instanceof RbRange) return rbInspect(v);
  if (typeof v.to_s === 'function') return v.to_s();
  return String(v);
}
function rbPuts(...args) {
  if (args.length === 0) { process.stdout.write('\n'); return null; }
  for (const a of args.flat(Infinity)) {
    const s = rbToS(a);
    process.stdout.write(s.endsWith('\n') ? s : s + '\n');
  }
  return null;
}
function rbPrint(...args) {
  for (const a of args) process.stdout.write(rbToS(a));
  return null;
}
function rbP(...args) {
  for (const a of args) process.stdout.write(rbInspect(a) + '\n');
  return args.length === 0 ? null : args.length === 1 ? args[0] : args;
}

// ---- Issue 3: Aritmética ----
// Float é um objeto RbFloat (ponto 1): literais decimais viram rbFloat(200.0)
// e imprimem "200.0". Para o Float não se perder nas contas, o gerar_binario
// sempre chama uma função do runtime: rbSomarOp, rbSubtrairOp (issue 14),
// rbMultiplicar, rbDividir, rbResto e rbPotencia; o menos unário chama rbNegar.
// Regra: se um dos lados é Float o resultado é Float; senão é Integer (number).
class RbFloat {
  constructor(v) { this.v = v; }
  valueOf() { return this.v; }
  toString() { // como o Ruby: 1.0e+16 e 1.0e-05 fora de 0.0001 <= x < 10**16
    const v = this.v;
    if (Number.isNaN(v)) return 'NaN';
    if (!Number.isFinite(v)) return v > 0 ? 'Infinity' : '-Infinity';
    if (v === 0) return Object.is(v, -0) ? '-0.0' : '0.0';
    const abs = Math.abs(v);
    if (abs >= 1e16 || abs < 1e-4) {
      const [m, e] = v.toExponential().split('e');
      return (m.includes('.') ? m : m + '.0') + 'e' + e[0] + e.slice(1).padStart(2, '0');
    }
    return Number.isInteger(v) ? v.toFixed(1) : String(v);
  }
}
function rbFloat(x) { return x instanceof RbFloat ? x : new RbFloat(Number(x)); }
function rbDividir(a, b) {
  const x = _n(a), y = _n(b);
  if (_ehFloat(a) || _ehFloat(b)) return new RbFloat(Number(x) / Number(y));
  if (_opUsuario(a, 'op_dividido')) return a.op_dividido(b);
  if (!_ehNumero(a)) throw new NoMethodError("undefined method '/' for " + rbInspect(a));
  if (y === 0 || y === 0n) throw new ZeroDivisionError('divided by 0');
  if (typeof x === 'bigint' || typeof y === 'bigint') {
    const p = BigInt(x), q = BigInt(y);
    let r = p / q;
    if (p % q !== 0n && (p < 0n) !== (q < 0n)) r -= 1n; // arredonda para baixo, como o Ruby
    return _norm(r);
  }
  return Math.floor(x / y); // -7 / 2 = -4
}
function rbResto(a, b) {
  if (typeof a === 'string') return rbFormat(a, ...(Array.isArray(b) ? b : [b])); // '%.2f' % x
  if (_opUsuario(a, 'op_resto')) return a.op_resto(b);
  const x = _n(a), y = _n(b);
  if (_ehFloat(a) || _ehFloat(b)) { // fmod + ajuste de sinal, como o Ruby: 1 % 0.1 = 0.09999999999999995
    const fx = Number(x), fy = Number(y);
    let m = fx % fy;
    if (m !== 0 && (m < 0) !== (fy < 0)) m += fy;
    return new RbFloat(m);
  }
  if (y === 0 || y === 0n) throw new ZeroDivisionError('divided by 0');
  if (typeof x === 'bigint' || typeof y === 'bigint') { const q = BigInt(y); return _norm(((BigInt(x) % q) + q) % q); }
  return ((x % y) + y) % y; // sinal do divisor: -7 % 3 = 2
}

function rbMultiplicar(a, b) {
  if (_ehNumero(a) && _ehNumero(b)) return _aritmetica(a, b, (x, y) => x * y, (x, y) => x * y);
  if (typeof a === 'string' && typeof b === 'number') { // "-" * 20
    if (b < 0) throw new ArgumentError('negative argument');
    return a.repeat(b);
  }
  if (Array.isArray(a) && typeof b === 'number') return Array.from({ length: b }, () => a).flat(1); // [0] * 3
  if (Array.isArray(a) && typeof b === 'string') return rbJuntar(a, b); // [1, 2] * ","
  if (typeof a === 'string') throw new RbTypeError('no implicit conversion of ' + rbToS(rbClasse(b)) + ' into Integer');
  if (_ehNumero(a)) throw new RbTypeError(rbToS(rbClasse(b)) + " can't be coerced into " + rbToS(rbClasse(a)));
  if (_opUsuario(a, 'op_vezes')) return a.op_vezes(b);
  throw new NoMethodError("undefined method '*' for " + rbInspect(a));
}
function rbPotencia(a, b) { // a ** b
  if (!_ehNumero(a) || !_ehNumero(b)) {
    if (_ehNumero(a)) throw new RbTypeError(rbToS(rbClasse(b)) + " can't be coerced into " + rbToS(rbClasse(a)));
    if (_opUsuario(a, 'op_potencia')) return a.op_potencia(b);
    throw new NoMethodError("undefined method '**' for " + rbInspect(a));
  }
  if (_inteiro(a) && _inteiro(b) && b >= 0) return _norm(BigInt(a) ** BigInt(b)); // Integer ** Integer é exato
  const r = Math.pow(Number(_n(a)), Number(_n(b)));
  // Com expoente negativo o Ruby devolve Racional (2 ** -1 = (1/2)); aqui sai Float (0.5).
  return _ehFloat(a) || _ehFloat(b) || _n(b) < 0 ? new RbFloat(r) : r;
}
function rbNegar(x) { // -x
  if (x instanceof RbFloat) return new RbFloat(-x.v);
  if (typeof x === 'bigint') return _norm(-x);
  if (typeof x === 'number') return -x;
  if (_opUsuario(x, 'op_negar')) return x.op_negar();
  throw new NoMethodError("undefined method '-@' for " + rbInspect(x));
}

function rbMaisUnario(x) { // +x
  if (x instanceof RbFloat || typeof x === 'bigint' || typeof x === 'number') return x;
  if (_opUsuario(x, 'op_positivo')) return x.op_positivo();
  throw new NoMethodError("undefined method '+@' for " + rbInspect(x));
}

// ---- Issue 5: Tipos e valores ----
class RbSimbolo {
  constructor(nome) { this.nome = nome; }
  to_s() { return this.nome; }
}
const _simbolos = new Map();
function rbSimbolo(nome) { // internado: :a === :a
  if (!_simbolos.has(nome)) _simbolos.set(nome, new RbSimbolo(nome));
  return _simbolos.get(nome);
}
function rbInspect(v) {
  if (v === null || v === undefined) return 'nil';
  if (typeof v === 'string') return JSON.stringify(v).replace(/#(?=[{$@])/g, '\\#'); // como o Ruby: "\#{x}"
  if (typeof v === 'number' || typeof v === 'boolean' || typeof v === 'bigint') return String(v);
  if (v instanceof RbFloat) return v.toString();
  if (v instanceof RbSimbolo) return /^(?:(?:@@?|\$)?[A-Za-z_][A-Za-z0-9_]*[?!=]?|\[\]=?|<=>|===?|=~|!=|!|[+\-*\/%<>~^&|]|\*\*|<<|>>|<=|>=|[+\-]@)$/.test(v.nome) ? ':' + v.nome : ':' + JSON.stringify(v.nome); // :"con espaço"
  if (Array.isArray(v)) return '[' + v.map(rbInspect).join(', ') + ']';
  if (v instanceof RbClasse) return v.name;
  if (typeof v === 'function') return v.rubyName || v.name;
  if (typeof v.inspect === 'function') return v.inspect();
  if (v instanceof Error) return '#<' + v.name + ': ' + v.message + '>';
  return '#<' + (v.constructor ? v.constructor.name : 'Object') + '>';
}
function rbClasse(v) {
  if (v === null || v === undefined) return rbClasseNomeada('NilClass');
  if (v === true) return rbClasseNomeada('TrueClass');
  if (v === false) return rbClasseNomeada('FalseClass');
  if (typeof v === 'bigint') return rbClasseNomeada('Integer');
  if (typeof v === 'number') return rbClasseNomeada(Number.isInteger(v) ? 'Integer' : 'Float');
  if (v instanceof RbFloat) return rbClasseNomeada('Float');
  if (typeof v === 'string') return rbClasseNomeada('String');
  if (v instanceof RbSimbolo) return rbClasseNomeada('Symbol');
  if (Array.isArray(v)) return rbClasseNomeada('Array');
  if (v instanceof RbHash) return rbClasseNomeada('Hash');
  if (v instanceof RbRange) return rbClasseNomeada('Range');
  if (v instanceof RbClasse) return rbClasseNomeada('Class'); // 1.class.class
  if (typeof v === 'function') return _ehClasseJs(v) ? rbClasseNomeada('Class') : rbClasseNomeada('Proc'); // Conta.class
  return v.constructor;
}
Object.assign(rbMetodos, { class: rbClasse, inspect: rbInspect });

// ---- Issue 6: Operadores relacionais e lógicos ----
function rbVerdadeiro(v) { return v !== false && v !== null && v !== undefined; } // 0 e "" são verdadeiros
function rbIgual(a, b) {
  if (a === null || a === undefined || b === null || b === undefined) {
    return (a === null || a === undefined) && (b === null || b === undefined);
  }
  if (_ehNumero(a) && _ehNumero(b)) return _n(a) === _n(b);
  if (Array.isArray(a)) return Array.isArray(b) && a.length === b.length && a.every((x, i) => rbIgual(x, b[i]));
  if (a instanceof RbHash) return a.igual(b);
  if (typeof a.op_igual === 'function') return rbVerdadeiro(a.op_igual(b)); // convenção da issue 14
  return a === b;
}

// ---- Issue 7: Condicionais ----
// rbCasa(padrao, valor): o === do Ruby usado por "when".
// Range -> cobre; classe -> é instância; RegExp -> casa; resto -> ==.
function rbCasa(padrao, valor) {
  if (padrao instanceof RbRange) { // 1..10 não cobre "5" (no JS "5" >= 1 seria true)
    const mesmoTipo = _ehNumero(padrao.inicio) ? _ehNumero(valor) : typeof valor === 'string';
    return mesmoTipo && rbCobre(padrao, valor);
  }
  if (padrao instanceof RbClasse) return rbClasse(valor) === padrao;
  if (typeof padrao === 'function' && /^class\s/.test(Function.prototype.toString.call(padrao))) return valor instanceof padrao;
  if (typeof padrao === 'function') return rbVerdadeiro(padrao(valor)); // when ->(n) { n.even? }
  if (padrao !== null && typeof padrao === 'object' && typeof padrao.op_igual_triplo === 'function') return rbVerdadeiro(padrao.op_igual_triplo(valor)); // def ===(o) na sua classe
  if (padrao instanceof RegExp) return typeof valor === 'string' && padrao.test(valor);
  return rbIgual(padrao, valor);
}

// ---- Issue 9: Arrays e hashes ----
class RbHash {
  constructor(padrao = null) { this.mapa = new Map(); this.padrao = padrao; this.proc = null; this.congelado = false; }
  static de(pares) { const h = new RbHash(); for (const [k, v] of pares) h.set(k, v); return h; }
  static _k(k) { return k instanceof RbFloat ? k.v : k; }
  get(k) {
    k = RbHash._k(k);
    if (this.mapa.has(k)) return this.mapa.get(k);
    if (this.proc) {
      // Se o bloco não devolveu nada (undefined), vale o que ele gravou em h[k]
      const r = this.proc(this, k);
      return r !== undefined ? r : (this.mapa.has(k) ? this.mapa.get(k) : null);
    }
    return this.padrao;
  }
  set(k, v) { if (this.congelado) _livre(this); this.mapa.set(RbHash._k(k), v); return v; }
  has(k) { return this.mapa.has(RbHash._k(k)); }
  delete(k) { if (this.congelado) _livre(this); k = RbHash._k(k); const v = this.mapa.has(k) ? this.mapa.get(k) : null; this.mapa.delete(k); return v; }
  get size() { return this.mapa.size; }
  keys() { return [...this.mapa.keys()]; }
  values() { return [...this.mapa.values()]; }
  entries() { return [...this.mapa.entries()]; }
  igual(o) {
    return o instanceof RbHash && o.size === this.size &&
      this.entries().every(([k, v]) => o.has(k) && rbIgual(v, o.get(k)));
  }
  inspect() {
  if (this.size === 0) return '{}';

  const partes = this.entries().map(([k, v]) =>
    rbInspect(k) + '=>' + rbInspect(v)
  );

  return '{' + partes.join(', ') + '}';
}

}
function rbIndice(o, i, n) { // o[i], o[i, n], o[a..b]
  if (o instanceof RbHash) return o.get(i);
  if (Array.isArray(o) || typeof o === 'string') {
    if (i instanceof RbRange) return _fatiaIntervalo(o, i);
    if (n !== undefined) return _fatia(o, _n(i), _n(n));
    if (typeof i === 'string') return typeof o === 'string' && o.includes(i) ? i : null; // "abc"["b"]
    const k = _n(i) < 0 ? o.length + _n(i) : _n(i);
    return o[k] === undefined ? null : o[k];
  }
  const resto = n === undefined ? [] : [n];
  if (typeof o === 'function') return o(i, ...resto); // lambda[1]
  if (_opUsuario(o, 'op_indice')) return o.op_indice(i, ...resto);
  if (_inteiro(o)) return Number((BigInt(o) >> BigInt(i)) & 1n); // 5[0] é o bit 0
  throw new NoMethodError("undefined method '[]' for " + rbInspect(o));
}
function rbDefinirIndice(o, i, v) {
  if (o instanceof RbHash) return o.set(i, v);
  if (Array.isArray(o)) {
    _livre(o);
    let k = _n(i);
    if (k < 0) {
      k += o.length;
      if (k < 0) throw new IndexError('index ' + _n(i) + ' too small for array; minimum: -' + o.length);
    }
    while (o.length < k) o.push(null); // a[5] = x numa lista curta completa com nil
    o[k] = v;
    return v;
  }
  if (_opUsuario(o, 'op_indice_atrib')) { o.op_indice_atrib(i, v); return v; }
  throw new NoMethodError("undefined method '[]=' for " + rbInspect(o));
}
function rbPrimeiro(c, n) { // first e first(n)
  if (c instanceof RbRange) { // sem montar a lista toda: (1..).first(3)
    if (n === undefined) { for (const x of c) return x; return null; }
    const r = [];
    if (n > 0) for (const x of c) { r.push(x); if (r.length >= n) break; }
    return r;
  }
  const itens = _itens(c);
  return n === undefined ? (itens.length ? itens[0] : null) : itens.slice(0, n);
}
function rbTamanho(c) {
  if (c instanceof RbHash) return c.size;
  if (c instanceof RbRange) return c.fim === null ? new RbFloat(Infinity) : c.toArray().length;
  if (typeof c === 'string') return [...c].length;
  if (c === null || c === undefined) throw new NoMethodError("undefined method 'size' for nil");
  return c.length;
}
function rbJuntar(a, sep = '') { return a.flat(Infinity).map(rbToS).join(sep); }
function rbInserir(c, v) { // c << v
  if (Array.isArray(c)) { _livre(c); c.push(v); return c; }
  if (typeof c === 'string') return c + (typeof v === 'number' ? String.fromCodePoint(v) : rbToS(v));
  if (_inteiro(c) && _inteiro(v)) return _norm(_n(v) >= 0 ? BigInt(c) << BigInt(v) : BigInt(c) >> BigInt(-v)); // 1 << 3
  if (_opUsuario(c, 'op_inserir')) return c.op_inserir(v);
  if (c !== null && c !== undefined && typeof c === 'object' && typeof c['<<'] === 'function') return c['<<'](v); // $stdout << "x"
  throw new NoMethodError("undefined method '<<' for " + rbInspect(c));
}
function rbIncluir(c, v) {
  if (c instanceof RbHash) return c.has(v);
  if (c instanceof RbRange) return rbCobre(c, v);
  if (typeof c === 'string') {
    if (typeof v !== 'string') throw new RbTypeError('no implicit conversion of ' + rbToS(rbClasse(v)) + ' into String');
    return c.includes(v);
  }
  return _itens(c).some((x) => rbIgual(x, v));
}
function rbRemover(c, v) { // delete
  if (c instanceof RbHash) return c.delete(v);
  if (typeof c === 'string') { const conj = _expandirTr(v); return [...c].filter((ch) => !conj.includes(ch)).join(''); }
  _livre(c);
  let achou = false;
  for (let i = c.length - 1; i >= 0; i--) if (rbIgual(c[i], v)) { c.splice(i, 1); achou = true; } // todas as iguais
  return achou ? v : null;
}
function rbDup(c) {
  if (Array.isArray(c)) return c.slice();
  if (c instanceof RbHash) { const h = new RbHash(c.padrao); h.proc = c.proc; c.entries().forEach(([k, v]) => h.set(k, v)); return h; }
  if (c !== null && typeof c === 'object' && !(c instanceof RbFloat || c instanceof RbSimbolo || c instanceof RbRange || c instanceof RbClasse)) {
    return Object.assign(Object.create(Object.getPrototypeOf(c)), c); // objeto do usuário: cópia rasa
  }
  return c;
}
function rbTomar(a, n) { return _itens(a).slice(0, n); }
Object.assign(rbMetodos, {
  first: rbPrimeiro, size: rbTamanho, length: rbTamanho, join: rbJuntar, dup: rbDup,
  'include?': rbIncluir, delete: rbRemover, take: rbTomar,
});

// ---- Issue 10: Ranges e iteração ----
class RbRange {
  constructor(inicio, fim, exclusivo = false) { this.inicio = inicio; this.fim = fim; this.exclusivo = exclusivo; }
  *[Symbol.iterator]() {
    if (typeof this.inicio === 'string') { // 'a'..'e': de succ em succ
      let x = this.inicio;
      const fim = this.fim;
      if (x.length > fim.length) return;
      for (;;) {
        if (x === fim) { if (!this.exclusivo) yield x; return; }
        if (x.length > fim.length) return;
        yield x;
        x = _succ(x);
      }
    }
    const f = this.fim === null ? Infinity : _n(this.fim); // (1..) não termina
    for (let x = _n(this.inicio); this.exclusivo ? x < f : x <= f; x++) yield x;
  }
  toArray() {
    if (this.fim === null) throw new RangeError('cannot convert endless range to an array');
    return [...this];
  }
  inspect() {
    return (this.inicio === null ? '' : rbInspect(this.inicio)) + (this.exclusivo ? '...' : '..') + (this.fim === null ? '' : rbInspect(this.fim));
  }
}
function rbCobre(r, v) {
  if (v === null || v === undefined) return false;
  const x = _n(v);
  return (r.inicio === null || x >= _n(r.inicio)) && (r.fim === null || (r.exclusivo ? x < _n(r.fim) : x <= _n(r.fim)));
}
function rbEntre(v, a, b) { return _ordem(v, a) >= 0 && _ordem(v, b) <= 0; }
function rbVazio(c) {
  if (c instanceof RbHash) return c.size === 0;
  if (c instanceof RbRange) return c.toArray().length === 0;
  return c.length === 0;
}
// Itera arrays e ranges com fn(x) e hashes com fn(chave, valor)
function _pares(col) { return col instanceof RbHash ? col.entries() : col instanceof RbRange ? col.toArray() : col; }
const rbBreak = Symbol('ruby-break');
const rbRetry = Symbol('ruby-retry'); // retry dentro do rescue (issue 29)
class RbBreakValor { constructor(v) { this.valor = v; } } // break valor: o método do bloco devolve o valor (issue 29)
function rbBreakCom(v) { return new RbBreakValor(v); }
const rbRedo = Symbol('ruby-redo');
function rbCada(col, fn) {
  if (col !== null && col !== undefined && typeof col === 'object' && !Array.isArray(col) && !(col instanceof RbHash) &&
      !(col instanceof RbRange) && typeof col.each === 'function') {
    return col.each(fn); // each definido na classe do usuário
  }
  for (const item of col instanceof RbRange ? col : _itens(col)) {
    let repetir = true;
    while (repetir) {
      repetir = false;
      try {
        _bl(fn, item);
      } catch (sinal) {
        if (sinal === rbBreak) return col;
        if (sinal instanceof RbBreakValor) return sinal.valor;
        if (sinal === rbRedo) repetir = true;
        else throw sinal;
      }
    }
  }
  return col;
}
function rbMapear(col, fn) {
  if (!fn) return _itens(col).slice(); // map sem bloco: map.with_index, map.each_with_index
  return _itens(col).map((x) => _bl(fn, x));
}
function _filtrar(col, fn, manter) {
  if (col instanceof RbHash) return RbHash.de(col.entries().filter((par) => rbVerdadeiro(_bl(fn, par)) === manter));
  return _itens(col).filter((x) => rbVerdadeiro(_bl(fn, x)) === manter);
}
function rbSelecionar(col, fn) { return _filtrar(col, fn, true); }
function rbRejeitar(col, fn) { return _filtrar(col, fn, false); }
function rbContar(col, ...resto) {
  if (typeof col === 'string') { // "hello".count("l"): quantos caracteres do conjunto
    const conj = _expandirTr(resto[0]);
    return [...col].filter((ch) => conj.includes(ch)).length;
  }
  const itens = _itens(col);
  if (resto.length === 0) return itens.length;
  if (typeof resto[0] === 'function') return itens.filter((x) => rbVerdadeiro(_bl(resto[0], x))).length;
  return itens.filter((x) => rbIgual(x, resto[0])).length;
}
function rbSomar(col, ...resto) { // sum, sum(0.0), sum { |x| ... }
  const fn = typeof resto[resto.length - 1] === 'function' ? resto.pop() : null;
  const itens = _itens(col).map((x) => (fn ? _bl(fn, x) : x));
  let acc = resto.length ? resto[0] : 0;
  let i = 0;
  // Inteiros somam exato. Quando entra um Float o Ruby passa a somar com compensação
  // (Kahan-Babuska): [0.1, 0.2, 0.3].sum dá 0.6 e não 0.6000000000000001
  while (i < itens.length && !(_ehNumero(acc) && _ehNumero(itens[i]) && (_ehFloat(acc) || _ehFloat(itens[i])))) acc = rbSomarOp(acc, itens[i++]);
  if (i < itens.length) {
    let f = Number(_n(acc)), c = 0;
    for (; i < itens.length && _ehNumero(itens[i]); i++) {
      const x = Number(_n(itens[i])), t = f + x;
      c += Math.abs(f) >= Math.abs(x) ? (f - t) + x : (x - t) + f;
      f = t;
    }
    acc = new RbFloat(f + c);
    for (; i < itens.length; i++) acc = rbSomarOp(acc, itens[i]);
  }
  return acc;
}
function rbShift(a, n) { return _matriz.shift(a, n); }
function _preencher(s, largura, esquerda, zeros) {
  if (largura === undefined || s.length >= largura) return s;
  if (esquerda) return s + ' '.repeat(largura - s.length);
  if (zeros) { const sinal = /^[-+]/.test(s) ? s[0] : ''; return sinal + '0'.repeat(largura - s.length) + s.slice(sinal.length); }
  return ' '.repeat(largura - s.length) + s;
}
function _inteiroDe(a) { // o argumento de %d, %x...
  if (_inteiro(a)) return a;
  if (a instanceof RbFloat) return Math.trunc(a.v);
  if (typeof a === 'string') return rbConverterInteger(a);
  if (a === null || a === undefined) throw new RbTypeError("can't convert nil into Integer");
  return Math.trunc(Number(_n(a)));
}
function rbFormat(fmt, ...args) {
  let i = 0;
  const hash = args.length === 1 && args[0] instanceof RbHash ? args[0] : null;
  return fmt.replace(/%(?:<(\w+)>)?([-+ 0#]*)(\d+)?(?:\.(\d+))?([sdifeEgxXpbBoc%])|%\{(\w+)\}/g, (m, nome, flags, larg, prec, tipo, simples) => {
    if (simples !== undefined) return rbToS(hash.get(rbSimbolo(simples)));
    if (tipo === '%') return '%';
    const a = nome !== undefined ? hash.get(rbSimbolo(nome)) : args[i++];
    let s;
    switch (tipo) {
      case 'd': case 'i': s = String(_inteiroDe(a)); break;
      case 'f': s = _casasDecimais(Number(_n(a)), prec === undefined ? 6 : Number(prec)); break;
      case 'e': case 'E': s = Number(_n(a)).toExponential(prec === undefined ? 6 : Number(prec)).replace(/e([+-])(\d)$/, 'e$10$2'); if (tipo === 'E') s = s.toUpperCase(); break;
      case 'g': s = String(Number(Number(_n(a)).toPrecision(prec === undefined ? 6 : Number(prec) || 1))); break;
      case 'x': s = _inteiroDe(a).toString(16); break;
      case 'X': s = _inteiroDe(a).toString(16).toUpperCase(); break;
      case 'b': case 'B': s = _inteiroDe(a).toString(2); break;
      case 'o': s = _inteiroDe(a).toString(8); break;
      case 'c': s = typeof a === 'string' ? a.slice(0, 1) : String.fromCodePoint(_n(a)); break;
      case 'p': s = rbInspect(a); break;
      default: s = rbToS(a); if (prec !== undefined) s = s.slice(0, Number(prec));
    }
    const numerico = 'dfieEgxXbBo'.includes(tipo);
    if (numerico && flags.includes('#') && 'xXbBo'.includes(tipo)) s = { x: '0x', X: '0X', b: '0b', B: '0B', o: '0' }[tipo] + s;
    if (numerico && !s.startsWith('-')) { if (flags.includes('+')) s = '+' + s; else if (flags.includes(' ')) s = ' ' + s; }
    return _preencher(s, larg === undefined ? undefined : Number(larg), flags.includes('-'), flags.includes('0') && numerico);
  });
}
Object.assign(rbMetodos, {
  each: rbCada,
  map: rbMapear,
  select: rbSelecionar,
  reject: rbRejeitar,
  count: rbContar,
  sum: rbSomar,
  'empty?': rbVazio,
  'cover?': rbCobre,
  'between?': rbEntre,
});

// ---- Issue 11: Métodos e parâmetros ----
let _linhasStdin = null;
let _posStdin = 0;
function rbGets() {
  if (_linhasStdin === null) {
    try { _linhasStdin = fs.readFileSync(0, 'utf8').match(/[^\n]*\n|[^\n]+/g) || []; }
    catch (e) { _linhasStdin = []; }
  }
  return _posStdin < _linhasStdin.length ? _linhasStdin[_posStdin++] : null; // nil no EOF
}
function rbChomp(s, sufixo) {
  if (sufixo !== undefined) return s.endsWith(sufixo) ? s.slice(0, s.length - sufixo.length) : s;
  return s.replace(/\r?\n$/, '');
}
function rbStrip(s) { return s.trim(); }
function rbSplit(s, sep) {
  if (sep === undefined || sep === null || sep === ' ') { const t = s.trim(); return t === '' ? [] : t.split(/\s+/); }
  const partes = s.split(sep);
  while (partes.length && partes[partes.length - 1] === '') partes.pop(); // Ruby descarta vazios finais
  return partes;
}
function rbParaI(s, base) { // to_i, to_i(16)
  if (typeof s === 'number' || typeof s === 'bigint') return s;
  if (s instanceof RbFloat) return _comoInteiro(_paraInteiroRuby(Math.trunc(s.v)));
  if (s === null || s === undefined) return 0;
  return _paraIntBase(s, base);
}
function rbParaF(s) {
  if (typeof s === 'number' || typeof s === 'bigint') return new RbFloat(Number(s));
  if (s instanceof RbFloat) return s;
  if (s === null || s === undefined) return new RbFloat(0);
  const m = /^\s*([-+]?\d[\d_]*(?:\.\d+)?(?:[eE][-+]?\d+)?)/.exec(s);
  return new RbFloat(m ? parseFloat(m[1].replace(/_/g, '')) : 0);
}
function rbDowncase(s) { return s.toLowerCase(); }
function rbUpcase(s) { return s.toUpperCase(); }
function _expandirTr(c) { // 'a-e' -> 'abcde'
  let r = '';
  for (let i = 0; i < c.length; i++) {
    if (c[i + 1] === '-' && i + 2 < c.length) {
      for (let k = c.charCodeAt(i); k <= c.charCodeAt(i + 2); k++) r += String.fromCharCode(k);
      i += 2;
    } else r += c[i];
  }
  return r;
}
function rbTr(s, de, para) {
  const D = _expandirTr(de), P = _expandirTr(para);
  return [...s].map((ch) => {
    const k = D.indexOf(ch);
    if (k < 0) return ch;
    return P.length === 0 ? '' : P[Math.min(k, P.length - 1)];
  }).join('');
}
Object.assign(rbMetodos, {
  gets: rbGets, chomp: rbChomp, strip: rbStrip, split: rbSplit, to_i: rbParaI, to_f: rbParaF,
  downcase: rbDowncase, upcase: rbUpcase, tr: rbTr,
});

// Argumentos nomeados. f(1, moeda: "USD") chega à função como o último argumento,
// um RbHash. Um def com argumentos nomeados recebe tudo em rb$args e usa estas
// funções para separar o hash e ler cada nome.
function rbSepararKw(args, obrigatorios) {
  const ultimo = args[args.length - 1];
  if (args.length > obrigatorios && ultimo instanceof RbHash) { args.pop(); return ultimo; }
  return null;
}
function rbKw(kw, nome, padrao) { // nome: valor_padrao
  const chave = rbSimbolo(nome);
  return kw && kw.has(chave) ? kw.get(chave) : padrao();
}
function rbKwObrigatorio(kw, nome) { // nome: (sem valor padrão)
  const chave = rbSimbolo(nome);
  if (kw && kw.has(chave)) return kw.get(chave);
  throw new ArgumentError('missing keyword: :' + nome);
}
function _naoListado(kw, nomes) {
  return kw.keys().filter((k) => !(k instanceof RbSimbolo && nomes.includes(k.nome)));
}
function rbKwResto(kw, nomes) { // **opcoes: os nomeados que sobraram
  const h = new RbHash();
  if (kw) for (const k of _naoListado(kw, nomes)) h.set(k, kw.get(k));
  return h;
}
function rbKwVerificar(kw, nomes) { // sem **opcoes, nome desconhecido é erro
  if (!kw) return;
  const extras = _naoListado(kw, nomes);
  if (extras.length) {
    throw new ArgumentError('unknown keyword' + (extras.length > 1 ? 's' : '') + ': ' + extras.map(rbInspect).join(', '));
  }
}

// return dentro de um bloco (each, map...) sai do método, e não só do bloco:
// vira throw new RbRetorno(valor) e o método captura.
class RbRetorno { constructor(valor) { this.valor = valor; } }

// raise Classe, "mensagem" / raise "mensagem" / raise objeto_de_erro
function rbRaise(classe, mensagem, excecaoAtual) {
  // raise sozinho: relança a exceção capturada
  if (arguments.length === 0) {
    if (excecaoAtual) throw excecaoAtual;
    throw new RuntimeError("No current exception to reraise");
  }

  // raise "mensagem"
  if (typeof classe === 'string') {
    throw new RuntimeError(classe);
  }

  // raise Classe, "mensagem"
  if (typeof classe === 'function') {
    throw new classe(mensagem);
  }

  // raise objeto_de_erro
  if (classe instanceof Error) {
    throw classe;
  }

  throw new RbTypeError("exception class/object expected");
}

// ---- Issue 12: Blocos, lambdas e procs ----
// rbChamar(obj, 'nome', ...args): usado por gerar_chamada_metodo quando o
// nome não é conhecido em tempo de geração. Objeto de classe do usuário com
// o método próprio tem prioridade; senão vale a tabela rbMetodos.
// (issue 13) A classe do usuário (class Conta) também: Conta.criar chama o
// método static, mesmo que a tabela rbMetodos tenha um método de mesmo nome.
function _ehClasseJs(o) {
  return typeof o === 'function' && /^class\s/.test(Function.prototype.toString.call(o));
}
function _ehEmbutido(o) {
  return o === null || o === undefined || typeof o !== 'object' || Array.isArray(o) ||
    o instanceof RbHash || o instanceof RbRange || o instanceof RbFloat || o instanceof RbSimbolo;
}
function rbChamar(obj, nome, ...args) {
  if ((!_ehEmbutido(obj) || _ehClasseJs(obj)) && typeof obj[nome] === 'function') return obj[nome](...args);
  if (Object.prototype.hasOwnProperty.call(rbMetodos, nome)) return rbMetodos[nome](obj, ...args);
  if (obj !== null && obj !== undefined && typeof obj[nome] === 'function') return obj[nome](...args);
  if (obj !== null && obj !== undefined && typeof obj.method_missing === 'function') return obj.method_missing(rbSimbolo(nome), ...args);
  throw new NoMethodError("undefined method '" + nome + "' for " + rbInspect(obj));
}
function rbBlocoSimbolo(nome) { // &:strip
  const n = nome instanceof RbSimbolo ? nome.nome : nome;
  const f = (x, ...resto) => rbChamar(x, n, ...resto);
  _comResto.set(f, false); // [[1, 2], [3]].map(&:sum): o par chega inteiro, não espalhado (issue 29)
  return f;
}
function rbMetodo(obj, nome) { // method(:pagar): o método de obj como função
  if (typeof nome === 'function') return nome;
  const n = nome instanceof RbSimbolo ? nome.nome : nome;
  if (obj === null || obj === undefined || typeof obj[n] !== 'function')
    throw new StandardError("undefined method '" + n + "' for " + rbInspect(obj));
  return obj[n].bind(obj);
}
Object.assign(rbMetodos, { method: rbMetodo }); // objeto.method(:nome) (issue 26)
function rbHashComPadrao(fn) { // Hash.new { |hash, chave| ... }
  const h = new RbHash();
  h.proc = fn;
  return h;
}
// proc.call(...) vira chamada direta quando o alvo é um nome (gerar_chamada_metodo);
// em qualquer outra expressão, ou via &:call, vale esta linha
Object.assign(rbMetodos, { call: (f, ...a) => f(...a) });

// ---- Issue 14: Herança e sobrecarga ----
// Convenção para a issue 14: operadores de classe do usuário viram métodos
// op_mais, op_menos, op_igual (nome_operador gera esses nomes).
function rbSomarOp(a, b) {
  if (a !== null && a !== undefined && typeof a.op_mais === 'function') return a.op_mais(b);
  if (typeof a === 'string') {
    if (typeof b !== 'string') throw new RbTypeError('no implicit conversion of ' + rbToS(rbClasse(b)) + ' into String');
    return a + b;
  }
  if (Array.isArray(a)) return a.concat(b);
  if (_ehNumero(a) && _ehNumero(b)) return _aritmetica(a, b, (x, y) => x + y, (x, y) => x + y);
  throw new RbTypeError(rbToS(rbClasse(b)) + " can't be coerced into " + rbToS(rbClasse(a)));
}
function rbSubtrairOp(a, b) {
  if (a !== null && a !== undefined && typeof a.op_menos === 'function') return a.op_menos(b);
  if (Array.isArray(a)) return a.filter((x) => !b.some((y) => rbIgual(x, y)));
  if (_ehNumero(a) && _ehNumero(b)) return _aritmetica(a, b, (x, y) => x - y, (x, y) => x - y);
  throw new RbTypeError(rbToS(rbClasse(b)) + " can't be coerced into " + rbToS(rbClasse(a)));
}
Object.assign(rbMetodos, { to_s: rbToS });

// ---- Issue 15: Tratamento de exceções ----
class ArgumentError extends StandardError {}
class RbTypeError extends StandardError {}
RbTypeError.rubyName = 'TypeError'; // no Ruby a classe se chama TypeError
class RuntimeError extends StandardError {} // raise "msg" sem classe
function rbConverterFloat(v) { // Float(x)
  if (v === null || v === undefined) throw new RbTypeError("can't convert nil into Float");
  if (typeof v === 'number') return new RbFloat(v);
  if (v instanceof RbFloat) return v;
  const t = String(v).trim();
  if (!/^[-+]?\d[\d_]*(\.\d+)?([eE][-+]?\d+)?$/.test(t)) {
    throw new ArgumentError('invalid value for Float(): ' + JSON.stringify(String(v)));
  }
  return new RbFloat(parseFloat(t.replace(/_/g, '')));
}

// ---- Issue 16: Exceções personalizadas ----
// StandardError fica na BASE COMUM, no topo do arquivo (a issue 15 a estende).
function rbAncestrais(cls) {
  const nomes = [];
  for (let c = cls; typeof c === 'function' && c !== Function.prototype; c = Object.getPrototypeOf(c)) {
    nomes.push(c === Error ? 'Exception' : (c.rubyName || c.name));
    if (Object.prototype.hasOwnProperty.call(c, 'rbIncluidos')) // issue 29: os módulos incluídos vêm logo depois da classe, o último include primeiro
      for (const m of [...c.rbIncluidos].reverse()) nomes.push(m instanceof RbClasse ? m.name : (m.rubyName || m.name));
  }
  const unicos = nomes.filter((n, i) => nomes.indexOf(n) === i);
  return unicos.concat(['Object', 'Kernel', 'BasicObject']).map(rbClasseNomeada);
}
Object.assign(rbMetodos, { message: (e) => e.message, ancestors: rbAncestrais, backtrace: () => [] });

// ---- Issue 18: Fibers ----
// Fiber sobre async/await (estratégia do ponto 7): resume e Fiber.yield são
// assíncronos, então o gerador emite await nos dois.
class RbFiber {
  constructor(fn) { this.fn = fn; this.estado = 'novo'; }
  'alive?'() { return this.estado !== 'morto'; } // fiber.alive?
  async resume(...args) {
    if (this.estado === 'morto') throw new FiberError('dead fiber called');
    const anterior = RbFiber.atual;
    RbFiber.atual = this;
    const parou = new Promise((r) => { this._parar = r; });
    if (this.estado === 'novo') {
      this.estado = 'rodando';
      Promise.resolve().then(() => this.fn(...args)).then(
        (v) => { this.estado = 'morto'; this._parar({ valor: v === undefined ? null : v }); },
        (e) => { this.estado = 'morto'; this._parar({ erro: e }); });
    } else {
      this.estado = 'rodando';
      this._continuar(args.length > 1 ? args : args.length === 1 ? args[0] : null);
    }
    const r = await parou;
    RbFiber.atual = anterior;
    if (r.erro) throw r.erro;
    return r.valor;
  }
  static async yield(valor = null) {
    const f = RbFiber.atual;
    if (!f) throw new FiberError("can't yield from root fiber");
    f.estado = 'suspenso';
    const proximo = new Promise((r) => { f._continuar = r; });
    f._parar({ valor });
    return proximo;
  }
}
RbFiber.atual = null;

// loop do ... end: repete até um break, que chega como throw rbBreak.
// rbLoopAsync é a versão para o bloco que espera (fiber.resume dentro do loop).
function rbLoop(fn) {
  for (;;) {
    try { fn(); } catch (sinal) { if (sinal === rbBreak) return null; if (sinal instanceof RbBreakValor) return sinal.valor; throw sinal; }
  }
}
async function rbLoopAsync(fn) {
  for (;;) {
    try { await fn(); } catch (sinal) { if (sinal === rbBreak) return null; if (sinal instanceof RbBreakValor) return sinal.valor; throw sinal; }
  }
}

// ---- Issue 19: Threads ----
// Thread.new não para a thread principal: o corpo só começa depois que ela
// chega no primeiro await (como no Ruby, onde a principal segue até esperar).
// value() espera o resultado e join() espera o fim.
class RbThread {
  constructor(fn, ...args) { this.promessa = (async () => { await null; return fn(...args); })(); }
  async value() { const v = await this.promessa; return v === undefined ? null : v; }
  async join() { await this.promessa; return this; }
}
function rbSleep(segundos) { return new Promise((r) => setTimeout(r, _n(segundos) * 1000)); }
function rbRelogio() { return Number(process.hrtime.bigint()) / 1e9; } // Process.clock_gettime
// Process::CLOCK_MONOTONIC e Process.clock_gettime(...) saem do gerador como
// Process.CLOCK_MONOTONIC e rbChamar(Process, 'clock_gettime', ...)
const Process = { CLOCK_MONOTONIC: 'monotonic', clock_gettime: () => rbRelogio() };
Object.assign(rbMetodos, { value: (t) => t.value() });

// ---- Issue 20: Mutex ----
class RbMutex {
  constructor() { this._fila = Promise.resolve(); }
  async synchronize(fn) {
    const anterior = this._fila;
    let liberar;
    this._fila = new Promise((r) => { liberar = r; });
    await anterior;
    try { const v = await fn(); return v === undefined ? null : v; } finally { liberar(); }
  }
}

// ---- Issue 21: Async ----
class RbTarefa {
  constructor(fn, pai = null) {
    this.pai = pai;
    this.filhos = [];
    this.promessa = (async () => {
      const r = await fn(this);
      await Promise.all(this.filhos.map((f) => f.promessa)); // Async espera as filhas
      return r === undefined ? null : r;
    })();
  }
  async(fn) { const t = new RbTarefa(fn, this); this.filhos.push(t); return t; } // parent.async
  sleep(s) { return rbSleep(s); }                                              // parent.sleep
  async wait() { return this.promessa; }
}
function rbAsync(fn) { return new RbTarefa(fn).promessa; } // Async do |parent| ... end
// n.times; sem bloco (3.times.map { }) é a lista 0...n
// each, times, map... cujo bloco espera (sleep, join, wait): uma volta de cada vez.
// rbBreak e rbRedo chegam como throw, como no rbCada.
async function rbBlocoAsync(col, nome, fn, ...args) {
  async function volta(...a) {
    for (;;) {
      try { return { v: await fn(...a) }; } catch (sinal) {
        if (sinal === rbRedo) continue;
        throw sinal;
      }
    }
  }
  const hash = col instanceof RbHash;
  const itens = hash ? col.entries() : typeof col === 'number' ? null : _pares(col);
  const chamar = (item, i) => (hash ? volta(item[0], item[1]) : volta(item, i));
  try {
    switch (nome) {
      case 'each': for (const item of itens) await chamar(item); return col;
      case 'each_with_index': {
        let i = 0;
        for (const item of itens) await volta(item, i++);
        return col;
      }
      case 'map': case 'collect': {
        const r = [];
        for (const item of itens) r.push((await chamar(item)).v);
        return r;
      }
      case 'select': case 'filter': case 'reject': {
        const manter = nome !== 'reject', r = [];
        for (const item of itens) if (rbVerdadeiro((await chamar(item)).v) === manter) r.push(item);
        return hash ? RbHash.de(r) : r;
      }
      case 'times': for (let i = 0; i < col; i++) await volta(i); return col;
      case 'upto': for (let i = col; i <= _n(args[0]); i++) await volta(i); return col;
      case 'downto': for (let i = col; i >= _n(args[0]); i--) await volta(i); return col;
      default: throw new StandardError("'" + nome + "' com espera dentro do bloco não é suportado");
    }
  } catch (sinal) {
    if (sinal === rbBreak) return null;
    if (sinal instanceof RbBreakValor) return sinal.valor;
    throw sinal;
  }
}
function rbVezes(n, fn) { // n.times { }; sem bloco (3.times.map { }) é a lista 0...n
  if (typeof fn !== 'function') return Array.from({ length: n }, (_, i) => i);
  for (let i = 0; i < n; i++) fn(i);
  return n;
}
Object.assign(rbMetodos, { times: rbVezes, wait: (t) => t.wait() });

// ---- Issue 22: Ractors ----
// Ractors não compartilham memória: os argumentos chegam como cópia (Array e Hash,
// até o fundo). Outros objetos seguem como estão.
function _copiaRactor(v) {
  if (Array.isArray(v)) return v.map(_copiaRactor);
  if (v instanceof RbHash) {
    const h = new RbHash(v.padrao);
    h.proc = v.proc;
    v.entries().forEach(([k, x]) => h.set(k, _copiaRactor(x)));
    return h;
  }
  return v;
}
class RbRactor {
  constructor(fn, ...args) {
    const copias = args.map(_copiaRactor);
    this.promessa = (async () => fn(...copias))();
  }
  async value() { const v = await this.promessa; return v === undefined ? null : v; }
}

// ---- Issue 23: Referências e escopos ----
const rbStdin = { gets: rbGets }; // $stdin.gets
// a.equal?(b): as duas variáveis apontam para o mesmo objeto? Array, Hash e objetos
// são objetos do JS e comparam por identidade; texto e número comparam pelo valor
// (o JS não distingue "a" de outro "a")
Object.assign(rbMetodos, { 'equal?': (a, b) => a === b });

// ---- Issue 29: métodos que faltavam e resultados iguais aos do Ruby ----
// Classes de erro que o Ruby tem e faltavam
class NameError extends StandardError {}
class NoMethodError extends NameError {}
class KeyError extends StandardError {}
class IndexError extends StandardError {}
class StopIteration extends IndexError {}
class RangeError extends StandardError {}
class FrozenError extends RuntimeError {}
class IOError extends StandardError {}
class NotImplementedError extends StandardError {}
class FloatDomainError extends RangeError {}
class MathDomainError extends ArgumentError {}
MathDomainError.rubyName = 'Math::DomainError';

// Chama o bloco com o item. Bloco de 2 ou mais parâmetros ({ |k, v| }) recebe os
// elementos de um item que é array (o par de um hash, um sub-array)
// um bloco com 2 ou mais parâmetros, ou 1 parâmetro e um *resto, recebe os elementos do item (|a, b|, |a, *r|)
const _comResto = new WeakMap();
function _espalha(fn) {
  if (fn.length > 1) return true;
  if (fn.length < 1) return false;
  let r = _comResto.get(fn);
  if (r === undefined) {
    const m = /^\s*(?:async\s*)?(?:function[^(]*)?\(([^)]*)\)/.exec(Function.prototype.toString.call(fn));
    r = !!(m && m[1].includes('...'));
    _comResto.set(fn, r);
  }
  return r;
}
function _bl(fn, x) { return Array.isArray(x) && _espalha(fn) ? fn(...x) : fn(x); }
// Os itens de um array, hash (pares [k, v]), range ou objeto com each próprio
function _itens(col) {
  if (Array.isArray(col)) return col;
  if (col instanceof RbHash) return col.entries();
  if (col instanceof RbRange) return col.toArray();
  if (col !== null && col !== undefined && typeof col.each === 'function') {
    const r = [];
    col.each((...a) => { r.push(a.length > 1 ? a : a[0]); });
    return r;
  }
  throw new NoMethodError("undefined method 'each' for " + rbInspect(col));
}
function _livre(c) { // array e hash congelados não aceitam mudança
  if (Object.isFrozen(c) || c.congelado) throw new FrozenError("can't modify frozen " + rbToS(rbClasse(c)) + ': ' + rbInspect(c));
}
// break dentro do bloco chega como throw rbBreak; o método devolve nil
function _comBreak(f) {
  return (...a) => { try { return f(...a); } catch (s) { if (s === rbBreak) return null; if (s instanceof RbBreakValor) return s.valor; throw s; } };
}
const _vazio = (x) => (x === undefined ? null : x);

// <=> do Ruby: -1, 0, 1, ou null se os dois não se comparam
function _cmp(a, b) {
  if (_ehNumero(a) && _ehNumero(b)) {
    const x = _n(a), y = _n(b);
    return x < y ? -1 : x > y ? 1 : x === y ? 0 : null;
  }
  if (typeof a === 'string' && typeof b === 'string') return a < b ? -1 : a > b ? 1 : 0;
  if (a instanceof RbSimbolo && b instanceof RbSimbolo) return _cmp(a.nome, b.nome);
  if (Array.isArray(a) && Array.isArray(b)) {
    for (let i = 0; i < Math.min(a.length, b.length); i++) {
      const r = _cmp(a[i], b[i]);
      if (r !== 0) return r;
    }
    return _cmp(a.length, b.length);
  }
  if (a !== null && a !== undefined && typeof a.op_comparar === 'function') {
    const r = a.op_comparar(b);
    return r === null || r === undefined ? null : Number(_n(r));
  }
  return rbIgual(a, b) ? 0 : null;
}
function _ordem(a, b) { // como _cmp, mas erro se não se comparam (sort, min, max)
  const r = _cmp(a, b);
  if (r === null) {
    const resto = b === null || b === undefined || typeof b === 'boolean' || _ehNumero(b) ? rbInspect(b) : rbToS(rbClasse(b));
    throw new ArgumentError('comparison of ' + rbToS(rbClasse(a)) + ' with ' + resto + ' failed');
  }
  return r;
}
const _porBloco = (fn) => (a, b) => {
  const r = fn(a, b);
  if (r === null || r === undefined) throw new ArgumentError('comparison of ' + rbToS(rbClasse(a)) + ' with ' + rbToS(rbClasse(b)) + ' failed');
  return Number(_n(r));
};

// Integer sem limite de tamanho: é number enquanto cabe em 2^53 e vira BigInt depois
function _norm(b) { return b >= -9007199254740991n && b <= 9007199254740991n ? Number(b) : b; }
function rbBig(b) { return _norm(b); } // literal inteiro grande (12345678901234567890n)
const _inteiro = (x) => typeof x === 'bigint' || (typeof x === 'number' && Number.isInteger(x));
// a op b para dois números: Float se um deles é Float, senão Integer exato
function _aritmetica(a, b, fnNum, fnBig) {
  if (_ehFloat(a) || _ehFloat(b)) return new RbFloat(fnNum(Number(_n(a)), Number(_n(b))));
  if (_inteiro(a) && _inteiro(b)) {
    if (typeof a === 'number' && typeof b === 'number') {
      const r = fnNum(a, b);
      if (Number.isSafeInteger(r)) return r;
    }
    return _norm(fnBig(BigInt(a), BigInt(b)));
  }
  return fnNum(Number(a), Number(b));
}

// ---- Float: texto e arredondamento ----
function _arredondarC(x) { return x < 0 ? -Math.round(-x) : Math.round(x); } // meio vai para longe de zero
function _comoInteiro(x) { return Number.isSafeInteger(x) ? x : _norm(BigInt(x)); }
function _arredondarFloat(x, nd) { // round_half_up do Ruby
  if (!Number.isFinite(x)) return x;
  const s = 10 ** nd;
  let f = _arredondarC(x * s);
  if (x > 0) { if ((f + 0.5) / s <= x) f += 1; } else if (x < 0) { if ((f - 0.5) / s >= x) f -= 1; }
  return f / s;
}
function _paraInteiroRuby(c, nome) { // NaN e Infinity não viram Integer
  if (Number.isNaN(c)) throw new FloatDomainError('NaN');
  if (!Number.isFinite(c)) throw new FloatDomainError(c > 0 ? 'Infinity' : '-Infinity');
  return c;
}
function _arredondar(c, nd, modo) { // round, floor, ceil e truncate com ou sem casas
  nd = nd === undefined ? 0 : _n(nd);
  if (_inteiro(c)) {
    if (nd >= 0) return c;
    const p = 10n ** BigInt(-nd), b = BigInt(c);
    let q = b / p; const r = b - q * p;
    if (modo === 'floor' && r < 0n) q -= 1n;
    else if (modo === 'ceil' && r > 0n) q += 1n;
    else if (modo === 'round' && (r < 0n ? -r : r) * 2n >= p) q += b < 0n ? -1n : 1n;
    return _norm(q * p);
  }
  const x = Number(_n(c));
  if (nd > 0) {
    if (!Number.isFinite(x) || nd >= 15) return new RbFloat(x);
    const s = 10 ** nd;
    const f = modo === 'round' ? _arredondarFloat(x, nd) : modo === 'floor' ? Math.floor(x * s) / s
      : modo === 'ceil' ? Math.ceil(x * s) / s : Math.trunc(x * s) / s;
    return new RbFloat(f);
  }
  _paraInteiroRuby(x);
  if (nd === 0) {
    return _comoInteiro(modo === 'round' ? _arredondarC(x) : modo === 'floor' ? Math.floor(x)
      : modo === 'ceil' ? Math.ceil(x) : Math.trunc(x));
  }
  const p = 10 ** -nd;
  const q = modo === 'round' ? _arredondarC(x / p) : modo === 'floor' ? Math.floor(x / p) : modo === 'ceil' ? Math.ceil(x / p) : Math.trunc(x / p);
  return _comoInteiro(q * p);
}
// printf("%.1f", 1.25) dá 1.2 no Ruby (empate exato vai para o par); o toFixed do JS dá 1.3
function _casasDecimais(x, f) {
  const s = x.toFixed(f);
  if (f > 70 || !Number.isFinite(x)) return s;
  const longa = Math.abs(x).toFixed(f + 25);
  const ponto = longa.indexOf('.');
  if (!/^50*$/.test(longa.slice(ponto + 1 + f))) return s;
  const cortada = longa.slice(0, ponto + 1 + f).replace(/\.$/, '');
  if (Number(cortada.replace('.', '').slice(-1)) % 2 !== 0) return s;
  return (x < 0 ? '-' : '') + cortada;
}

// ---- Coleções: Array, Hash, Range e objetos que têm each ----
function _teste(args) { // any?, all?, none?: bloco, padrão (any?(Integer)) ou o próprio valor
  const fn = args.find((a) => typeof a === 'function');
  if (fn) return (x) => rbVerdadeiro(_bl(fn, x));
  if (args.length) return (x) => rbCasa(args[0], x);
  return rbVerdadeiro;
}
function _ordenarPor(itens, fn) {
  return itens.map((x) => [_bl(fn, x), x]).sort((p, q) => _ordem(p[0], q[0])).map((p) => p[1]);
}
function _extremo(c, args, sinal) { // sinal 1: max, -1: min (com n ou bloco de comparação)
  const fn = args.find((a) => typeof a === 'function');
  const n = args.find((a) => typeof a === 'number');
  const itens = _itens(c);
  const cmp = fn ? _porBloco(fn) : _ordem;
  if (n !== undefined) return itens.slice().sort((a, b) => (sinal > 0 ? cmp(b, a) : cmp(a, b))).slice(0, n);
  if (itens.length === 0) return null;
  return itens.reduce((m, x) => (sinal * cmp(x, m) > 0 ? x : m));
}
function rbMax(c, ...args) { return _extremo(c, args, 1); }
function rbMin(c, ...args) { return _extremo(c, args, -1); }
const _eql = (a, b) => (_ehFloat(a) !== _ehFloat(b) ? false : rbIgual(a, b)); // 1 e 1.0 são diferentes no uniq
function _unicos(itens, fn) {
  const chaves = [], r = [];
  for (const x of itens) {
    const k = fn ? _bl(fn, x) : x;
    if (!chaves.some((v) => _eql(v, k))) { chaves.push(k); r.push(x); }
  }
  return r;
}
function _combinacoes(itens, n) {
  if (n === 0) return [[]];
  const r = [];
  itens.forEach((x, i) => { for (const resto of _combinacoes(itens.slice(i + 1), n - 1)) r.push([x, ...resto]); });
  return r;
}
function _permutacoes(itens, n) {
  if (n === 0) return [[]];
  const r = [];
  itens.forEach((x, i) => {
    for (const resto of _permutacoes([...itens.slice(0, i), ...itens.slice(i + 1)], n - 1)) r.push([x, ...resto]);
  });
  return r;
}
function _fatiaIntervalo(o, r) { // a[1..2], a[1..], a[..2], "abc"[0...2]
  const len = o.length;
  let ini = r.inicio === null ? 0 : _n(r.inicio);
  let fim = r.fim === null ? len - 1 : _n(r.fim);
  if (ini < 0) ini += len;
  if (ini < 0 || ini > len) return null;
  if (fim < 0) fim += len;
  if (r.exclusivo && r.fim !== null) fim -= 1;
  const n = Math.max(0, fim - ini + 1);
  return o.slice(ini, ini + n);
}
function _fatia(o, ini, n) { // a[1, 2]
  if (ini < 0) ini += o.length;
  if (ini < 0 || ini > o.length || n < 0) return null;
  return o.slice(ini, ini + n);
}
function _buscarItem(c, args) { // find_index / index: valor ou bloco
  const fn = args.find((a) => typeof a === 'function');
  return _itens(c).findIndex((x) => (fn ? rbVerdadeiro(_bl(fn, x)) : rbIgual(x, args[0])));
}

const _colecao = {
  each_with_index(c, fn) {
    const itens = _itens(c);
    if (!fn) return itens.map((x, i) => [x, i]);
    itens.forEach((x, i) => { fn(x, i); });
    return c;
  },
  with_index(c, ...args) { // map.with_index(1) { |x, i| }: o map sem bloco é a própria lista
    const fn = args.pop();
    const desde = args.length ? _n(args[0]) : 0;
    return _itens(c).map((x, i) => fn(x, i + desde));
  },
  each_with_object(c, memo, fn) { _itens(c).forEach((x) => { fn(x, memo); }); return memo; },
  inject(c, ...args) { // inject(0) { }, inject(:+), inject(1, :*)
    const fn = typeof args[args.length - 1] === 'function' ? args.pop() : null;
    const op = !fn && args.length && args[args.length - 1] instanceof RbSimbolo ? args.pop().nome : null;
    const itens = _itens(c);
    let i = 0, acc;
    if (args.length) acc = args[0];
    else { if (itens.length === 0) return null; acc = itens[0]; i = 1; }
    for (; i < itens.length; i++) acc = op ? rbChamar(acc, op, itens[i]) : fn(acc, itens[i]);
    return acc;
  },
  'any?': (c, ...args) => _itens(c).some(_teste(args)),
  'all?': (c, ...args) => _itens(c).every(_teste(args)),
  'none?': (c, ...args) => !_itens(c).some(_teste(args)),
  'one?': (c, ...args) => _itens(c).filter(_teste(args)).length === 1,
  find(c, fn) { for (const x of _itens(c)) if (rbVerdadeiro(_bl(fn, x))) return x; return null; },
  find_index: (c, ...args) => { const i = _buscarItem(c, args); return i < 0 ? null : i; },
  min: rbMin,
  max: rbMax,
  minmax: (c) => [rbMin(c), rbMax(c)],
  min_by(c, n, fn) {
    if (typeof n === 'function') { fn = n; n = undefined; }
    const itens = _itens(c);
    if (n !== undefined) return _ordenarPor(itens, fn).slice(0, _n(n)); // min_by(2) { }
    if (!itens.length) return null;
    let melhor = itens[0], chave = _bl(fn, melhor);
    for (const x of itens) { const k = _bl(fn, x); if (_ordem(k, chave) < 0) { melhor = x; chave = k; } }
    return melhor;
  },
  max_by(c, n, fn) {
    if (typeof n === 'function') { fn = n; n = undefined; }
    const itens = _itens(c);
    if (n !== undefined) return _ordenarPor(itens, fn).reverse().slice(0, _n(n)); // max_by(2) { }
    if (!itens.length) return null;
    let melhor = itens[0], chave = _bl(fn, melhor);
    for (const x of itens) { const k = _bl(fn, x); if (_ordem(k, chave) > 0) { melhor = x; chave = k; } }
    return melhor;
  },
  sort(c, fn) { return _itens(c).slice().sort(fn ? _porBloco(fn) : _ordem); },
  sort_by: (c, fn) => _ordenarPor(_itens(c), fn),
  group_by(c, fn) {
    const h = new RbHash();
    for (const x of _itens(c)) { const k = _bl(fn, x); if (h.has(k)) h.get(k).push(x); else h.set(k, [x]); }
    return h;
  },
  partition(c, fn) {
    const sim = [], nao = [];
    for (const x of _itens(c)) (rbVerdadeiro(_bl(fn, x)) ? sim : nao).push(x);
    return [sim, nao];
  },
  tally(c) { const h = new RbHash(); for (const x of _itens(c)) h.set(x, h.has(x) ? h.get(x) + 1 : 1); return h; },
  each_slice(c, n, fn) {
    const itens = _itens(c), r = [];
    for (let i = 0; i < itens.length; i += n) r.push(itens.slice(i, i + n));
    if (!fn) return r;
    r.forEach((s) => { _bl(fn, s); });
    return c;
  },
  each_cons(c, n, fn) {
    const itens = _itens(c), r = [];
    for (let i = 0; i + n <= itens.length; i++) r.push(itens.slice(i, i + n));
    if (!fn) return r;
    r.forEach((s) => { _bl(fn, s); });
    return c;
  },
  flat_map(c, fn) { const r = []; for (const x of _itens(c)) { const v = _bl(fn, x); if (Array.isArray(v)) r.push(...v); else r.push(v); } return r; },
  filter_map(c, fn) { return _itens(c).map((x) => _bl(fn, x)).filter(rbVerdadeiro); },
  take_while(c, fn) { const r = []; for (const x of _itens(c)) { if (!rbVerdadeiro(_bl(fn, x))) break; r.push(x); } return r; },
  drop_while(c, fn) {
    const itens = _itens(c);
    let i = 0;
    while (i < itens.length && rbVerdadeiro(_bl(fn, itens[i]))) i++;
    return itens.slice(i);
  },
  drop: (c, n) => _itens(c).slice(n),
  zip: (c, ...outros) => _itens(c).map((x, i) => [x, ...outros.map((o) => { const it = _itens(o); return i < it.length ? it[i] : null; })]),
  uniq: (c, fn) => _unicos(_itens(c), fn),
  to_h(c, fn) {
    if (c instanceof RbHash && !fn) return c;
    const h = new RbHash();
    for (const x of _itens(c)) { const par = fn ? _bl(fn, x) : x; h.set(par[0], par[1]); }
    return h;
  },
  reverse_each(c, fn) { if (!fn) return _itens(c).slice().reverse(); _itens(c).slice().reverse().forEach((x) => { _bl(fn, x); }); return c; },
  each_entry: (c, fn) => rbCada(c, fn),
  cycle(c, n, fn) { // cycle(2) { }; sem n repete até um break; sem bloco é um enumerador
    if (typeof n === 'function') { fn = n; n = null; }
    const itens = _itens(c);
    if (!fn) {
      if (n === null || n === undefined) return new RbLazy(function* () { if (itens.length) for (;;) yield* itens; });
      const r = [];
      for (let v = 0; v < n; v++) r.push(...itens);
      return r;
    }
    for (let v = 0; n === null || n === undefined || v < n; v++) for (const x of itens) _bl(fn, x);
    return null;
  },
};

// Só de Array
const _matriz = {
  last(c, n) {
    if (c instanceof RbRange && n === undefined) return c.fim;
    const itens = _itens(c);
    return n === undefined ? (itens.length ? itens[itens.length - 1] : null) : itens.slice(Math.max(0, itens.length - n));
  },
  flatten: (c, nivel) => c.flat(nivel === undefined || nivel === null ? Infinity : _n(nivel)),
  compact(c) {
    if (c instanceof RbHash) return RbHash.de(c.entries().filter(([, v]) => v !== null && v !== undefined));
    return c.filter((x) => x !== null && x !== undefined);
  },
  rotate(c, n = 1) {
    if (!c.length) return [];
    const k = ((_n(n) % c.length) + c.length) % c.length;
    return c.slice(k).concat(c.slice(0, k));
  },
  insert(c, i, ...vs) {
    _livre(c);
    i = _n(i);
    const pos = i < 0 ? c.length + i + 1 : i;
    while (c.length < pos) c.push(null);
    c.splice(pos, 0, ...vs);
    return c;
  },
  clear(c) {
    _livre(c);
    if (c instanceof RbHash) c.mapa.clear(); else c.length = 0;
    return c;
  },
  push(c, ...vs) { _livre(c); c.push(...vs); return c; },
  pop(c, n) {
    _livre(c);
    if (n !== undefined) return c.splice(Math.max(0, c.length - n), n);
    return _vazio(c.pop());
  },
  shift(c, n) {
    _livre(c);
    if (n !== undefined) return c.splice(0, n);
    return c.length ? c.shift() : null;
  },
  unshift(c, ...vs) { _livre(c); c.unshift(...vs); return c; },
  concat(c, ...outros) { _livre(c); for (const o of outros) c.push(...o); return c; },
  delete_at(c, i) {
    _livre(c);
    i = _n(i) < 0 ? c.length + _n(i) : _n(i);
    return i >= 0 && i < c.length ? c.splice(i, 1)[0] : null;
  },
  delete_if(c, fn) {
    _livre(c);
    if (c instanceof RbHash) { for (const [k, v] of c.entries()) if (rbVerdadeiro(fn(k, v))) c.delete(k); return c; }
    for (let i = c.length - 1; i >= 0; i--) if (rbVerdadeiro(_bl(fn, c[i]))) c.splice(i, 1);
    return c;
  },
  keep_if(c, fn) {
    _livre(c);
    if (c instanceof RbHash) { for (const [k, v] of c.entries()) if (!rbVerdadeiro(fn(k, v))) c.delete(k); return c; }
    for (let i = c.length - 1; i >= 0; i--) if (!rbVerdadeiro(_bl(fn, c[i]))) c.splice(i, 1);
    return c;
  },
  sample: (c) => (c.length ? c[Math.floor(Math.random() * c.length)] : null),
  shuffle(c) {
    const r = c.slice();
    for (let i = r.length - 1; i > 0; i--) { const j = Math.floor(Math.random() * (i + 1)); [r[i], r[j]] = [r[j], r[i]]; }
    return r;
  },
  values_at: (c, ...is) => (c instanceof RbHash ? is.map((k) => c.get(k)) : is.map((i) => rbIndice(c, i))),
  fetch(c, k, ...resto) {
    const fn = typeof resto[resto.length - 1] === 'function' ? resto.pop() : null;
    if (c instanceof RbHash) {
      if (c.has(k)) return c.get(k);
      if (fn) return fn(k);
      if (resto.length) return resto[0];
      throw new KeyError('key not found: ' + rbInspect(k));
    }
    const i = _n(k) < 0 ? c.length + _n(k) : _n(k);
    if (i >= 0 && i < c.length) return c[i];
    if (fn) return fn(k);
    if (resto.length) return resto[0];
    throw new IndexError('index ' + k + ' outside of array bounds: ' + -c.length + '...' + c.length);
  },
  dig(c, k, ...resto) {
    const v = rbIndice(c, k);
    return resto.length && v !== null && v !== undefined ? rbChamar(v, 'dig', ...resto) : v;
  },
  product: (c, ...outros) => outros.reduce((acc, o) => acc.flatMap((p) => o.map((y) => [...p, y])), c.map((x) => [x])),
  combination(c, n, fn) { const r = _combinacoes(c, n); if (!fn) return r; r.forEach((x) => { fn(x); }); return c; },
  permutation(c, n, fn) {
    const r = _permutacoes(c, n === undefined ? c.length : n);
    if (!fn) return r;
    r.forEach((x) => { fn(x); });
    return c;
  },
  transpose: (c) => (c.length ? c[0].map((_, i) => c.map((linha) => linha[i])) : []),
  each_index(c, fn) { c.forEach((_, i) => { fn(i); }); return c; },
  rindex(c, ...args) {
    const fn = args.find((a) => typeof a === 'function');
    for (let i = c.length - 1; i >= 0; i--) if (fn ? rbVerdadeiro(_bl(fn, c[i])) : rbIgual(c[i], args[0])) return i;
    return null;
  },
  slice: (c, i, n) => rbIndice(c, i, n),
};

// ---- Hash ----
const _hash = {
  'key?': (h, k) => h.has(k),
  'value?': (h, v) => h.values().some((x) => rbIgual(x, v)),
  key: (h, v) => { const e = h.entries().find(([, x]) => rbIgual(x, v)); return e ? e[0] : null; },
  store: (h, k, v) => h.set(k, v),
  merge(h, ...outros) {
    const fn = typeof outros[outros.length - 1] === 'function' ? outros.pop() : null;
    const r = rbDup(h);
    for (const o of outros) for (const [k, v] of o.entries()) r.set(k, fn && r.has(k) ? fn(k, r.get(k), v) : v);
    return r;
  },
  'merge!'(h, ...outros) {
    _livre(h);
    const fn = typeof outros[outros.length - 1] === 'function' ? outros.pop() : null;
    for (const o of outros) for (const [k, v] of o.entries()) h.set(k, fn && h.has(k) ? fn(k, h.get(k), v) : v);
    return h;
  },
  transform_values: (h, fn) => RbHash.de(h.entries().map(([k, v]) => [k, fn(v)])),
  transform_keys(h, fn) {
    const trocar = fn instanceof RbHash ? (k) => (fn.has(k) ? fn.get(k) : k) : fn;
    return RbHash.de(h.entries().map(([k, v]) => [trocar(k), v]));
  },
  'transform_values!'(h, fn) { _livre(h); for (const [k, v] of h.entries()) h.set(k, fn(v)); return h; },
  invert: (h) => RbHash.de(h.entries().map(([k, v]) => [v, k])),
  each_pair: (h, fn) => rbCada(h, fn),
  each_key(h, fn) { h.keys().forEach((k) => { fn(k); }); return h; },
  each_value(h, fn) { h.values().forEach((v) => { fn(v); }); return h; },
  fetch_values: (h, ...ks) => ks.map((k) => _matriz.fetch(h, k)),
  slice: (h, ...ks) => RbHash.de(ks.filter((k) => h.has(k)).map((k) => [k, h.get(k)])),
  except: (h, ...ks) => RbHash.de(h.entries().filter(([k]) => !ks.some((x) => rbIgual(x, k)))),
  default: (h) => h.padrao,
  'default='(h, v) { h.padrao = v; return v; },
  keys: (h) => h.keys(),
  values: (h) => h.values(),
};

// ---- String ----
function _preencherTexto(c, n, pad, modo) {
  const falta = _n(n) - c.length;
  if (falta <= 0 || pad === '') return c;
  const fazer = (k) => pad.repeat(Math.ceil(k / pad.length)).slice(0, k);
  if (modo === 'l') return c + fazer(falta);
  if (modo === 'r') return fazer(falta) + c;
  const esq = Math.floor(falta / 2);
  return fazer(esq) + c + fazer(falta - esq);
}
function _succ(s) { // "az".succ = "ba", "zz".succ = "aaa", "a9".succ = "b0"
  if (s === '') return '';
  const cs = [...s];
  const alnum = (c) => /[A-Za-z0-9]/.test(c);
  if (!cs.some(alnum)) { cs[cs.length - 1] = String.fromCharCode(cs[cs.length - 1].charCodeAt(0) + 1); return cs.join(''); }
  let i = cs.length - 1;
  while (!alnum(cs[i])) i--;
  for (;;) {
    const c = cs[i];
    let vai;
    if (c === 'z') { cs[i] = 'a'; vai = 'a'; } else if (c === 'Z') { cs[i] = 'A'; vai = 'A'; } else if (c === '9') { cs[i] = '0'; vai = '1'; } else {
      cs[i] = String.fromCharCode(c.charCodeAt(0) + 1);
      return cs.join('');
    }
    let j = i - 1;
    while (j >= 0 && !alnum(cs[j])) j--;
    if (j < 0) { cs.splice(i, 0, vai); return cs.join(''); }
    i = j;
  }
}
function _trocarTexto(c, pad, rep, todos) { // sub e gsub com texto (sem regex)
  if (typeof pad !== 'string') throw new RbTypeError('wrong argument type ' + rbToS(rbClasse(pad)) + ' (expected Regexp)');
  let r = '', i = 0;
  for (;;) {
    const k = pad === '' ? (i <= c.length ? i : -1) : c.indexOf(pad, i);
    if (k < 0) break;
    r += c.slice(i, k);
    r += rep instanceof RbHash ? rbToS(rep.get(pad)) : typeof rep === 'function' ? rbToS(rep(pad)) : rbToS(rep).replace(/\\0/g, pad);
    if (pad === '') { if (k < c.length) r += c[k]; i = k + 1; } else i = k + pad.length;
    if (!todos) break;
  }
  return r + c.slice(Math.min(i, c.length));
}
function _paraIntBase(s, base) {
  const t = String(s).trim().replace(/_/g, '');
  const m = /^([-+]?)(0x|0b|0o)?([0-9a-z]*)/i.exec(t);
  let b = base === undefined ? 10 : _n(base);
  if (m[2] && b === 10) b = { '0x': 16, '0b': 2, '0o': 8 }[m[2].toLowerCase()];
  const digitos = m[3].split('').findIndex((d) => Number.isNaN(parseInt(d, b)));
  const corpo = digitos < 0 ? m[3] : m[3].slice(0, digitos);
  if (corpo === '') return 0;
  const r = BigInt(m[1] === '-' ? -1 : 1) * [...corpo].reduce((a, d) => a * BigInt(b) + BigInt(parseInt(d, b)), 0n);
  return _norm(r);
}
const _texto = {
  capitalize: (s) => s.charAt(0).toUpperCase() + s.slice(1).toLowerCase(),
  swapcase: (s) => [...s].map((c) => (c === c.toUpperCase() ? c.toLowerCase() : c.toUpperCase())).join(''),
  to_sym: (s) => rbSimbolo(s),
  intern: (s) => rbSimbolo(s),
  chars: (s) => [...s],
  bytes: (s) => [...Buffer.from(s, 'utf8')],
  'start_with?': (s, ...ps) => ps.some((p) => s.startsWith(p)),
  'end_with?': (s, ...ps) => ps.some((p) => s.endsWith(p)),
  gsub(s, pad, rep, fn) { return _trocarTexto(s, pad, typeof rep === 'function' ? rep : fn || rep, true); },
  sub(s, pad, rep, fn) { return _trocarTexto(s, pad, typeof rep === 'function' ? rep : fn || rep, false); },
  center: (s, n, pad = ' ') => _preencherTexto(s, n, pad, 'c'),
  ljust: (s, n, pad = ' ') => _preencherTexto(s, n, pad, 'l'),
  rjust: (s, n, pad = ' ') => _preencherTexto(s, n, pad, 'r'),
  each_char(s, fn) { [...s].forEach((c) => { fn(c); }); return s; },
  lines: (s) => s.match(/[^\n]*\n|[^\n]+/g) || [],
  each_line(s, fn) { (s.match(/[^\n]*\n|[^\n]+/g) || []).forEach((l) => { fn(l); }); return s; },
  chop: (s) => s.slice(0, -1),
  lstrip: (s) => s.trimStart(),
  rstrip: (s) => s.trimEnd(),
  hex: (s) => _paraIntBase(s, 16),
  oct: (s) => _paraIntBase(s, 8),
  squeeze: (s, set) => s.replace(/(.)\1+/gs, (m, ch) => (set === undefined || set.includes(ch) ? ch : m)),
  partition(s, sep) { if (typeof s !== 'string') return _colecao.partition(s, sep); const i = s.indexOf(sep); return i < 0 ? [s, '', ''] : [s.slice(0, i), sep, s.slice(i + sep.length)]; },
  rpartition(s, sep) { if (typeof s !== 'string') return _colecao.partition(s, sep); const i = s.lastIndexOf(sep); return i < 0 ? ['', '', s] : [s.slice(0, i), sep, s.slice(i + sep.length)]; },
  prepend: (s, ...ps) => ps.join('') + s,
  casecmp: (s, o) => _cmp(s.toLowerCase(), o.toLowerCase()),
  'casecmp?': (s, o) => s.toLowerCase() === o.toLowerCase(),
  replace: (s, o) => o,
  to_str: (s) => s,
};

// ---- Número ----
const _numero = {
  round: (c, nd) => _arredondar(c, nd && !(nd instanceof RbHash) ? nd : 0, 'round'),
  floor: (c, nd) => _arredondar(c, nd, 'floor'),
  ceil: (c, nd) => _arredondar(c, nd, 'ceil'),
  truncate: (c, nd) => _arredondar(c, nd, 'trunc'),
  abs: (c) => (c instanceof RbFloat ? new RbFloat(Math.abs(c.v)) : c < 0 ? _norm(-BigInt(c)) : c),
  'even?': (c) => (typeof c === 'bigint' ? c % 2n === 0n : _n(c) % 2 === 0),
  'odd?': (c) => (typeof c === 'bigint' ? c % 2n !== 0n : Math.abs(_n(c) % 2) === 1),
  'zero?': (c) => _n(c) == 0, // eslint-disable-line eqeqeq
  'positive?': (c) => _n(c) > 0,
  'negative?': (c) => _n(c) < 0,
  'nonzero?': (c) => (_n(c) == 0 ? null : c), // eslint-disable-line eqeqeq
  'integer?': (c) => _inteiro(c),
  'finite?': (c) => Number.isFinite(Number(_n(c))),
  'nan?': (c) => Number.isNaN(Number(_n(c))),
  'infinite?': (c) => { const x = Number(_n(c)); return x === Infinity ? 1 : x === -Infinity ? -1 : null; },
  divmod: (a, b) => [rbChamar(rbDividir(a, b), _ehFloat(a) || _ehFloat(b) ? 'floor' : 'to_i'), rbResto(a, b)],
  div: (a, b) => { const q = rbDividir(a, b); return q instanceof RbFloat ? _arredondar(q, 0, 'floor') : q; },
  modulo: (a, b) => rbResto(a, b),
  fdiv: (a, b) => new RbFloat(Number(_n(a)) / Number(_n(b))),
  remainder: (a, b) => { const r = rbResto(a, b); return _n(r) != 0 && (_n(a) < 0) !== (_n(b) < 0) ? rbSubtrairOp(r, b) : r; }, // eslint-disable-line eqeqeq
  pred: (c) => rbSubtrairOp(c, 1),
  clamp(c, a, b) {
    if (a instanceof RbRange) { b = a.fim; a = a.inicio; }
    if (a !== null && _ordem(c, a) < 0) return a;
    if (b !== null && _ordem(c, b) > 0) return b;
    return c;
  },
  upto(c, limite, fn) {
    const r = [];
    if (typeof c === 'string') { // "a".upto("e")
      for (const x of new RbRange(c, limite)) r.push(x);
      if (!fn) return r;
      r.forEach((x) => { fn(x); });
      return c;
    }
    for (let i = c; _n(i) <= _n(limite); i = rbSomarOp(i, 1)) r.push(i);
    if (!fn) return r;
    r.forEach((x) => { fn(x); });
    return c;
  },
  downto(c, limite, fn) {
    const r = [];
    for (let i = c; _n(i) >= _n(limite); i = rbSubtrairOp(i, 1)) r.push(i);
    if (!fn) return r;
    r.forEach((x) => { fn(x); });
    return c;
  },
  step(c, ...args) { // 1.step(10, 3) { }, (1..10).step(2) { }, 1.0.step(2.0, 0.5) { }
    const fn = typeof args[args.length - 1] === 'function' ? args.pop() : null;
    let ini = c, fim, passo = 1;
    if (c instanceof RbRange) { ini = c.inicio; fim = c.fim; passo = args.length ? args[0] : 1; } else { fim = args[0]; if (args.length > 1) passo = args[1]; }
    if (passo instanceof RbHash) passo = 1;
    const flt = _ehFloat(ini) || _ehFloat(fim) || _ehFloat(passo);
    const p = Number(_n(passo)), a = Number(_n(ini)), z = Number(_n(fim));
    if (p === 0) throw new ArgumentError("step can't be 0");
    const r = [];
    const excl = c instanceof RbRange && c.exclusivo;
    const n = Math.floor((z - a) / p + 1e-9);
    for (let i = 0; i <= n; i++) {
      const v = a + i * p;
      if (excl && v === z) break;
      r.push(flt ? new RbFloat(v) : v);
    }
    if (!fn) return r;
    r.forEach((x) => { fn(x); });
    return c;
  },
  chr: (c) => String.fromCodePoint(_n(c)),
  digits: (c, base = 10) => { const r = []; let x = BigInt(c); const b = BigInt(base); if (x === 0n) return [0]; while (x > 0n) { r.push(Number(x % b)); x /= b; } return r; },
  gcd: (a, b) => { let x = BigInt(a) < 0n ? -BigInt(a) : BigInt(a), y = BigInt(b) < 0n ? -BigInt(b) : BigInt(b); while (y) [x, y] = [y, x % y]; return _norm(x); },
  lcm: (a, b) => { if (_n(a) == 0 || _n(b) == 0) return 0; return rbDividir(rbMultiplicar(rbChamar(a, 'abs'), rbChamar(b, 'abs')), rbChamar(a, 'gcd', b)); }, // eslint-disable-line eqeqeq
  pow: (a, b, m) => (m === undefined ? rbPotencia(a, b) : _norm((() => { let r = 1n, x = BigInt(a) % BigInt(m), e = BigInt(b); const mm = BigInt(m); while (e > 0n) { if (e & 1n) r = (r * x) % mm; x = (x * x) % mm; e >>= 1n; } return r; })())),
  bit_length: (c) => (BigInt(c) < 0n ? (-BigInt(c) - 1n) : BigInt(c)).toString(2).replace(/^0$/, '').length,
};

// ---- Object e Kernel ----
const _ids = new WeakMap();
const _idsTexto = new Map();
let _proximoId = 8;
function _objectId(v) {
  if (v === null || v === undefined) return 8;
  if (v === true) return 20;
  if (v === false) return 0;
  if (_inteiro(v)) return typeof v === 'bigint' ? _norm(2n * v + 1n) : 2 * v + 1;
  const mapa = typeof v === 'string' ? _idsTexto : _ids;
  if (typeof v !== 'object' && typeof v !== 'function' && typeof v !== 'string') return 12;
  if (!mapa.has(v)) { _proximoId += 8; mapa.set(v, _proximoId); }
  return mapa.get(v);
}
function _incluiModulo(v, mod) { // o objeto é de uma classe que faz include do módulo?
  if (v === null || v === undefined || (typeof v !== 'object' && typeof v !== 'function')) return false;
  const inicio = typeof v === 'function' ? v : v.constructor;
  for (let c = inicio; typeof c === 'function' && c !== Function.prototype; c = Object.getPrototypeOf(c)) {
    if (Object.prototype.hasOwnProperty.call(c, 'rbIncluidos') && c.rbIncluidos.includes(mod)) return true;
  }
  return false;
}
function _ehInstancia(v, cls) { // is_a?, kind_of?
  if (cls === Object) return true;
  if (cls === String) return typeof v === 'string';
  if (cls === Array) return Array.isArray(v);
  if (cls instanceof RbClasse) {
    switch (cls.name) {
      case 'Integer': return _inteiro(v);
      case 'Float': return v instanceof RbFloat || (typeof v === 'number' && !Number.isInteger(v));
      case 'Numeric': return _ehNumero(v);
      case 'String': return typeof v === 'string';
      case 'Symbol': return v instanceof RbSimbolo;
      case 'Array': return Array.isArray(v);
      case 'Hash': return v instanceof RbHash;
      case 'Range': return v instanceof RbRange;
      case 'NilClass': return v === null || v === undefined;
      case 'TrueClass': return v === true;
      case 'FalseClass': return v === false;
      case 'Proc': return typeof v === 'function' && !_ehClasseJs(v);
      case 'Class': return typeof v === 'function' && _ehClasseJs(v);
      case 'Comparable': return _ehNumero(v) || typeof v === 'string' || _incluiModulo(v, cls);
      case 'Enumerable': return Array.isArray(v) || v instanceof RbHash || v instanceof RbRange || _incluiModulo(v, cls);
      case 'Object': case 'Kernel': case 'BasicObject': return true;
      default: return false;
    }
  }
  if (typeof cls === 'function') return v !== null && v !== undefined && (typeof v === 'object' || typeof v === 'function') && (v instanceof cls || _incluiModulo(v, cls));
  if (cls !== null && typeof cls === 'object') return _incluiModulo(v, cls);
  return false;
}
function _nomeMetodo(n) { return n instanceof RbSimbolo ? n.nome : String(n); }
// Métodos que o Ruby dá a todo objeto (respond_to?)
const _DE_TODOS = new Set(['to_s', 'inspect', 'class', 'nil?', 'is_a?', 'kind_of?', 'instance_of?', 'respond_to?', 'send',
  'public_send', 'freeze', 'frozen?', 'dup', 'clone', 'tap', 'then', 'itself', 'object_id', 'hash', 'method', 'instance_variables',
  'instance_variable_get', 'instance_variable_set', 'equal?', 'eql?', '==', '!=', '===']);
const _DO_TIPO = {}; // nome do tipo -> conjunto de métodos (preenchido no fim da seção)
function _tipoDe(v) {
  if (typeof v === 'string') return 'texto';
  if (_ehNumero(v)) return 'numero';
  if (Array.isArray(v)) return 'array';
  if (v instanceof RbHash) return 'hash';
  if (v instanceof RbRange) return 'range';
  if (v instanceof RbSimbolo) return 'simbolo';
  return 'outro';
}
function _responde(v, nome) {
  const n = _nomeMetodo(nome);
  if (_DE_TODOS.has(n)) return true;
  if (v !== null && v !== undefined && typeof v === 'object' && !_ehEmbutido(v)) {
    if (typeof v[n] === 'function') {
      const vis = typeof v.constructor === 'function' ? _visibilidadeDe(v.constructor, n) : null;
      return !(vis && vis.vis !== 'public') && !(v.constructor.rbPrivados && v.constructor.rbPrivados.has(n));
    }
    if (typeof v['respond_to_missing?'] === 'function') return rbVerdadeiro(v['respond_to_missing?'](rbSimbolo(n), false));
    if (typeof v.respond_to_missing === 'function') return rbVerdadeiro(v.respond_to_missing(rbSimbolo(n), false));
    return false;
  }
  if (typeof v === 'function') return typeof v[n] === 'function' || (_ehClasseJs(v) && n === 'new');
  const t = _DO_TIPO[_tipoDe(v)];
  return t ? t.has(n) : v === null || v === undefined ? ['to_a', 'to_s', 'to_i', 'to_f', 'inspect'].includes(n) : false;
}
function rbConverterInteger(v, base) { // Integer(x), Integer("ff", 16)
  if (v === null || v === undefined) throw new RbTypeError("can't convert nil into Integer");
  if (_inteiro(v)) return v;
  if (v instanceof RbFloat) return _comoInteiro(_paraInteiroRuby(Math.trunc(v.v)));
  if (typeof v === 'string') {
    const t = v.trim().replace(/(\d)_(?=\d)/g, '$1');
    const b = base === undefined ? 10 : _n(base);
    const ok = b === 10 ? /^[-+]?(0x[0-9a-f]+|0b[01]+|0o?[0-7]+|\d+)$/i.test(t) : /^[-+]?[0-9a-z]+$/i.test(t) && [...t.replace(/^[-+]/, '')].every((d) => parseInt(d, b) < b);
    if (!ok) throw new ArgumentError('invalid value for Integer(): ' + JSON.stringify(v));
    return _paraIntBase(t, b);
  }
  throw new RbTypeError("can't convert " + rbToS(rbClasse(v)) + ' into Integer');
}
function rbConverterArray(v) { // Array(x)
  if (v === null || v === undefined) return [];
  if (Array.isArray(v)) return v;
  if (v instanceof RbHash) return v.entries();
  if (v instanceof RbRange) return v.toArray();
  return [v];
}

class RbSaida { constructor(codigo) { this.codigo = codigo; } } // exit: sai depois dos ensure
class RbLancamento { constructor(tag, valor) { this.tag = tag; this.valor = valor; } } // throw :tag, valor
const _aoSair = [];
process.on('exit', () => { while (_aoSair.length) _aoSair.pop()(); });
process.on('unhandledRejection', (e) => {
  if (e instanceof RbSaida) { process.exitCode = e.codigo; return; }
  if (e instanceof RbLancamento) { process.exitCode = 1; process.stderr.write('uncaught throw ' + rbInspect(e.tag) + ' (UncaughtThrowError)\n'); return; }
  throw e;
});

class RbIO { // $stdout, $stderr, STDOUT, STDERR
  constructor(fd) { this.fd = fd; }
  _escrever(s) { (this.fd === 2 ? process.stderr : process.stdout).write(s); }
  puts(...args) {
    if (this.fd !== 2) return rbPuts(...args);
    this._escrever(args.length ? args.flat(Infinity).map((a) => { const s = rbToS(a); return s.endsWith('\n') ? s : s + '\n'; }).join('') : '\n');
    return null;
  }
  print(...args) { this._escrever(args.map(rbToS).join('')); return null; }
  write(...args) { const s = args.map(rbToS).join(''); this._escrever(s); return Buffer.byteLength(s); }
  printf(fmt, ...args) { this._escrever(rbFormat(fmt, ...args)); return null; }
  p(...args) { this._escrever(args.map((a) => rbInspect(a) + '\n').join('')); return args.length === 1 ? args[0] : args; }
  flush() { return this; }
  fsync() { return 0; }
  'sync'() { return true; }
  'sync='(v) { return v; }
  'tty?'() { return false; }
  'isatty'() { return false; }
  fileno() { return this.fd; }
  inspect() { return this.fd === 2 ? '#<IO:<STDERR>>' : '#<IO:<STDOUT>>'; }
}
RbIO.prototype['<<'] = function (v) { this.print(v); return this; };
const $stdout = new RbIO(1);
const $stderr = new RbIO(2);

function _numeroAleatorio(arg) {
  if (arg === undefined || arg === null || arg === 0) return new RbFloat(Math.random());
  if (arg instanceof RbRange) {
    const a = _n(arg.inicio), b = _n(arg.fim);
    if (_ehFloat(arg.inicio) || _ehFloat(arg.fim)) return new RbFloat(Number(a) + Math.random() * (Number(b) - Number(a)));
    return a + Math.floor(Math.random() * (b - a + (arg.exclusivo ? 0 : 1)));
  }
  if (arg instanceof RbFloat) return new RbFloat(Math.random() * arg.v);
  return Math.floor(Math.random() * Number(arg));
}
const _objeto = {
  'is_a?': (o, cls) => _ehInstancia(o, cls),
  'kind_of?': (o, cls) => _ehInstancia(o, cls),
  'instance_of?': (o, cls) => rbClasse(o) === cls || (cls === String && typeof o === 'string') || (cls === Array && Array.isArray(o)),
  'nil?': (o) => o === null || o === undefined,
  'respond_to?': (o, nome) => _responde(o, nome),
  send: (o, nome, ...args) => rbChamar(o, _nomeMetodo(nome), ...args),
  __send__: (o, nome, ...args) => rbChamar(o, _nomeMetodo(nome), ...args),
  object_id: _objectId,
  hash: (o) => _objectId(o),
  instance_variable_get: (o, nome) => _vazio(o['_' + _nomeMetodo(nome).slice(1)]),
  instance_variable_set(o, nome, v) { o['_' + _nomeMetodo(nome).slice(1)] = v; return v; },
  'instance_variable_defined?': (o, nome) => Object.prototype.hasOwnProperty.call(o, '_' + _nomeMetodo(nome).slice(1)),
  instance_variables: (o) => Object.keys(o).filter((k) => k.startsWith('_')).map((k) => rbSimbolo('@' + k.slice(1))),
  tap: (o, fn) => { fn(o); return o; },
  then: (o, fn) => fn(o),
  yield_self: (o, fn) => fn(o),
  itself: (o) => o,
  freeze(o) {
    if (o instanceof RbHash) o.congelado = true;
    else if (o !== null && typeof o === 'object' && !(o instanceof RbFloat || o instanceof RbSimbolo)) Object.freeze(o);
    return o;
  },
  'frozen?'(o) {
    if (o instanceof RbHash) return !!o.congelado;
    if (typeof o === 'string') return false;
    if (o !== null && typeof o === 'object') return o instanceof RbSimbolo || o instanceof RbFloat || o instanceof RbRange || Object.isFrozen(o);
    return true;
  },
  clone(o) { const c = rbDup(o); return rbMetodos['frozen?'](o) && typeof c === 'object' && c !== o ? rbMetodos.freeze(c) : c; },
  'eql?': (a, b) => _eql(a, b),
  'equal?': (a, b) => a === b,
  new(cls, ...args) {
    if (cls === Array || (cls instanceof RbClasse && cls.name === 'Array')) {
      const fn = args.find((a) => typeof a === 'function');
      const nums = args.filter((a) => typeof a !== 'function');
      if (Array.isArray(nums[0])) return nums[0].slice();
      return Array.from({ length: nums.length ? _n(nums[0]) : 0 }, (_, i) => (fn ? fn(i) : nums.length > 1 ? nums[1] : null));
    }
    if (cls === String) return args.length ? rbToS(args[0]) : '';
    if (cls === Object) return {};
    if (cls === RbRange) return new RbRange(args[0], args[1], rbVerdadeiro(args[2]));
    if (typeof cls === 'function') return new cls(...args);
    throw new NoMethodError("undefined method 'new' for " + rbInspect(cls));
  },
  rand: (_, arg) => _numeroAleatorio(arg),
  srand: () => 0,
  printf(_, fmt, ...args) { process.stdout.write(rbFormat(fmt, ...args)); return null; },
  pp: (_, ...args) => rbP(...args),
  warn(_, ...msgs) { for (const m of msgs.flat(Infinity)) process.stderr.write(rbToS(m) + '\n'); return null; },
  exit(_, codigo) { throw new RbSaida(codigo === undefined || codigo === true ? 0 : codigo === false ? 1 : _n(codigo)); },
  abort(_, msg) { if (msg !== undefined) process.stderr.write(rbToS(msg) + '\n'); throw new RbSaida(1); },
  at_exit(_, fn) { _aoSair.push(fn); return fn; },
  catch(_, tag, fn) {
    if (typeof tag === 'function') { fn = tag; tag = {}; }
    try { return fn(tag); } catch (e) {
      if (e instanceof RbLancamento && (e.tag === tag || rbIgual(e.tag, tag))) return e.valor;
      throw e;
    }
  },
  throw(_, tag, valor) { throw new RbLancamento(tag, valor === undefined ? null : valor); },
};

// ---- Math, Float::INFINITY, Integer.sqrt ----
const _f = (fn) => (x) => new RbFloat(fn(Number(_n(x))));
const _dominio = (nome, ok) => (x) => { const v = Number(_n(x)); if (!ok(v)) throw new MathDomainError('Numerical argument is out of domain - "' + nome + '"'); return v; };
const RbMath = {
  PI: new RbFloat(Math.PI),
  E: new RbFloat(Math.E),
  sqrt: (x) => new RbFloat(Math.sqrt(_dominio('sqrt', (v) => v >= 0)(x))),
  cbrt: _f(Math.cbrt),
  sin: _f(Math.sin), cos: _f(Math.cos), tan: _f(Math.tan),
  asin: _f(Math.asin), acos: _f(Math.acos), atan: _f(Math.atan),
  sinh: _f(Math.sinh), cosh: _f(Math.cosh), tanh: _f(Math.tanh),
  exp: _f(Math.exp),
  atan2: (y, x) => new RbFloat(Math.atan2(Number(_n(y)), Number(_n(x)))),
  hypot: (a, b) => new RbFloat(Math.hypot(Number(_n(a)), Number(_n(b)))),
  log(x, base) {
    const v = _dominio('log', (a) => a >= 0)(x);
    return new RbFloat(base === undefined ? Math.log(v) : Math.log(v) / Math.log(Number(_n(base))));
  },
  log2: (x) => new RbFloat(Math.log2(_dominio('log2', (a) => a >= 0)(x))),
  log10: (x) => new RbFloat(Math.log10(_dominio('log10', (a) => a >= 0)(x))),
};
Object.assign(rbClasseNomeada('Float'), {
  INFINITY: new RbFloat(Infinity), NAN: new RbFloat(NaN), EPSILON: new RbFloat(Number.EPSILON),
  MAX: new RbFloat(Number.MAX_VALUE), MIN: new RbFloat(2.2250738585072014e-308),
});
rbClasseNomeada('Integer').sqrt = (n) => {
  if (_n(n) < 0) throw new MathDomainError('Numerical argument is out of domain - "isqrt"');
  const b = BigInt(n);
  if (b < 2n) return _norm(b);
  let x = BigInt(Math.floor(Math.sqrt(Number(b))));
  while (x * x > b) x -= 1n;
  while ((x + 1n) * (x + 1n) <= b) x += 1n;
  return _norm(x);
};
const Integer = rbClasseNomeada('Integer');
const Float = rbClasseNomeada('Float');
const Numeric = rbClasseNomeada('Numeric');
const NilClass = rbClasseNomeada('NilClass');
const TrueClass = rbClasseNomeada('TrueClass');
const FalseClass = rbClasseNomeada('FalseClass');
const Proc = rbClasseNomeada('Proc');
const Kernel = rbClasseNomeada('Kernel');
const BasicObject = rbClasseNomeada('BasicObject');
const Comparable = rbClasseNomeada('Comparable');
const Enumerable = rbClasseNomeada('Enumerable');
const Hash = RbHash;
const Range = RbRange;
const ARGV = process.argv.slice(2);
const ENV = RbHash.de(Object.entries(process.env));

// ---- Operadores que o Ruby deixa o objeto definir ----
// Nome do método do usuário para cada operador (nome_operador, no gerador):
//   +  op_mais        -  op_menos       *  op_vezes      /  op_dividido   %  op_resto
//   ** op_potencia    == op_igual       <  op_menor      >  op_maior      <= op_menor_igual
//   >= op_maior_igual <=> op_comparar   [] op_indice     []= op_indice_atrib
//   << op_inserir     -@ op_negar       +@ op_positivo   !  op_nao        ===  op_igual_triplo
//   &  op_e           |  op_ou          ^  op_ou_exclusivo   ~ op_complemento   >> op_deslocar_direita
function _opUsuario(a, nome) { return a !== null && a !== undefined && typeof a === 'object' && typeof a[nome] === 'function'; }
function _relacional(a, b, nome, jsOp, teste) {
  if (_ehNumero(a) && _ehNumero(b)) return jsOp(_n(a), _n(b));
  if (_opUsuario(a, nome)) return a[nome](b);
  return teste(_ordem(a, b));
}
function rbMenor(a, b) { return _relacional(a, b, 'op_menor', (x, y) => x < y, (r) => r < 0); }
function rbMaior(a, b) { return _relacional(a, b, 'op_maior', (x, y) => x > y, (r) => r > 0); }
function rbMenorIgual(a, b) { return _relacional(a, b, 'op_menor_igual', (x, y) => x <= y, (r) => r <= 0); }
function rbMaiorIgual(a, b) { return _relacional(a, b, 'op_maior_igual', (x, y) => x >= y, (r) => r >= 0); }
function rbComparar(a, b) { return _cmp(a, b); } // a <=> b
function rbE(a, b) { // a & b
  if (typeof a === 'boolean' || a === null || a === undefined) return rbVerdadeiro(a) && rbVerdadeiro(b);
  if (Array.isArray(a)) return _unicos(a.filter((x) => b.some((y) => rbIgual(x, y))));
  if (_inteiro(a) && _inteiro(b)) return _norm(BigInt(a) & BigInt(b));
  if (_opUsuario(a, 'op_e')) return a.op_e(b);
  throw new NoMethodError("undefined method '&' for " + rbInspect(a));
}
function rbOu(a, b) { // a | b
  if (typeof a === 'boolean' || a === null || a === undefined) return rbVerdadeiro(a) || rbVerdadeiro(b);
  if (Array.isArray(a)) return _unicos(a.concat(b));
  if (_inteiro(a) && _inteiro(b)) return _norm(BigInt(a) | BigInt(b));
  if (_opUsuario(a, 'op_ou')) return a.op_ou(b);
  throw new NoMethodError("undefined method '|' for " + rbInspect(a));
}
function rbOuExclusivo(a, b) { // a ^ b
  if (typeof a === 'boolean' || a === null || a === undefined) return rbVerdadeiro(a) !== rbVerdadeiro(b);
  if (_inteiro(a) && _inteiro(b)) return _norm(BigInt(a) ^ BigInt(b));
  if (_opUsuario(a, 'op_ou_exclusivo')) return a.op_ou_exclusivo(b);
  throw new NoMethodError("undefined method '^' for " + rbInspect(a));
}
function rbComplemento(a) { // ~a
  if (_inteiro(a)) return _norm(~BigInt(a));
  if (_opUsuario(a, 'op_complemento')) return a.op_complemento();
  throw new NoMethodError("undefined method '~' for " + rbInspect(a));
}
function rbDeslocarDireita(a, b) { // a >> b (com lambdas: composição)
  if (typeof a === 'function' && typeof b === 'function') return (...args) => b(a(...args));
  if (_inteiro(a) && _inteiro(b)) return _norm(BigInt(a) >> BigInt(b));
  if (_opUsuario(a, 'op_deslocar_direita')) return a.op_deslocar_direita(b);
  throw new NoMethodError("undefined method '>>' for " + rbInspect(a));
}
function rbIgualTriplo(padrao, valor) { // padrao === valor
  if (_opUsuario(padrao, 'op_igual_triplo')) return padrao.op_igual_triplo(valor);
  return rbCasa(padrao, valor);
}
function rbNaoIgual(a, b) { return !rbIgual(a, b); }

// ---- Registro na tabela rbMetodos ----
Object.assign(rbMetodos, _colecao, _matriz, _hash, _texto, _numero, _objeto, {
  // nomes que existem para mais de um tipo
  reverse: (c) => (typeof c === 'string' ? [...c].reverse().join('') : c.slice().reverse()),
  succ: (c) => (typeof c === 'string' ? _succ(c) : rbSomarOp(c, 1)),
  next: (c) => (typeof c === 'string' ? _succ(c) : rbSomarOp(c, 1)),
  ord: (c) => (typeof c === 'string' ? c.codePointAt(0) : c),
  index(c, ...args) {
    if (typeof c === 'string') { const i = c.indexOf(args[0], args[1]); return i < 0 ? null : i; }
    const i = _buscarItem(c, args);
    return i < 0 ? null : i;
  },
  rindex(c, ...args) {
    if (typeof c === 'string') { const i = c.lastIndexOf(args[0]); return i < 0 ? null : i; }
    return _matriz.rindex(c, ...args);
  },
  slice: (c, ...args) => (c instanceof RbHash ? _hash.slice(c, ...args) : rbIndice(c, ...args)),
  prepend: (c, ...vs) => (typeof c === 'string' ? vs.join('') + c : _matriz.unshift(c, ...vs)),
  to_s: (c, base) => (base !== undefined && _inteiro(c) ? c.toString(_n(base)) : rbToS(c)),
  to_a(c) {
    if (c instanceof RbRange || c instanceof RbHash) return _itens(c).slice();
    if (Array.isArray(c)) return c.slice();
    if (c !== null && typeof c === 'object' && typeof c.each === 'function') return _itens(c).slice(); // issue 29: classe sua com each
    return c === null || c === undefined ? [] : [c];
  },
  round: _numero.round,
  // apelidos
  collect: rbMapear, filter: rbSelecionar, find_all: rbSelecionar, detect: _colecao.find, reduce: _colecao.inject,
  'member?': rbIncluir, entries: (c) => _itens(c).slice(), append: _matriz.push, 'has_key?': _hash['key?'], 'has_value?': _hash['value?'],
  update: _hash['merge!'], collect_concat: _colecao.flat_map,
  // operadores chamados por nome: reduce(:+), sort(&:<), x.send(:+, 1)
  '+': rbSomarOp, '-': rbSubtrairOp, '*': rbMultiplicar, '/': rbDividir, '%': rbResto, '**': rbPotencia,
  '==': rbIgual, '!=': rbNaoIgual, '<': rbMenor, '>': rbMaior, '<=': rbMenorIgual, '>=': rbMaiorIgual, '<=>': rbComparar,
  '<<': rbInserir, '[]': rbIndice, '[]=': rbDefinirIndice, '-@': rbNegar, '+@': rbMaisUnario, '===': rbIgualTriplo,
  '&': rbE, '|': rbOu, '^': rbOuExclusivo, '~': rbComplemento, '>>': rbDeslocarDireita,
});
// reverse!, sort!, map!... mudam o array (ou hash) no lugar
for (const nome of ['sort', 'sort_by', 'map', 'collect', 'uniq', 'reverse', 'compact', 'flatten', 'shuffle', 'rotate', 'select', 'filter', 'reject']) {
  rbMetodos[nome + '!'] = (c, ...args) => {
    _livre(c);
    const r = rbMetodos[nome](c, ...args);
    if (c instanceof RbHash) c.mapa = r.mapa; else c.splice(0, c.length, ...r);
    return c;
  };
}
// s.upcase!, s.gsub!...: o texto do JS não muda; o gerador atribui o resultado de volta à variável
function rbMutar(valor, nome, ...args) {
  if (typeof valor === 'string') {
    const base = nome.endsWith('!') ? nome.slice(0, -1) : nome;
    if (base === 'concat') return valor + args.map((a) => rbToS(a)).join('');
    if (base === 'prepend') return args.map((a) => rbToS(a)).join('') + valor;
    if (base === 'replace') return rbToS(args[0]);
    if (base === 'clear') return '';
    if (base === 'insert') {
      let i = args[0];
      if (i < 0) i = valor.length + i + 1;
      return valor.slice(0, i) + rbToS(args[1]) + valor.slice(i);
    }
    return rbChamar(valor, base, ...args);
  }
  rbChamar(valor, nome, ...args);
  return valor;
}
// a&.b: só chama se a não for nil
function rbSeguro(alvo, fn) { return alvo === null || alvo === undefined ? null : fn(alvo); }
// x rescue y: o valor de y se x lançar um erro (só StandardError, como no Ruby)
function rbResgatar(fn, padrao) {
  try { return fn(); } catch (e) { if (e instanceof StandardError) return padrao(); throw e; }
}
// a, b = x: o que cada destino recebe (vetor como está; qualquer outro valor vira [x])
function rbDesempacotar(v) {
  if (Array.isArray(v)) return v;
  if (v !== null && v !== undefined && typeof v.to_ary === 'function') return v.to_ary();
  return [v];
}
// objeto.nome = v: chama nome= e devolve v
function rbAtribuirAttr(obj, nome, valor) { rbChamar(obj, nome + '=', valor); return valor; }
// um break no bloco sai do método que chamou o bloco
for (const nome of ['each_with_index', 'each_with_object', 'inject', 'reduce', 'find', 'detect', 'find_index', 'index', 'min_by', 'max_by',
  'sort_by', 'sort', 'group_by', 'partition', 'each_slice', 'each_cons', 'flat_map', 'filter_map', 'take_while', 'drop_while', 'reverse_each',
  'cycle', 'map', 'collect', 'select', 'filter', 'reject', 'find_all', 'count', 'sum', 'any?', 'all?', 'none?', 'one?', 'upto', 'downto',
  'step', 'times', 'each_char', 'each_line', 'each_key', 'each_value', 'each_pair', 'each_index', 'transform_values', 'transform_keys',
  'delete_if', 'keep_if', 'combination', 'permutation', 'to_h', 'uniq', 'tap', 'with_index', 'each_entry', 'each']) {
  if (typeof rbMetodos[nome] === 'function') rbMetodos[nome] = _comBreak(rbMetodos[nome]);
}
// o que cada tipo responde (respond_to?)
const _juntarNomes = (...tabelas) => new Set(tabelas.flatMap((t) => (Array.isArray(t) ? t : Object.keys(t))));
const _NOMES_COLECAO = ['each', 'map', 'select', 'reject', 'count', 'sum', 'first', 'take', 'include?', 'to_a', 'size', 'length', 'empty?',
  'min', 'max', 'sort', 'find', 'collect', 'filter', 'inject', 'reduce', 'to_h', 'entries', 'member?', 'each_with_index', 'zip'];
_DO_TIPO.array = _juntarNomes(_colecao, _matriz, _NOMES_COLECAO, ['join', 'reverse', '+', '-', '*', '&', '|', '<<', '[]', '[]=', 'concat',
  'delete', 'sort!', 'map!', 'uniq!', 'pack', 'flatten', 'push', 'pop', 'shift', 'unshift', 'index', 'slice', 'to_ary', 'to_a', 'first', 'last']);
_DO_TIPO.hash = _juntarNomes(_colecao, _hash, _NOMES_COLECAO, ['keys', 'values', '[]', '[]=', 'delete', 'key?', 'has_key?', 'compact', 'clear', 'fetch', 'dig', 'to_hash', 'each_pair']);
_DO_TIPO.range = _juntarNomes(_colecao, _NOMES_COLECAO, ['last', 'cover?', 'step', 'begin', 'end', '===', 'exclude_end?']);
_DO_TIPO.texto = _juntarNomes(_texto, ['upcase', 'downcase', 'strip', 'chomp', 'split', 'to_i', 'to_f', 'to_s', 'to_str', 'to_sym', 'tr', 'reverse', 'length',
  'size', 'include?', 'empty?', '+', '*', '%', '<=>', '[]', '<<', 'count', 'index', 'slice', 'succ', 'next', 'ord', 'delete', 'between?', 'freeze']);
_DO_TIPO.numero = _juntarNomes(_numero, ['to_i', 'to_f', 'to_s', 'to_int', 'times', '+', '-', '*', '/', '%', '**', '<=>', 'between?', 'succ', 'next', 'ord', 'chr', 'size', 'coerce']);
_DO_TIPO.simbolo = new Set(['to_s', 'to_sym', 'to_proc', 'length', 'size', 'upcase', 'downcase', '<=>', 'inspect']);


// ---- Issue 29: módulos, visibilidade e classes reabertas ----
const _hasOwn = (o, n) => Object.prototype.hasOwnProperty.call(o, n);
function _def(alvo, nome, valor) { // método não enumerável, como os do class
  Object.defineProperty(alvo, nome, { value: valor, writable: true, configurable: true, enumerable: false });
}
// o que o Ruby dá a todo objeto: super dentro de method_missing e de respond_to_missing? cai aqui
_def(Object.prototype, 'method_missing', function (nome, ...args) {
  throw new NoMethodError("undefined method '" + _nomeMetodo(nome) + "' for " + rbInspect(this));
});
_def(Object.prototype, 'respond_to_missing?', function () { return false; });
function _cadeia(cls) {
  const r = [];
  for (let c = cls; typeof c === 'function' && c !== Function.prototype && c !== Object; c = Object.getPrototypeOf(c)) r.push(c);
  return r;
}
// onde o método foi definido e com qual visibilidade: { dono, vis } ou null
function _visibilidadeDe(cls, nome) {
  for (const c of _cadeia(cls)) {
    const mapa = _hasOwn(c, 'rbVisibilidade') ? c.rbVisibilidade : null;
    if (mapa && mapa[nome]) return { dono: c, vis: mapa[nome] };
    if (_hasOwn(c.prototype, nome)) return { dono: c, vis: 'public' };
  }
  return null;
}
function _nomeDaClasse(o) { return o.constructor.rubyName || o.constructor.name; }
// chamada com objeto explícito quando o programa usa private ou protected:
// ctx é o objeto de quem chama (o this do trecho de código)
function rbChamarEx(ctx, obj, nome, ...args) {
  if (obj !== null && obj !== undefined && typeof obj === 'object' && !_ehEmbutido(obj) && typeof obj.constructor === 'function') {
    const v = _visibilidadeDe(obj.constructor, nome);
    if (v && v.vis === 'private' && obj !== ctx)
      throw new NoMethodError("private method '" + nome + "' called for an instance of " + _nomeDaClasse(obj));
    if (v && v.vis === 'protected' && !(ctx !== null && ctx !== undefined && typeof ctx === 'object' && ctx instanceof v.dono))
      throw new NoMethodError("protected method '" + nome + "' called for an instance of " + _nomeDaClasse(obj));
  }
  return rbChamar(obj, nome, ...args);
}
function _herdaVisibilidade(cls, mod) { // os métodos copiados do módulo mantêm private/protected
  if (typeof mod !== 'function' || !_hasOwn(mod, 'rbVisibilidade')) return;
  if (!_hasOwn(cls, 'rbVisibilidade')) cls.rbVisibilidade = {};
  for (const [n, v] of Object.entries(mod.rbVisibilidade)) if (!_hasOwn(cls.prototype, n) || !_visibilidadeProprio(cls, n)) cls.rbVisibilidade[n] = v;
}
function _visibilidadeProprio(cls, n) { return _hasOwn(cls, 'rbVisibilidade') && cls.rbVisibilidade[n] !== undefined; }
function _instalarComparable(cls) { // include Comparable: tudo sai de <=>
  const cmp = (a, b) => {
    const r = typeof a.op_comparar === 'function' ? a.op_comparar(b) : null;
    if (r === null || r === undefined) throw new ArgumentError('comparison of ' + _nomeDaClasse(a) + ' with ' + (b === null || b === undefined || typeof b === 'boolean' || _ehNumero(b) ? rbInspect(b) : rbToS(rbClasse(b))) + ' failed');
    return Number(_n(r));
  };
  const instala = (n, fn) => { if (!_hasOwn(cls.prototype, n)) _def(cls.prototype, n, fn); };
  instala('op_menor', function (o) { return cmp(this, o) < 0; });
  instala('op_maior', function (o) { return cmp(this, o) > 0; });
  instala('op_menor_igual', function (o) { return cmp(this, o) <= 0; });
  instala('op_maior_igual', function (o) { return cmp(this, o) >= 0; });
  instala('op_igual', function (o) {
    if (this === o) return true;
    const r = typeof this.op_comparar === 'function' ? this.op_comparar(o) : null;
    return r !== null && r !== undefined && Number(_n(r)) === 0;
  });
  instala('between?', function (a, b) { return cmp(this, a) >= 0 && cmp(this, b) <= 0; });
  instala('clamp', function (a, b) {
    if (b === undefined && a instanceof RbRange) { b = a.fim; a = a.inicio; }
    if (cmp(a, b) > 0) throw new ArgumentError('min argument must be less than or equal to max argument');
    return cmp(this, a) < 0 ? a : cmp(this, b) > 0 ? b : this;
  });
}
function rbIncluirModulo(cls, mod) { // include Modulo
  if (!_hasOwn(cls, 'rbIncluidos')) cls.rbIncluidos = [];
  if (cls.rbIncluidos.includes(mod)) return;
  if (typeof mod === 'function') for (const sub of _hasOwn(mod, 'rbIncluidos') ? mod.rbIncluidos : []) rbIncluirModulo(cls, sub);
  cls.rbIncluidos.push(mod);
  if (mod === Comparable) { _instalarComparable(cls); return; }
  if (typeof mod !== 'function') return;
  for (const n of Object.getOwnPropertyNames(mod.prototype)) {
    if (n === 'constructor' || _hasOwn(cls.prototype, n)) continue; // o método da própria classe vale mais que o do módulo
    Object.defineProperty(cls.prototype, n, Object.getOwnPropertyDescriptor(mod.prototype, n));
  }
  _herdaVisibilidade(cls, mod);
  if (typeof mod.included === 'function') mod.included(cls);
}
function rbExtender(alvo, mod) { // extend Modulo (na classe) e obj.extend(Modulo)
  if (typeof mod !== 'function' || alvo === null || alvo === undefined) return alvo;
  for (const n of Object.getOwnPropertyNames(mod.prototype)) {
    if (n === 'constructor') continue;
    Object.defineProperty(alvo, n, Object.getOwnPropertyDescriptor(mod.prototype, n));
  }
  if (typeof alvo === 'function') { // os métodos de classe do módulo (module_function e def self.x) não são herdados: só os de instância
    if (!_hasOwn(alvo, 'rbExtendidos')) alvo.rbExtendidos = [];
    alvo.rbExtendidos.push(mod);
  }
  if (typeof mod.extended === 'function' && alvo !== mod) mod.extended(alvo);
  return alvo;
}
function rbAlias(cls, novo, velho) { // alias novo velho, alias_method :novo, :velho
  let f = cls.prototype[velho];
  if (typeof f !== 'function' && _hasOwn(rbMetodos, velho)) { const m = rbMetodos[velho]; f = function (...a) { return m(this, ...a); }; }
  if (typeof f !== 'function') throw new NameError("undefined method '" + velho + "' for class '" + (cls.rubyName || cls.name) + "'");
  _def(cls.prototype, novo, f);
  const v = _visibilidadeDe(cls, velho);
  if (v && v.vis !== 'public') { if (!_hasOwn(cls, 'rbVisibilidade')) cls.rbVisibilidade = {}; cls.rbVisibilidade[novo] = v.vis; }
  return rbSimbolo(novo);
}
function rbDefinirMetodo(cls, nome, fn) { // define_method(:nome) { ... }
  _def(cls.prototype, nome, fn);
  return rbSimbolo(nome);
}
function rbReabrir(cls, tmp) { // class Pessoa ... end uma segunda vez: copia o que a classe nova trouxe
  for (const n of Object.getOwnPropertyNames(tmp.prototype)) {
    if (n === 'constructor') continue;
    Object.defineProperty(cls.prototype, n, Object.getOwnPropertyDescriptor(tmp.prototype, n));
    if (_hasOwn(cls, 'rbVisibilidade') && !(_hasOwn(tmp, 'rbVisibilidade') && tmp.rbVisibilidade[n])) delete cls.rbVisibilidade[n];
  }
  for (const n of Object.getOwnPropertyNames(tmp)) {
    if (['length', 'name', 'prototype', 'rbVisibilidade', 'rbIncluidos'].includes(n)) continue;
    Object.defineProperty(cls, n, Object.getOwnPropertyDescriptor(tmp, n));
  }
  if (_hasOwn(tmp, 'rbVisibilidade')) cls.rbVisibilidade = Object.assign(_hasOwn(cls, 'rbVisibilidade') ? cls.rbVisibilidade : {}, tmp.rbVisibilidade);
  return cls;
}
const _TIPOS_EMBUTIDOS = { // class String ... end: a que valores o método novo vale
  String: (o) => typeof o === 'string', Integer: (o) => _inteiro(o), Float: (o) => o instanceof RbFloat,
  Numeric: (o) => _ehNumero(o), Array: (o) => Array.isArray(o), Hash: (o) => o instanceof RbHash,
  Symbol: (o) => o instanceof RbSimbolo, Range: (o) => o instanceof RbRange, NilClass: (o) => o === null || o === undefined,
  TrueClass: (o) => o === true, FalseClass: (o) => o === false, Proc: (o) => typeof o === 'function', Object: () => true,
  Comparable: () => true, Kernel: () => true, Enumerable: (o) => Array.isArray(o) || o instanceof RbHash || o instanceof RbRange,
};
function rbReabrirBuiltin(nome, tmp) { // class String; def gritar ... end; end
  const vale = _TIPOS_EMBUTIDOS[nome];
  for (const n of Object.getOwnPropertyNames(tmp.prototype)) {
    if (n === 'constructor') continue;
    const f = tmp.prototype[n];
    if (typeof f !== 'function') continue;
    const anterior = _hasOwn(rbMetodos, n) ? rbMetodos[n] : null;
    rbMetodos[n] = function (o, ...args) {
      if (vale && vale(o)) return f.apply(o, args);
      if (anterior) return anterior(o, ...args);
      throw new NoMethodError("undefined method '" + n + "' for " + rbInspect(o));
    };
    if (nome === 'Object') _def(Object.prototype, n, f);
  }
}
rbMetodos.superclass = (c) => { // Filho.superclass
  const p = typeof c === 'function' ? Object.getPrototypeOf(c) : null;
  if (typeof p === 'function' && p !== Function.prototype) return p === Error ? rbClasseNomeada('Exception') : p;
  return rbClasseNomeada('Object');
};
const _incluirColecao = rbMetodos['include?'];
rbMetodos['include?'] = (o, ...a) => (typeof o === 'function' && _ehClasseJs(o) ? _incluiModulo(o, a[0]) : _incluirColecao(o, ...a)); // Classe.include?(Modulo)
Object.assign(rbMetodos, {
  public_send: (o, nome, ...args) => rbChamarEx(null, o, _nomeMetodo(nome), ...args),
  extend: (o, ...mods) => { for (const m of mods) rbExtender(o, m); return o; },
});

// ---- Issue 29: mais métodos de coleção e texto, e lazy ----
class RbLazy { // (1..Float::INFINITY).lazy.map { }.select { }.first(3)
  constructor(gen) { this.gen = gen; }
  [Symbol.iterator]() { return this.gen(); }
  _novo(fn) { const g = this.gen; return new RbLazy(() => fn(g())); }
  map(fn) { return this._novo(function* (it) { for (const x of it) yield _bl(fn, x); }); }
  select(fn) { return this._novo(function* (it) { for (const x of it) if (rbVerdadeiro(_bl(fn, x))) yield x; }); }
  reject(fn) { return this._novo(function* (it) { for (const x of it) if (!rbVerdadeiro(_bl(fn, x))) yield x; }); }
  filter_map(fn) { return this._novo(function* (it) { for (const x of it) { const v = _bl(fn, x); if (rbVerdadeiro(v)) yield v; } }); }
  flat_map(fn) { return this._novo(function* (it) { for (const x of it) { const v = _bl(fn, x); if (Array.isArray(v)) yield* v; else yield v; } }); }
  take_while(fn) { return this._novo(function* (it) { for (const x of it) { if (!rbVerdadeiro(_bl(fn, x))) return; yield x; } }); }
  drop_while(fn) { return this._novo(function* (it) { let indo = true; for (const x of it) { if (indo && rbVerdadeiro(_bl(fn, x))) continue; indo = false; yield x; } }); }
  take(n) { return this._novo(function* (it) { if (n <= 0) return; let i = 0; for (const x of it) { yield x; if (++i >= n) return; } }); }
  drop(n) { return this._novo(function* (it) { let i = 0; for (const x of it) { if (i++ >= n) yield x; } }); }
  with_index(desde = 0, fn) {
    if (typeof desde === 'function') { fn = desde; desde = 0; }
    return this._novo(function* (it) { let i = _n(desde); for (const x of it) { yield fn ? fn(x, i) : [x, i]; i++; } });
  }
  each_with_index(fn) { return this.with_index(0, fn); }
  uniq() { return this._novo(function* (it) { const vistos = []; for (const x of it) if (!vistos.some((y) => rbIgual(x, y))) { vistos.push(x); yield x; } }); }
  lazy() { return this; }
  first(n) {
    if (n === undefined) { for (const x of this) return x; return null; }
    const r = [];
    if (n <= 0) return r;
    for (const x of this) { r.push(x); if (r.length >= n) break; }
    return r;
  }
  to_a() { return [...this]; }
  force() { return [...this]; }
  eager() { return [...this]; }
  each(fn) { for (const x of this) _bl(fn, x); return this; }
  include(v) { for (const x of this) if (rbIgual(x, v)) return true; return false; }
  'include?'(v) { return this.include(v); }
  find(fn) { for (const x of this) if (rbVerdadeiro(_bl(fn, x))) return x; return null; }
  inspect() { return '#<Enumerator::Lazy: ...>'; }
  to_s() { return this.inspect(); }
}
const _unir = (c, ...outros) => _unicos([...c, ...outros.flat(1)]);
Object.assign(rbMetodos, {
  lazy: (c) => new RbLazy(function* () { if (c instanceof RbRange) yield* c; else yield* _itens(c); }),
  chunk_while(c, fn) {
    const itens = _itens(c), r = [];
    for (const x of itens) { const ult = r[r.length - 1]; if (ult && rbVerdadeiro(fn(ult[ult.length - 1], x))) ult.push(x); else r.push([x]); }
    return r;
  },
  slice_when(c, fn) {
    const itens = _itens(c), r = [];
    for (const x of itens) { const ult = r[r.length - 1]; if (ult && !rbVerdadeiro(fn(ult[ult.length - 1], x))) ult.push(x); else r.push([x]); }
    return r;
  },
  chunk(c, fn) {
    const r = [];
    for (const x of _itens(c)) {
      const k = _bl(fn, x), ult = r[r.length - 1];
      if (ult && rbIgual(ult[0], k)) ult[1].push(x); else r.push([k, [x]]);
    }
    return r;
  },
  tally_by(c, fn) { const h = new RbHash(); for (const x of _itens(c)) { const k = _bl(fn, x); h.set(k, h.has(k) ? h.get(k) + 1 : 1); } return h; },
  at: (c, i) => rbIndice(c, i),
  union: _unir,
  intersection: (c, ...outros) => outros.reduce((a, o) => _unicos(a.filter((x) => o.some((y) => rbIgual(x, y)))), _itens(c)),
  difference: (c, ...outros) => outros.reduce((a, o) => a.filter((x) => !o.some((y) => rbIgual(x, y))), _itens(c)),
  'intersect?': (c, o) => _itens(c).some((x) => o.some((y) => rbIgual(x, y))),
  minmax_by(c, fn) { const itens = _itens(c); return [rbChamar(itens, 'min_by', fn), rbChamar(itens, 'max_by', fn)]; },
  assoc: (c, k) => (c instanceof RbHash ? (c.has(k) ? [k, c.get(k)] : null) : _itens(c).find((p) => Array.isArray(p) && rbIgual(p[0], k)) || null),
  rassoc: (c, v) => _itens(c).find((p) => Array.isArray(p) && rbIgual(p[1], v)) || null,
  fill(c, ...args) {
    _livre(c);
    if (typeof args[args.length - 1] === 'function') { const fn = args.pop(); for (let i = args.length ? _n(args[0]) : 0; i < c.length; i++) c[i] = fn(i); return c; }
    const ini = args.length > 1 ? _n(args[1]) : 0, qtd = args.length > 2 ? _n(args[2]) : c.length - ini;
    for (let i = ini; i < ini + qtd; i++) c[i] = args[0];
    return c;
  },
  'slice!': (c, ...args) => {
    if (typeof c === 'string') throw new NoMethodError("undefined method 'slice!' for " + rbInspect(c));
    _livre(c);
    const r = rbIndice(c, ...args);
    if (args.length === 1 && _inteiro(args[0])) { const i = _n(args[0]) < 0 ? c.length + _n(args[0]) : _n(args[0]); if (i >= 0 && i < c.length) c.splice(i, 1); return r; }
    let ini, qtd;
    if (args[0] instanceof RbRange) { ini = _n(args[0].inicio) || 0; if (ini < 0) ini += c.length; let f = args[0].fim === null ? c.length - 1 : _n(args[0].fim); if (f < 0) f += c.length; if (args[0].exclusivo && args[0].fim !== null) f--; qtd = f - ini + 1; }
    else { ini = _n(args[0]) < 0 ? c.length + _n(args[0]) : _n(args[0]); qtd = _n(args[1]); }
    if (ini <= c.length && qtd > 0) c.splice(ini, qtd);
    return r;
  },
  bsearch(c, fn) { for (const x of _itens(c)) { const r = fn(x); if (r === true || r === 0) return x; } return null; },
  delete_prefix: (s, p) => (s.startsWith(p) ? s.slice(p.length) : s),
  delete_suffix: (s, p) => (p !== '' && s.endsWith(p) ? s.slice(0, -p.length) : s),
  bytesize: (s) => Buffer.byteLength(s, 'utf8'),
  codepoints: (s) => [...s].map((ch) => ch.codePointAt(0)),
  'ascii_only?': (s) => /^[\x00-\x7f]*$/.test(s),
  magnitude: (n) => rbChamar(n, 'abs'),
  to_int: (n) => rbChamar(n, 'to_i'),
  gcdlcm: (a, b) => [rbChamar(a, 'gcd', b), rbChamar(a, 'lcm', b)],
});

// ---- Issue 29: iteradores chamados sem bloco devolvem a lista (o "enumerador" do Ruby) ----
const _SEM_BLOCO = {
  each_char: (o) => [...o],
  each_byte: (o) => [...Buffer.from(o, 'utf8')],
  each_line: (o) => rbChamar(o, 'lines'),
  each_index: (o) => Array.from({ length: o.length }, (_, i) => i),
  each_key: (o) => rbChamar(o, 'keys'),
  each_value: (o) => rbChamar(o, 'values'),
  each_pair: (o) => _itens(o).slice(),
};
for (const [n, lista] of Object.entries(_SEM_BLOCO)) {
  const orig = _hasOwn(rbMetodos, n) ? rbMetodos[n] : null;
  rbMetodos[n] = (o, ...a) => (typeof a[a.length - 1] === 'function' || (!orig && a.length) ? (orig ? orig(o, ...a) : lista(o)) : lista(o));
}

const _inserirArray = rbMetodos.insert;
rbMetodos.insert = (c, i, ...vs) => { // "hello".insert(2, "XX") devolve o texto novo (o texto não muda no lugar)
  if (typeof c !== 'string') return _inserirArray(c, i, ...vs);
  const p = _n(i) < 0 ? c.length + _n(i) + 1 : _n(i);
  if (p < 0 || p > c.length) throw new IndexError('index ' + _n(i) + ' out of string');
  return c.slice(0, p) + vs.join('') + c.slice(p);
};

for (const n of ['length', 'size']) {
  const orig = rbMetodos[n];
  rbMetodos[n] = (o, ...a) => (o instanceof RbSimbolo ? [...o.nome].length : orig(o, ...a)); // :abc.length
}

function rand(arg) { return _numeroAleatorio(arg); } // rand, rand(10), rand(1..6) sem objeto
function srand() { return 0; }
function printf(fmt, ...args) { process.stdout.write(rbFormat(fmt, ...args)); return null; } // printf("%d\n", x)
function pp(...args) { return rbP(...args); } // pp x
function warn(...msgs) { for (const m of msgs.flat()) process.stderr.write(rbToS(m) + '\n'); return null; }
class RbLancar { constructor(tag, valor) { this.tag = tag; this.valor = valor; } } // throw :x, valor
function catch_(tag, fn) { // catch(:x) { ... throw :x, valor ... }
  if (typeof tag === 'function') { fn = tag; tag = {}; }
  try { return fn(tag); } catch (e) { if (e instanceof RbLancar && rbIgual(e.tag, tag)) return e.valor; throw e; }
}
function throw_(tag, valor = null) { throw new RbLancar(tag, valor); }
function exit(codigo) { process.exit(codigo === false ? 1 : codigo === undefined || codigo === true || codigo === null ? 0 : Number(_n(codigo))); } // exit, exit(1)
function abort(msg) { if (msg !== undefined) process.stderr.write(rbToS(msg) + '\n'); process.exit(1); }
function putc(c) { process.stdout.write(typeof c === 'string' ? c.slice(0, 1) : String.fromCharCode(_n(c))); return c; }

// ---- Issue 24: Integração do runtime ----
module.exports = {
  // base
  StandardError, ZeroDivisionError, FiberError, RbClasse, rbClasseNomeada, rbMetodos,
  // issue 2
  rbPuts, rbPrint, rbP, rbToS,
  // issue 3
  RbFloat, rbFloat, rbDividir, rbResto, rbMultiplicar, rbPotencia, rbNegar, rbMaisUnario,
  // issue 5
  RbSimbolo, rbSimbolo, rbInspect, rbClasse,
  // issue 6
  rbVerdadeiro, rbIgual,
  // issue 7
  rbCasa,
  // issue 9
  RbHash, rbIndice, rbDefinirIndice, rbPrimeiro, rbTamanho, rbJuntar, rbInserir, rbIncluir,
  rbRemover, rbDup, rbTomar,
  // issue 10
  RbRange, rbCobre, rbEntre, rbVazio, rbCada, rbBreak, rbRedo, rbMapear, rbSelecionar, rbRejeitar, rbContar,
  rbSomar, rbShift, rbFormat, rbMax, rbMin,
  // issue 11
  rbGets, rbChomp, rbStrip, rbSplit, rbParaI, rbParaF, rbDowncase, rbUpcase, rbTr,
  rbSepararKw, rbKw, rbKwObrigatorio, rbKwResto, rbKwVerificar, RbRetorno, rbRaise,
  // issue 12
  rbChamar, rbBlocoSimbolo, rbMetodo, rbHashComPadrao,
  // issue 14
  rbSomarOp, rbSubtrairOp,
  // issue 15
  ArgumentError, RbTypeError, RuntimeError, rbConverterFloat,
  // issue 16
  rbAncestrais,
  // issues 18 a 23
  RbFiber, rbLoop, rbLoopAsync, RbThread, rbSleep, rbRelogio, Process, RbMutex, RbTarefa, rbAsync, rbVezes, RbRactor, rbStdin, rbBlocoAsync,
  // issue 29: classes de erro, operadores, conversões, Math, saída e constantes do Ruby
  NameError, NoMethodError, KeyError, IndexError, StopIteration, RangeError, FrozenError, IOError, NotImplementedError, FloatDomainError,
  rand, srand, printf, putc, pp, exit, abort, warn, catch_, throw_, rbRetry, rbBreakCom, RbLazy, rbChamarEx, rbIncluirModulo, rbExtender, rbAlias, rbDefinirMetodo, rbReabrir, rbReabrirBuiltin,
  rbBig, rbMutar, rbSeguro, rbResgatar, rbDesempacotar, rbAtribuirAttr, rbMenor, rbMaior, rbMenorIgual, rbMaiorIgual, rbComparar, rbE, rbOu, rbOuExclusivo, rbComplemento, rbDeslocarDireita,
  rbIgualTriplo, rbNaoIgual, rbConverterInteger, rbConverterArray, RbMath, RbSaida, RbLancamento, RbIO,
  $stdout, $stderr, STDOUT: $stdout, STDERR: $stderr, Integer, Float, Numeric, NilClass, TrueClass, FalseClass, Proc, Kernel, BasicObject,
  Comparable, Enumerable, Hash, Range, ARGV, ENV,
};

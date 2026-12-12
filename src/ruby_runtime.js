'use strict';
// ruby_runtime.js: funções e classes usadas pelo JavaScript gerado
//
// Seções por issue (procure por "Issue N"). Cada item é uma função rbXxx
// ou classe RbXxx. Métodos chamados por nome entram na tabela rbMetodos.
// Pendência: estratégia assíncrona (issues 18 a 22).
//
// Testar: node tests/runtime_smoke.js

const fs = require('fs');

// ---- Base comum (antes de tudo: as outras seções dependem destas classes) ----
// Valores: nil=null, Integer=number, Float=RbFloat, Symbol=RbSimbolo,
// Hash=RbHash, Range=RbRange, Array=Array, String=string.

// Tabela única nome Ruby -> função do runtime (ponto 9 das decisões).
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
const _ehNumero = (x) => typeof x === 'number' || x instanceof RbFloat;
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
  toString() {
    const v = this.v;
    if (Number.isNaN(v)) return 'NaN';
    if (!Number.isFinite(v)) return v > 0 ? 'Infinity' : '-Infinity';
    return Number.isInteger(v) ? v.toFixed(1) : String(v);
  }
}
function rbFloat(x) { return x instanceof RbFloat ? x : new RbFloat(Number(x)); }
function rbDividir(a, b) {
  const x = _n(a), y = _n(b);
  if (_ehFloat(a) || _ehFloat(b)) return new RbFloat(x / y);
  if (y === 0) throw new ZeroDivisionError('divided by 0');
  return Math.floor(x / y); // Ruby arredonda para baixo: -7 / 2 = -4
}
function rbResto(a, b) {
  if (typeof a === 'string') return rbFormat(a, ...(Array.isArray(b) ? b : [b])); // '%.2f' % x
  const x = _n(a), y = _n(b);
  if (_ehFloat(a) || _ehFloat(b)) { // fmod + ajuste de sinal, como o Ruby: 1 % 0.1 = 0.09999999999999995
    let m = x % y;
    if (m !== 0 && (m < 0) !== (y < 0)) m += y;
    return new RbFloat(m);
  }
  if (y === 0) throw new ZeroDivisionError('divided by 0');
  return ((x % y) + y) % y; // sinal do divisor: -7 % 3 = 2
}

function rbMultiplicar(a, b) {
  if (_ehNumero(a) && _ehNumero(b)) {
    const r = _n(a) * _n(b);
    return _ehFloat(a) || _ehFloat(b) ? new RbFloat(r) : r;
  }
  if (typeof a === 'string' && typeof b === 'number') { // "-" * 20
    if (b < 0) throw new ArgumentError('negative argument');
    return a.repeat(b);
  }
  if (typeof a === 'string') throw new RbTypeError('no implicit conversion of ' + rbToS(rbClasse(b)) + ' into Integer');
  if (_ehNumero(a)) throw new RbTypeError(rbToS(rbClasse(b)) + " can't be coerced into " + rbToS(rbClasse(a)));
  throw new StandardError("undefined method '*' for " + rbInspect(a));
}
function rbPotencia(a, b) { // a ** b
  if (!_ehNumero(a) || !_ehNumero(b)) {
    if (_ehNumero(a)) throw new RbTypeError(rbToS(rbClasse(b)) + " can't be coerced into " + rbToS(rbClasse(a)));
    throw new StandardError("undefined method '**' for " + rbInspect(a));
  }
  const r = Math.pow(_n(a), _n(b));
  // Integer ** Integer (expoente >= 0) é Integer. Com expoente negativo o Ruby
  // devolve Racional (2 ** -1 = (1/2)); aqui sai Float (0.5).
  return _ehFloat(a) || _ehFloat(b) || _n(b) < 0 ? new RbFloat(r) : r;
}
function rbNegar(x) { // -x
  if (x instanceof RbFloat) return new RbFloat(-x.v);
  if (typeof x === 'number') return -x;
  throw new StandardError("undefined method '-@' for " + rbInspect(x));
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
  if (typeof v === 'number' || typeof v === 'boolean') return String(v);
  if (v instanceof RbFloat) return v.toString();
  if (v instanceof RbSimbolo) return ':' + v.nome;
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
  if (padrao instanceof RegExp) return typeof valor === 'string' && padrao.test(valor);
  return rbIgual(padrao, valor);
}

// ---- Issue 9: Arrays e hashes ----
class RbHash {
  constructor(padrao = null) { this.mapa = new Map(); this.padrao = padrao; this.proc = null; }
  static de(pares) { const h = new RbHash(); for (const [k, v] of pares) h.set(k, v); return h; }
  static _k(k) { return k instanceof RbFloat ? k.v : k; }
  get(k) {
    k = RbHash._k(k);
    if (this.mapa.has(k)) return this.mapa.get(k);
    if (this.proc) {
      // O bloco gerado ainda não devolve o valor da última linha (retorno implícito
      // é da issue 11): se não devolveu nada, vale o que o bloco gravou em h[k]
      const r = this.proc(this, k);
      return r !== undefined ? r : (this.mapa.has(k) ? this.mapa.get(k) : null);
    }
    return this.padrao;
  }
  set(k, v) { this.mapa.set(RbHash._k(k), v); return v; }
  has(k) { return this.mapa.has(RbHash._k(k)); }
  delete(k) { k = RbHash._k(k); const v = this.mapa.has(k) ? this.mapa.get(k) : null; this.mapa.delete(k); return v; }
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
function rbIndice(o, i) {
  if (o instanceof RbHash) return o.get(i);
  if (Array.isArray(o) || typeof o === 'string') {
    const k = _n(i) < 0 ? o.length + _n(i) : _n(i);
    return o[k] === undefined ? null : o[k];
  }
  throw new RbTypeError('objeto sem indexação: ' + rbInspect(o));
}
function rbDefinirIndice(o, i, v) {
  if (o instanceof RbHash) return o.set(i, v);
  const k = i < 0 ? o.length + i : i;
  o[k] = v;
  return v;
}
function rbPrimeiro(c, n) { // first e first(n)
  if (n !== undefined) return rbTomar(c instanceof RbRange ? c.toArray() : c, n);
  return c instanceof RbRange ? c.inicio : (c[0] === undefined ? null : c[0]);
}
function rbTamanho(c) {
  if (c instanceof RbHash) return c.size;
  if (c instanceof RbRange) return c.toArray().length;
  return c.length;
}
function rbJuntar(a, sep = '') { return a.flat(Infinity).map(rbToS).join(sep); }
function rbInserir(c, v) { // c << v
  if (Array.isArray(c)) { c.push(v); return c; }
  return c + rbToS(v);
}
function rbIncluir(c, v) {
  if (c instanceof RbHash) return c.has(v);
  if (c instanceof RbRange) return rbCobre(c, v);
  if (typeof c === 'string') return c.includes(v);
  return c.some((x) => rbIgual(x, v));
}
function rbRemover(c, v) { // delete
  if (c instanceof RbHash) return c.delete(v);
  const i = c.findIndex((x) => rbIgual(x, v));
  if (i < 0) return null;
  c.splice(i, 1);
  return v;
}
function rbDup(c) {
  if (Array.isArray(c)) return c.slice();
  if (c instanceof RbHash) { const h = new RbHash(c.padrao); h.proc = c.proc; c.entries().forEach(([k, v]) => h.set(k, v)); return h; }
  return c;
}
function rbTomar(a, n) { return a.slice(0, n); }
Object.assign(rbMetodos, {
  first: rbPrimeiro, size: rbTamanho, length: rbTamanho, join: rbJuntar, dup: rbDup,
  'include?': rbIncluir, delete: rbRemover, take: rbTomar,
});

// ---- Issue 10: Ranges e iteração ----
class RbRange {
  constructor(inicio, fim, exclusivo = false) { this.inicio = inicio; this.fim = fim; this.exclusivo = exclusivo; }
  *[Symbol.iterator]() {
    const f = _n(this.fim);
    for (let x = _n(this.inicio); this.exclusivo ? x < f : x <= f; x++) yield x;
  }
  toArray() { return [...this]; }
  inspect() { return rbInspect(this.inicio) + (this.exclusivo ? '...' : '..') + rbInspect(this.fim); }
}
function rbCobre(r, v) {
  const x = _n(v);
  return x >= _n(r.inicio) && (r.exclusivo ? x < _n(r.fim) : x <= _n(r.fim));
}
function rbEntre(v, a, b) { return _n(v) >= _n(a) && _n(v) <= _n(b); }
function rbVazio(c) {
  if (c instanceof RbHash) return c.size === 0;
  if (c instanceof RbRange) return c.toArray().length === 0;
  return c.length === 0;
}
// Itera arrays e ranges com fn(x) e hashes com fn(chave, valor)
function _pares(col) { return col instanceof RbHash ? col.entries() : col instanceof RbRange ? col.toArray() : col; }
const rbBreak = Symbol('ruby-break');
const rbRedo = Symbol('ruby-redo');
function rbCada(col, fn) {
  const itens = col instanceof RbHash ? col.entries() : _pares(col);
  for (const item of itens) {
    let repetir = true;
    while (repetir) {
      repetir = false;
      try {
        if (col instanceof RbHash) fn(item[0], item[1]);
        else fn(item);
      } catch (sinal) {
        if (sinal === rbBreak) return col;
        if (sinal === rbRedo) repetir = true;
        else throw sinal;
      }
    }
  }
  return col;
}
function rbMapear(col, fn) {
  return col instanceof RbHash ? col.entries().map(([k, v]) => fn(k, v)) : _pares(col).map((x) => fn(x));
}
function _filtrar(col, fn, manter) {
  if (col instanceof RbHash) {
    return RbHash.de(col.entries().filter(([k, v]) => rbVerdadeiro(fn(k, v)) === manter));
  }
  return _pares(col).filter((x) => rbVerdadeiro(fn(x)) === manter);
}
function rbSelecionar(col, fn) { return _filtrar(col, fn, true); }
function rbRejeitar(col, fn) { return _filtrar(col, fn, false); }
function rbContar(col, ...resto) {
  const itens = col instanceof RbHash ? col.entries() : _pares(col);
  if (resto.length === 0) return itens.length;
  if (typeof resto[0] === 'function') {
    return col instanceof RbHash
      ? itens.filter(([k, v]) => rbVerdadeiro(resto[0](k, v))).length
      : itens.filter((x) => rbVerdadeiro(resto[0](x))).length;
  }
  return itens.filter((x) => rbIgual(x, resto[0])).length;
}
function rbSomar(col, fn) {
  const itens = _pares(col).map((x) => (fn ? fn(x) : x));
  const soma = itens.reduce((s, x) => s + _n(x), 0);
  return itens.some(_ehFloat) ? new RbFloat(soma) : soma;
}
function rbShift(a) { return a.length ? a.shift() : null; }
function rbMax(a) {
  if (a.length === 0) return null;
  return a.reduce((m, x) => (_n(x) > _n(m) ? x : m));
}
function _preencher(s, largura, esquerda, zeros) {
  if (largura === undefined || s.length >= largura) return s;
  if (esquerda) return s + ' '.repeat(largura - s.length);
  if (zeros) { const sinal = /^[-+]/.test(s) ? s[0] : ''; return sinal + '0'.repeat(largura - s.length) + s.slice(sinal.length); }
  return ' '.repeat(largura - s.length) + s;
}
function rbFormat(fmt, ...args) {
  let i = 0;
  return fmt.replace(/%([-+ 0#]*)(\d+)?(?:\.(\d+))?([sdifeEgxXp%])/g, (m, flags, larg, prec, tipo) => {
    if (tipo === '%') return '%';
    const a = args[i++];
    let s;
    switch (tipo) {
      case 'd': case 'i': s = String(Math.floor(_n(a))); break;
      case 'f': s = _n(a).toFixed(prec === undefined ? 6 : Number(prec)); break;
      case 'e': case 'E': s = _n(a).toExponential(prec === undefined ? 6 : Number(prec)).replace(/e([+-])(\d)$/, 'e$10$2'); if (tipo === 'E') s = s.toUpperCase(); break;
      case 'g': s = String(Number(_n(a).toPrecision(prec === undefined ? 6 : Number(prec) || 1))); break;
      case 'x': s = Math.floor(_n(a)).toString(16); break;
      case 'X': s = Math.floor(_n(a)).toString(16).toUpperCase(); break;
      case 'p': s = rbInspect(a); break;
      default: s = rbToS(a); if (prec !== undefined) s = s.slice(0, Number(prec));
    }
    if ('dfieEgxX'.includes(tipo) && flags.includes('+') && !s.startsWith('-')) s = '+' + s;
    return _preencher(s, larg === undefined ? undefined : Number(larg), flags.includes('-'),
      flags.includes('0') && 'dfieEgxX'.includes(tipo));
  });
}
Object.assign(rbMetodos, {
  each: rbCada,
  map: rbMapear,
  select: rbSelecionar,
  reject: rbRejeitar,
  count: rbContar,
  sum: rbSomar,
  shift: rbShift,
  'empty?': rbVazio,
  'cover?': rbCobre,
  'between?': rbEntre,
  max: rbMax,
  to_a: (a) => {
    if (a instanceof RbRange) return a.toArray();
    if (Array.isArray(a)) return a.slice();
    return [a];
  },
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
function rbChomp(s) { return s.replace(/\r?\n$/, ''); }
function rbStrip(s) { return s.trim(); }
function rbSplit(s, sep) {
  if (sep === undefined || sep === null || sep === ' ') { const t = s.trim(); return t === '' ? [] : t.split(/\s+/); }
  const partes = s.split(sep);
  while (partes.length && partes[partes.length - 1] === '') partes.pop(); // Ruby descarta vazios finais
  return partes;
}
function rbParaI(s) {
  if (typeof s === 'number') return s;
  if (s instanceof RbFloat) return Math.trunc(s.v);
  if (s === null || s === undefined) return 0;
  const m = /^\s*([-+]?\d[\d_]*)/.exec(s);
  return m ? parseInt(m[1].replace(/_/g, ''), 10) : 0;
}
function rbParaF(s) {
  if (typeof s === 'number') return new RbFloat(s);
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
  throw new StandardError("undefined method '" + nome + "' for " + rbInspect(obj));
}
function rbBlocoSimbolo(nome) { // &:strip
  const n = nome instanceof RbSimbolo ? nome.nome : nome;
  return (x, ...resto) => rbChamar(x, n, ...resto);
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
  if (_ehNumero(a) && _ehNumero(b)) { const r = _n(a) + _n(b); return _ehFloat(a) || _ehFloat(b) ? new RbFloat(r) : r; }
  throw new RbTypeError(rbToS(rbClasse(b)) + " can't be coerced into " + rbToS(rbClasse(a)));
}
function rbSubtrairOp(a, b) {
  if (a !== null && a !== undefined && typeof a.op_menos === 'function') return a.op_menos(b);
  if (Array.isArray(a)) return a.filter((x) => !b.some((y) => rbIgual(x, y)));
  if (_ehNumero(a) && _ehNumero(b)) { const r = _n(a) - _n(b); return _ehFloat(a) || _ehFloat(b) ? new RbFloat(r) : r; }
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
  }
  const unicos = nomes.filter((n, i) => nomes.indexOf(n) === i);
  return unicos.concat(['Object', 'Kernel', 'BasicObject']).map(rbClasseNomeada);
}
Object.assign(rbMetodos, { message: (e) => e.message, ancestors: rbAncestrais });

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
    try { fn(); } catch (sinal) { if (sinal === rbBreak) return null; throw sinal; }
  }
}
async function rbLoopAsync(fn) {
  for (;;) {
    try { await fn(); } catch (sinal) { if (sinal === rbBreak) return null; throw sinal; }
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
    throw sinal;
  }
}
function rbVezes(n, fn) {
  const r = [];
  for (let i = 0; i < n; i++) r.push(typeof fn === 'function' ? fn(i) : i);
  return r;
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

// ---- Issue 24: Integração do runtime ----
module.exports = {
  // base
  StandardError, ZeroDivisionError, FiberError, RbClasse, rbClasseNomeada, rbMetodos,
  // issue 2
  rbPuts, rbPrint, rbP, rbToS,
  // issue 3
  RbFloat, rbFloat, rbDividir, rbResto, rbMultiplicar, rbPotencia, rbNegar,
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
  rbSomar, rbShift, rbFormat, rbMax,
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
};

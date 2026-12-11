# Classes e objetos (issue 13): construtor, métodos de instância e de classe,
# attr_reader, @x, constantes da classe, herança e self
class Conta
  LIMITE = 3
  TAXA = LIMITE * 2

  attr_reader :titular, :saldo, :moeda

  def initialize(titular, saldo = 0)
    @titular = titular
    @saldo = saldo
    @moeda = "R$"
  end

  def depositar(valor)
    @saldo += valor
    self
  end

  def sacar(valor)
    @saldo -= valor + TAXA
  end

  def resumo
    "#{titular}: #{self.moeda} #{self.saldo}"
  end

  def limite_total
    total = LIMITE * 100
    total + saldo
  end

  def self.abrir(titular)
    Conta.new(titular, 10)
  end

  def self.descricao()
    "Conta com limite #{LIMITE} e taxa #{TAXA}"
  end

  def to_s
    "Conta de #{@titular}"
  end
end

class Poupanca < Conta
end

class Erro < StandardError; end

class Ponto
  attr_reader(:x, :y)

  def initialize(x, y)
    @x = x
    @y = y
  end

  def somar(outro)
    Ponto.new(@x + outro.x, @y + outro.y())
  end

  def tipo
    self.class
  end

  def to_s
    "(#{x}, #{y})"
  end
end

class Carrinho
  attr_reader :total

  def initialize
    @itens = []
    @total = 0
  end

  def adicionar(preco)
    @itens << preco
    self
  end

  def somar
    @itens.each { |preco| @total += preco }
    @total
  end

  def vazio?
    @itens.empty?
  end
end

c = Conta.new("Ana", 100)
c.depositar(50)
puts c.saldo
puts c.saldo()
puts c.resumo
puts c.sacar(20)
puts c.saldo
puts c.limite_total
puts Conta.descricao
c.depositar(1).depositar(2)
puts c.saldo

d = Conta.abrir("Bia")
puts d.resumo
puts d
puts "#{d} tem #{d.saldo}"

p1 = Poupanca.new("Caio")
puts p1.titular
puts p1.saldo
puts p1.resumo
puts p1.class
puts Erro.new("falhou").class

a = Ponto.new(1, 2)
b = Ponto.new(3, 4)
puts a.somar(b)
puts a.somar(b).somar(a).x
puts a.tipo

k = Carrinho.new
puts k.vazio?
k.adicionar(10).adicionar(5)
puts k.somar
puts k.total
puts k.vazio?

module Util
  PI2 = 6.28
  def self.dobro(x)
    x * 2
  end
  def triplo(x)
    x * 3
  end
  module_function
  def quadrado(x)
    x * x
  end
end
puts Util.dobro(4)
puts Util.quadrado(5)
puts Util::PI2

module Falante
  def falar
    "#{nome} fala"
  end
end

module Contador
  def self.included(base)
    puts "incluido em #{base}"
  end
end

class Animal
  include Falante
  include Contador
  attr_reader :nome
  def initialize(nome)
    @nome = nome
  end
end
puts Animal.new("Rex").falar
puts Animal.include?(Falante)
puts Animal.new("a").is_a?(Falante)

class Conta
  attr_reader :saldo
  def initialize(s)
    @saldo = s
  end
  def maior_que?(outra)
    saldo > outra.saldo
  end
  def comparar_segredo(outra)
    outra.segredo
  end
  def comparar_privado(outra)
    outra.interno
  end
  protected
  def segredo
    "s#{@saldo}"
  end
  private
  def interno
    "i"
  end
end
c1 = Conta.new(10)
c2 = Conta.new(5)
puts c1.maior_que?(c2)
puts c1.comparar_segredo(c2)
begin
  c1.segredo
rescue NoMethodError => e
  puts "erro protected: #{e.class}"
end
begin
  c1.comparar_privado(c2)
rescue NoMethodError => e
  puts "erro private: #{e.class}"
end
puts c1.respond_to?(:segredo)
puts c1.respond_to?(:saldo)
puts c1.send(:interno)

class Ponto
  attr_accessor :x, :y
  def initialize(x, y)
    @x, @y = x, y
  end
  def +(o) = Ponto.new(x + o.x, y + o.y)
  def -@
    Ponto.new(-x, -y)
  end
  def [](i)
    i == 0 ? x : y
  end
  def []=(i, v)
    if i == 0
      @x = v
    else
      @y = v
    end
  end
  def ==(o)
    o.is_a?(Ponto) && x == o.x && y == o.y
  end
  def *(k)
    Ponto.new(x * k, y * k)
  end
  def to_s = "(#{x}, #{y})"
end
p1 = Ponto.new(1, 2)
p2 = Ponto.new(3, 4)
puts p1 + p2
puts -p1
puts p1[0]
p1[1] = 9
puts p1
puts p1 == Ponto.new(1, 9)
puts p1 * 3
p1.x += 10
puts p1

class Cfg
  @contagem = 0
  class << self
    attr_accessor :contagem
    def incrementar
      @contagem += 1
    end
  end
  def self.criar
    incrementar
    new
  end
end
Cfg.criar
Cfg.criar
puts Cfg.contagem

obj = Object.new
def obj.saudar
  "oi do obj"
end
puts obj.saudar

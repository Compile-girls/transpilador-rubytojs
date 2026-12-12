class Livro
  attr_reader :titulo
  def initialize(t)
    @titulo = t
  end
  def mostrar
    "Livro: #{titulo}"
  end
  alias exibir mostrar
  alias_method :ver, :mostrar
  define_method(:get_a) { "valor a" }
  define_method(:get_b) { "valor b" }
  define_method(:dobrar) { |x| x * 2 }
end

class Livro
  def extra
    "extra #{titulo}"
  end
end
l = Livro.new("Dom Casmurro")
puts l.exibir
puts l.ver
puts l.get_a
puts l.get_b
puts l.dobrar(4)
puts l.extra

class String
  def gritar
    upcase + "!"
  end
end
class Integer
  def dobro
    self * 2
  end
  def par?
    self % 2 == 0
  end
end
class Array
  def segundo
    self[1]
  end
end
puts "oi".gritar
puts 5.dobro
puts 4.par?
puts [1, 2, 3].segundo

class Externa
  class Interna
    def oi
      "interna"
    end
  end
  def criar
    Interna.new
  end
  module Aux
    VALOR = 7
  end
end
puts Externa.new.criar.oi
puts Externa::Interna.new.oi
puts Externa::Aux::VALOR

class Fila
  include Enumerable
  def initialize(*itens)
    @itens = itens
  end
  def each
    @itens.each { |i| yield i }
  end
end
f = Fila.new(3, 1, 2)
p f.sort
p f.map { |x| x * 2 }
p f.select { |x| x > 1 }
p f.include?(2)
p f.min
p f.max
p f.sum
p f.first
p f.first(2)
p f.to_a
p f.reduce(:+)
p f.count
p f.sort_by { |x| -x }
p f.each_with_index.map { |x, i| x * i }
p f.min_by { |x| -x }
p f.partition { |x| x.odd? }
p f.each_slice(2).to_a
p f.zip([4, 5, 6])
p f.entries
p f.group_by(&:odd?)
p f.reject(&:odd?)
p f.find { |x| x > 1 }
p f.take(2)
p f.inject { |a, b| a * b }

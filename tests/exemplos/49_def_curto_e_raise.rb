# Métodos de uma linha, raise com parênteses e === em classes próprias

class Contador
  attr_reader :total

  def initialize(inicio) = @total = inicio

  def somar(n) = @total += n

  def self.zero = new(0)

  def self.de(n) = new(n)

  def falhar = raise(ArgumentError, "falhou de propósito")

  def vazio = raise("sem implementação")
end

c = Contador.zero
puts c.total
puts c.somar(5)
puts c.somar(2)
puts Contador.de(10).total

begin
  c.falhar
rescue ArgumentError => e
  puts "#{e.class}: #{e.message}"
end

begin
  c.vazio
rescue => e
  puts "#{e.class}: #{e.message}"
end

begin
  raise(KeyError, "chave")
rescue KeyError => e
  puts e.message
end

class Faixa
  def initialize(a, b)
    @a = a
    @b = b
  end

  def ===(n) = n >= @a && n <= @b
end

[5, 50, 500].each do |n|
  case n
  when Faixa.new(1, 10) then puts "#{n}: baixa"
  when Faixa.new(11, 100) then puts "#{n}: média"
  else puts "#{n}: alta"
  end
end

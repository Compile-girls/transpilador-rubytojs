class Numero
  attr_reader :valor

  def initialize(valor)
    @valor = valor
  end

  def +(outro)
    Numero.new(@valor + outro.valor)
  end

  def -(outro)
    Numero.new(@valor - outro.valor)
  end

  def ==(outro)
    @valor == outro.valor
  end

  def to_s
    "Numero: #{@valor}"
  end
end

a = Numero.new(10)
b = Numero.new(10)

puts a + b
puts a - b
puts a == b
puts "#{a}"
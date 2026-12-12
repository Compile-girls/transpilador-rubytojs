# Referências e escopos (issue 23): variáveis globais, de classe e referências

# variável global: vale em qualquer lugar; sem valor ainda, é nil
$visitas = 0

def registrar_visita
  $visitas += 1
end

3.times { registrar_visita }
puts $visitas
p $nunca_usada

# $stdin é a entrada padrão; gets devolve nil no fim, e || "" evita o nil
nome = $stdin.gets || ""
puts "Nome: #{nome.chomp}"
resto = $stdin.gets || ""
puts "Resto: #{resto.inspect}"

# @@variavel de classe: uma só para a classe, usada em instância e em def self.
class Conta
  @@total = 0

  def initialize(saldo)
    @saldo = saldo
    @@total += 1
  end

  def self.registrar
    @@total += 1
  end

  def self.total
    @@total
  end

  def self.zerar
    @@total = 0
  end
end

Conta.new(10)
Conta.new(20)
Conta.registrar
puts Conta.total
Conta.zerar
puts Conta.total

# a subclasse enxerga a mesma @@total
class Poupanca < Conta
  def self.criadas
    @@total
  end
end

Poupanca.new(5)
puts Poupanca.criadas
puts Conta.total

# referências: b aponta para o mesmo array de a
a = [1, 2, 3]
b = a
b << 4
p a
puts a.equal?(b)

# reatribuir b só troca a variável: a continua como estava
b = b + [5]
p a
p b
puts a.equal?(b)

# o método recebe a referência e altera o mesmo array
def adicionar(lista, item)
  lista << item
end

adicionar(a, 9)
p a

# dup cria outro array
c = a.dup
c << 0
p a
p c

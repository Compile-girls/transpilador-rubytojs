# Blocos, lambdas e procs (issue 12)
require "forwardable"

# lambdas: ->(x) { }, ->(x) do ... end, -> { } e lambda do |x| ... end
dobro = ->(x) { x * 2 }
soma = ->(a, b) do
  a + b
end
sorteio = -> { 42 }
quadrado = lambda do |x|
  x * x
end
par = ->(n) do
  return "par" if n % 2 == 0
  "impar"
end
puts dobro.call(21)
puts soma.call(2, 3)
puts sorteio.call
puts quadrado.call(7)
puts par.call(4)
puts par.call(7)

# Proc.new
saudacao = Proc.new do |nome|
  "Oi, #{nome}!"
end
puts saudacao.call("Ana")

# yield: o bloco de quem chama roda dentro do método
def repetir(vezes)
  contador = 0
  while contador < vezes
    yield contador
    contador += 1
  end
end

repetir(3) { |i| puts "volta #{i}" }

# block_given?
def cumprimentar(nome)
  if block_given?
    yield nome
  else
    "Oi, #{nome}"
  end
end

puts cumprimentar("Ana") { |n| "Bem-vinda, #{n}!" }
puts cumprimentar("Bia")

# &bloco recebe o bloco como proc
def executar(&bloco)
  bloco.call(10)
end

puts executar { |n| n + 1 }

# &:strip e method(:nome)
nomes = ["  ana ", " bia"]
puts nomes.map(&:strip).inspect

def pagar(valor)
  "pago #{valor}"
end

pagador = method(:pagar)
puts pagador.call(50)
[1, 2].each(&method(:puts))

# bloco com dois parâmetros: Hash.new { |hash, chave| ... }
grupos = Hash.new { |hash, chave| hash[chave] = [] }
grupos["a"] << 1
grupos["a"] << 2
grupos["b"] << 3
puts grupos["a"].inspect
puts grupos["b"].inspect
puts grupos.size

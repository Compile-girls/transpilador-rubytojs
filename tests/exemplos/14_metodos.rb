# métodos: parâmetros, retorno e chamadas
def saudar(nome, saudacao = "Olá")
  "#{saudacao}, #{nome}!"
end

def somar(*numeros)
  total = 0
  numeros.each do |n|
    total += n
  end
  total
end

def preco(valor, moeda: "R$")
  "#{moeda} #{format('%.2f', valor)}"
end

def cadastrar(nome:, idade: 18, **extras)
  "#{nome} (#{idade}) #{extras.size}"
end

def par?(n)
  n % 2 == 0
end

def classificar(n)
  if n < 0
    "negativo"
  elsif n == 0
    "zero"
  else
    "positivo"
  end
end

def fatorial(n)
  return 1 if n <= 1
  n * fatorial(n - 1)
end

def achar(lista, alvo)
  lista.each do |x|
    return "achou #{x}" if x == alvo
  end
  "nao achou"
end

def faixa(n)
  if n > 5
    r = "alto"
  else
    r = "baixo"
  end
  r
end

def dividir(a, b)
  return nil if b == 0
  return a / b, a % b
end

def ola
  puts "ola!"
end

puts saudar("Ana")
puts saudar("Beto", "Oi")
puts somar(1, 2, 3)
numeros = [4, 5, 6]
puts somar(*numeros)
puts preco(10)
puts preco(10, moeda: "US$")
puts cadastrar(nome: "Ana")
puts cadastrar(nome: "Bia", idade: 30, cidade: "X", pais: "Y")
puts par?(4)
puts par?(3)
puts classificar(-2)
puts classificar(0)
puts classificar(7)
puts fatorial(5)
puts achar([1, 2, 3], 2)
puts achar([1, 2, 3], 9)
puts faixa(9)
puts faixa(1)
p dividir(7, 2)
p dividir(7, 0)
ola
soma_total = somar 10, 20
puts soma_total
dobrados = numeros
  .map { |n| n * 2 }
  .select { |n| n > 8 }
p dobrados
rotulos = numeros.map do |n|
  if n > 4
    "grande"
  else
    "pequeno"
  end
end
p rotulos
raise ArgumentError, "nunca acontece" if numeros.empty?
puts preco(1234.5,
           moeda: "R$").tr('.', ',')

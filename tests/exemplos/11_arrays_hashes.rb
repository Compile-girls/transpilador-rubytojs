# arrays, hashes, indexação, << e métodos de coleção
frutas = ["maçã", "banana", "uva"]
puts frutas[0]
puts frutas[-1]
p frutas[10]
puts frutas.first
p frutas.first(2)
puts frutas.size
puts frutas.length
puts frutas.join(", ")
p frutas.include?("uva")
p frutas.include?("kiwi")
p frutas.take(2)

copia = frutas.dup
copia << "kiwi"
copia.delete("banana")
p copia
p frutas

frutas[1] = "pera"
p frutas
numeros = [1, 2, 3,]
numeros[0] += 10
numeros << 4 << 5
p numeros
p []

cores = %w[azul verde
           roxo]
p cores

# hashes
idades = {"ana" => 20, "bia" => 31}
idades["caio"] = 45
puts idades["bia"]
p idades["ninguem"]
p idades
puts idades.size
p idades.include?("ana")
p idades.delete("ana")
p idades
p idades.first

vazio = {}
p vazio
p vazio.size

produto = "caneta"
preco = 2.5
item = {produto:, preco:, quantidade: 3}
p item
puts item[:produto]

# Hash.new(0) e hash[x] += 1
contagem = Hash.new(0)
%w[a b a c a b].each do |letra|
  contagem[letra] += 1
end
p contagem
p contagem["z"]

grupos = Hash.new { |hash, chave| hash[chave] = [] }
grupos[:par] << 2
grupos[:impar] << 1
grupos[:par] << 4
p grupos

# hash multilinha depois de <<
pedidos = []
pedidos << {
  produto: "lápis",
  quantidade: 2
}
pedidos << {produto: "borracha", quantidade: 1}
p pedidos
puts pedidos[1][:produto]

# array que começa a linha e recebe método
total = 0
[10, 20, 30].each do |n|
  total += n
end
puts total
["a", "b"].each do |x|
  puts x
end
["c", "d"].each { |x| puts x }
p [1, 2, 3].map { |x| x * 2 }
idades.each do |nome, idade|
  puts "#{nome}: #{idade}"
end

# argumento nomeado
class Carrinho
  attr_reader :itens

  def initialize(opcoes)
    @itens = opcoes[:itens]
    @dono = opcoes[:dono]
  end

  def resumo
    "#{@dono}: #{itens.join(", ")}"
  end
end

dono = "Ana"
c = Carrinho.new(itens: %w[x y], dono:)
puts c.resumo
p c.itens.size

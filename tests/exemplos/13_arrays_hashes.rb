# Issue 9: arrays e hashes
nomes = ["ana", "bia", "carla"]
p nomes
puts nomes.first
p nomes.first(2)
puts nomes.size
puts nomes.length
puts nomes.join(", ")
puts nomes[0]
puts nomes[-1]
p nomes[10]
puts "tem #{nomes.size} nomes"

# inserção com << (encadeada) e atribuição por índice
nomes << "dani"
nomes << "eva" << "fabi"
p nomes
nomes[0] = "ANA"
p nomes

# include?, delete, take, dup
puts nomes.include?("bia")
puts nomes.include?("zed")
nomes.delete("bia")
p nomes.take(2)
original = [1, 2]
copia = original.dup
copia << 3
p original
p copia

# vazio, aninhado e %w
p []
matriz = [[1, 2], [3, 4]]
p matriz
puts matriz[1][0]
letras = %w[a b c]
p letras
p %w(x y)

# array que começa a linha e recebe método
["x", "y"].each do |letra|
  puts letra
end

# hash com rótulos e com =>
pessoa = { nome: "Ana", idade: 30 }
p pessoa
puts pessoa[:nome]
pessoa[:cidade] = "Rio"
puts pessoa.size
puts pessoa.include?(:nome)
pessoa.delete(:idade)
p pessoa
preco = { "arroz" => 5, "feijao" => 8 }
p preco
puts preco["feijao"]
p preco["sal"]
pessoa.each do |chave, valor|
  puts "#{chave}: #{valor}"
end

# hash vazio
vazio = {}
p vazio
puts vazio.size

# Hash.new(0) e hash[x] += 1
contagem = Hash.new(0)
["a", "b", "a"].each do |x|
  contagem[x] += 1
end
p contagem
puts contagem["a"]
puts contagem["z"]

# Hash.new com bloco
grupos = Hash.new { |h, k| h[k] = [] }
grupos["pares"] << 2
grupos["pares"] << 4
p grupos

# hash multilinha depois de <<
produtos = []
produtos << {
  nome: "caneta",
  preco: 2
}
produtos << { nome: "lapis", preco: 1 }
p produtos
puts produtos.size

# rótulo sem valor: usa a variável de mesmo nome
produto = "borracha"
valor = 3
item = { produto:, valor: }
p item

# Ractors (issue 22): Ractor.new(arg) e value
#
# Cada Ractor roda um bloco que recebe os argumentos. Eles são copiados: o Ractor
# não enxerga nem altera as variáveis de fora. O value exige Ruby 3.5 ou mais novo.

# Ractor.new(arg) e value
dobro = Ractor.new(21) do |n|
  n * 2
end
puts dobro.value

# vários Ractors ao mesmo tempo; map(&:value) espera todos
quadrados = (1..4).map do |i|
  Ractor.new(i) { |x| x * x }
end
puts quadrados.map(&:value).inspect

# o argumento é copiado: a lista de fora não muda
lista = [1, 2, 3]
soma = Ractor.new(lista) do |itens|
  itens << 4
  itens.sum
end
puts soma.value
puts lista.inspect

# sem argumento; o bloco pode esperar
lento = Ractor.new do
  sleep 0.01
  "pronto"
end
puts lento.value

# o value direto no Ractor.new, e texto com interpolação
puts Ractor.new("Ana") { |nome| "Oi, #{nome}!" }.value

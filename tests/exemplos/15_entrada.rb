# entrada padrão e métodos de texto
nome = gets.chomp
idade = gets.strip.to_i
altura = gets.to_f
palavras = gets.split
puts "Nome: #{nome.upcase}"
puts "Idade daqui a um ano: #{idade + 1}"
puts "Altura: #{altura}"
p palavras
puts "ABC Def".downcase
puts format('%.2f', 1234.5).tr('.', ',')

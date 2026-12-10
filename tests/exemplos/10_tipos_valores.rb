# true, false, nil, símbolos, .class e .inspect
puts true
puts false
puts nil
p true, false, nil
print true, " ", nil, " ", false, "\n"

ativo = true
inativo = false
vazio = nil
puts ativo
p inativo, vazio

# símbolos (com @, _, ? e !)
puts :processador
p :processador
p :@processador
p :memoria_ram, :ligado?, :salvar!
estado = :ativo
puts "estado: #{estado}"

# .class
puts 150.class
puts 150.75.class
puts 200.00.class
puts "texto".class
puts true.class
puts false.class
puts nil.class
puts :a.class
valor = 15_000
puts valor.class
puts valor.class.class
puts (1 + 2.0).class
puts((10 / 3).class)
p 150.class

# .inspect
puts 150.inspect
puts 200.00.inspect
puts "texto".inspect
puts nil.inspect
puts true.inspect
puts :a.inspect
puts "a\tb\n".inspect
puts '#{x} #$y #@z # só'.inspect
puts valor.class.inspect

# menos antes de número com método: faz parte do literal
puts -5.class
puts(-2.5.class)
puts -5.inspect
p -1.5e3.inspect, -010.inspect
puts "#{-5.class} #{-5.0.inspect}"
n = 10
puts n-5.to_s.to_i
puts n - 5.to_s.to_i
puts 2 - -5.inspect.to_i
puts 3 * -5.to_s.to_i
puts -2.to_i ** 2
puts -2 ** 2

# parênteses, interpolação e quebra de linha depois do ponto
puts valor.inspect()
puts valor.class()
puts "#{valor} é #{valor.class}"
puts "inspect: #{:a.inspect} #{nil.inspect}"
puts "vazio: [#{nil}] #{true} #{false}"
puts valor.
  class

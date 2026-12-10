# Ranges
puts (1..5).to_a
puts (1...5).to_a

# Iteracao em arrays
numeros = [1, 2, 3, 4, 5]

puts numeros.map { |x| x * 2 }
puts numeros.select { |x| x > 3 }
puts numeros.reject { |x| x > 3 }
puts numeros.count
puts numeros.count { |x| x > 3 }
puts numeros.sum

# Iteracao em ranges
puts (1..5).map { |x| x * 2 }
puts (1..5).select { |x| x > 3 }

# Outros metodos
puts [10, 20, 30].shift
puts [].empty?
puts (1..5).cover?(3)
puts 3.between?(1, 5)
puts [10, 20, 30].max

# Formatacao
puts format("%.2f", 3.14159)
puts sprintf("%.2f", 3.14159)
puts "%.2f" % 3.14159

# Chamadas encadeadas
puts (1..3).map { |x| x * 2 }.max

# '%' com string à esquerda é formatação, não resto
puts '%.2f' % 3.14159
puts "%.2f" % 2
puts '%d itens' % 7
puts '%05.1f' % 3.14159
puts 'R$ %.2f' % (10 * 2.5)
puts "R$ %.2f" % 1234.5
puts "total: #{'%.2f' % 7.005}"
puts "%d%%" % 50
# repetição de texto
puts "=" * 20
puts "-" * 3 + ">"
puts "ab" * 0
puts "x" * 2 * 2

# precedência e associatividade
puts 10 + 5 * 2
puts (10 + 5) * 2
puts((10 + 5) * 2)
puts 10 - 4 - 3
puts 100 / 10 / 5
puts 2 ** 3 ** 2
puts 2**3
puts 2 * 3 + 4 * 5
puts 20 - 6 / 2 * 3
puts 2 + 3 * 4 ** 2
puts ((1 + 2) * (3 + 4))
puts (((7)))
# menos unário
puts(-2 ** 2)
puts((-2) ** 2)
puts(-2 * 3)
puts 2 * -3
puts 10 - -3
puts 10 + -3
puts(-(3 + 4))
puts(- -3)
puts(-5 + 2)
puts(-2.5)
puts(-200.0)
puts(-(2.5 * 2))
# resto e divisão
puts 17 % 5
puts 7%3
puts(-7 % 3)
puts 7 % -3
puts 17 / 5
puts 6/3
puts(-7 / 2)
puts 7 / -2
puts 0 / 5
# Integer x Float
puts 17.0 / 5
puts 17 / 5.0
puts 6 / 2.0
puts 7.5 % 2
puts(-7.5 % 2)
puts 10 % 3.0
puts 2 ** 0.5
puts 2.0 ** 3
puts 2 ** 10
puts 3 * 1.5
puts 3.0 * 2
puts 1 + 2.0
puts 5.0 - 5
puts 100.0 * 2
puts 10 / 4 * 2.0
puts 10.0 / 4 * 2
puts 0.1 + 0.2
puts 1.1 * 3
puts 10.0 / 3
# quebra de linha depois do operador
puts 1 +
  2
puts 2 *
  3 +
  4
# expressão como comando (sem saída) e comentário no fim da linha
1 + 2
5 * 5
puts 1 + 1 # soma
p 7 / 2
p 7.0 / 2
p 2 ** 10
p(-3)
print 6 / 4, " ", 6 / 4.0, "\n"

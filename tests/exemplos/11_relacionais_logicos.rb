# operadores relacionais e lógicos
x = nil
a = 3

# comparações
puts 1 == 1
puts 1 != 2
puts 2 > 1
puts 2 < 1
puts 2 >= 2
puts 1 <= 0
puts 1 == 1.0
puts 150.75 > 150
puts -1 < 0
puts "a" == "a"
puts "abc" < "abd"
puts :a == :a
puts nil == false
puts 150.class == 200.class

# != colado em um nome
puts a!=3
puts "abc".size!=0
puts :a!=:b

# precedência
puts 1 + 2 > 2 * 1
puts 1 < 2 == true
puts !1 == 2
puts !(1 == 2)
puts true || false && false
puts !true && false
puts !!0

# só nil e false são falsos: 0 e "" são verdadeiros
puts !0
puts !""
puts !nil
puts 0 || 5
puts "" || "x"
puts 0 && "zero é verdadeiro"

# || e && devolvem o valor, não true/false
puts nil || "padrão"
puts false || nil || "terceiro"
p false || nil
p nil && 1
p 1 && 2
puts (x || "").strip
p (x || "  Ana  ").strip
valor = x || 10
puts valor

# o lado direito só é avaliado se precisar
puts x && x.nao_existe
puts a || x.nao_existe

# agrupados, em interpolação e com quebra de linha
puts (nil || (0 && 7)) || 9
puts "maior: #{a > 2 && a < 10}, nome: #{x || "vazio"}"
puts a > 1 &&
  a < 5
puts a ==
  3
puts(!
  false)

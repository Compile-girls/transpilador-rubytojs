# atribuição composta
x = 10
x *= 3
puts x
x /= 4
puts x
x **= 2
puts x
x %= 7
puts x
y = nil
y ||= 5
puts y
y ||= 9
puts y
y &&= y + 1
puts y
z ||= "novo"
puts z
@a = nil
h = {}
h[:k] ||= []
h[:k] << 1
h[:k] << 2
p h
h[:n] = 1
h[:n] *= 5
h[:n] -= 2
p h
lista = [1, 2, 3]
lista[1] *= 10
p lista
# atribuição múltipla
a, b = 1, 2
a, b = b, a
puts "#{a} #{b}"
c, d = [10, 20]
puts c + d
primeiro, *resto = [1, 2, 3, 4]
p primeiro, resto
*ini, ultimo = [1, 2, 3, 4]
p ini, ultimo
q, w = 5
p q, w
v = [3, 1, 2]
v[0], v[2] = v[2], v[0]
p v
e, f, g = 1, 2
p [e, f, g]
# and / or / not
t = (true and false)
puts t
puts (not true)
puts(1 > 2 || 3 > 2)
r = nil
puts "ok" if r.nil? and not false
# operadores
puts 5 <=> 3
puts 3 <=> 5
puts "a" <=> "a"
puts 6 & 3
puts 6 | 3
puts 6 ^ 3
puts ~5
puts 256 >> 2
puts 1 << 4
puts Integer === 3
puts (1..5) === 3
puts 0xff
puts 0b101
puts 0o17
puts 1e3
puts 2.5e-3
puts 12345678901234567890
puts 2 ** 100

# navegação segura
nome = nil
puts nome&.upcase.inspect
s = "abc"
puts s&.upcase
puts s&.length
l = nil
p l&.first
# case sem valor
n = 15
case
when n < 10 then puts "pequeno"
when n < 20 then puts "médio"
else puts "grande"
end
r = case
    when n.even? then "par"
    when n.odd? then "ímpar"
    end
puts r
# while com do
i = 0
while i < 3 do
  puts i
  i += 1
end
until i == 0 do i -= 1 end
puts i
for k in 1..3 do
  print k
end
puts
# =begin / =end
=begin
isto é um comentário
de várias linhas
=end
puts "depois do comentário"
# modificadores de laço
j = 0
j += 1 while j < 5
puts j
j -= 1 until j <= 2
puts j
k = 10
begin
  k += 1
end while k < 5
puts k
# blocos com vários parâmetros
pares = [[1, [2, 3]], [4, [5, 6]]]
pares.each do |a, (b, c)|
  puts a + b + c
end
[[1, 2], [3, 4]].each { |a, b| puts a * b }
{ x: 1, y: 2 }.each { |k, v| puts "#{k}=#{v}" }
[1, 2, 3].each_with_index { |v, idx| puts v * idx }
[[1, 2, 3]].each { |primeiro, *resto| p primeiro, resto }
{ a: 1 }.map { |k, v| [k, v] }.each { |(k, v)| p [k, v] }
# %i e lambdas
p %i[a b c]
dobro = ->(x) { x * 2 }
puts dobro.(4)
puts dobro[5]
# ranges abertos
p (1..).first(3)
v = [10, 20, 30, 40, 50]
p v[2..]
p v[..1]
p v[1..-2]
p v[1, 2]
p "abcdef"[2, 3]
p "abcdef"[1..3]
# x rescue y
x = Integer("abc") rescue -1
puts x
puts((Integer("x") rescue "resgatado"))
# or/and como fluxo
def teste(a)
  a or return "vazio"
  "tem #{a}"
end
puts teste(nil)
puts teste(3)
# p como variável
p = 5
puts p + 1
puts p

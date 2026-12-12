loop do
  puts 1
  break
end
a = [1, 2, 3].each do |v|
  break v * 100 if v == 2
end
p a
b = [1, 2, 3].map do |v|
  next 0 if v == 2
  v
end
p b

def sem_ou_com
  return "sem bloco" unless block_given?
  yield 5
end
puts sem_ou_com
puts sem_ou_com { |x| x * 2 }
def chamar_bloco(&blk)
  blk.call(3)
end
puts chamar_bloco { |x| x + 1 }
puts chamar_bloco(&:succ)

puts rand.class
puts rand(10).class
puts rand(1..6).between?(1, 6)
srand(42)
printf("%d-%s\n", 5, "a")
puts sprintf("%03d", 7)
puts format("%.1f", 2.56)
pp [1, { a: 2 }]
print "a", "b\n"
putc "x"
puts
puts Integer("42") + 1
puts Float("1.5") + 1
puts String(42) + "!"
puts Array(nil).inspect
puts Array([1]).inspect
puts Array(1..3).inspect
x = loop do
  break 5
end
puts x
puts block_given?
puts "ok" if __FILE__ == $0
exit
puts "nao deve aparecer"

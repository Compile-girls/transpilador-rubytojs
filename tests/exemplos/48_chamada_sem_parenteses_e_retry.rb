a = [3, 1, 2]
puts a.size if a.size > 2
puts a.sort.first unless a.empty?
x = a.include? 3
puts x
puts a.include?(1) ? "s" : "n"
a.each do |v| puts v end
h = { a: 1 }
puts h.fetch :a
puts h.key? :a
puts a.first 2
a.push 4 if true
puts a.map { |q| q * 2 }.join ", "
r = a.empty? ? 1 : 2
puts r
$stdout.puts "ok"
$stdout.print "x", "y\n"
STDOUT.puts "const"
a.delete 4
p a
s = "hello"
puts s.center 11, "*"
puts s.start_with? "he"
y = s.ljust 8, "."
puts y
v = a.index 1
p v
class T
  def add(x, y)
    x + y
  end
  def run
    self.add 1, 2
  end
  def self.make(x)
    new
  end
end
t = T.new
puts t.add 5, 6
p T.make(1).class
puts t.respond_to? :add
puts a.sum / a.size.to_f
[1, 2, 3].each_slice 2 do |s| p s end
def f a
  a * 2
end
y = f 4
puts y

class Mestra
  def self.m a, b
    a + b
  end
  def self.n x
    x * 2
  end
  def go
    self.class.m 1, 2
  end
end
y = Mestra.m 1, 2
puts y
y = Mestra.n 4
puts y
puts Mestra.new.go

def tentar
  tentativas = 0
  begin
    tentativas += 1
    puts "tentativa #{tentativas}"
    raise ArgumentError, "falha" if tentativas < 3
    "ok depois de #{tentativas}"
  rescue ArgumentError => e
    retry if tentativas < 3
    "desistiu"
  ensure
    puts "limpeza"
  end
end
puts tentar
[1, 2].each do |i|
  n = 0
  begin
    n += 1
    raise "x" if n < 2
    puts "item #{i} ok"
  rescue
    retry
  end
end

n = 0
begin
  n += 1
  raise "x" if n < 3
  puts "ok"
rescue
  puts "retry #{n}"
  retry
ensure
  puts "ensure"
end

puts catch(:achou) { 10.times { |i| throw :achou, i if i == 3 }; :nada }
case 4
when ->(n) { n.even? } then puts "par"
end
puts [1, 2, 3].lazy.map { |z| z * 2 }.first(2).inspect

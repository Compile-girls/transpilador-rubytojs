def f
  puts 1
ensure
  puts 2
end
f
def g(x)
  Float(x)
rescue ArgumentError
  puts "invalido"
  -1
end
puts g("12")
puts g("abc")
def h
  yield
rescue ZeroDivisionError => e
  puts "div: #{e.message}"
  :erro
else
  :ok
ensure
  puts "fim h"
end
p h { 1 / 0 }
p h { 1 }
def k
  a = 5
  raise "boom"
rescue => e
  puts "k: #{a} #{e.message}"
  a * 2
end
puts k
class C
  def initialize(v)
    @v = Float(v)
  rescue ArgumentError
    @v = 0
  end
  def self.criar(v)
    C.new(v)
  rescue StandardError
    nil
  end
  attr_reader :v
end
puts C.new("7").v
puts C.new("x").v
puts C.criar("3").v

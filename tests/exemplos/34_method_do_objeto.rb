class A
  def f(x)
    x + 1
  end
  def soma(a, b)
    a + b
  end
end
a = A.new
m = a.method(:f)
puts m.call(1)
s = a.method(:soma)
puts s.call(2, 3)
p [1, 2, 3].map(&a.method(:f))
def dobro(x)
  x * 2
end
d = method(:dobro)
puts d.call(4)

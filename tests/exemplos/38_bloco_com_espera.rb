3.times do |i|
  sleep(0.01)
  puts "volta #{i}"
end
[1, 2, 3].each do |x|
  sleep(0.01)
  next if x == 2
  puts "x=#{x}"
end
[1, 2, 3, 4].each do |x|
  sleep(0.01)
  break if x == 3
  puts "y=#{x}"
end
r = [1, 2, 3].map do |x|
  sleep(0.01)
  x * 2
end
p r
[10, 20].each_with_index do |v, i|
  sleep(0.01)
  puts "#{i}: #{v}"
end
s = [1, 2, 3, 4].select do |x|
  sleep(0.01)
  x % 2 == 0
end
p s
h = { a: 1, b: 2 }
h.each do |k, v|
  sleep(0.01)
  puts "#{k}=#{v}"
end
def espera(n)
  n.times do |i|
    sleep(0.01)
    puts "dentro #{i}"
  end
  :fim
end
p espera(2)
(1..3).each do |i|
  sleep(0.01)
  puts "r#{i}"
end
1.upto(2) do |i|
  sleep(0.01)
  puts "u#{i}"
end

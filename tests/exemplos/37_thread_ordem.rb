t = Thread.new { puts "a"; 1 }
puts "b"
puts t.value
resultados = []
m = Mutex.new
ths = 3.times.map do |i|
  Thread.new do
    m.synchronize { resultados << i }
  end
end
puts "criadas"
ths.each(&:join)
puts resultados.sort.inspect

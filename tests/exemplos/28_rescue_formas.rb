begin
  puts 1
  raise ArgumentError, "a"
rescue ArgumentError => e
  puts "arg #{e.message}"
rescue TypeError => e
  puts "tipo #{e.message}"
end
begin
  Float(nil)
rescue ArgumentError => e
  puts "arg"
rescue TypeError => e
  puts "tipo #{e.message}"
end
begin
  raise "qualquer"
rescue => e
  puts "gen #{e.message} #{e.class}"
end
begin
  raise ArgumentError, "dois"
rescue TypeError, ArgumentError => e
  puts "lista #{e.class}"
end
begin
  raise ZeroDivisionError
rescue TypeError, ArgumentError
  puts "x"
rescue StandardError => outro
  puts "std #{outro.class}"
end
x = [1, 2].map do |i|
  begin
    raise "ruim" if i == 2
    i * 10
  rescue => e
    -1
  end
end
p x

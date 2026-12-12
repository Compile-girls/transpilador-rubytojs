begin
  Float(nil)
rescue TypeError
  puts "tipo"
end
begin
  Float(nil)
rescue StandardError => e
  puts "std #{e.class}"
  puts e.class == TypeError
end
begin
  raise TypeError, "meu"
rescue TypeError => e
  puts e.message
  puts e.class
end
begin
  raise TypeError, "meu2"
rescue StandardError => e
  puts "pega #{e.message} #{e.class}"
end
begin
  1 + "a"
rescue TypeError => e
  puts e.class
end

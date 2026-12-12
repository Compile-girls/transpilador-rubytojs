begin
  nota = 5
rescue ArgumentError
  puts "e"
else
  puts nota
end
puts nota
begin
  v = Float("9")
ensure
  puts "f"
end
puts v
begin
  raise "x"
rescue => e
  msg = e.message
end
puts msg
[1, 2].each do |i|
  begin
    t = i * 2
  rescue
    t = 0
  end
  puts t
end
def d
  begin
    z = 3
  rescue
    z = 0
  end
  z
end
puts d

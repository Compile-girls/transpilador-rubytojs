begin
  raise ArgumentError.new("Erro de objeto")
rescue ArgumentError => e
  puts e.message
end

def a
  begin
    raise ArgumentError, "x"
  rescue ArgumentError => e
    puts "a: relança"
    raise
  end
end
begin
  a
rescue ArgumentError => z
  puts "pegou #{z.message}"
end
begin
  begin
    raise TypeError, "t"
  rescue TypeError
    puts "interno"
    raise
  ensure
    puts "ens"
  end
rescue TypeError => z
  puts "externo #{z.class} #{z.message}"
end
begin
  begin
    raise "um"
  rescue => erro
    begin
      raise "dois"
    rescue => outro
      puts "in #{outro.message}"
    end
    puts "ainda #{erro.message}"
    raise
  end
rescue => final
  puts "final #{final.message}"
end
class A
  def f
    begin
      raise ArgumentError, "x"
    rescue ArgumentError => e
      puts "r #{e.message}"
      raise
    end
  end
end
begin
  A.new.f
rescue ArgumentError => z
  puts z.message
end
begin
  raise "fora"
rescue => e
  [1].each { |i| puts "bloco #{e.message}" }
end

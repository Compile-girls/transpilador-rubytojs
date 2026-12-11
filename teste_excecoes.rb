# Teste 1: multiplos rescue
begin
  raise ArgumentError, "Erro de argumento"
rescue TypeError
  puts "Rescue TypeError"
rescue ArgumentError
  puts "Rescue ArgumentError"
rescue
  puts "Rescue geral"
end

# Teste 2: rescue geral
begin
  raise "Erro simples"
rescue
  puts "Rescue geral funcionando"
end

# Teste 3: raise sozinho (relancamento)
begin
  begin
    raise "Erro relancado"
  rescue
    raise
  end
rescue
  puts "Relancamento funcionando"
end

# Teste 4: raise condicional
begin
  raise "Erro condicional" if true
rescue
  puts "Raise condicional funcionando"
end

# Teste 5: conversao Float
puts Float("3.5")

# Teste 6: ensure com excecao
begin
  begin
    raise "Erro no ensure"
  ensure
    puts "Ensure executado com excecao"
  end
rescue
  puts "Excecao propagada apos ensure"
end

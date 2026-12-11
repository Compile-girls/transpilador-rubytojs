# Teste 1: rescue e ensure dentro de def
def testar_excecao
  begin
    raise "Erro dentro do método"
  rescue
    puts "Rescue dentro do método"
  ensure
    puts "Ensure dentro do método"
  end
end

testar_excecao

# Teste 2: else quando não ocorre exceção
begin
  puts "Bloco begin executado"
rescue
  puts "Não deveria executar rescue"
else
  puts "Else executado"
ensure
  puts "Ensure executado"
end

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

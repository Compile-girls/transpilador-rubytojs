
# TESTE 1: redo em um while dentro de each

numeros.each do |x|
  i = 0

  while i < 3
    i = i + 1

    if i == 2
      redo
    end

    puts x * 10 + i
  end
end

# TESTE 2: redo em um each dentro de while

i = 0

while i < 2
  i = i + 1
  contador = 0

  numeros.each do |x|
    if x == 2 && contador == 0
      contador = contador + 1
      redo
    end

    puts i * 100 + x
  end
end

# TESTE 3: each aninhado com break

numeros.each do |x|
  outros.each do |y|
    if y == 2
      break
    end

    puts x * 10 + y
  end
end

# TESTE 4: each aninhado com next

numeros.each do |x|
  outros.each do |y|
    if y == 2
      next
    end

    puts x * 10 + y
  end
end

# TESTE 5: each aninhado com redo

numeros.each do |x|
  contador = 0

  outros.each do |y|
    if y == 2 && contador == 0
      contador = contador + 1
      redo
    end

    puts x * 10 + y
  end
end

# TESTE 6: sintaxe de bloco com chaves

numeros.each { |x|
  puts x
}

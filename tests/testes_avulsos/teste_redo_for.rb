contador = 0

for x in numeros
  if x == 2 && contador == 0
    contador = contador + 1
    redo
  end

  puts x
end

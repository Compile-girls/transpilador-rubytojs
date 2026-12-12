i = 0

while i < 2
  i = i + 1

  numeros.each do |x|
    if x == 2
      next
    end

    puts i * 10 + x
  end
end

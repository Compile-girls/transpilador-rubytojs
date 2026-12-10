i = 0

while i < 3
  i = i + 1
  j = 0

  while j < 3
    j = j + 1

    if j == 2
      next
    end

    puts i * 10 + j
  end
end

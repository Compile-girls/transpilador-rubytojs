a = [5, 3, 8, 1, 9, 2]
p a.sort.reverse
p a.minmax
p a.sum
p a.each_slice(2).to_a
p a.each_cons(3).to_a
p a.partition(&:even?)
p a.group_by { |x| x % 3 }
p a.tally
p a.zip(a.rotate)
p a.take_while { |x| x > 2 }
p a.drop_while { |x| x > 2 }
p a.each_with_object([]) { |x, acc| acc << x * 2 }
p a.inject(:+)
p a.find_index(8)
p a.sample.class
p a.shuffle.length
p a.flat_map { |x| [x, x] }.first(4)
p a.chunk_while { |x, y| y == x + 1 }.to_a
p a.cycle.first(8)
p a.values_at(0, 2, 4)
p a.rotate(2)
p a.combination(2).count
p a.permutation(2).first(3)
p a.each_with_index.map { |x, i| x * i }
p a.min(2)
p a.max(2)
p a.sum { |x| x * 2 }
p a.count(&:odd?)
p a.none? { |x| x > 10 }
p a.all?(Integer)
p a.any?(8)
p (1..10).step(3).to_a
p (1..10).each_slice(4).map(&:sum)
p [[1, 2], [3, 4]].transpose
p [[1, 2], [3, 4]].to_h
p [1, [2, [3, [4]]]].flatten
p [1, [2, [3, [4]]]].flatten(1)
p [3, 1, 2].sort { |x, y| y <=> x }
p [1, 2, 3, 4].each_slice(2).map(&:sum)
p %w[a b c].each_with_index.to_a
p %w[apple pie].map(&:capitalize)
p [1, nil, 2, nil].compact
p [1, 2, 2, 3, 3].uniq
p [1, 2, 3].product([4, 5]).length
p [1, 2, 3, 4, 5].slice(1, 3)
p [1, 2, 3, 4, 5][1..-2]
p [1, 2, 3, 4, 5].first(2) + [1, 2, 3, 4, 5].last(2)
p ["a", "b"].cycle(2).to_a
p [1, 2, 3].reverse_each.to_a
h = { a: 1, b: 2, c: 3 }
p h.map { |k, v| [k, v * 2] }.to_h
p h.select { |k, v| v > 1 }
p h.reject { |k, v| v > 1 }
p h.transform_values { |v| v * 10 }
p h.transform_keys(&:to_s)
p h.min_by { |k, v| -v }
p h.sum { |k, v| v }
p h.sort_by { |k, v| -v }
p h.to_a
p h.invert
p h.key(2)
p h.find { |k, v| v == 2 }
p h.count { |k, v| v.odd? }
p h.each_with_object({}) { |(k, v), acc| acc[v] = k }
p h.group_by { |k, v| v.odd? }
p h.partition { |k, v| v > 1 }
p h.filter_map { |k, v| k if v > 1 }
p h.any? { |k, v| v > 2 }
p h.all? { |k, v| v > 0 }
p h.sum { |_, v| v }
p h.merge({ d: 4 }) { |k, o, n| o + n }
p h.dig(:a)
p h.fetch(:z, 0)
p h.values_at(:a, :c)
p h.slice(:a, :b)
p h.except(:a)
p h.compact
p h.each_slice(2).to_a
p h.min_by(2) { |k, v| v }
p h.flat_map { |k, v| [k] * v }
p h.reduce(0) { |s, (k, v)| s + v }
p h.sort_by { |k, v| -v }.first(2).to_h
p h.entries
h.each_pair { |k, v| print k, v, " " }
puts
h.delete(:a)
p h
h.store(:z, 26)
p h.length
p h.keys.zip(h.values)
p Hash.new(0).tap { |x| "hello".each_char { |c| x[c] += 1 } }
p h.default
p h.key?(:b), h.value?(26), h.member?(:q)
p h.sum { |k, v| v }

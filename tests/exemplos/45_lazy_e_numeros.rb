p (1..Float::INFINITY).lazy.map { |x| x * 2 }.select { |x| x % 3 == 0 }.first(3)
p (1..20).lazy.select(&:even?).map { |x| x * x }.reject { |x| x > 200 }.to_a
p (1..Float::INFINITY).lazy.take_while { |x| x < 5 }.to_a
p [1, 2, 3].lazy.map { |x| x + 1 }.to_a
p (1..3).each_slice(2).to_a
p [4, 5, 6].cycle.first(5)
p [1, 2, 3].each_cons(2).map { |a, b| b - a }
p [3, 1, 2].max_by { |x| -x }
p [1, 2, 3, 4].each_slice(2).map(&:sum)
p [[1, 2], [3, 4]].map(&:sum)
p [[1, 2], [3, 4]].sum { |a, b| a * b }
p [[1, :a], [2, :b]].each_with_object({}) { |(n, s), h| h[s] = n }
p [1, 2, 3].zip([4, 5, 6], [7, 8, 9])
p [1, 2, 3].each_with_index.select { |x, i| i > 0 }
p [1, 2, 3].inject { |a, b| a + b }
puts [1, 2, 3].to_s
puts (1..5).to_a.inspect
puts [0.1, 0.2, 0.3].sum
puts [0.1] * 3 == [0.1, 0.1, 0.1]
puts 10.0 / 3
puts 10 / 3
puts -7 / 2
puts -7 % 3
puts 7.fdiv(2)
puts 2 ** 0.5
puts 10.0.to_s
puts 1e3.to_i
puts 1_000_000
puts 255.to_s(2)
puts "ff".to_i(16)
puts 3.14.truncate
puts -3.7.round
puts 3.5.round
puts 4.5.round
puts 1234.5678.round(-2)
puts 1234.5678.round(2)
puts Float::INFINITY
puts -Float::INFINITY
puts (0.0 / 0.0).nan?
puts Integer.sqrt(17)
puts Math.sqrt(16)
puts Math.hypot(3, 4)
puts Math::PI.round(5)
puts Math.log(Math::E)
puts Math.log2(8)
puts Math.log10(1000)
puts Math.sin(0)
puts Math.cbrt(27)
puts 10.pow(3, 7)
puts 5.pred
puts 5.succ
puts 0.1 + 0.2
puts 0.1 + 0.2 == 0.3
puts (0.1 + 0.2 - 0.3).abs < Float::EPSILON
puts 100.digits.inspect
puts 3.zero?
puts 5.positive?
puts -5.abs
puts 5.0.floor
puts 12345678901234567890 * 98765432109876543210
puts 2 ** 64
puts (2 ** 64).class
puts 1.0.class
puts 1.class
puts nil.to_a.inspect
puts nil.to_s.empty?
puts nil.inspect
puts [nil, 1].compact.inspect
puts 5.clamp(1, 3)
puts 5.clamp(..3)
puts rand.class
puts rand(10).class
puts [1, 2, 3].sample.class
puts (1..10) === 5
puts Integer === 5
puts (1..3).sum
puts (1...10).size
puts ('a'..'e').to_a.join
puts 1.step(10, 4).to_a.inspect
puts 10.downto(7).to_a.inspect
puts 3.times.to_a.inspect
puts 1.upto(4).select(&:even?).inspect

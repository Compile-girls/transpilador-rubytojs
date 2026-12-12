puts [0.1, 0.2, 0.3].sum
puts [0.1, 0.2, 0.3].sum(0.0)
puts 2.675.round(2)
puts 3.14159.round(3)
puts 2.5.round
puts (-2.5).round
puts 1234.round(-2)
puts 1250.round(-2)
puts 3.7.floor
puts 3.2.ceil
puts 3.14159.floor(2)
puts 3.14159.ceil(2)
puts format("%.1f", 1.25)
puts format("%.0f", 0.5)
puts format("%5.1f|%-8s|%+d|%05d", 3.14159, "ab", 5, 42)
puts format("%x %o %b %e", 255, 8, 5, 12345.678)
puts 10.divmod(3).inspect
puts (-7).divmod(2).inspect
puts 7.5.divmod(2).inspect
puts 10.fdiv(4)
puts 25.clamp(1, 10)
puts 5.between?(1, 10)
puts 2**100
puts (1..25).reduce(1) { |a, b| a * b }
puts 100.digits.inspect
puts 12.gcd(18)
puts 12.lcm(18)
puts 1e20
puts 1.5e-7
puts 123456789.123456789
puts 10.0 / 3
puts 1_000_000 * 1_000_000 * 1_000_000
puts 7.pred
puts Math.sqrt(16)
puts Math::PI
puts Math.hypot(3, 4)
puts Integer.sqrt(50)
puts 255.to_s(2)
puts "ff".to_i(16)
puts "12abc".to_i
puts Integer("42")
puts Float::INFINITY
puts (0.1 + 0.2)
puts 3.0 * 2
puts 5.0.floor
puts 5.0 / 2
puts 1.23456789e10

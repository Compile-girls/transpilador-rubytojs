s = "Hello, World"
puts s.center(20, '*')
puts s.ljust(15, '.') + "|"
puts s.rjust(15) + "|"
puts s.sub("World", "Ruby")
puts s.gsub("l", "L")
puts s.tr('lo', 'xy')
puts s.delete('l')
puts s.squeeze('l')
puts s.count('lo')
puts s.index('o')
puts s.rindex('o')
puts s[0, 5]
puts s[-5..]
puts s[0..4]
puts s.slice(7, 5)
puts s.start_with?("Hell")
puts s.end_with?("ld")
puts s.swapcase
puts s.reverse
puts s.chars.first(3).inspect
puts s.bytes.first(3).inspect
puts s.each_char.to_a.length
puts s.split(", ").inspect
puts s.split("").length
puts "a,b,,c".split(",").inspect
puts "a b  c".split.inspect
puts "line1\nline2".lines.inspect
puts "line1\nline2".each_line.count
puts "abc".succ
puts "az".next
puts "abc" <=> "abd"
puts "abc".eql?("abc")
puts "abc" * 3
puts "abc" + "def"
puts "%s e %s" % ["a", "b"]
puts "%05.1f" % 3.14159
puts "%-5s|" % "ab"
puts "%+d" % 5
puts "%x" % 255
puts "%08b" % 37
puts "%e" % 12345.678
puts "%10.3f|" % 3.14159
puts "abc".ord
puts 97.chr
puts "ß".upcase
puts "héllo".length
puts "héllo".bytesize
puts "  x ".strip + "|"
puts "xxhixx".delete_prefix("xx").delete_suffix("xx")
puts "snake_case_word".split("_").map.with_index { |w, i| i.zero? ? w : w.capitalize }.join
puts "title case".split.map(&:capitalize).join(" ")
puts "abc".each_char.map { |c| c.ord }.sum
puts "hello world".capitalize
puts "HELLO".downcase
puts "a-b-c".tr("-", "_")
puts "hello"[1]
puts "hello"[1..3]
puts "hello"[10].inspect
puts "hello".insert(2, "XX")
puts "hello".between?("a", "z")
puts "abc".casecmp("ABC")
puts "abc".casecmp?("ABC")
puts "3.7".to_f + 1
puts "42abc".to_i
puts "abc".to_i
puts "0x1A".hex
puts "12".rjust(5, "0")
puts "ab".ljust(5, "-") + "|"
puts "madam".reverse == "madam"
puts "hello world".split.map(&:reverse).join(" ")
puts "a".upto("e").to_a.inspect
x = "abc"
x << "def"
x.upcase!
puts x
x.concat("!", "?")
puts x
y = x.dup
y.downcase!
puts x, y
puts x.object_id == y.object_id
puts :abc.length
puts :a <=> :b
puts "abc".to_sym.inspect
puts "con espaço".to_sym.inspect
puts "ab".hash == "ab".hash

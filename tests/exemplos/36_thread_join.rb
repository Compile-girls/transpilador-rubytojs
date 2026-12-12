t = Thread.new { puts "a" }
t.join
puts "fim"
Thread.new { puts "b" }.join
puts "fim2"
threads = 3.times.map do |i|
  Thread.new(i) do |n|
    sleep(0.1 * (3 - n))
    puts "thread #{n}"
    n * 10
  end
end
threads.each(&:join)
puts "todas"
puts threads.map(&:value).inspect
ts = [1, 2].map { |i| Thread.new { sleep(0.01 * i); puts "x#{i}" } }
ts.each { |t2| t2.join }
puts "ok"
puts [1, 2, 3].join("-")
puts %w[a b].join

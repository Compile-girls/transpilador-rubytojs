# Fibers (issue 18): Fiber.new, Fiber.yield, resume e loop do
#
# Um Fiber é uma rotina que pode parar no meio (Fiber.yield) e continuar depois
# (resume). No JavaScript ele roda sobre async/await.

require "fiber"

# resume roda o bloco até o próximo Fiber.yield; o último resume devolve o valor
# final do bloco
gerador = Fiber.new do
  puts "começou"
  Fiber.yield 1
  Fiber.yield 2
  3
end

puts gerador.resume
puts gerador.resume
puts gerador.resume
puts gerador.alive?

# o argumento do primeiro resume entra como parâmetro do bloco; o Fiber.yield
# devolve o valor do próximo resume
processar = Fiber.new do |pedido_id|
  puts "recebido #{pedido_id}"
  status = Fiber.yield "aguardando pagamento"
  puts "status: #{status}"
  "pedido #{pedido_id} #{status}"
end

puts processar.resume(42)
puts processar.resume("pago")

# loop do repete até o break
contagem = Fiber.new do
  Fiber.yield 1
  Fiber.yield 2
  :fim
end

loop do
  valor = contagem.resume
  puts valor
  break unless contagem.alive?
end

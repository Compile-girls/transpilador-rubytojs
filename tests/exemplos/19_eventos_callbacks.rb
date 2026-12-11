# Eventos e callbacks (issue 17): métodos que recebem um bloco com &callback
#
# O bloco (do ... end), o proc (&meu_proc) e a lambda (-> (x) do ... end) chegam
# ao método como o último argumento: no JavaScript são funções.

class CentralEventos
  def initialize
    @ouvintes = Hash.new { |hash, evento| hash[evento] = [] }
  end

  def registrar(evento, &callback)
    raise ArgumentError, "callback obrigatório para #{evento}" unless callback
    @ouvintes[evento] << callback
  end

  def disparar(evento, dados)
    @ouvintes[evento].each { |ouvinte| ouvinte.call(dados) }
  end
end

central = CentralEventos.new

# bloco depois da chamada com parênteses
central.registrar(:confirmado) do |pedido|
  puts "Pedido #{pedido} confirmado"
end

# &variavel com uma lambda do ... end (note o espaço depois do ->)
aviso = -> (pedido) do
  puts "Aviso: pedido #{pedido}"
end
central.registrar(:confirmado, &aviso)

# &variavel com uma lambda de uma linha
registro = ->(pedido) { puts "Registro: pedido #{pedido}" }
central.registrar(:cancelado, &registro)

central.disparar(:confirmado, 42)
central.disparar(:cancelado, 7)
central.disparar(:sem_ouvintes, 1)

# sem callback o registrar recusa: raise ... unless callback
begin
  central.registrar(:sem_callback)
rescue ArgumentError => e
  puts "Erro: #{e.message}"
end

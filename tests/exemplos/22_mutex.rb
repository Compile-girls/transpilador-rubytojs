# Mutex (issue 20): Mutex.new, synchronize e blocos sem parâmetros
#
# Cada thread confere se há vaga, espera um instante e só depois tira a vaga.
# Sem Mutex todas passam na conferência antes de alguém tirar a vaga.

def reservar_vagas(vagas_iniciais:, usar_mutex:)
  vagas = vagas_iniciais
  mutex = Mutex.new

  # lambda sem parâmetros; o valor dela é o do if/else; vagas -= 1 altera a de fora
  tentar = lambda do
    if vagas > 0
      sleep 0.01
      vagas -= 1
      true
    else
      false
    end
  end

  # (1..n).map do ... end e Thread.new do ... end: blocos sem parâmetros
  threads = (1..8).map do
    Thread.new do
      if usar_mutex
        mutex.synchronize { tentar.call }
      else
        tentar.call
      end
    end
  end

  resultados = threads.map(&:value)
  puts "reservas: #{resultados.count(true)}, vagas: #{vagas}"
end

reservar_vagas(
  vagas_iniciais: 3,
  usar_mutex: true
)
reservar_vagas(
  vagas_iniciais: 3,
  usar_mutex: false
)

# synchronize devolve o valor do bloco
trava = Mutex.new
puts trava.synchronize { 6 * 7 }

# o Mutex dentro de um objeto: @mutex.synchronize
class Conta
  def initialize(saldo)
    @saldo = saldo
    @mutex = Mutex.new
  end

  def sacar(valor)
    @mutex.synchronize do
      if @saldo >= valor
        sleep 0.01
        @saldo -= valor
        true
      else
        false
      end
    end
  end

  def saldo
    @saldo
  end
end

conta = Conta.new(100)
saques = (1..5).map do
  Thread.new do
    conta.sacar(30)
  end
end
puts saques.map(&:value).count(true)
puts conta.saldo

# lambda com ->; quem chama espera o resultado
pausa = -> do
  sleep 0.01
  "pronto"
end
puts pausa.call

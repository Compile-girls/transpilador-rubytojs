# Threads (issue 19): Thread.new, value, sleep e Process.clock_gettime
#
# Quem espera (sleep, value) usa await no JavaScript. Por isso o def que usa sleep
# vira async, e a chamada a ele também espera.

inicio = Process.clock_gettime(Process::CLOCK_MONOTONIC)

# um def com sleep: no JS vira async function, e quem o chama espera o resultado
def pausar_e_dobrar(n)
  sleep 0.05
  n * 2
end

puts pausar_e_dobrar(21)

# Thread.new(arg): o argumento entra como parâmetro do bloco; as três threads
# rodam ao mesmo tempo
threads = [1, 2, 3].map do |id|
  Thread.new(id) do |n|
    pausar_e_dobrar(n)
  end
end

# map(&:value) espera todas as threads (Promise.all) e junta os resultados
resultados = threads.map(&:value)
puts resultados.inspect

# value de uma thread só
unica = Thread.new do
  sleep 0.05
  "pronto"
end
puts unica.value

fim = Process.clock_gettime(Process::CLOCK_MONOTONIC)
duracao = fim - inicio
puts duracao < 1

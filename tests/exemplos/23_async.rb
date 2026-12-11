# Async (issue 21): Async do, tarefas filhas, parent.sleep, wait e times
#
# Async do |parent| ... end só termina quando todas as tarefas filhas terminam.
# Quem espera (sleep, wait) vira função async no JavaScript.
require "async"

inicio = Process.clock_gettime(Process::CLOCK_MONOTONIC)

Async do |parent|
  puts "começou"

  # 3.times com parent.async: as três tarefas filhas rodam ao mesmo tempo, e a
  # mais rápida termina primeiro
  3.times do |i|
    parent.async do |tarefa|
      tarefa.sleep(0.07 * (3 - i))
      puts "tarefa #{i} terminou"
    end
  end

  # wait espera a tarefa e devolve o valor do bloco
  soma = parent.async do
    parent.sleep(0.01)
    1 + 2
  end
  puts "soma: #{soma.wait}"

  # 3.times.map guarda as tarefas; map(&:wait) espera todas
  tarefas = 3.times.map do |i|
    parent.async do
      parent.sleep(0.01 * (i + 1))
      (i + 1) * 10
    end
  end
  puts tarefas.map(&:wait).inspect
end

puts "fim"

# um def com Async: o programa só segue depois que todas as tarefas acabam
def quadrados(numeros)
  resultado = nil
  Async do |parent|
    tarefas = numeros.map do |n|
      parent.async do
        parent.sleep(0.01)
        n * n
      end
    end
    resultado = tarefas.map(&:wait)
  end
  resultado
end

puts quadrados([1, 2, 3]).inspect

duracao = Process.clock_gettime(Process::CLOCK_MONOTONIC) - inicio
puts duracao < 1

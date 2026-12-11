# Exceções personalizadas (issue 16): classes de erro, super e .message
#
# Uma classe de erro é uma classe comum que herda de StandardError.
# O super(...) vai para a primeira linha do construtor no JavaScript (o this só
# existe depois do super), mesmo quando no Ruby ele vem depois de @x = ...

class ErroDeNegocio < StandardError
end

class LivroIndisponivel < ErroDeNegocio
  attr_reader :titulo

  def initialize(titulo)
    @titulo = titulo
    super("O livro '#{titulo}' não está disponível.")
  end
end

class SaldoInsuficiente < ErroDeNegocio
  def initialize(saldo = 0)
    super("Saldo insuficiente: #{saldo}")
  end
end

# super sem parênteses repassa os parâmetros do método
class ErroPadrao < StandardError
  def initialize(mensagem = "algo deu errado")
    super
  end
end

# super também vale em métodos comuns: chama o método da superclasse
class Saudacao
  def saudar(nome)
    "Olá, #{nome}"
  end
end

class SaudacaoAnimada < Saudacao
  def saudar(nome)
    base = super(nome)
    base + "!"
  end
end

erro = LivroIndisponivel.new("Dom Casmurro")
puts erro.message
puts erro.titulo
puts SaldoInsuficiente.new(10).message
puts SaldoInsuficiente.new.message
puts ErroPadrao.new.message
puts ErroPadrao.new("outra mensagem").message
puts ErroDeNegocio.new.message
puts ErroDeNegocio.new("falha").message
puts LivroIndisponivel.ancestors.take(3).inspect
puts SaudacaoAnimada.new.saudar("Ana")

# a hierarquia vale no rescue: o erro do livro é capturado como ErroDeNegocio
begin
  raise LivroIndisponivel.new("Grande Sertão")
rescue ErroDeNegocio => e
  puts "Capturado: #{e.message}"
end

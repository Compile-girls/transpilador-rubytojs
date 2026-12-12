require "forwardable"
class Proc1
  def pagar(v)
    "pago #{v}"
  end
  def total
    42
  end
  def nome
    "proc"
  end
end
class Loja
  extend Forwardable
  def_delegators :@p, :pagar, :total
  def_delegator :@p, :nome, :nome_processador
  def initialize
    @p = Proc1.new
  end
end
l = Loja.new
puts l.pagar(10)
puts l.total
puts l.nome_processador
class Outra
  extend Forwardable
  def_delegator :@p, :nome
  def initialize
    @p = Proc1.new
  end
  def dobro
    total * 2
  end
  def total
    21
  end
end
puts Outra.new.nome
puts Outra.new.dobro

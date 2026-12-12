class Base
  def initialize(nome)
    @nome = nome
  end
  def saudacao
    "Base #{@nome}"
  end
  def to_s
    "Base(#{@nome})"
  end
  def <=>(o)
    @nome <=> o.nome
  end
  attr_reader :nome
  include Comparable
end
class Filho < Base
  def initialize(nome, extra)
    super(nome)
    @extra = extra
  end
  def saudacao
    super + " e #{@extra}"
  end
end
f = Filho.new("a", "x")
puts f.saudacao
puts f
puts Filho.ancestors.first(3).inspect
puts Filho.superclass
puts f.is_a?(Comparable)
puts Filho.new("a", 1) == Filho.new("a", 2)
puts [Filho.new("b", 1), Filho.new("a", 2)].min
puts [Filho.new("b", 1), Filho.new("a", 2)].sort.map(&:nome).inspect
puts Filho.new("b", 1).clamp(Filho.new("a", 0), Filho.new("c", 0))
puts Filho.new("b", 1).between?(Filho.new("a", 0), Filho.new("c", 0))

module Loggable
  def log(msg)
    "[#{self.class}] #{msg}"
  end
end
module Auditavel
  def self.included(base)
    base.extend(ClasseMetodos)
  end
  module ClasseMetodos
    def auditado?
      true
    end
  end
end
class Servico
  include Loggable
  include Auditavel
end
puts Servico.new.log("oi")
puts Servico.auditado?

module Cumprimento
  def cumprimentar
    "Olá, #{nome}"
  end
end
class Aluno
  attr_reader :nome
  def initialize(n)
    @nome = n
  end
end
a = Aluno.new("Lia")
a.extend(Cumprimento)
puts a.cumprimentar

class Registro
  @@total = 0
  TIPOS = %w[a b].freeze
  def self.total
    @@total
  end
  def initialize
    @@total += 1
  end
  def self.tipos
    TIPOS
  end
end
Registro.new
Registro.new
puts Registro.total
puts Registro.tipos.inspect

class Maquina
  def method_missing(nome, *args)
    if nome.to_s.start_with?("ligar_")
      "ligando #{nome.to_s.sub('ligar_', '')}"
    else
      super
    end
  end
  def respond_to_missing?(nome, incluir = false)
    nome.to_s.start_with?("ligar_") || super
  end
end
m = Maquina.new
puts m.ligar_luz
puts m.respond_to?(:ligar_x)
puts m.respond_to?(:outra)
begin
  m.desligar
rescue NoMethodError => e
  puts "NoMethodError"
end

class Pilha
  include Enumerable
  def initialize
    @a = []
  end
  def push(x)
    @a.push(x)
    self
  end
  def each(&bloco)
    @a.each(&bloco)
    self
  end
end
pl = Pilha.new.push(3).push(1).push(2)
p pl.sort
p pl.map { |x| x + 1 }
p pl.include?(1)
p pl.min_by { |x| -x }
p pl.each_with_index.to_a
p pl.lazy.map { |x| x * 2 }.first(2)
p pl.first
p pl.reduce(:+)

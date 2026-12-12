class E1 < StandardError
  attr_reader :titulo
  def initialize(t)
    @titulo = t
    super("sem #{t}")
  end
end
class A
  def f(t)
    begin
      raise E1.new(t)
    rescue E1 => erro
      puts "reg #{erro.titulo} / #{erro.message}"
    end
  end
  def self.g
    raise "z"
  rescue => erro
    puts "g #{erro.message}"
  end
end
A.new.f("livro")
A.g

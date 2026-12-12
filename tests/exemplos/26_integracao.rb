# Integração do runtime (issue 24): vários recursos juntos num programa só.
# Uma loja pequena: classes com herança, exceção própria, variável de classe e
# global, entrada padrão, blocos, lambda, case, threads com Mutex e saída formatada.

$eventos = []
cliente = ($stdin.gets || "visitante").chomp

class EstoqueErro < StandardError
  def initialize(produto)
    super("sem estoque de #{produto}")
  end
end

class Produto
  attr_reader :nome, :preco
  @@criados = 0

  def initialize(nome, preco)
    @nome = nome
    @preco = preco
    @@criados += 1
  end

  def self.criados
    @@criados
  end

  def descricao
    "#{@nome} (R$ #{format('%.2f', @preco)})"
  end
end

class Perecivel < Produto
  def initialize(nome, preco, dias)
    super(nome, preco)
    @dias = dias
  end

  def descricao
    "#{super()}, vence em #{@dias} dias"
  end
end

class Estoque
  def initialize
    @itens = Hash.new(0)
    @mutex = Mutex.new
  end

  def adicionar(produto, quantidade)
    @itens[produto.nome] += quantidade
    $eventos << "entrada de #{quantidade} #{produto.nome}"
  end

  def retirar(produto)
    @mutex.synchronize do
      raise EstoqueErro.new(produto.nome) if @itens[produto.nome] < 1
      sleep 0.01
      @itens[produto.nome] -= 1
    end
  end

  def quantidade(produto)
    @itens[produto.nome]
  end
end

leite = Perecivel.new("leite", 4.5, 3)
pao = Produto.new("pão", 1.25)
estoque = Estoque.new
estoque.adicionar(leite, 3)
estoque.adicionar(pao, 10)

puts "Cliente: #{cliente}"
puts leite.descricao
puts pao.descricao
puts "Produtos criados: #{Produto.criados}"

# cinco clientes disputam três leites: o Mutex deixa um por vez (a ordem de chegada varia, então só contamos)
disputa = (1..5).map do |n|
  Thread.new do
    mensagem = ""
    begin
      estoque.retirar(leite)
      mensagem = "cliente #{n}: comprou"
    rescue EstoqueErro => erro
      mensagem = "cliente #{n}: #{erro.message}"
    end
    mensagem
  end
end
resultados = disputa.map(&:value)
puts resultados.count { |r| r.include?("comprou") }
puts resultados.count { |r| r.include?("sem estoque de leite") }
puts "Leite no estoque: #{estoque.quantidade(leite)}"

# lambda, case com range e ternário
desconto = lambda do |produto|
  case produto.preco
  when 0...2 then 0
  when 2..5 then 10
  else 20
  end
end

[leite, pao].each do |produto|
  pct = desconto.call(produto)
  situacao = pct > 0 ? "com desconto" : "sem desconto"
  puts "#{produto.nome}: #{pct}% (#{situacao})"
end

# hash, select, map e laço
precos = { "leite" => 4.5, "pão" => 1.25, "café" => 12.0 }
caros = precos.select { |_nome, valor| valor > 4 }
puts caros.keys.inspect
total = 0
precos.each { |_nome, valor| total += valor }
puts "Total: #{format('%.2f', total)}"

contador = 3
while contador > 0
  $eventos << "contagem #{contador}"
  contador -= 1
end
$eventos.each { |e| puts e }

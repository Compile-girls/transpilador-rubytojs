# Issue 7: condicionais
idade = 20

# if / elsif / else
if idade < 12
  puts "criança"
elsif idade < 18
  puts "adolescente"
else
  puts "adulto"
end

# then na mesma linha
if idade > 18 then puts "maior" end
if idade < 18 then puts "menor" else puts "não é menor" end

# só nil e false são falsos: "" e 0 passam
texto = ""
if texto then puts "string vazia é verdadeira" end
if 0
  puts "zero é verdadeiro"
end

# unless com e sem else
unless idade < 18
  puts "pode entrar"
end
unless idade >= 18
  puts "barrado"
else
  puts "liberado"
end

# modificadores no fim da linha
puts "tem idade" if idade >= 18
puts "não sai" unless idade >= 18
idade += 1 if idade == 20
puts idade
apelido = "Bia" if idade > 100
p apelido
nivel = 3 unless idade > 100
puts nivel

# variável criada dentro do if continua existindo depois
if idade > 18
  categoria = "sênior"
  puts categoria
end
puts categoria
if false
  fantasma = 1
end
p fantasma

# if usado como valor
faixa = if idade < 12 then "infantil" elsif idade < 18 then "juvenil" else "livre" end
puts faixa
nada = if idade < 0 then "negativa" end
p nada
bonus = if idade > 18
  base = 100
  base * 2
else
  0
end
puts bonus
p base
situacao = unless idade > 18 then "menor" else "maior" end
puts situacao
puts((if idade > 18 then "sim" else "não" end))
puts "resultado: #{if idade > 18 then "ok" else "não" end}"

# case com range, lista, then, else
nota = 7
case nota
when 9..10
  puts "ótimo"
when 7...9
  puts "bom"
when 5, 6 then puts "regular"
else
  puts "insuficiente"
end

case 6
when 1...5 then puts "baixo"
when 5, 6 then puts "cinco ou seis"
end

case "5"
when 1..10 then puts "número"
else puts "não é número"
end

# case como valor
conceito = case nota
           when 0..4 then "D"
           when 5..6 then "C"
           when 7..8 then "B"
           else "A"
           end
puts conceito
vazio = case 9
        when 1 then 2
        end
p vazio
puts((case nota when 7 then 1 else 2 end) + 10)

# when com classes e símbolos
case idade
when Float then puts "decimal"
when Integer then puts "inteiro"
end
case :ativo
when :inativo then puts "parado"
when :ativo then puts "rodando"
end
puts idade.class == Integer
puts idade.class != String

# ternário
puts idade >= 18 ? "adulto" : "menor"
x = true
puts x ? :a : :b
puts x ?"colado" :"outro"
puts x ? 1 :2
puts idade > 30 ? "30+" : idade > 20 ? "20+" : "até 20"
puts false || true ? "verdade" : "falso"
puts "status: #{x ? "on" : "off"}"
longo = idade > 18 ?
  "quebrou a linha" :
  "não"
puts longo

# aninhados
if idade > 18
  if x
    interno = case idade
              when 21 then "vinte e um"
              else "outra"
              end
    puts interno
  end
end
puts interno

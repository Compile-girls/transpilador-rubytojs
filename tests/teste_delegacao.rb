# Issue 12: extend Forwardable e def_delegators. Entrada para conferir o JS gerado
# (não roda em tests/run_exemplos.sh): a delegação vira métodos soltos, que só
# valem dentro do corpo de uma classe (issue 13).
#
# Saída esperada para as três linhas abaixo:
#   /* require forwardable */
#   pagar(...rb$args) {
#     return rbChamar(this._processador, 'pagar', ...rb$args);
#   }
#
#   total_recebido(...rb$args) {
#     return rbChamar(this._processador, 'total_recebido', ...rb$args);
#   }
require "forwardable"
extend Forwardable
def_delegators :@processador, :pagar, :total_recebido

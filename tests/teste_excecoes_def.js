'use strict';
Object.assign(globalThis, require('../src/ruby_runtime.js'));

(async () => {
  function testar_excecao() {
    try {
      rbRaise(`Erro dentro do método`);
    }catch (rb$erro) {
    let rb$capturado = false;
      if (!rb$capturado && (true)) {
      rb$capturado = true;
        rbPuts(`Rescue dentro do método`);
      }
    if (!rb$capturado) throw rb$erro;
    }
    finally {
      rbPuts(`Ensure dentro do método`);
    }

    return null;
  }
  testar_excecao();
})();

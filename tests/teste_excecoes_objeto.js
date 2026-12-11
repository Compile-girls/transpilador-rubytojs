'use strict';
Object.assign(globalThis, require('../src/ruby_runtime.js'));

(async () => {
  try {
    rbRaise(new ArgumentError(`Erro de objeto`));
  }catch (rb$erro) {
  let rb$capturado = false;
    if (!rb$capturado && (rb$erro instanceof ArgumentError)) {
    rb$capturado = true;
    let e = rb$erro;
      rbPuts(rbChamar(e, 'message'));
    }
  if (!rb$capturado) throw rb$erro;
  }

})();

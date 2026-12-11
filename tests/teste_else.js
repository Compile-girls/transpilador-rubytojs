'use strict';
Object.assign(globalThis, require('../src/ruby_runtime.js'));

(async () => {
  try {
    {
    let rb$semErro = false;
    try {
      rbPuts(`Bloco begin executado`);
    rb$semErro = true;
    } catch (rb$erro) {
    let rb$capturado = false;
      if (!rb$capturado && (true)) {
      rb$capturado = true;
        rbPuts(`Rescue executado`);
      }
    if (!rb$capturado) throw rb$erro;
    }
    if (rb$semErro) {
      rbPuts(`Else executado`);
    }

    }
  } finally {
    rbPuts(`Ensure executado`);
  }
})();

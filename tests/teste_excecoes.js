'use strict';
Object.assign(globalThis, require('../src/ruby_runtime.js'));

(async () => {
  {
  let rb$semErro = false;
  try {
    rbRaise(ArgumentError, `Erro de argumento`);
  rb$semErro = true;
  } catch (rb$erro) {
  let rb$capturado = false;
    if (!rb$capturado && (rb$erro instanceof TypeError)) {
    rb$capturado = true;
      rbPuts(`Rescue TypeError`);
    }
    if (!rb$capturado && (rb$erro instanceof ArgumentError)) {
    rb$capturado = true;
      rbPuts(`Rescue ArgumentError`);
    }
    if (!rb$capturado && (true)) {
    rb$capturado = true;
      rbPuts(`Rescue geral`);
    }
  if (!rb$capturado) throw rb$erro;
  }

  }
  {
  let rb$semErro = false;
  try {
    rbRaise(`Erro simples`);
  rb$semErro = true;
  } catch (rb$erro) {
  let rb$capturado = false;
    if (!rb$capturado && (true)) {
    rb$capturado = true;
      rbPuts(`Rescue geral funcionando`);
    }
  if (!rb$capturado) throw rb$erro;
  }

  }
  {
  let rb$semErro = false;
  try {
    {
    let rb$semErro = false;
    try {
      rbRaise(`Erro relancado`);
    rb$semErro = true;
    } catch (rb$erro) {
    let rb$capturado = false;
      if (!rb$capturado && (true)) {
      rb$capturado = true;
        rbRaise();
      }
    if (!rb$capturado) throw rb$erro;
    }

    }
  rb$semErro = true;
  } catch (rb$erro) {
  let rb$capturado = false;
    if (!rb$capturado && (true)) {
    rb$capturado = true;
      rbPuts(`Relancamento funcionando`);
    }
  if (!rb$capturado) throw rb$erro;
  }

  }
  {
  let rb$semErro = false;
  try {
    if (rbVerdadeiro(true)) {
      rbRaise(`Erro condicional`);
    }
  rb$semErro = true;
  } catch (rb$erro) {
  let rb$capturado = false;
    if (!rb$capturado && (true)) {
    rb$capturado = true;
      rbPuts(`Raise condicional funcionando`);
    }
  if (!rb$capturado) throw rb$erro;
  }

  }
  rbPuts(rbConverterFloat(`3.5`));
  {
  let rb$semErro = false;
  try {
    try {
      {
      let rb$semErro = false;
      try {
        rbRaise(`Erro no ensure`);
      rb$semErro = true;
      } catch (rb$erro) { throw rb$erro; }

      }
    } finally {
      rbPuts(`Ensure executado com excecao`);
    }
  rb$semErro = true;
  } catch (rb$erro) {
  let rb$capturado = false;
    if (!rb$capturado && (true)) {
    rb$capturado = true;
      rbPuts(`Excecao propagada apos ensure`);
    }
  if (!rb$capturado) throw rb$erro;
  }

  }
})();

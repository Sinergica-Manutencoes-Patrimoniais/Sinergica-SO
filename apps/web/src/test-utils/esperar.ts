// E00-S38/E00-S39 — esperas determinísticas para teste de componente.
//
// `findBy*`/`waitFor` desistem após 1 s de RELÓGIO. Com a VM carregada (load 50+ em 16 núcleos) o
// worker do Vitest fica sem CPU e a cadeia de carga mockada (autorização → lista → detalhe) não
// termina nesse 1 s, embora nada esteja errado: o teste falha só por carga. Aumentar o prazo só
// empurra o problema. Aqui a espera é por ESTADO: o mesmo mecanismo do Testing Library (o
// `asyncWrapper` dele, que deixa o React renderizar sem `act` forçado), mas o limite é de VOLTAS do
// loop de eventos, não de tempo. O teto real continua sendo o timeout do teste no Vitest.
//
// Por que não `act()` a cada volta: o `act` esvazia de uma vez todo trabalho pendente do React, e o
// teste deixa de ver os estados intermediários que o `findBy` vê (achado na E00-S39).
import { getConfig } from "@testing-library/react";

// setTimeout real, guardado no carregamento: com vi.useFakeTimers() ativo, o global não avançaria e
// a espera ficaria parada até o timeout do teste.
const setTimeoutReal = globalThis.setTimeout;

// Uma cadeia de dados mockados resolve em dezenas de voltas; debounce/backoff de 300 ms do app, em
// algumas centenas. 2.000 dá folga e ainda falha com a mensagem da consulta, não com "timed out".
const VOLTAS = 2_000;

const volta = () => new Promise((resolve) => setTimeoutReal(resolve, 0));

/**
 * `waitFor` sem prazo de relógio: repete `afirmacao` (pode ser assíncrona) a cada volta do loop até
 * ela não lançar; devolve o resultado. Se nunca passar, lança o último erro dela (mensagem útil).
 */
export async function esperarSemErro<T>(
  afirmacao: () => T | Promise<T>,
  { voltas = VOLTAS } = {},
): Promise<T> {
  return getConfig().asyncWrapper(async () => {
    let ultimo: unknown;
    for (let i = 0; i < voltas; i++) {
      try {
        return await afirmacao();
      } catch (erro) {
        ultimo = erro;
      }
      await volta();
    }
    throw ultimo;
  });
}

/** Avança o loop de eventos até `condicao()` valer. */
export async function esperarAte(condicao: () => boolean, { voltas = VOLTAS } = {}): Promise<void> {
  await esperarSemErro(
    () => {
      if (!condicao())
        throw new Error(
          `esperarAte: condição não satisfeita em ${voltas} voltas do loop de eventos`,
        );
    },
    { voltas },
  );
}

/**
 * `findBy*` sem prazo de relógio: avança o loop até `consulta()` (um `queryBy*`) achar o elemento.
 * Como o findBy, erro da consulta (ex.: "Found multiple elements" num render intermediário) conta
 * como "ainda não"; se nunca achar, lança o último erro (ou "não encontrado").
 */
export async function esperarElemento<T>(
  consulta: () => T | null,
  { voltas = VOLTAS } = {},
): Promise<T> {
  return esperarSemErro(
    () => {
      const achado = consulta();
      if (achado === null) throw new Error("esperarElemento: a consulta não encontrou o elemento");
      return achado;
    },
    { voltas },
  );
}

// E00-S38 — esperas determinísticas para teste de componente.
//
// `findBy*`/`waitFor` desistem após 1 s de RELÓGIO. Com a VM carregada (load 50+ em 16 núcleos) o
// worker do Vitest fica sem CPU e a cadeia de carga mockada (autorização → lista → detalhe) não
// termina nesse 1 s, embora nada esteja errado: o teste falha só por carga. Aumentar o prazo só
// empurra o problema. Aqui a espera é por ESTADO: avança o loop de eventos (dentro de `act`, para o
// React aplicar efeitos e re-renderizar) até a condição valer. O limite é de voltas do loop, não de
// tempo; o teto real continua sendo o timeout do teste no Vitest.
//
// Use a condição exata que o teste vai afirmar (o elemento, a chamada ao mock). "Nenhuma query
// buscando" NÃO serve: há telas que encadeiam trabalho assíncrono fora do TanStack Query.
import { act } from "@testing-library/react";

const volta = () =>
  act(async () => {
    await new Promise((resolve) => setTimeout(resolve, 0));
  });

/** Avança o loop de eventos até `condicao()` valer. */
export async function esperarAte(condicao: () => boolean, { voltas = 5_000 } = {}): Promise<void> {
  for (let i = 0; i < voltas; i++) {
    if (condicao()) return;
    await volta();
  }
  throw new Error(`condição não satisfeita em ${voltas} voltas do loop de eventos`);
}

/** `findBy*` sem prazo de relógio: avança o loop até `consulta()` (um `queryBy*`) achar o elemento. */
export async function esperarElemento<T>(
  consulta: () => T | null,
  { voltas = 5_000 } = {},
): Promise<T> {
  let achado: T | null = null;
  await esperarAte(
    () => {
      achado = consulta();
      return achado !== null;
    },
    { voltas },
  );
  return achado as T;
}

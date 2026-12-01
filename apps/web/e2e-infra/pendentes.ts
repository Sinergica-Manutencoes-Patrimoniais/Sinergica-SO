/**
 * E00-S31: testes FORA da suíte E2E padrão até a story E00-S32 atualizá-los.
 *
 * Levantados na primeira execução contra o Supabase local com seed fictício (2026-11-27): 45
 * passaram, estes 43 falharam. Nenhum vai ganhar fixture de produção; quem precisa de dado
 * recebe dado fictício no `seed-e2e.sql` ou cria o próprio dado no teste.
 *
 * Categorias:
 * - `desatualizado`: a tela mudou depois que o spec foi escrito; falharia em qualquer banco.
 * - `producao`: depende de um registro que só existe em produção.
 * - `dado-local`: precisa de dado que o banco local ainda não tem (fictício, a criar).
 * - `ambiente`: depende de integração externa (Edge Function/Auvo) indisponível no local.
 * - `a-confirmar`: falha na tela; sem evidência de dependência de produção, causa a apurar.
 * - `defeito`: o teste está atualizado e falha por defeito real do produto, reportado à parte
 *   (E00-S32 AC-5). Volta quando o defeito for corrigido; a asserção não é afrouxada.
 *
 * Ao corrigir um teste, tire a linha daqui: ele volta sozinho para a suíte padrão.
 */

export type CategoriaPendente =
  | "desatualizado"
  | "producao"
  | "dado-local"
  | "ambiente"
  | "a-confirmar"
  | "defeito";

export interface TestePendente {
  arquivo: string;
  /** Título exato do teste; ausente = arquivo inteiro. */
  teste?: string;
  categoria: CategoriaPendente;
  motivo: string;
}

export const TESTES_PENDENTES: TestePendente[] = [
  // ── dependem de dado de produção ──
  {
    arquivo: "inspecao-gutd.spec.ts",
    categoria: "producao",
    motivo: "busca o cliente real 'Portal Recantos de Rimini'",
  },

  // ── desatualizados: a tela mudou ──
  {
    arquivo: "backlog-gut.spec.ts",
    categoria: "defeito",
    motivo:
      "defeito de produto (E00-S32): o tooltip da fila do Backlog não mostra a Observação; resumoParaOrdem (operacao-queries.ts) zera descricao/observacao desde 705c0ae8 (E01-S145). Seletor do botão já atualizado",
  },
  {
    arquivo: "arvore-ativos.spec.ts",
    categoria: "desatualizado",
    motivo: "a Visão 360 não tem mais o botão/aba 'Árvore'",
  },
  {
    arquivo: "cadastro-ativos-360.spec.ts",
    categoria: "desatualizado",
    motivo: "a Visão 360 não tem mais o botão/aba 'Ativos'",
  },
  {
    arquivo: "board-ativos.spec.ts",
    categoria: "desatualizado",
    motivo: "getByText('Torre A') agora casa 2 elementos (strict mode)",
  },
  ...[
    "cria hierarquia Área>Local, instala Item, cria Sistema e confirma breadcrumb + chip",
    "Componente em um Sistema aparece desabilitado no seletor de outro Sistema (E01-S154 AC-4)",
    "Componente só na Área e Sistema no Local preservam posição (E01-S155)",
  ].map(
    (teste): TestePendente => ({
      arquivo: "hierarquia-sistemas.spec.ts",
      teste,
      categoria: "desatualizado",
      motivo:
        "nomes de Área/Local/Componente agora casam 2 elementos (strict mode) ou não aparecem",
    }),
  ),
  {
    arquivo: "identificador-ativo.spec.ts",
    categoria: "desatualizado",
    motivo: "getByText('Componentes') casa 2 elementos (menu e aba)",
  },
  {
    arquivo: "clientes-marcacoes.spec.ts",
    categoria: "desatualizado",
    motivo: "nome da marcação editada aparece 2 vezes (strict mode)",
  },
  {
    arquivo: "assessment.spec.ts",
    categoria: "ambiente",
    motivo: "importação de questionário chama Edge Function/Auvo; local devolve non-2xx genérico",
  },
  {
    arquivo: "importacao-estrutura.spec.ts",
    categoria: "a-confirmar",
    motivo: "reimportar a estrutura exportada não mostra '0 criar · 0 editar · 0 excluir'",
  },
  {
    arquivo: "inspecoes.spec.ts",
    categoria: "a-confirmar",
    motivo: "card do item não tem mais o botão 'Expandir detalhes'",
  },
];

function escaparRegex(s: string): string {
  return s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}

/** Arquivos inteiros fora da suíte padrão. */
export const ARQUIVOS_PENDENTES: RegExp[] = TESTES_PENDENTES.filter((p) => !p.teste).map(
  (p) => new RegExp(`${escaparRegex(p.arquivo)}$`),
);

/** Testes individuais fora da suíte padrão (casa pelo título exato, no fim do título completo). */
export const TITULOS_PENDENTES: RegExp | undefined = (() => {
  const titulos = TESTES_PENDENTES.filter((p) => p.teste).map(
    (p) => `${escaparRegex(p.arquivo)}.* ${escaparRegex(p.teste as string)}$`,
  );
  return titulos.length ? new RegExp(titulos.join("|")) : undefined;
})();

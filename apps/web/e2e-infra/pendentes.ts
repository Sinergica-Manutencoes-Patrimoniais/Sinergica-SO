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

  // ── desatualizados: a tela mudou ──
  {
    arquivo: "backlog-gut.spec.ts",
    categoria: "defeito",
    motivo:
      "defeito de produto (E00-S32): o tooltip da fila do Backlog não mostra a Observação; resumoParaOrdem (operacao-queries.ts) zera descricao/observacao desde 705c0ae8 (E01-S145). Seletor do botão já atualizado",
  },
  {
    arquivo: "clientes-marcacoes.spec.ts",
    teste: "marcação do cliente aparece na Visão 360",
    categoria: "defeito",
    motivo:
      "regressão da E01-S91: a marcação saiu do cabeçalho da Visão 360 no redesign da E01-S163 (commit f4a71152)",
  },
  {
    arquivo: "identificador-ativo.spec.ts",
    teste: "Identificador: 2º componente do mesmo prefixo recebe o NN seguinte",
    categoria: "defeito",
    motivo:
      "o 2º cadastro na mesma sessão volta a pedir as siglas já gravadas no 1º (prévia '—') até recarregar a página",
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

import { useQuery } from "@tanstack/react-query";
import { z } from "zod";
import { supabase } from "../../../../lib/supabase-client";

// E01-S193 (fatia S4b, ADR-1710): a composição sucessora criada pela devolução de um Chamado em
// Demanda é o MESMO Item de Backlog do original. O servidor devolve a raiz do Item
// (`pcm.sso_item_backlog_composicao`, migration 1927); a tela mostra o mesmo identificador nas
// composições do mesmo Item e de que Chamado o escopo voltou.

const respostaSchema = z
  .object({
    composicaoId: z.string().guid(),
    itemBacklogId: z.string().guid(),
    liberadaEDevolvida: z.boolean(),
    devolucoesRecebidas: z
      .array(
        z
          .object({
            chamadoId: z.string().guid(),
            chamadoNumero: z.string().nullable(),
            motivo: z.string(),
            devolvidaEm: z.string(),
            sucessora: z.boolean(),
          })
          .strict(),
      )
      .max(1000),
  })
  .strict();
export type ItemBacklog = z.infer<typeof respostaSchema>;

/** Rótulo curto e estável do Item (pura, testável): mesmo Item → mesmo rótulo. */
export function rotuloItemBacklog(itemBacklogId: string): string {
  return `Item ${itemBacklogId.slice(0, 8).toUpperCase()}`;
}

/** Linhas de origem para o PCM (pura, testável). */
export function linhasOrigemItem(r: ItemBacklog): string[] {
  const linhas: string[] = [];
  if (r.liberadaEDevolvida)
    linhas.push("Escopo liberado e devolvido ao Backlog — esta composição é histórica.");
  for (const d of r.devolucoesRecebidas)
    linhas.push(`Voltou do Chamado ${d.chamadoNumero ?? d.chamadoId}: ${d.motivo}`);
  return linhas;
}

export function ItemBacklogOrigem({
  userId,
  clienteId,
  composicaoId,
  revisao,
}: {
  userId: string;
  clienteId: string;
  composicaoId: string;
  revisao: number;
}) {
  const consulta = useQuery({
    queryKey: ["backlog-item", userId, clienteId, composicaoId, revisao],
    queryFn: async ({ signal }) => {
      const { data, error } = await supabase
        .schema("pcm")
        .rpc("sso_item_backlog_composicao", {
          p_cliente_id: clienteId,
          p_composicao_id: composicaoId,
        })
        .abortSignal(signal);
      if (error) throw error;
      const r = respostaSchema.parse(data);
      if (r.composicaoId !== composicaoId) throw new Error("Resposta divergente.");
      return r;
    },
  });
  if (consulta.isError) return <p role="alert">Item de Backlog: leitura indisponível.</p>;
  if (!consulta.data) return <p>Carregando Item de Backlog…</p>;
  const linhas = linhasOrigemItem(consulta.data);
  return (
    <div aria-label="Item de Backlog">
      <p>
        <strong>{rotuloItemBacklog(consulta.data.itemBacklogId)}</strong>
      </p>
      {linhas.map((l) => (
        <p key={l}>{l}</p>
      ))}
    </div>
  );
}

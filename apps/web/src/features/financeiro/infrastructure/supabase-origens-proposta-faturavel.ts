import { z } from "zod";
import { supabase } from "../../../lib/supabase-client";

import type {
  OrigemPropostaFaturavel,
  TipoOrigemProposta,
} from "../application/origens-proposta-faturavel-queries";

const origem = z.object({
  id: z.string().guid(),
  os_id: z.string().guid(),
  os_numero: z.string(),
  versao: z.number().int().positive(),
  publicada_em: z.iso.datetime({ offset: true }),
  valor_centavos: z.string().regex(/^\d+$/).nullable(),
  linhas: z
    .array(
      z.object({
        id: z.string().guid(),
        descricao: z.string(),
        quantidade: z.number().int().positive(),
      }),
    )
    .max(100),
});

export async function listarOrigensPropostaFaturavel(
  usuario: string,
  cliente: string,
  tipo: TipoOrigemProposta,
  busca: string,
  apos: string | null,
  signal: AbortSignal,
): Promise<OrigemPropostaFaturavel[]> {
  const antes = await supabase.auth.getUser();
  if (antes.error || antes.data.user?.id !== usuario || signal.aborted) {
    throw new Error("Sessão alterada.");
  }
  const { data, error } = await supabase
    .schema("financeiro")
    .rpc("sso_listar_origens_proposta_faturavel", {
      p_cliente_id: cliente,
      p_tipo: tipo,
      p_busca: busca,
      p_apos: apos,
    })
    .abortSignal(signal);
  if (error) throw error;
  const pagina = z.array(origem).max(20).parse(data);
  const depois = await supabase.auth.getUser();
  if (depois.error || depois.data.user?.id !== usuario || signal.aborted) {
    throw new Error("Sessão alterada.");
  }
  let anterior = apos ?? "";
  for (const item of pagina) {
    if (item.id <= anterior) throw new Error("Página de propostas divergente.");
    anterior = item.id;
  }
  return pagina;
}

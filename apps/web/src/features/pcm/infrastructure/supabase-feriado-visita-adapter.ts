import { z } from "zod";
import { supabase } from "../../../lib/supabase-client";

const fotografia = z.object({
  clienteId: z.string(),
  contratoId: z.string().nullable(),
  inicio: z.string(),
  fim: z.string(),
  total: z.number().int().min(0).max(2),
  itens: z.array(z.object({ ativo: z.boolean() })).max(2),
});

export async function temFeriadoDeclarado(
  usuario: string,
  clienteId: string,
  contratoId: string | null,
  data: string,
  signal: AbortSignal,
): Promise<boolean> {
  // A chave (Cliente, contrato, data) é única. A consulta pode trazer o feriado geral e o do contrato.
  const { data: itens, error } = await supabase
    .schema("pcm")
    .rpc("sso_fotografia_feriados", {
      p_ator_id: usuario,
      p_cliente_id: clienteId,
      p_contrato_id: contratoId,
      p_inicio: data,
      p_fim: data,
      p_apos: null,
      p_limite: 2,
    })
    .abortSignal(signal);
  if (error) throw error;
  const resultado = fotografia.parse(itens);
  if (
    resultado.clienteId !== clienteId ||
    resultado.contratoId !== contratoId ||
    resultado.inicio !== data ||
    resultado.fim !== data ||
    resultado.total !== resultado.itens.length
  ) {
    throw new Error("Consulta de feriado divergente.");
  }
  return resultado.itens.some((feriado) => feriado.ativo);
}

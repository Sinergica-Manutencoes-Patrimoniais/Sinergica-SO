import { useQuery } from "@tanstack/react-query";
import { z } from "zod";
import { supabase } from "../../../../lib/supabase-client";

// E01-S193: a lista de Pendências mostrava a chave da pergunta ("p1"). O texto do questionário
// congelado vem de `pcm.sso_textos_perguntas_pendencias` (migration 1926), em lote.

const linhaSchema = z
  .object({ pendencia_id: z.string().guid(), texto: z.string().nullable() })
  .strict();

/** Rótulo da Pendência: o texto do questionário quando inequívoco; senão a chave, como antes. */
export function rotuloPergunta(chave: string, texto: string | null | undefined): string {
  const limpo = texto?.trim();
  return limpo ? limpo : `Pergunta ${chave}`;
}

export function useTextosPerguntas(userId: string, clienteId: string, ids: readonly string[]) {
  const chave = [...new Set(ids.map((id) => id.toLowerCase()))].sort().slice(0, 100);
  return useQuery({
    queryKey: ["pendencias-tecnicas", userId, clienteId, "textos-perguntas", chave],
    enabled: chave.length > 0,
    gcTime: 0,
    queryFn: async ({ signal }) => {
      const { data, error } = await supabase
        .schema("pcm")
        .rpc("sso_textos_perguntas_pendencias", { p_cliente_id: clienteId, p_pendencias: chave })
        .abortSignal(signal);
      if (error) throw error;
      const linhas = z.array(linhaSchema).max(100).parse(data);
      return new Map(linhas.map((l) => [l.pendencia_id.toLowerCase(), l.texto]));
    },
  });
}

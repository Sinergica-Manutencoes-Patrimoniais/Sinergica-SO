import { supabase } from "../../../lib/supabase-client";

export async function lerNomesAlvosBacklog(
  clienteId: string,
  alvos: { id: string; tipo: string }[],
  signal: AbortSignal,
) {
  const nomes = new Map<string, string>();
  const registros = [
    { tipo: "sistema", tabela: "sistemas", colunaCliente: "cliente_id" },
    { tipo: "grupo", tabela: "grupos_quantitativos", colunaCliente: "cliente_id" },
    { tipo: "componente", tabela: "equipamentos", colunaCliente: "client_id" },
  ] as const;
  await Promise.all(
    registros.map(async ({ tipo, tabela, colunaCliente }) => {
      const ids = [...new Set(alvos.filter((alvo) => alvo.tipo === tipo).map((alvo) => alvo.id))];
      for (let i = 0; i < ids.length; i += 50) {
        const { data, error } = await supabase
          .schema("pcm")
          .from(tabela)
          .select("id,nome")
          .eq(colunaCliente, clienteId)
          .in("id", ids.slice(i, i + 50))
          .abortSignal(signal);
        if (error) break;
        for (const linha of data ?? []) {
          if (typeof linha.id === "string" && typeof linha.nome === "string")
            nomes.set(`${tipo}:${linha.id}`, linha.nome);
        }
      }
    }),
  );
  return nomes;
}

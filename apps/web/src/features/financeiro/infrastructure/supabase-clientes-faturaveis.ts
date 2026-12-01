import { z } from "zod";
import { supabase } from "../../../lib/supabase-client";

const clienteSchema = z.object({ id: z.string().guid(), nome: z.string() }).strict();

async function conferirSessao(usuario: string, signal: AbortSignal) {
  const sessao = await supabase.auth.getSession();
  if (sessao.error || sessao.data.session?.user.id !== usuario || signal.aborted) {
    throw new Error("Sessão alterada.");
  }
}

export async function listarClientesFaturaveis(
  usuario: string,
  apos: string | null,
  limite: number,
  signal: AbortSignal,
) {
  await conferirSessao(usuario, signal);
  const { data, error } = await supabase
    .schema("financeiro")
    .rpc("sso_listar_clientes_faturaveis", { p_apos: apos, p_limite: limite })
    .abortSignal(signal);
  if (error) throw error;
  await conferirSessao(usuario, signal);
  return z.array(clienteSchema).max(limite).parse(data);
}

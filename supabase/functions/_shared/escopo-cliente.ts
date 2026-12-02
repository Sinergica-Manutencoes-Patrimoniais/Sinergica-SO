// _shared/escopo-cliente.ts — E00-S46 F6 (ADR-1713): escopo por Cliente nas Edge Functions que agem em
// nome do usuário com service_role (contornando o RLS).
//
// Regra: o usuário vem SEMPRE do requireAuth (nunca do corpo) e o Cliente é resolvido no banco a partir
// do registro (config.sso_registro_no_escopo_do_usuario), nunca de um cliente_id vindo do corpo.
//
// Com o gate desligado a função do banco devolve true para tudo: a Edge Function segue exatamente como
// antes. Com o gate ligado, registro inexistente e de outro Cliente dão o mesmo erro (sem oráculo).
import { HttpError } from "./auth.ts";

export type TipoRegistroEscopo =
  | "cliente"
  | "os"
  | "lancamento"
  | "ocorrencia_preventiva"
  | "avaliacao_preventiva"
  | "pmoc_record"
  | "global";

type ResultadoRpc = { data: unknown; error: { code?: string; message?: string } | null };
export type ClienteEscopo = {
  schema(nome: string): { rpc(funcao: string, args: Record<string, unknown>): PromiseLike<ResultadoRpc> };
};

// Janela de publicação: as Edge Functions sobem depois das migrations, mas se a função do banco ainda
// não existir (migration 1942 não aplicada) nada pode mudar — e o gate não existe ligado sem ela.
const FUNCAO_AUSENTE = new Set(["PGRST202", "42883"]);

export async function exigirEscopoCliente(
  db: ClienteEscopo,
  usuarioId: string,
  tipo: TipoRegistroEscopo,
  id: string | null,
): Promise<void> {
  const { data, error } = await db.schema("config").rpc("sso_registro_no_escopo_do_usuario", {
    p_usuario_id: usuarioId,
    p_tipo: tipo,
    p_id: id,
  });
  if (error) {
    if (error.code && FUNCAO_AUSENTE.has(error.code)) return;
    throw new HttpError(503, "Verificação de acesso indisponível");
  }
  // Registro de outro Cliente e registro inexistente dão o MESMO erro (BAIXO-3 da revisão do #215):
  // com o gate ligado, o banco responde false para os dois.
  if (data !== true) throw new HttpError(404, "nao_encontrado_ou_sem_acesso");
}

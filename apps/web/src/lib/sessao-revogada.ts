// E00-S27 — sessão revogada no servidor (ADR-1706).
// O banco recusa todo request de usuário desativado com HTTP 401 e `code = "sessao_revogada"`
// (`public.sso_verificar_sessao`, pre-request do PostgREST). Este fetch embrulha o do client
// Supabase e avisa quem estiver ouvindo, para a UI encerrar a sessão local na mesma hora — a
// regra é "próxima ação", não push em tempo real.

export const CODIGO_SESSAO_REVOGADA = "sessao_revogada";

type Ouvinte = () => void;
const ouvintes = new Set<Ouvinte>();

/** Registra quem reage à revogação. Retorna o unsubscribe. */
export function aoSessaoRevogada(ouvinte: Ouvinte): () => void {
  ouvintes.add(ouvinte);
  return () => ouvintes.delete(ouvinte);
}

function avisarRevogacao() {
  for (const ouvinte of [...ouvintes]) ouvinte();
}

async function respostaIndicaRevogacao(resposta: Response): Promise<boolean> {
  if (resposta.status !== 401) return false;
  try {
    const corpo = (await resposta.clone().json()) as { code?: unknown } | null;
    return corpo?.code === CODIGO_SESSAO_REVOGADA;
  } catch {
    return false;
  }
}

export function criarFetchComRevogacao(
  base: typeof fetch = (...args) => fetch(...args),
): typeof fetch {
  return async (...args) => {
    const resposta = await base(...args);
    if (await respostaIndicaRevogacao(resposta)) avisarRevogacao();
    return resposta;
  };
}

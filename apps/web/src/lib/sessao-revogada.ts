// E00-S27 — sessão revogada no servidor (ADR-1707). E00-S47 (ADR-1720): também sessão encerrada.
// O banco recusa com HTTP 401 e `code = "sessao_revogada"` (`public.sso_verificar_sessao`,
// pre-request do PostgREST) todo request de usuário desativado, de sessão apagada por "Sair"
// (inclusive em outro dispositivo: o signOut do supabase-js é global) ou vencida. Este fetch
// embrulha o do client Supabase e avisa quem estiver ouvindo, para a UI encerrar a sessão local —
// a regra é "próxima ação", não push em tempo real.
//
// E00-S47 (revisão independente): o aviso leva a IDENTIDADE da credencial que recebeu o 401
// (sub + session_id do Bearer enviado). Uma resposta atrasada da conta A não pode derrubar a
// conta B que entrou na mesma aba depois. Não há repetição automática de pedido.

export const CODIGO_SESSAO_REVOGADA = "sessao_revogada";

export const MENSAGEM_SESSAO_REVOGADA =
  "Sua sessão foi encerrada (saída em outro dispositivo ou acesso revogado). Entre novamente.";

/** Erro do PostgREST/supabase-js que indica sessão revogada (código vem no corpo do 401). */
export function erroIndicaRevogacao(erro: unknown): boolean {
  return (
    typeof erro === "object" &&
    erro !== null &&
    (erro as { code?: unknown }).code === CODIGO_SESSAO_REVOGADA
  );
}

/** Identidade da credencial que recebeu o 401. Nulo quando o pedido não levava token de usuário. */
export interface CredencialRevogada {
  userId: string;
  sessionId: string | null;
  /** O Bearer que recebeu o 401 — para encerrar no servidor SÓ essa sessão. */
  token?: string;
}

/** Lê `sub` e `session_id` de um JWT sem verificar a assinatura (só para COMPARAR identidade). */
export function identidadeDoToken(token: string | null | undefined): CredencialRevogada | null {
  const payload = token?.split(".")[1];
  if (!payload) return null;
  try {
    const base64 = payload.replace(/-/g, "+").replace(/_/g, "/");
    const json = JSON.parse(atob(base64.padEnd(Math.ceil(base64.length / 4) * 4, "="))) as {
      sub?: unknown;
      session_id?: unknown;
    };
    if (typeof json.sub !== "string" || !json.sub) return null;
    return {
      userId: json.sub,
      sessionId: typeof json.session_id === "string" ? json.session_id : null,
    };
  } catch {
    return null;
  }
}

/** A credencial revogada é a mesma da sessão atual? Sem identidade conhecida, não derruba. */
export function mesmaCredencial(
  revogada: CredencialRevogada | null,
  atual: CredencialRevogada | null,
): boolean {
  if (!revogada || !atual) return false;
  return revogada.userId === atual.userId && revogada.sessionId === atual.sessionId;
}

type Ouvinte = (credencial: CredencialRevogada | null) => void;
const ouvintes = new Set<Ouvinte>();

/** Registra quem reage à revogação. Retorna o unsubscribe. */
export function aoSessaoRevogada(ouvinte: Ouvinte): () => void {
  ouvintes.add(ouvinte);
  return () => ouvintes.delete(ouvinte);
}

function avisarRevogacao(credencial: CredencialRevogada | null) {
  for (const ouvinte of [...ouvintes]) ouvinte(credencial);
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

function bearerDoPedido(entrada: RequestInfo | URL, init?: RequestInit): string | null {
  const headers = new Headers(
    init?.headers ?? (entrada instanceof Request ? entrada.headers : undefined),
  );
  return headers.get("Authorization")?.replace(/^Bearer\s+/i, "") ?? null;
}

export function criarFetchComRevogacao(
  base: typeof fetch = (...args) => fetch(...args),
): typeof fetch {
  return async (entrada, init) => {
    // A identidade é lida ANTES de enviar: é a do token que o servidor recusou.
    const bearer = bearerDoPedido(entrada, init);
    const identidade = identidadeDoToken(bearer);
    const credencial = identidade && bearer ? { ...identidade, token: bearer } : null;
    const resposta = await base(entrada, init);
    if (await respostaIndicaRevogacao(resposta)) avisarRevogacao(credencial);
    return resposta;
  };
}

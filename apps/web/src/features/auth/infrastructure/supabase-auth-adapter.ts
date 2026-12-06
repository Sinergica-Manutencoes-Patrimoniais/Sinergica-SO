// Implementa AuthGateway usando @supabase/supabase-js (único ponto da feature auth que conhece
// o SDK do Supabase — ver docs/ARCHITECTURE.md, regra de dependência da camada infrastructure/).
import {
  type CredencialRevogada,
  MENSAGEM_SESSAO_REVOGADA,
  erroIndicaRevogacao,
  identidadeDoToken,
  mesmaCredencial,
} from "../../../lib/sessao-revogada";
import { CHAVE_SESSAO, supabase } from "../../../lib/supabase-client";
import type { AuthGateway, PerfilUsuario, SessaoBasica } from "../application/auth-gateway";
import { serializarAutenticacao } from "./serializar-autenticacao";

const operacoes = serializarAutenticacao(supabase.auth);

function paraSessao(user: { id: string; email?: string | null }): SessaoBasica {
  return { userId: user.id, email: user.email ?? "" };
}

export const supabaseAuthAdapter: AuthGateway = {
  async signInWithPassword(email, senha) {
    const { data, error } = await operacoes.signInWithPassword({ email, password: senha });
    if (error || !data.session) {
      throw error ?? new Error("Falha ao autenticar");
    }
    return paraSessao(data.session.user);
  },

  async signOut(usuarioEsperado) {
    await operacoes.signOut(usuarioEsperado);
  },

  async getSession() {
    const { data } = await supabase.auth.getSession();
    return data.session ? paraSessao(data.session.user) : null;
  },

  async getPerfil(userId): Promise<PerfilUsuario | null> {
    const { data, error } = await supabase
      .schema("config")
      .from("usuarios")
      .select("papel, nome")
      .eq("user_id", userId)
      .maybeSingle();

    // E00-S27: usuário desativado consegue autenticar no Auth, mas o banco recusa o perfil.
    if (error && erroIndicaRevogacao(error)) throw new Error(MENSAGEM_SESSAO_REVOGADA);
    if (error) throw new Error("Não foi possível consultar o perfil. Tente novamente.");
    if (!data) return null;
    return { papel: data.papel, nome: data.nome };
  },

  onAuthStateChange(callback) {
    const { data } = supabase.auth.onAuthStateChange((_event, session) => {
      callback(session ? paraSessao(session.user) : null);
    });
    return () => data.subscription.unsubscribe();
  },
};

/** Quem está no armazenamento local: ninguém, a credencial esperada, ou outra. */
export type SituacaoSessaoLocal = "removida" | "sem-sessao" | "outra";

function identidadeArmazenada(bruto: string | null): CredencialRevogada | null {
  const sessao = bruto ? (JSON.parse(bruto) as { access_token?: unknown }) : null;
  return identidadeDoToken(typeof sessao?.access_token === "string" ? sessao.access_token : null);
}

/**
 * E00-S47: remove a sessão do armazenamento local SÓ se ela ainda for da credencial dada. Leitura
 * e remoção no mesmo trecho síncrono: nenhuma outra operação desta aba (nem o supabase-js, que lê
 * a sessão do armazenamento a cada uso) entra no meio. A remoção dispara o evento `storage` nas
 * outras abas da mesma origem (ver `aoSessaoRemovidaEmOutraAba`).
 */
export function removerSessaoLocalSeFor(
  credencial: CredencialRevogada,
  armazenamento: Pick<Storage, "getItem" | "removeItem"> = globalThis.localStorage,
  chave: string = CHAVE_SESSAO,
): SituacaoSessaoLocal {
  let atual: CredencialRevogada | null;
  let bruto: string | null;
  try {
    bruto = armazenamento.getItem(chave);
    atual = identidadeArmazenada(bruto);
  } catch {
    return "outra";
  }
  if (!bruto) return "sem-sessao";
  if (!mesmaCredencial(credencial, atual)) return "outra";
  armazenamento.removeItem(chave);
  return "removida";
}

/**
 * E00-S27/E00-S47: encerra a sessão revogada, presa à credencial que recebeu o 401 do começo ao
 * fim. Na fila de login/logout da aba: (1) remove a sessão local só se ainda for essa credencial;
 * (2) encerra no servidor SÓ a sessão desse token (`/logout?scope=local` com o próprio token).
 * Devolve true quando a tela deve sair: removeu a sessão desta credencial, ou não há mais sessão
 * local (outra aba já removeu a mesma sessão). Devolve false — e não mexe em nada — se a sessão
 * aberta já é outra (resposta atrasada de outra conta/sessão).
 */
export async function encerrarSessaoRevogada(
  credencial: CredencialRevogada | null,
): Promise<boolean> {
  if (!credencial) return false;
  return operacoes.exclusivo(async () => {
    if (removerSessaoLocalSeFor(credencial) === "outra") return false;
    if (credencial.token) {
      // Sessão já apagada no servidor devolve erro: ignorado, o objetivo é ela não existir.
      try {
        await supabase.auth.admin.signOut(credencial.token, "local");
      } catch {
        // idem: falha de rede não impede a saída local
      }
    }
    return true;
  });
}

/**
 * E00-S47: outra aba da mesma origem removeu a sessão compartilhada (encerramento reativo, ou
 * qualquer remoção da chave). O navegador entrega o evento `storage` só às OUTRAS abas; avisa com
 * a identidade da sessão que saiu (lida do valor antigo), SÓ se ela ainda for a sessão atual
 * (mesmo `session_id`) ou se não houver mais sessão: evento atrasado da sessão anterior não derruba
 * a nova. Troca/renovação de token (valor novo presente) não avisa: o supabase-js já trata.
 * Retorna o unsubscribe.
 */
export function aoSessaoRemovidaEmOutraAba(
  ouvinte: (credencial: CredencialRevogada | null) => void,
  alvo: Pick<Window, "addEventListener" | "removeEventListener"> = globalThis.window,
  chave: string = CHAVE_SESSAO,
  armazenamento: Pick<Storage, "getItem"> = globalThis.localStorage,
): () => void {
  const tratar = (evento: Event) => {
    const e = evento as StorageEvent;
    if (e.key !== chave || e.newValue !== null) return;
    let credencial: CredencialRevogada | null = null;
    try {
      credencial = identidadeArmazenada(e.oldValue);
    } catch {
      credencial = null;
    }
    // O evento pode chegar atrasado, depois de um login novo (até da MESMA conta) ter gravado outra
    // sessão. Só derruba se a sessão removida for a sessão atual — mesmo usuário E mesmo
    // session_id — ou se não houver mais sessão nenhuma no armazenamento.
    let atual: CredencialRevogada | null = null;
    let haSessao = false;
    try {
      const bruto = armazenamento.getItem(chave);
      haSessao = bruto !== null;
      atual = identidadeArmazenada(bruto);
    } catch {
      return;
    }
    if (haSessao && !mesmaCredencial(credencial, atual)) return;
    ouvinte(credencial);
  };
  alvo.addEventListener("storage", tratar);
  return () => alvo.removeEventListener("storage", tratar);
}

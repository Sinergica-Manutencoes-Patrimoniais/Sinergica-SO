// Implementa AuthGateway usando @supabase/supabase-js (único ponto da feature auth que conhece
// o SDK do Supabase — ver docs/ARCHITECTURE.md, regra de dependência da camada infrastructure/).
import { MENSAGEM_SESSAO_REVOGADA, erroIndicaRevogacao } from "../../../lib/sessao-revogada";
import { supabase } from "../../../lib/supabase-client";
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

/**
 * E00-S27: encerra no servidor todas as sessões do usuário revogado — inclusive a recém-criada
 * por um login de usuário desativado, que a desativação não tinha como apagar. Se o servidor
 * recusar (sessão já apagada), limpa ao menos o armazenamento local.
 */
export async function encerrarSessaoRevogada(): Promise<void> {
  try {
    const { error } = await supabase.auth.signOut({ scope: "global" });
    if (!error) return;
  } catch {
    // cai no encerramento local abaixo
  }
  await supabase.auth.signOut({ scope: "local" });
}

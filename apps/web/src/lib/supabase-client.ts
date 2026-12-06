// Client único do @supabase/supabase-js — compartilhado por toda a app.
// Não crie outra instância de createClient(): toda feature que precisar de auth ou dados
// reusa este client (ver docs/ARCHITECTURE.md — lib/ é para helpers genéricos cross-feature).
import { createClient } from "@supabase/supabase-js";
import { carregarEnv } from "../config/env";
import { criarFetchComRevogacao } from "./sessao-revogada";

const env = carregarEnv(import.meta.env as unknown as Record<string, string | undefined>);

export const supabaseUrl = env.VITE_SUPABASE_URL;
// E00-S27: o fetch embrulhado detecta `sessao_revogada` em qualquer request (tabela, RPC, Edge).
// E00-S47: chave EXPLÍCITA da sessão no armazenamento local, igual ao padrão do supabase-js
// (`sb-<host>-auth-token`, então ninguém perde a sessão). O encerramento reativo compara e remove
// por esta chave, preso à credencial que recebeu o 401.
export const CHAVE_SESSAO = `sb-${new URL(env.VITE_SUPABASE_URL).hostname.split(".")[0]}-auth-token`;
export const supabase = createClient(env.VITE_SUPABASE_URL, env.VITE_SUPABASE_ANON_KEY, {
  global: { fetch: criarFetchComRevogacao() },
  auth: { storageKey: CHAVE_SESSAO },
});

// _shared/integracao-url.ts — E00-S40 (ADR-1711). Único ponto que decide a URL base das
// integrações externas (Auvo, Mercado Pago, Resend, OpenRouter, Meta/Graph).
//
// • Produção (SUPABASE_URL remoto): sempre a URL real. INTEGRACOES_STUB_URL é IGNORADA (log de erro).
// • Supabase local + INTEGRACOES_STUB_URL local: `<stub>/<integração><caminho da API real>` (scripts/sl/stub-integracoes.mjs).
// • Supabase local sem stub: RECUSA antes do fetch, salvo INTEGRACOES_REAIS_LOCAL=1 — dado
//   fictício não sai da máquina por omissão.
// • Sem SUPABASE_URL (teste unitário com fetch mockado): URL real, como antes.
// O ambiente é lido a cada chamada (não no import), para teste e runtime verem o valor atual.

export type Integracao = "auvo" | "mercadopago" | "resend" | "openrouter" | "meta";

export const URL_REAL: Record<Integracao, string> = {
  auvo: "https://api.auvo.com.br/v2",
  mercadopago: "https://api.mercadopago.com",
  resend: "https://api.resend.com",
  openrouter: "https://openrouter.ai/api/v1",
  meta: "https://graph.facebook.com",
};

const HOSTS_LOCAIS = new Set(["127.0.0.1", "localhost", "::1", "[::1]", "kong", "host.docker.internal"]);

export class IntegracaoExternaBloqueada extends Error {
  constructor(integracao: Integracao) {
    super(
      `integração ${integracao} bloqueada: Supabase local sem INTEGRACOES_STUB_URL ` +
        "(suba scripts/sl/stub-integracoes.mjs; ou INTEGRACOES_REAIS_LOCAL=1 para um sandbox real, conscientemente)",
    );
    this.name = "IntegracaoExternaBloqueada";
  }
}

/** Loopback, nomes do Docker conhecidos ou nome de uma parte só (ex.: o container do stub,
 * `sl-stub-integracoes`): nome sem ponto não existe no DNS público, só na rede local do Docker. */
export function hostLocal(url: string | undefined): boolean {
  if (!url) return false;
  let host: string;
  try {
    host = new URL(url).hostname.toLowerCase();
  } catch {
    return false;
  }
  if (HOSTS_LOCAIS.has(host)) return true;
  return /^[a-z0-9][a-z0-9_-]*$/.test(host) && !/^[0-9]+$/.test(host);
}

type LerEnv = (nome: string) => string | undefined;
const lerEnvDeno: LerEnv = (nome) => Deno.env.get(nome);

/** URL base (sem barra final) da integração, conforme o ambiente. */
export function urlBaseIntegracao(integracao: Integracao, env: LerEnv = lerEnvDeno): string {
  const supabaseUrl = env("SUPABASE_URL");
  const stub = env("INTEGRACOES_STUB_URL")?.trim().replace(/\/+$/, "");
  const local = hostLocal(supabaseUrl);

  if (stub) {
    // Mantém o prefixo de caminho da API real (/v2 do Auvo, /api/v1 do OpenRouter): o stub vê o
    // mesmo caminho que a API veria, e a fixture usa esse caminho.
    if (local && hostLocal(stub)) return `${stub}/${integracao}${new URL(URL_REAL[integracao]).pathname.replace(/\/+$/, "")}`;
    console.error(
      JSON.stringify({
        nivel: "error",
        escopo: "integracao-url",
        msg: "INTEGRACOES_STUB_URL ignorada: só vale com SUPABASE_URL e stub locais",
        integracao,
      }),
    );
    if (local) throw new IntegracaoExternaBloqueada(integracao); // stub remoto em pilha local: nem stub nem real
    return URL_REAL[integracao];
  }
  if (local && env("INTEGRACOES_REAIS_LOCAL") !== "1") throw new IntegracaoExternaBloqueada(integracao);
  return URL_REAL[integracao];
}

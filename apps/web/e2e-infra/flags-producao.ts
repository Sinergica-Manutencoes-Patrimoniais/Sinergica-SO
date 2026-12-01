import { readFileSync } from "node:fs";

/**
 * E00-S32: as flags `VITE_*` que o build de produção liga ficam em `[build.environment]` do
 * `netlify.toml`. Sem elas o dev server da suíte sobe com TODAS as flags desligadas, enquanto o
 * banco local (migrations) tem os gates ligados — o front fica fora de sincronia com o banco e o
 * teste prova um app que não existe em produção (achado: o vínculo de levantamento à proposta ia
 * pelo caminho legado, recusado pelo banco com `vinculo_assessment_exige_comando`).
 *
 * Só leva flags: qualquer chave de conexão (`VITE_SUPABASE_*`) é ignorada — URL e chave vêm
 * sempre da trava (`guarda-banco.ts`). Valor que não seja "true"/"false" é recusado, para nada
 * além de liga/desliga entrar por aqui.
 */
export function lerFlagsDeProducao(caminhoNetlifyToml: string): Record<string, string> {
  const linhas = readFileSync(caminhoNetlifyToml, "utf8").split("\n");
  const flags: Record<string, string> = {};
  let naSecao = false;
  for (const bruta of linhas) {
    const linha = bruta.trim();
    if (linha.startsWith("[")) {
      naSecao = linha === "[build.environment]";
      continue;
    }
    if (!naSecao || linha === "" || linha.startsWith("#")) continue;
    const casamento = /^(VITE_[A-Z0-9_]+)\s*=\s*"([^"]*)"$/.exec(linha);
    if (!casamento) continue;
    const [, chave, valor] = casamento;
    if (chave.startsWith("VITE_SUPABASE_")) continue;
    if (valor !== "true" && valor !== "false") {
      throw new Error(`[E2E] netlify.toml: ${chave} não é flag liga/desliga ("${valor}")`);
    }
    flags[chave] = valor;
  }
  return flags;
}

import { mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import { lerFlagsDeProducao } from "./flags-producao";

function toml(conteudo: string): string {
  const caminho = join(mkdtempSync(join(tmpdir(), "flags-e2e-")), "netlify.toml");
  writeFileSync(caminho, conteudo);
  return caminho;
}

describe("lerFlagsDeProducao (E00-S32)", () => {
  it("lê só as flags VITE_* de [build.environment]", () => {
    const caminho = toml(`[build]
  command = "pnpm build"
  VITE_FORA_DA_SECAO = "true"

[build.environment]
  # comentário
  VITE_SSO_A_ENABLED = "true"
  VITE_SSO_B_ENABLED = "false"
  NODE_VERSION = "22"

[[redirects]]
  VITE_DEPOIS = "true"
`);
    expect(lerFlagsDeProducao(caminho)).toEqual({
      VITE_SSO_A_ENABLED: "true",
      VITE_SSO_B_ENABLED: "false",
    });
  });

  it("nunca leva URL/chave do Supabase", () => {
    const caminho = toml(`[build.environment]
  VITE_SUPABASE_URL = "true"
  VITE_SUPABASE_ANON_KEY = "false"
  VITE_SSO_A_ENABLED = "true"
`);
    expect(lerFlagsDeProducao(caminho)).toEqual({ VITE_SSO_A_ENABLED: "true" });
  });

  it("recusa valor que não seja liga/desliga", () => {
    const caminho = toml(`[build.environment]
  VITE_ALGUMA_URL = "https://exemplo.invalid"
`);
    expect(() => lerFlagsDeProducao(caminho)).toThrow(/não é flag liga\/desliga/);
  });

  it("o netlify.toml do repositório tem flags e nenhuma é de conexão", () => {
    const flags = lerFlagsDeProducao(
      fileURLToPath(new URL("../../../netlify.toml", import.meta.url)),
    );
    expect(Object.keys(flags).length).toBeGreaterThan(0);
    expect(Object.keys(flags).some((k) => k.startsWith("VITE_SUPABASE_"))).toBe(false);
    expect(flags.VITE_SSO_VINCULO_ASSESSMENT_MEDIADO_ENABLED).toBe("true");
  });
});

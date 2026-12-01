import { describe, expect, it, vi } from "vitest";
import { aoSessaoRevogada, criarFetchComRevogacao } from "./sessao-revogada";

function resposta(status: number, corpo: unknown) {
  return new Response(JSON.stringify(corpo), {
    status,
    headers: { "content-type": "application/json" },
  });
}

describe("criarFetchComRevogacao (E00-S27)", () => {
  it("avisa quando o servidor responde 401 sessao_revogada e devolve a resposta intacta", async () => {
    const ouvinte = vi.fn();
    const sair = aoSessaoRevogada(ouvinte);
    const fetchRevogado = criarFetchComRevogacao(async () =>
      resposta(401, { code: "sessao_revogada", message: "Acesso revogado. Entre novamente." }),
    );
    const r = await fetchRevogado("https://x.test/rest/v1/tabela");
    expect(ouvinte).toHaveBeenCalledTimes(1);
    expect(await r.json()).toMatchObject({ code: "sessao_revogada" });
    sair();
  });

  it("contraprova: 401 de outro motivo e 200 não derrubam a sessão", async () => {
    const ouvinte = vi.fn();
    const sair = aoSessaoRevogada(ouvinte);
    await criarFetchComRevogacao(async () =>
      resposta(401, { code: "PGRST301", message: "JWT expired" }),
    )("u");
    await criarFetchComRevogacao(async () => resposta(200, [{ code: "sessao_revogada" }]))("u");
    await criarFetchComRevogacao(async () => new Response("não é json", { status: 401 }))("u");
    expect(ouvinte).not.toHaveBeenCalled();
    sair();
  });
});

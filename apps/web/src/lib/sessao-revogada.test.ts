import { describe, expect, it, vi } from "vitest";
import {
  aoSessaoRevogada,
  criarFetchComRevogacao,
  identidadeDoToken,
  mesmaCredencial,
} from "./sessao-revogada";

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

function jwt(claims: Record<string, unknown>): string {
  const b64 = (o: unknown) => Buffer.from(JSON.stringify(o)).toString("base64url");
  return `${b64({ alg: "HS256" })}.${b64(claims)}.assinatura`;
}

describe("identidade da credencial revogada (E00-S47)", () => {
  it("o aviso leva sub e session_id do Bearer ENVIADO, não da sessão de agora", async () => {
    const ouvinte = vi.fn();
    const sair = aoSessaoRevogada(ouvinte);
    const tokenA = jwt({ sub: "user-a", session_id: "sessao-a" });
    await criarFetchComRevogacao(async () => resposta(401, { code: "sessao_revogada" }))("u", {
      headers: { Authorization: `Bearer ${tokenA}` },
    });
    expect(ouvinte).toHaveBeenCalledWith({
      userId: "user-a",
      sessionId: "sessao-a",
      token: tokenA,
    });
    sair();
  });

  it("não repete o pedido: uma chamada ao servidor por chamada ao fetch, mesmo com 401", async () => {
    const base = vi.fn(async () => resposta(401, { code: "sessao_revogada" }));
    await criarFetchComRevogacao(base as unknown as typeof fetch)("u", {
      method: "POST",
      body: "{}",
    });
    expect(base).toHaveBeenCalledTimes(1);
  });

  it("mesmaCredencial: só a mesma conta E a mesma sessão; sem identidade, nunca", () => {
    const a = { userId: "a", sessionId: "s1" };
    expect(mesmaCredencial(a, { userId: "a", sessionId: "s1" })).toBe(true);
    expect(mesmaCredencial(a, { userId: "b", sessionId: "s1" })).toBe(false);
    expect(mesmaCredencial(a, { userId: "a", sessionId: "s2" })).toBe(false);
    expect(mesmaCredencial(null, a)).toBe(false);
    expect(mesmaCredencial(a, null)).toBe(false);
  });

  it("identidadeDoToken tolera token ausente ou malformado", () => {
    expect(identidadeDoToken(undefined)).toBeNull();
    expect(identidadeDoToken("abc")).toBeNull();
    expect(identidadeDoToken("a.%%%.c")).toBeNull();
    expect(identidadeDoToken(jwt({ sub: "x" }))).toEqual({ userId: "x", sessionId: null });
  });
});

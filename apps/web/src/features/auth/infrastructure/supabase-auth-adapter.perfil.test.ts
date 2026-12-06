// @vitest-environment jsdom

import { expect, it, vi } from "vitest";

const mocks = vi.hoisted(() => ({
  resultado: vi.fn(),
  sair: vi.fn(),
  sessao: vi.fn(),
  sairServidor: vi.fn(),
}));
vi.mock("../../../lib/supabase-client", () => ({
  CHAVE_SESSAO: "sb-teste-auth-token",
  supabase: {
    auth: {
      signOut: mocks.sair,
      getSession: mocks.sessao,
      admin: { signOut: mocks.sairServidor },
    },
    schema: () => ({
      from: () => ({
        select: () => ({ eq: () => ({ maybeSingle: mocks.resultado }) }),
      }),
    }),
  },
}));

import { MENSAGEM_SESSAO_REVOGADA } from "../../../lib/sessao-revogada";
import {
  aoSessaoRemovidaEmOutraAba,
  encerrarSessaoRevogada,
  removerSessaoLocalSeFor,
  supabaseAuthAdapter,
} from "./supabase-auth-adapter";

it("não confunde falha de consulta com perfil inexistente", async () => {
  mocks.resultado.mockResolvedValueOnce({ data: null, error: { code: "401" } });
  await expect(supabaseAuthAdapter.getPerfil("usuario")).rejects.toThrow(
    "Não foi possível consultar o perfil. Tente novamente.",
  );
});

it("retorna perfil ausente apenas quando consulta tem sucesso sem registro", async () => {
  mocks.resultado.mockResolvedValueOnce({ data: null, error: null });
  await expect(supabaseAuthAdapter.getPerfil("usuario")).resolves.toBeNull();
});

it("E00-S27: login de usuário desativado mostra a mensagem de revogado, não erro genérico", async () => {
  mocks.resultado.mockResolvedValueOnce({
    data: null,
    error: { code: "sessao_revogada", message: "Acesso revogado. Entre novamente." },
  });
  await expect(supabaseAuthAdapter.getPerfil("usuario")).rejects.toThrow(MENSAGEM_SESSAO_REVOGADA);
});

const b64 = (o: unknown) => Buffer.from(JSON.stringify(o)).toString("base64url");
const tokenDe = (sub: string, sid: string) => `x.${b64({ sub, session_id: sid })}.y`;
function armazenamentoCom(sub: string, sid: string) {
  const dados = new Map([
    ["sb-teste-auth-token", JSON.stringify({ access_token: tokenDe(sub, sid) })],
  ]);
  return {
    dados,
    getItem: (k: string) => dados.get(k) ?? null,
    removeItem: (k: string) => void dados.delete(k),
  };
}

it("E00-S47: remove a sessão local só se ainda for a MESMA credencial (conta e sessão)", () => {
  const a = armazenamentoCom("b", "sb");
  const remover = (userId: string, sessionId: string) =>
    removerSessaoLocalSeFor({ userId, sessionId }, a, "sb-teste-auth-token");
  expect(remover("a", "sa")).toBe("outra");
  expect(remover("b", "outra")).toBe("outra");
  expect(a.dados.size).toBe(1);
  expect(remover("b", "sb")).toBe("removida");
  expect(a.dados.size).toBe(0);
  expect(remover("b", "sb")).toBe("sem-sessao");
});

it("E00-S47: encerra no servidor SÓ a sessão do token que recebeu o 401, e só se ela ainda é a aberta", async () => {
  mocks.sairServidor.mockReset();
  mocks.sair.mockReset();
  const tokenA = tokenDe("a", "sa");
  // A aba já trocou para a conta B: nada acontece (nem local, nem servidor, nem signOut do SDK).
  localStorage.setItem("sb-teste-auth-token", JSON.stringify({ access_token: tokenDe("b", "sb") }));
  await expect(
    encerrarSessaoRevogada({ userId: "a", sessionId: "sa", token: tokenA }),
  ).resolves.toBe(false);
  expect(localStorage.getItem("sb-teste-auth-token")).not.toBeNull();
  expect(mocks.sairServidor).not.toHaveBeenCalled();

  // Ainda é a conta A: remove local e encerra no servidor com o PRÓPRIO token A, escopo local.
  mocks.sairServidor.mockResolvedValueOnce({ error: { status: 404 } });
  localStorage.setItem("sb-teste-auth-token", JSON.stringify({ access_token: tokenA }));
  await expect(
    encerrarSessaoRevogada({ userId: "a", sessionId: "sa", token: tokenA }),
  ).resolves.toBe(true);
  expect(localStorage.getItem("sb-teste-auth-token")).toBeNull();
  expect(mocks.sairServidor).toHaveBeenCalledWith(tokenA, "local");
  expect(mocks.sair).not.toHaveBeenCalled();
  await expect(encerrarSessaoRevogada(null)).resolves.toBe(false);

  // Outra aba já removeu a MESMA sessão compartilhada: esta aba também sai (true), sem tocar em
  // sessão alheia; o logout no servidor com o token original é idempotente.
  mocks.sairServidor.mockReset();
  expect(localStorage.getItem("sb-teste-auth-token")).toBeNull();
  await expect(
    encerrarSessaoRevogada({ userId: "a", sessionId: "sa", token: tokenA }),
  ).resolves.toBe(true);
  expect(mocks.sairServidor).toHaveBeenCalledWith(tokenA, "local");
});

it("E00-S47: remoção da chave em OUTRA aba avisa com a identidade da sessão que saiu", () => {
  const alvo = new EventTarget();
  const ouvinte = vi.fn();
  const vazio = { getItem: () => null };
  const parar = aoSessaoRemovidaEmOutraAba(
    ouvinte,
    alvo as unknown as Window,
    "sb-teste-auth-token",
    vazio,
  );
  const evento = (key: string | null, oldValue: string | null, newValue: string | null) =>
    alvo.dispatchEvent(Object.assign(new Event("storage"), { key, oldValue, newValue }));
  const antigo = JSON.stringify({ access_token: tokenDe("a", "sa") });
  evento("sb-teste-auth-token", antigo, JSON.stringify({ access_token: tokenDe("a", "sa") })); // renovação
  evento("outra-chave", antigo, null);
  expect(ouvinte).not.toHaveBeenCalled();
  evento("sb-teste-auth-token", antigo, null);
  expect(ouvinte).toHaveBeenCalledWith({ userId: "a", sessionId: "sa" });
  evento("sb-teste-auth-token", "não é json", null);
  expect(ouvinte).toHaveBeenLastCalledWith(null);
  parar();
  evento("sb-teste-auth-token", antigo, null);
  expect(ouvinte).toHaveBeenCalledTimes(2);
});

it("E00-S47: evento ATRASADO da sessão anterior não derruba a sessão nova da MESMA conta", () => {
  // Aba 1: logout da sessão sa1. Aba 2 (esta): login novo da mesma conta, sessão sa2, gravado no
  // armazenamento. Só então chega a esta aba o evento da remoção de sa1.
  const alvo = new EventTarget();
  const ouvinte = vi.fn();
  const dados = new Map<string, string>();
  const armazenamento = { getItem: (k: string) => dados.get(k) ?? null };
  aoSessaoRemovidaEmOutraAba(
    ouvinte,
    alvo as unknown as Window,
    "sb-teste-auth-token",
    armazenamento,
  );
  const removida = (sid: string) =>
    alvo.dispatchEvent(
      Object.assign(new Event("storage"), {
        key: "sb-teste-auth-token",
        oldValue: JSON.stringify({ access_token: tokenDe("a", sid) }),
        newValue: null,
      }),
    );

  dados.set("sb-teste-auth-token", JSON.stringify({ access_token: tokenDe("a", "sa2") }));
  removida("sa1");
  expect(ouvinte, "sessão nova (sa2) intacta: o evento é da sa1").not.toHaveBeenCalled();
  // Sessão de outra conta aberta agora: também não derruba.
  dados.set("sb-teste-auth-token", JSON.stringify({ access_token: tokenDe("b", "sb") }));
  removida("sa1");
  expect(ouvinte).not.toHaveBeenCalled();
  // Contraprova: o evento é da sessão ATUAL (o valor ainda não refletiu a remoção) → derruba.
  dados.set("sb-teste-auth-token", JSON.stringify({ access_token: tokenDe("a", "sa2") }));
  removida("sa2");
  expect(ouvinte).toHaveBeenCalledWith({ userId: "a", sessionId: "sa2" });
  // Sem sessão nenhuma no armazenamento → derruba (não há sessão nova a proteger).
  dados.clear();
  removida("sa1");
  expect(ouvinte).toHaveBeenLastCalledWith({ userId: "a", sessionId: "sa1" });
});

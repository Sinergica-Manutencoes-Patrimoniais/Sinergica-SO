import { expect, it, vi } from "vitest";

const mocks = vi.hoisted(() => ({ resultado: vi.fn(), sair: vi.fn() }));
vi.mock("../../../lib/supabase-client", () => ({
  supabase: {
    auth: { signOut: mocks.sair },
    schema: () => ({
      from: () => ({
        select: () => ({ eq: () => ({ maybeSingle: mocks.resultado }) }),
      }),
    }),
  },
}));

import { MENSAGEM_SESSAO_REVOGADA } from "../../../lib/sessao-revogada";
import { encerrarSessaoRevogada, supabaseAuthAdapter } from "./supabase-auth-adapter";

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

it("E00-S27: encerra a sessão no servidor (global) e só limpa local se o servidor recusar", async () => {
  mocks.sair.mockReset();
  mocks.sair.mockResolvedValueOnce({ error: null });
  await encerrarSessaoRevogada();
  expect(mocks.sair).toHaveBeenCalledTimes(1);
  expect(mocks.sair).toHaveBeenCalledWith({ scope: "global" });

  mocks.sair.mockReset();
  mocks.sair
    .mockResolvedValueOnce({ error: { status: 403 } })
    .mockResolvedValueOnce({ error: null });
  await encerrarSessaoRevogada();
  expect(mocks.sair).toHaveBeenNthCalledWith(1, { scope: "global" });
  expect(mocks.sair).toHaveBeenNthCalledWith(2, { scope: "local" });
});

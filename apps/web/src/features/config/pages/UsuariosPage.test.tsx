// @vitest-environment jsdom
// E01-S211 — Configurações → Usuários não oferece mais "Cliente-síndico" na criação: a tela não
// sabe qual Cliente vincular e a config-gerenciar-usuario recusava com 422. O síndico nasce pela
// Visão 360 do Cliente (Criar acesso ao portal).
import { fireEvent, render, screen, within } from "@testing-library/react";
import { afterEach, expect, it, vi } from "vitest";
import { UsuariosPage } from "./UsuariosPage";

const adapter = vi.hoisted(() => ({
  listarUsuarios: vi.fn(),
  listarGrupos: vi.fn(),
  criarUsuario: vi.fn(),
  definirPermissaoUsuario: vi.fn(),
}));
vi.mock("../infrastructure/supabase-config-adapter", () => ({ supabaseConfigAdapter: adapter }));

const usuarioLogado = vi.hoisted(() => ({ papel: "superadmin" }));
vi.mock("../../../app/auth-context", () => ({
  useAuth: () => ({ user: { id: "u-admin", papel: usuarioLogado.papel } }),
}));

afterEach(() => {
  vi.clearAllMocks();
});

async function abrirNovoUsuario() {
  adapter.listarUsuarios.mockResolvedValue([
    {
      userId: "u-sindico",
      nome: "Síndico Existente",
      papel: "cliente-sindico",
      ativo: true,
      modo: { tipo: "individual", permissoes: [] },
    },
  ]);
  adapter.listarGrupos.mockResolvedValue([]);
  render(<UsuariosPage />);
  await screen.findByText("Síndico Existente");
  fireEvent.click(screen.getByRole("button", { name: "Novo usuário" }));
  return screen.getByLabelText("Papel") as HTMLSelectElement;
}

it.each(["superadmin", "supervisor"])(
  "%s não vê Cliente-síndico entre os papéis de criação; o padrão é Colaborador",
  async (papel) => {
    usuarioLogado.papel = papel;
    const select = await abrirNovoUsuario();
    const opcoes = within(select)
      .getAllByRole("option")
      .map((o) => (o as HTMLOptionElement).value);
    expect(opcoes).not.toContain("cliente-sindico");
    expect(opcoes).toContain("colaborador");
    expect(select.value).toBe("colaborador");
    expect(screen.getByText(/Visão 360 → Criar acesso ao portal/)).toBeTruthy();
  },
);

it("síndico já existente continua rotulado como Cliente-síndico na lista", async () => {
  usuarioLogado.papel = "superadmin";
  await abrirNovoUsuario();
  expect(screen.getByText(/Cliente-síndico ·/)).toBeTruthy();
});

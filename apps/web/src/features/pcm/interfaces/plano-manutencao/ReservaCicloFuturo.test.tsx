// @vitest-environment jsdom
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen } from "@testing-library/react";
import { afterEach, expect, it, vi } from "vitest";
const api = vi.hoisted(() => ({ rpc: vi.fn() }));
vi.mock("../../../../lib/supabase-client", () => ({
  supabase: { schema: () => ({ rpc: api.rpc }) },
}));
vi.mock("./diagnostico-revisao-sessao", () => ({ conferirSessaoDiagnostico: async () => {} }));
import { esperarElemento } from "../../../../test-utils/esperar";
import { ReservaCicloFuturo } from "./ReservaCicloFuturo";
const id = (n: number) => `17600000-0000-4000-8000-${String(n).padStart(12, "0")}`;
afterEach(() => {
  cleanup();
  sessionStorage.clear();
  vi.resetAllMocks();
});
it.each(["primeira", "replay"] as const)(
  "trata conflito P0013 na %s tentativa de Visita",
  async (etapa) => {
    api.rpc.mockImplementation((nome: string) =>
      nome === "sso_listar_series_reserva_visita"
        ? { abortSignal: async () => ({ data: [{ serie_id: id(8) }], error: null }) }
        : nome === "sso_prever_visitas_rotina"
          ? {
              abortSignal: async () => ({
                data: [
                  {
                    visita_id: id(7),
                    semana_origem: "2026-11-02",
                    vencimento_original: "2026-11-06",
                    estado_visita: "planejada",
                    feriado_declarado: false,
                    vigencia_declarada: true,
                    ocorrencia_preparada: false,
                  },
                ],
                error: null,
              }),
            }
          : nome.startsWith("sso_prever_")
            ? {
                abortSignal: async () => ({
                  data: {
                    foto: {
                      modo: "visita",
                      efeitos: { reservaConflitante: false, reservaRevisao: 0 },
                    },
                    efeitos: { reservaConflitante: false, reservaRevisao: 0 },
                    equivalenciaComprovada: false,
                    ocorrenciaCriada: false,
                    osCriada: false,
                    tarefaAuvoCriada: false,
                  },
                  error: null,
                }),
              }
            : Promise.resolve({
                data: null,
                error:
                  etapa === "primeira"
                    ? { code: "P0013", message: "fotografia_obsoleta" }
                    : new Error("rede"),
              }),
    );
    const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
    render(
      <QueryClientProvider client={client}>
        <ReservaCicloFuturo
          userId={id(1)}
          clienteId={id(2)}
          planoId={id(3)}
          versaoId={id(4)}
          rotinaId={id(5)}
          legadoId={id(6)}
          revision={1}
        />
      </QueryClientProvider>,
    );
    fireEvent.change(screen.getByLabelText("Modo"), { target: { value: "visita" } });
    await esperarElemento(() => screen.queryByRole("option", { name: id(8) }));
    fireEvent.change(screen.getByLabelText("Série contratual"), { target: { value: id(8) } });
    fireEvent.change(screen.getByLabelText("Início das Visitas"), {
      target: { value: "2026-11-01" },
    });
    fireEvent.change(screen.getByLabelText("Fim das Visitas"), { target: { value: "2026-11-30" } });
    await esperarElemento(() => screen.queryByRole("option", { name: /2026-11-06/ }));
    fireEvent.change(screen.getByLabelText("Visita existente"), { target: { value: id(7) } });
    fireEvent.change(screen.getByLabelText("Índice legado"), { target: { value: "2" } });
    await esperarElemento(() => screen.queryByLabelText("Dados do candidato"));
    fireEvent.change(screen.getByLabelText("Motivo"), { target: { value: "Conferido pelo PCM" } });
    fireEvent.click(screen.getByRole("checkbox"));
    fireEvent.click(screen.getByRole("button", { name: "Registrar reserva" }));
    if (etapa === "primeira") {
      expect(await esperarElemento(() => screen.queryByText(/A reserva mudou/))).toBeTruthy();
      expect(sessionStorage.length).toBe(0);
    } else {
      expect(
        await esperarElemento(() =>
          screen.queryByRole("button", { name: "Repetir mesma tentativa" }),
        ),
      ).toBeTruthy();
      expect(sessionStorage.length).toBe(1);
      const anterior = api.rpc.getMockImplementation();
      if (!anterior) throw new Error("rpc sem implementação mockada");
      api.rpc.mockImplementation((nome: string, ...args: unknown[]) =>
        nome === "sso_decidir_reserva_visita_futura"
          ? Promise.resolve({
              data: null,
              error: { code: "P0013", message: "fotografia_obsoleta" },
            })
          : anterior(nome, ...args),
      );
      fireEvent.click(screen.getByRole("button", { name: "Repetir mesma tentativa" }));
      expect(
        await esperarElemento(() => screen.queryByText(/Resultado não confirmado/)),
      ).toBeTruthy();
      expect(sessionStorage.length).toBe(1);
    }
  },
);

it("registra intenção de Visita em rascunho sem afirmar aprovação", async () => {
  api.rpc.mockImplementation((nome: string, args: Record<string, unknown>) =>
    nome === "sso_listar_series_reserva_visita"
      ? { abortSignal: async () => ({ data: [{ serie_id: id(8) }], error: null }) }
      : nome === "sso_listar_visitas_reserva_rascunho"
        ? {
            abortSignal: async () => ({
              data: [
                {
                  visita_id: id(7),
                  semana_origem: "2026-11-02",
                  vencimento_original: "2026-11-06",
                  estado_visita: "planejada",
                  feriado_declarado: false,
                  vigencia_declarada: true,
                  ocorrencia_preparada: false,
                },
              ],
              error: null,
            }),
          }
        : nome === "sso_prever_reserva_visita_rascunho"
          ? {
              abortSignal: async () => ({
                data: {
                  foto: { modo: "visita" },
                  efeitos: { reservaConflitante: false, reservaRevisao: 0 },
                  equivalenciaComprovada: false,
                  ocorrenciaCriada: false,
                  osCriada: false,
                  tarefaAuvoCriada: false,
                  rascunhoNaoAprovado: true,
                },
                error: null,
              }),
            }
          : Promise.resolve({
              data: {
                requestId: args.p_request,
                revisao: 1,
                decisao: args.p_decisao,
                ocorrenciaCriada: false,
                osCriada: false,
                tarefaAuvoCriada: false,
                rascunhoNaoAprovado: true,
              },
              error: null,
            }),
  );
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  render(
    <QueryClientProvider client={client}>
      <ReservaCicloFuturo
        userId={id(1)}
        clienteId={id(2)}
        planoId={id(3)}
        versaoId={id(4)}
        rotinaId={id(5)}
        legadoId={id(6)}
        revision={1}
        rascunho
      />
    </QueryClientProvider>,
  );
  fireEvent.change(screen.getByLabelText("Modo"), { target: { value: "visita" } });
  await esperarElemento(() => screen.queryByRole("option", { name: id(8) }));
  fireEvent.change(screen.getByLabelText("Série contratual"), { target: { value: id(8) } });
  fireEvent.change(screen.getByLabelText("Início das Visitas"), {
    target: { value: "2026-11-01" },
  });
  fireEvent.change(screen.getByLabelText("Fim das Visitas"), { target: { value: "2026-11-30" } });
  await esperarElemento(() => screen.queryByRole("option", { name: /2026-11-06/ }));
  fireEvent.change(screen.getByLabelText("Visita existente"), { target: { value: id(7) } });
  fireEvent.change(screen.getByLabelText("Índice legado"), { target: { value: "2" } });
  await esperarElemento(() => screen.queryByLabelText("Dados do candidato"));
  fireEvent.change(screen.getByLabelText("Motivo"), { target: { value: "Conferido pelo PCM" } });
  fireEvent.click(screen.getByRole("checkbox"));
  fireEvent.click(screen.getByRole("button", { name: "Registrar reserva" }));
  expect(
    await esperarElemento(() => screen.queryByText(/Escolha registrada para revisão/)),
  ).toBeTruthy();
});

it("registra escolha de calendário em rascunho com a revisão retornada", async () => {
  api.rpc.mockImplementation((nome: string, args: Record<string, unknown>) =>
    nome === "sso_prever_reserva_calendario_rascunho"
      ? {
          abortSignal: async () => ({
            data: {
              foto: {
                dataSso: "2026-11-06",
                dataLegado: "2026-11-06",
                escolhaRevisao: 2,
                reservaOperacionalConflitante: false,
              },
              equivalenciaComprovada: false,
              efeitoOperacional: false,
            },
            error: null,
          }),
        }
      : Promise.resolve({
          data: {
            requestId: args.p_request,
            revisao: 3,
            decisao: args.p_decisao,
            selada: false,
            efeitoOperacional: false,
            osCriada: false,
            tarefaAuvoCriada: false,
          },
          error: null,
        }),
  );
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  render(
    <QueryClientProvider client={client}>
      <ReservaCicloFuturo
        userId={id(1)}
        clienteId={id(2)}
        planoId={id(3)}
        versaoId={id(4)}
        rotinaId={id(5)}
        legadoId={id(6)}
        revision={1}
        rascunho
      />
    </QueryClientProvider>,
  );
  fireEvent.change(screen.getByLabelText("Índice do ciclo SSO"), { target: { value: "1" } });
  fireEvent.change(screen.getByLabelText("Índice legado"), { target: { value: "2" } });
  await esperarElemento(() => screen.queryByLabelText("Dados do candidato"));
  fireEvent.change(screen.getByLabelText("Motivo"), { target: { value: "Conferido pelo PCM" } });
  fireEvent.click(screen.getByRole("checkbox"));
  fireEvent.click(screen.getByRole("button", { name: "Registrar reserva" }));
  expect(
    await esperarElemento(() => screen.queryByText(/Escolha registrada para revisão/)),
  ).toBeTruthy();
  expect(api.rpc).toHaveBeenCalledWith(
    "sso_escolher_reserva_calendario_rascunho",
    expect.objectContaining({ p_revisao_escolha: 2, p_indice_sso: 1, p_indice_legado: 2 }),
  );
});

it("mostra efeito legado e impede registrar reserva ao receber prévia com avaliação", async () => {
  api.rpc.mockImplementation((nome: string) =>
    nome === "sso_prever_reserva_calendario_rascunho"
      ? {
          abortSignal: async () => ({
            data: {
              foto: {
                dataSso: "2026-11-06",
                dataLegado: "2026-11-06",
                escolhaRevisao: 0,
                reservaOperacionalConflitante: false,
                efeitoLegado: true,
              },
              equivalenciaComprovada: false,
              efeitoOperacional: false,
            },
            error: null,
          }),
        }
      : Promise.resolve({ data: null, error: null }),
  );
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  render(
    <QueryClientProvider client={client}>
      <ReservaCicloFuturo
        userId={id(1)}
        clienteId={id(2)}
        planoId={id(3)}
        versaoId={id(4)}
        rotinaId={id(5)}
        legadoId={id(6)}
        revision={1}
        rascunho
      />
    </QueryClientProvider>,
  );
  fireEvent.change(screen.getByLabelText("Índice do ciclo SSO"), { target: { value: "1" } });
  fireEvent.change(screen.getByLabelText("Índice legado"), { target: { value: "2" } });
  expect(await esperarElemento(() => screen.queryByRole("alert"))).toHaveTextContent(
    /avaliação recebida/,
  );
  fireEvent.change(screen.getByLabelText("Motivo"), { target: { value: "Conferido pelo PCM" } });
  expect(screen.getByRole("checkbox")).toBeDisabled();
  expect(screen.getByRole("button", { name: "Registrar reserva" })).toBeDisabled();
  expect(api.rpc).not.toHaveBeenCalledWith(
    "sso_escolher_reserva_calendario_rascunho",
    expect.anything(),
  );
});

it("reconsulta Visitas após versão mudar de rascunho para aprovada", async () => {
  api.rpc.mockImplementation((nome: string) =>
    nome === "sso_listar_series_reserva_visita"
      ? { abortSignal: async () => ({ data: [{ serie_id: id(8) }], error: null }) }
      : nome === "sso_listar_visitas_reserva_rascunho" || nome === "sso_prever_visitas_rotina"
        ? {
            abortSignal: async () => ({
              data: [
                {
                  visita_id: id(7),
                  semana_origem: "2026-11-02",
                  vencimento_original: "2026-11-06",
                  estado_visita: "planejada",
                  feriado_declarado: false,
                  vigencia_declarada: true,
                  ocorrencia_preparada: false,
                },
              ],
              error: null,
            }),
          }
        : { abortSignal: async () => ({ data: null, error: new Error("indisponível") }) },
  );
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  const app = (draft: boolean) => (
    <QueryClientProvider client={client}>
      <ReservaCicloFuturo
        userId={id(1)}
        clienteId={id(2)}
        planoId={id(3)}
        versaoId={id(4)}
        rotinaId={id(5)}
        legadoId={id(6)}
        revision={1}
        rascunho={draft}
      />
    </QueryClientProvider>
  );
  const tela = render(app(true));
  const selecionar = async () => {
    fireEvent.change(screen.getByLabelText("Modo"), { target: { value: "visita" } });
    await esperarElemento(() => screen.queryByRole("option", { name: id(8) }));
    fireEvent.change(screen.getByLabelText("Série contratual"), { target: { value: id(8) } });
    fireEvent.change(screen.getByLabelText("Início das Visitas"), {
      target: { value: "2026-11-01" },
    });
    fireEvent.change(screen.getByLabelText("Fim das Visitas"), { target: { value: "2026-11-30" } });
    await esperarElemento(() => screen.queryByRole("option", { name: /2026-11-06/ }));
  };
  await selecionar();
  expect(api.rpc).toHaveBeenCalledWith("sso_listar_visitas_reserva_rascunho", expect.anything());
  tela.rerender(app(false));
  await selecionar();
  expect(api.rpc).toHaveBeenCalledWith("sso_prever_visitas_rotina", expect.anything());
});

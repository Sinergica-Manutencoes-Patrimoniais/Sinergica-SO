import { useInfiniteQuery, useMutation, useQueryClient } from "@tanstack/react-query";
import { useRef, useState } from "react";
import { z } from "zod";
import { flagLigada } from "../../../../config/flags-sso";
import { supabase } from "../../../../lib/supabase-client";
import type { OrigemPropostaFaturavel } from "../../infrastructure/supabase-origens-proposta-faturavel";
import { CandidatoServico } from "./CandidatoServico";
import { IdentidadeFatoServico } from "./IdentidadeFatoServico";
import { ReconciliacaoServicoMaterial } from "./ReconciliacaoServicoMaterial";
import { SelecionarOrigemProposta } from "./SelecionarOrigemProposta";
import { SnapshotServico } from "./SnapshotServico";
import { VinculoRespostaServico } from "./VinculoRespostaServico";

const uuid = z.string().guid();
const linha = z
  .object({
    id: uuid,
    os_id: uuid,
    proposta_id: uuid,
    versao: z.number().int(),
    linha_id: uuid,
    quantidade: z.number().int(),
    preco_unitario_centavos: z.string(),
    chave_evento: z.string(),
    justificativa: z.string(),
    ator_id: uuid,
    decisao: z.enum(["aceita", "rejeitada"]).nullable(),
  })
  .strict();
const pedido = z
  .object({
    requestId: uuid,
    cliente: uuid,
    tipo: z.enum(["declarar", "decidir"]),
    parametros: z.record(z.string(), z.union([z.string(), z.number()])),
  })
  .strict();
type Pedido = z.infer<typeof pedido>;
export function ServicosExtra({ usuario, cliente }: { usuario: string; cliente: string }) {
  const chave = `servico-extra:${JSON.stringify([usuario, cliente])}`;
  const cache = useQueryClient();
  const ocupado = useRef(false);
  const [pendente, setPendente] = useState<Pedido | "invalido" | null>(() => {
    try {
      const raw = sessionStorage.getItem(chave);
      if (!raw) return null;
      const p = pedido.parse(JSON.parse(raw));
      return p.cliente === cliente ? p : "invalido";
    } catch {
      return "invalido";
    }
  });
  const [origem, setOrigem] = useState<OrigemPropostaFaturavel | null>(null);
  const [linhaId, setLinhaId] = useState("");
  const [quantidade, setQuantidade] = useState("");
  const [evento, setEvento] = useState("");
  const [justificativa, setJustificativa] = useState("");
  const [selecionado, setSelecionado] = useState<string | null>(null);
  const [decisao, setDecisao] = useState<"aceita" | "rejeitada">("aceita");
  const [motivo, setMotivo] = useState("");
  const [confirmacao, setConfirmacao] = useState<string | null>(null);
  const [mensagem, setMensagem] = useState("");
  const linhaSelecionada = origem?.linhas.find((item) => item.id === linhaId);
  const fotoDeclaracao = JSON.stringify([
    usuario,
    cliente,
    origem,
    linhaId,
    quantidade,
    evento.trim(),
    justificativa.trim(),
  ]);
  const lista = useInfiniteQuery({
    queryKey: ["servicos-extra", usuario, cliente],
    gcTime: 0,
    retry: false,
    initialPageParam: null as string | null,
    queryFn: async ({ pageParam, signal }) => {
      const antes = await supabase.auth.getUser();
      if (antes.error || antes.data.user?.id !== usuario || signal.aborted)
        throw new Error("Sessão alterada.");
      const { data, error } = await supabase
        .schema("financeiro")
        .rpc("sso_listar_servicos_extra_mediado", {
          p_cliente_id: cliente,
          p_apos: pageParam,
          p_limite: 50,
        })
        .abortSignal(signal);
      if (error) throw error;
      const itens = z.array(linha).max(50).parse(data);
      let anterior = pageParam?.toLowerCase() ?? "";
      for (const item of itens) {
        if (item.id.toLowerCase() <= anterior) throw new Error("Página divergente.");
        anterior = item.id.toLowerCase();
      }
      const depois = await supabase.auth.getUser();
      if (depois.error || depois.data.user?.id !== usuario || signal.aborted)
        throw new Error("Sessão alterada.");
      return itens;
    },
    getNextPageParam: (p) => (p.length === 50 ? p.at(-1)?.id : undefined),
  });
  const itens = lista.data?.pages.flat() ?? [];
  const listaConsistente = new Set(itens.map((x) => x.id.toLowerCase())).size === itens.length;
  const listaVisivel = !!lista.data && !lista.isFetching && !lista.isError && listaConsistente;
  const registroSelecionado = listaVisivel
    ? (itens.find((x) => x.id === selecionado) ?? null)
    : null;
  const fotoDecisao = registroSelecionado
    ? JSON.stringify([usuario, cliente, registroSelecionado, decisao, motivo.trim()])
    : null;
  const comando = useMutation({
    mutationFn: async (p: Pedido) => {
      const antes = await supabase.auth.getUser();
      if (
        antes.error ||
        antes.data.user?.id !== usuario ||
        sessionStorage.getItem(chave) !== JSON.stringify(p)
      )
        throw new Error("Sessão ou tentativa alterada.");
      const nome =
        p.tipo === "declarar"
          ? "sso_declarar_servico_extra_mediado"
          : "sso_decidir_servico_extra_mediado";
      const { data, error } = await supabase
        .schema("financeiro")
        .rpc(nome, { p_request_id: p.requestId, p_cliente_id: p.cliente, ...p.parametros });
      if (error) throw error;
      if (p.tipo === "declarar") {
        const r = z
          .object({
            requestId: uuid,
            estado: z.literal("declarado_nao_faturavel"),
            cobrancaEnviada: z.literal(false),
          })
          .strict()
          .parse(data);
        if (r.requestId !== p.requestId) throw new Error("Resposta divergente");
      } else {
        const r = z
          .object({
            requestId: uuid,
            estado: z.enum(["aceita", "rejeitada"]),
            geraFaturavel: z.literal(false),
          })
          .strict()
          .parse(data);
        if (r.requestId !== p.requestId || r.estado !== p.parametros.p_decisao)
          throw new Error("Resposta divergente");
      }
      const depois = await supabase.auth.getUser();
      if (depois.error || depois.data.user?.id !== usuario) throw new Error("Sessão alterada.");
    },
  });
  const enviar = async (p: Pedido) => {
    if (ocupado.current) return;
    ocupado.current = true;
    try {
      await comando.mutateAsync(p);
      await cache.invalidateQueries({
        queryKey: ["servicos-extra", usuario, cliente],
        refetchType: "none",
      });
      const atual = await supabase.auth.getUser();
      if (
        atual.error ||
        atual.data.user?.id !== usuario ||
        sessionStorage.getItem(chave) !== JSON.stringify(p)
      )
        throw new Error("Sessão ou tentativa alterada.");
      sessionStorage.removeItem(chave);
      setPendente(null);
      setConfirmacao(null);
      setMensagem("Registro interno salvo. Nenhum faturável ou cobrança foi criado.");
      void cache.refetchQueries({ queryKey: ["servicos-extra", usuario, cliente], type: "active" });
    } catch {
      setMensagem("Resultado não confirmado. Repita o mesmo pedido ou procure suporte.");
    } finally {
      ocupado.current = false;
    }
  };
  const iniciar = (tipo: Pedido["tipo"], parametros: Pedido["parametros"]) => {
    const fotografia = tipo === "declarar" ? fotoDeclaracao : fotoDecisao;
    if (!fotografia || confirmacao !== fotografia || pendente || ocupado.current || !listaVisivel)
      return;
    const p = pedido.parse({ requestId: crypto.randomUUID(), cliente, tipo, parametros });
    try {
      if (sessionStorage.getItem(chave)) return;
      sessionStorage.setItem(chave, JSON.stringify(p));
    } catch {
      setMensagem("Não foi possível guardar o pedido; nada foi enviado.");
      return;
    }
    setPendente(p);
    void enviar(p);
  };
  return (
    <section aria-label="Declarações de serviço extra">
      <h3>Serviço extra por linha aprovada</h3>
      <p>
        Declaração e decisão são internas: não comprovam execução, não criam candidato faturável e
        não enviam cobrança. Relato é evidência declarada, não arquivo verificado. O snapshot não
        classifica automaticamente serviço ou material.
      </p>
      <form
        onSubmit={(e) => {
          e.preventDefault();
          const q = Number(quantidade);
          if (
            !origem ||
            !linhaSelecionada ||
            !Number.isSafeInteger(q) ||
            q < 1 ||
            q > linhaSelecionada.quantidade ||
            !evento.trim() ||
            !justificativa.trim()
          ) {
            setMensagem("Selecione a OS, a proposta e a linha e confira a quantidade e o relato.");
            return;
          }
          iniciar("declarar", {
            p_os_id: origem.os_id,
            p_proposta_id: origem.id,
            p_versao: origem.versao,
            p_linha_id: linhaSelecionada.id,
            p_quantidade: q,
            p_chave_evento: evento.trim(),
            p_justificativa: justificativa.trim(),
          });
        }}
      >
        <SelecionarOrigemProposta
          usuario={usuario}
          cliente={cliente}
          tipo="linhas"
          selecionada={origem?.id}
          disabled={!!pendente}
          onSelecionar={(item) => {
            setOrigem(item);
            setLinhaId("");
            setQuantidade("");
            setConfirmacao(null);
          }}
        />
        <label>
          Linha aprovada{" "}
          <select
            className="input"
            required
            value={linhaId}
            onChange={(e) => {
              setLinhaId(e.target.value);
              setQuantidade("");
            }}
            disabled={!!pendente || !origem}
          >
            <option value="">Selecione a linha</option>
            {origem?.linhas.map((item) => (
              <option key={item.id} value={item.id}>
                {item.descricao}
              </option>
            ))}
          </select>
        </label>
        <label>
          Quantidade{" "}
          <input
            type="number"
            min="1"
            max={linhaSelecionada?.quantidade ?? 999999}
            required
            value={quantidade}
            onChange={(e) => setQuantidade(e.target.value)}
            disabled={!!pendente}
          />
        </label>
        <label>
          Chave de evento declarada{" "}
          <input
            required
            maxLength={200}
            value={evento}
            onChange={(e) => setEvento(e.target.value)}
            disabled={!!pendente}
          />
        </label>
        <label>
          Relato / referência de evidência{" "}
          <textarea
            required
            maxLength={1000}
            value={justificativa}
            onChange={(e) => setJustificativa(e.target.value)}
            disabled={!!pendente}
          />
        </label>
        <label>
          <input
            type="checkbox"
            checked={confirmacao === fotoDeclaracao}
            onChange={(e) => setConfirmacao(e.target.checked ? fotoDeclaracao : null)}
            disabled={!!pendente}
          />{" "}
          Conferi os dados declarados.
        </label>
        <button
          type="submit"
          disabled={
            !linhaSelecionada ||
            !listaVisivel ||
            confirmacao !== fotoDeclaracao ||
            !!pendente ||
            comando.isPending
          }
        >
          Registrar declaração
        </button>
      </form>
      {lista.isFetching && <output>Consultando declarações…</output>}
      {lista.isError && (
        <p role="alert">
          Consulta indisponível ou sem permissão.{" "}
          <button type="button" onClick={() => void lista.refetch()}>
            Reconsultar
          </button>
        </p>
      )}
      {!lista.isFetching && !lista.isError && !listaConsistente && (
        <p role="alert">
          Declarações divergentes entre páginas.{" "}
          <button type="button" onClick={() => void lista.refetch()}>
            Reconsultar
          </button>
        </p>
      )}
      {listaVisivel && (
        <ul>
          {itens.map((x) => (
            <li key={x.id}>
              OS {x.os_id} · proposta {x.proposta_id} v{x.versao} · linha {x.linha_id} · quantidade{" "}
              {x.quantidade} · preço unitário {x.preco_unitario_centavos} centavos · evento{" "}
              {x.chave_evento} · relato {x.justificativa} · decisão {x.decisao ?? "pendente"}
              {!x.decisao && x.ator_id !== usuario && (
                <>
                  <button type="button" onClick={() => setSelecionado(x.id)}>
                    Revisar declaração
                  </button>
                  {selecionado === x.id && (
                    <form
                      onSubmit={(e) => {
                        e.preventDefault();
                        if (!motivo.trim()) {
                          setMensagem("Informe o motivo da decisão.");
                          return;
                        }
                        iniciar("decidir", {
                          p_declaracao_id: x.id,
                          p_decisao: decisao,
                          p_motivo: motivo.trim(),
                        });
                      }}
                    >
                      <label>
                        Decisão{" "}
                        <select
                          value={decisao}
                          onChange={(e) => setDecisao(e.target.value as "aceita" | "rejeitada")}
                          disabled={!!pendente}
                        >
                          <option value="aceita">Aceitar declaração interna</option>
                          <option value="rejeitada">Rejeitar declaração interna</option>
                        </select>
                      </label>
                      <label>
                        Motivo{" "}
                        <textarea
                          required
                          maxLength={1000}
                          value={motivo}
                          onChange={(e) => setMotivo(e.target.value)}
                          disabled={!!pendente}
                        />
                      </label>
                      <label>
                        <input
                          type="checkbox"
                          checked={fotoDecisao !== null && confirmacao === fotoDecisao}
                          onChange={(e) => setConfirmacao(e.target.checked ? fotoDecisao : null)}
                          disabled={!!pendente || !fotoDecisao}
                        />{" "}
                        Conferi a declaração.
                      </label>
                      <button
                        type="submit"
                        disabled={
                          !fotoDecisao ||
                          confirmacao !== fotoDecisao ||
                          !!pendente ||
                          comando.isPending
                        }
                      >
                        Registrar decisão interna
                      </button>
                    </form>
                  )}
                </>
              )}
              {x.decisao === "aceita" && (
                <SnapshotServico usuario={usuario} cliente={cliente} declaracao={x.id} />
              )}
              {x.decisao === "aceita" && (
                <CandidatoServico usuario={usuario} cliente={cliente} declaracao={x.id} />
              )}
              {x.decisao === "aceita" &&
                flagLigada("VITE_SSO_VINCULO_RESPOSTA_SERVICO_ENABLED") && (
                  <VinculoRespostaServico usuario={usuario} cliente={cliente} declaracao={x.id} />
                )}
              {x.decisao === "aceita" && flagLigada("VITE_SSO_FATO_EXECUCAO_DECLARADO_ENABLED") && (
                <IdentidadeFatoServico usuario={usuario} cliente={cliente} declaracao={x.id} />
              )}
              {flagLigada("VITE_SSO_RECONCILIACAO_SERVICO_MATERIAL_ENABLED") && (
                <ReconciliacaoServicoMaterial
                  usuario={usuario}
                  cliente={cliente}
                  servico={x.id}
                  os={x.os_id}
                />
              )}
            </li>
          ))}
        </ul>
      )}
      {lista.hasNextPage && (
        <button
          type="button"
          disabled={lista.isFetching}
          onClick={() => void lista.fetchNextPage()}
        >
          Mais declarações
        </button>
      )}
      {pendente === "invalido" && <p role="alert">Pedido ilegível; procure suporte.</p>}
      {pendente && pendente !== "invalido" && (
        <button type="button" disabled={comando.isPending} onClick={() => void enviar(pendente)}>
          Repetir mesmo pedido
        </button>
      )}
      {mensagem && <output>{mensagem}</output>}
    </section>
  );
}

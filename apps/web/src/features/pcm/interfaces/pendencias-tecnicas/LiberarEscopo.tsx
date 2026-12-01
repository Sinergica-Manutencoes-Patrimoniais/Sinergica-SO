import { useInfiniteQuery, useMutation, useQueryClient } from "@tanstack/react-query";
import { useRef, useState } from "react";
import { z } from "zod";
import { supabase } from "../../../../lib/supabase-client";
import { rotuloPergunta, useTextosPerguntas } from "./textos-perguntas";

// E01-S193 (fatia S2): "Liberar escopo" de um Item de Backlog, todo ou parte, numa chamada só
// (`pcm.sso_liberar_escopo_parcial_backlog`, migration 1923). O PCM marca as Pendências que vão ao
// Chamado; as demais continuam no Item. Nada vira OS nem tarefa Auvo: o Chamado nasce em Demanda.

const itemSchema = z
  .object({
    pendencia_id: z.string().guid(),
    pergunta: z.string(),
    estado: z.string(),
    revisao_atual: z.number().int().positive(),
    revisao_origem: z.number().int().positive(),
    situacao: z.string(),
  })
  .strict();
const pedidoSchema = z
  .object({
    requestId: z.string().guid(),
    clienteId: z.string().guid(),
    composicaoId: z.string().guid(),
    revisao: z.number().int().positive(),
    pendencias: z.array(z.string().guid()).min(1).max(100),
    chamadoId: z.string().guid(),
    titulo: z.string().min(1).max(200),
    descricao: z.string().max(10000),
    motivo: z.string().min(1).max(2000),
  })
  .strict();
type Pedido = z.infer<typeof pedidoSchema>;
const respostaSchema = z
  .object({
    requestId: z.string().guid(),
    composicaoId: z.string().guid(),
    chamadoId: z.string().guid(),
    numero: z.string(),
    parcelas: z
      .array(z.object({ pendenciaId: z.string().guid(), parcelaId: z.string().guid() }).strict())
      .min(1)
      .max(100),
    osCriada: z.literal(false),
    promocaoIntegral: z.literal(true),
    status: z.literal("demanda"),
    parcial: z.boolean(),
    composicaoLiberadaId: z.string().guid(),
    composicaoRestanteId: z.string().guid().nullable(),
  })
  .strict();

/** Mensagem final da liberação (pura, testável). O request_id e a composição devolvidos podem ser
 * os derivados da divisão no caminho parcial, por isso a conferência é pelo Chamado e pelas parcelas. */
export function mensagemLiberacao(r: { numero: string; parcial: boolean; parcelas: unknown[] }) {
  return r.parcial
    ? `Chamado ${r.numero} criado em Demanda com ${r.parcelas.length} Pendência(s); o restante continua no Item de Backlog. Nenhuma OS foi criada.`
    : `Chamado ${r.numero} criado em Demanda com o Item inteiro. Nenhuma OS foi criada.`;
}

export function LiberarEscopo({
  userId,
  clienteId,
  composicaoId,
  revisao,
}: {
  userId: string;
  clienteId: string;
  composicaoId: string;
  revisao: number;
}) {
  const cache = useQueryClient();
  const chave = `liberar-escopo-backlog:${JSON.stringify([userId, clienteId, composicaoId])}`;
  const trava = useRef(false);
  const [selecionadas, setSelecionadas] = useState<string[]>([]);
  const [titulo, setTitulo] = useState("");
  const [descricao, setDescricao] = useState("");
  const [motivo, setMotivo] = useState("");
  const [confirmacao, setConfirmacao] = useState<string | null>(null);
  const [aviso, setAviso] = useState("");
  const [pendente, setPendente] = useState<Pedido | "invalido" | null>(() => {
    try {
      const raw = sessionStorage.getItem(chave);
      if (!raw) return null;
      const p = pedidoSchema.parse(JSON.parse(raw));
      return p.clienteId === clienteId && p.composicaoId === composicaoId ? p : "invalido";
    } catch {
      return "invalido";
    }
  });
  async function conferirSessao() {
    const r = await supabase.auth.getUser();
    if (r.error || r.data.user?.id !== userId) throw new Error("Sessão alterada.");
  }
  const lista = useInfiniteQuery({
    queryKey: ["backlog-liberar-itens", userId, clienteId, composicaoId, revisao],
    initialPageParam: null as string | null,
    gcTime: 0,
    queryFn: async ({ pageParam, signal }) => {
      await conferirSessao();
      const { data, error } = await supabase
        .schema("pcm")
        .rpc("sso_listar_pendencias_sem_parcela", {
          p_composicao_id: composicaoId,
          p_apos: pageParam,
          p_limite: 20,
        })
        .abortSignal(signal);
      if (error) throw error;
      return z.array(itemSchema).max(20).parse(data);
    },
    getNextPageParam: (p) => (p.length === 20 ? p.at(-1)?.pendencia_id : undefined),
  });
  const linhas = lista.data?.pages.flat() ?? [];
  const textos = useTextosPerguntas(
    userId,
    clienteId,
    linhas.map((l) => l.pendencia_id),
  );
  const fotografia = JSON.stringify([
    userId,
    clienteId,
    composicaoId,
    revisao,
    [...selecionadas].sort(),
    titulo.trim(),
    descricao.trim(),
    motivo.trim(),
  ]);
  const confirmado = confirmacao === fotografia;
  const todas = linhas.length > 0 && !lista.hasNextPage && selecionadas.length === linhas.length;

  const envio = useMutation({
    mutationFn: async (p: Pedido) => {
      await conferirSessao();
      if (sessionStorage.getItem(chave) !== JSON.stringify(p))
        throw new Error("Tentativa divergente.");
      const { data, error } = await supabase
        .schema("pcm")
        .rpc("sso_liberar_escopo_parcial_backlog", {
          p_request_id: p.requestId,
          p_cliente_id: p.clienteId,
          p_composicao_id: p.composicaoId,
          p_expected_revision: p.revisao,
          p_pendencias: p.pendencias,
          p_chamado_id: p.chamadoId,
          p_titulo: p.titulo,
          p_descricao: p.descricao,
          p_motivo: p.motivo,
        });
      if (error) throw error;
      const r = respostaSchema.parse(data);
      const enviadas = new Set(p.pendencias.map((id) => id.toLowerCase()));
      if (
        r.chamadoId !== p.chamadoId ||
        r.parcelas.length !== p.pendencias.length ||
        r.parcelas.some((item) => !enviadas.has(item.pendenciaId.toLowerCase()))
      )
        throw new Error("Resposta divergente.");
      await conferirSessao();
      return r;
    },
    onSuccess: async (r, p) => {
      await Promise.all([
        cache.invalidateQueries({ queryKey: ["backlog-composicoes", userId, clienteId] }),
        cache.invalidateQueries({ queryKey: ["backlog-liberar-itens", userId, clienteId] }),
        cache.invalidateQueries({ queryKey: ["backlog-vinculo", userId, clienteId, composicaoId] }),
        cache.invalidateQueries({
          queryKey: ["backlog-composicao-direta", userId, clienteId, composicaoId],
        }),
        cache.invalidateQueries({ queryKey: ["operacao"] }),
      ]);
      try {
        if (sessionStorage.getItem(chave) !== JSON.stringify(p)) throw new Error();
        sessionStorage.removeItem(chave);
      } catch {
        setAviso("Liberação confirmada, mas a tentativa local não foi removida. Procure suporte.");
        return;
      }
      setPendente(null);
      setConfirmacao(null);
      setSelecionadas([]);
      setAviso(mensagemLiberacao(r));
    },
    onError: () =>
      setAviso(
        "Resultado não confirmado ou Item alterado. Repita a mesma tentativa ou procure suporte.",
      ),
    onSettled: () => {
      trava.current = false;
    },
  });
  const enviar = (p: Pedido) => {
    if (trava.current) return;
    trava.current = true;
    envio.mutate(p);
  };
  const iniciar = () => {
    if (pendente || trava.current || !confirmado) return;
    try {
      const p = pedidoSchema.parse({
        requestId: crypto.randomUUID(),
        clienteId,
        composicaoId,
        revisao,
        pendencias: [...selecionadas].sort(),
        chamadoId: crypto.randomUUID(),
        titulo: titulo.trim(),
        descricao: descricao.trim(),
        motivo: motivo.trim(),
      });
      if (sessionStorage.getItem(chave) !== null) throw new Error();
      sessionStorage.setItem(chave, JSON.stringify(p));
      setPendente(p);
      enviar(p);
    } catch {
      setAviso(
        "Marque ao menos uma Pendência e confira título, motivo e sessão. Nada foi enviado.",
      );
    }
  };

  return (
    <section aria-label="Liberar escopo">
      <h4>Liberar escopo ao Chamado</h4>
      <p>
        Marque as Pendências que vão ao Chamado. As não marcadas continuam neste Item de Backlog
        (que precisa ser repriorizado). O Chamado nasce em Demanda; nenhuma OS ou tarefa Auvo é
        criada.
      </p>
      {pendente === "invalido" && <p role="alert">Tentativa local ilegível. Procure suporte.</p>}
      {pendente && pendente !== "invalido" ? (
        <button type="button" disabled={envio.isPending} onClick={() => enviar(pendente)}>
          Repetir liberação
        </button>
      ) : (
        !pendente && (
          <form
            onSubmit={(e) => {
              e.preventDefault();
              iniciar();
            }}
          >
            {lista.isPending && <output>Carregando Pendências do Item…</output>}
            {lista.isError && (
              <p role="alert">
                Não foi possível carregar as Pendências do Item.{" "}
                <button type="button" onClick={() => void lista.refetch()}>
                  Tentar novamente
                </button>
              </p>
            )}
            <fieldset>
              <legend>Pendências do Item</legend>
              {linhas.map((item) => (
                <label key={item.pendencia_id}>
                  <input
                    type="checkbox"
                    checked={selecionadas.includes(item.pendencia_id)}
                    onChange={(e) => {
                      setConfirmacao(null);
                      setSelecionadas((atual) =>
                        e.target.checked
                          ? [...atual, item.pendencia_id]
                          : atual.filter((id) => id !== item.pendencia_id),
                      );
                    }}
                  />{" "}
                  Liberar{" "}
                  {rotuloPergunta(item.pergunta, textos.data?.get(item.pendencia_id.toLowerCase()))}{" "}
                  · {item.situacao}
                </label>
              ))}
              {lista.hasNextPage && (
                <button type="button" onClick={() => void lista.fetchNextPage()}>
                  Carregar mais Pendências
                </button>
              )}
            </fieldset>
            <p>
              {selecionadas.length} de {linhas.length} marcada(s)
              {todas ? " — liberação do Item inteiro" : ""}.
            </p>
            <label>
              Título do Chamado{" "}
              <input
                required
                maxLength={200}
                value={titulo}
                onChange={(e) => {
                  setTitulo(e.target.value);
                  setConfirmacao(null);
                }}
              />
            </label>
            <label>
              Descrição{" "}
              <textarea
                maxLength={10000}
                value={descricao}
                onChange={(e) => {
                  setDescricao(e.target.value);
                  setConfirmacao(null);
                }}
              />
            </label>
            <label>
              Motivo da liberação{" "}
              <input
                required
                maxLength={2000}
                value={motivo}
                onChange={(e) => {
                  setMotivo(e.target.value);
                  setConfirmacao(null);
                }}
              />
            </label>
            <label>
              <input
                type="checkbox"
                checked={confirmado}
                onChange={(e) => setConfirmacao(e.target.checked ? fotografia : null)}
              />{" "}
              Confirmo a liberação das Pendências marcadas
            </label>
            <button
              type="submit"
              disabled={!confirmado || envio.isPending || selecionadas.length < 1}
            >
              Liberar escopo
            </button>
          </form>
        )
      )}
      {aviso && <output>{aviso}</output>}
    </section>
  );
}

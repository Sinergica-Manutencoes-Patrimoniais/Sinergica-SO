import { RecursoNaoAtivado } from "@sinergica/ui";
import { useMutation, useQueryClient } from "@tanstack/react-query";
import { useRef, useState } from "react";
import { z } from "zod";
import { flagLigada } from "../../../../config/flags-sso";
import { supabase } from "../../../../lib/supabase-client";
import { itensMateriaisQueryKeys } from "../../application/itens-materiais-queries";
import {
  type ItemMaterial,
  publicarMateriaisNoPortal,
} from "../../infrastructure/supabase-itens-materiais-adapter";

const comandoSchema = z
  .object({
    requestId: z.string().guid(),
    listaId: z.string().guid(),
    expectedRevision: z.number().int().positive(),
    porItem: z.literal(true).optional(),
    linhas: z
      .array(
        z
          .object({
            descricao: z.string().min(1).max(1000),
            quantidade: z.string().min(1).max(100).nullable(),
            unidade: z.string().min(1).max(100).nullable(),
          })
          .strict(),
      )
      .min(1)
      .max(100),
  })
  .strict();
type Comando = z.infer<typeof comandoSchema>;
type Props = {
  usuario: string;
  cliente: string;
  ordemServico: string;
  listaId: string;
  revisao: number;
  itens?: Pick<ItemMaterial, "itemId" | "descricao" | "quantidade" | "unidade">[];
};

// O btrim(text) do PostgreSQL remove somente espaços U+0020.
function apararEspacos(valor: string | null) {
  return valor?.replace(/^ +| +$/g, "") ?? "";
}

export function PublicarPortal(props: Props) {
  if (
    !flagLigada("VITE_SSO_PUBLICAR_MATERIAIS_PORTAL_ENABLED") ||
    !flagLigada("VITE_SSO_PUBLICAR_MATERIAIS_MEDIADO_ENABLED")
  ) {
    return (
      <RecursoNaoAtivado
        recurso="Publicar materiais no portal"
        podeAdministrar={false}
        faltando={[
          "VITE_SSO_PUBLICAR_MATERIAIS_PORTAL_ENABLED",
          "VITE_SSO_PUBLICAR_MATERIAIS_MEDIADO_ENABLED",
        ]}
      />
    );
  }
  return (
    <Conteudo
      key={JSON.stringify([props.usuario, props.cliente, props.ordemServico, props.listaId])}
      {...props}
    />
  );
}
function Conteudo({ usuario, cliente, ordemServico, listaId, revisao, itens }: Props) {
  const cache = useQueryClient();
  const contexto = { usuario, cliente, ordemServico, listaId };
  const porItemHabilitado = flagLigada("VITE_SSO_PORTAL_MATERIAIS_POR_ITEM_ENABLED");
  const itensPublicos = porItemHabilitado ? itens : undefined;
  const chave = `sso-publicar-materiais:${usuario}:${cliente}:${ordemServico}:${listaId}`;
  const [texto, setTexto] = useState("");
  const [detalhes, setDetalhes] = useState<Record<number, { quantidade: string; unidade: string }>>(
    {},
  );
  const [confirmado, setConfirmado] = useState<string | null>(null);
  const [mensagem, setMensagem] = useState("");
  const trava = useRef(false);
  const [pendente, setPendente] = useState<Comando | "invalido" | null>(() => {
    try {
      const salvo = sessionStorage.getItem(chave);
      if (!salvo) return null;
      const pedido = comandoSchema.parse(JSON.parse(salvo));
      return pedido.listaId === listaId ? pedido : "invalido";
    } catch {
      return "invalido";
    }
  });
  const enviar = useMutation({
    mutationFn: async (pedido: Comando) => {
      const antes = await supabase.auth.getUser();
      if (
        antes.error ||
        antes.data.user?.id !== usuario ||
        sessionStorage.getItem(chave) !== JSON.stringify(pedido)
      )
        throw new Error("Sessão ou tentativa alterada.");
      if (!flagLigada("VITE_SSO_PUBLICAR_MATERIAIS_MEDIADO_ENABLED"))
        throw new Error("Publicação mediada indisponível.");
      if (pedido.porItem && !porItemHabilitado)
        throw new Error("Publicação por item indisponível.");
      await publicarMateriaisNoPortal(contexto, pedido);
    },
    onSuccess: async (_data, pedido) => {
      try {
        const atual = await supabase.auth.getUser();
        if (
          atual.error ||
          atual.data.user?.id !== usuario ||
          sessionStorage.getItem(chave) !== JSON.stringify(pedido)
        )
          throw new Error("Sessão ou tentativa alterada.");
        sessionStorage.removeItem(chave);
      } catch {
        setMensagem("Publicação salva; contate suporte para conferir a tentativa local.");
        return;
      }
      setPendente(null);
      setTexto("");
      setDetalhes({});
      setConfirmado(null);
      setMensagem("Versão pública publicada para o Cliente.");
      if (pedido.porItem) {
        await Promise.all([
          cache.invalidateQueries({ queryKey: itensMateriaisQueryKeys.raiz(contexto) }),
          cache.invalidateQueries({ queryKey: itensMateriaisQueryKeys.central(contexto) }),
        ]);
      }
    },
    onError: (erro, pedido) => {
      const codigo = erro && typeof erro === "object" && "code" in erro ? erro.code : null;
      if (
        pedido.porItem &&
        typeof codigo === "string" &&
        /^(22|23|42501$|55000$|40001$)/.test(codigo)
      ) {
        try {
          if (sessionStorage.getItem(chave) !== JSON.stringify(pedido))
            throw new Error("Tentativa alterada.");
          sessionStorage.removeItem(chave);
          setPendente(null);
          setConfirmado(null);
          setMensagem("A lista ou o acesso mudou. Confira os itens antes de publicar.");
          void cache.invalidateQueries({ queryKey: itensMateriaisQueryKeys.raiz(contexto) });
          return;
        } catch {
          setMensagem("Tentativa local alterada. Consulte suporte.");
          return;
        }
      }
      setMensagem("Resultado não confirmado. Repita a mesma tentativa; não crie outra publicação.");
    },
    onSettled: () => {
      trava.current = false;
    },
  });
  function registrar(pedido: Comando) {
    if (trava.current) return;
    try {
      const salvo = sessionStorage.getItem(chave);
      if (salvo !== null && salvo !== JSON.stringify(pedido))
        throw new Error("Tentativa divergente.");
      if (salvo === null && pendente) throw new Error("Tentativa ausente.");
      if (salvo === null) sessionStorage.setItem(chave, JSON.stringify(pedido));
    } catch {
      setMensagem("Não foi possível conferir a tentativa; publicação não enviada.");
      return;
    }
    trava.current = true;
    setPendente(pedido);
    setMensagem("");
    enviar.mutate(pedido);
  }
  const descricoes = texto
    .split(/\r?\n/)
    .map((v) => v.trim())
    .filter(Boolean);
  const ocorrencias = new Map<string, number>();
  const linhasEditaveis = descricoes.map((descricao) => {
    const ocorrencia = (ocorrencias.get(descricao) ?? 0) + 1;
    ocorrencias.set(descricao, ocorrencia);
    return { descricao, chave: JSON.stringify([descricao, ocorrencia]) };
  });
  const linhasPublicas = itensPublicos
    ? itensPublicos.map(({ descricao, quantidade, unidade }) => ({
        descricao: apararEspacos(descricao),
        quantidade: apararEspacos(quantidade) || null,
        unidade: apararEspacos(unidade) || null,
      }))
    : descricoes.map((descricao, indice) => ({
        descricao,
        quantidade: detalhes[indice]?.quantidade.trim() || null,
        unidade: detalhes[indice]?.unidade.trim() || null,
      }));
  const fotografia = JSON.stringify([
    usuario,
    cliente,
    ordemServico,
    listaId,
    revisao,
    itensPublicos?.map((item) => item.itemId),
    linhasPublicas,
  ]);
  function atualizarTexto(novoTexto: string) {
    const proximas = novoTexto
      .split(/\r?\n/)
      .map((v) => v.trim())
      .filter(Boolean);
    // Só transporta campos quando a descrição identifica uma única linha em ambas as versões.
    const contagem = (linhas: string[], linha: string) =>
      linhas.filter((valor) => valor === linha).length;
    setDetalhes((anteriores) => {
      const resultado: typeof anteriores = {};
      proximas.forEach((descricao, indice) => {
        if (contagem(proximas, descricao) !== 1 || contagem(descricoes, descricao) !== 1) return;
        const anterior = descricoes.indexOf(descricao);
        if (anteriores[anterior]) resultado[indice] = anteriores[anterior];
      });
      return resultado;
    });
    setTexto(novoTexto);
    setConfirmado(null);
  }
  return (
    <form
      onSubmit={(e) => {
        e.preventDefault();
        if (pendente || enviar.isPending || confirmado !== fotografia) return;
        try {
          const comando = comandoSchema.parse({
            requestId: crypto.randomUUID(),
            listaId,
            expectedRevision: revisao,
            porItem: itensPublicos ? true : undefined,
            linhas: linhasPublicas,
          });
          // Margem para os espaços acrescentados na representação JSONB do banco.
          if (new TextEncoder().encode(JSON.stringify(comando.linhas)).length > 64000) {
            setMensagem(
              "A lista pública é muito grande. Reduza as descrições ou divida o conteúdo antes de publicar.",
            );
            return;
          }
          registrar(comando);
        } catch {
          setMensagem("Informe de 1 a 100 linhas públicas válidas.");
        }
      }}
    >
      <h5>Publicar lista no Portal</h5>
      <fieldset disabled={!!pendente || enviar.isPending}>
        {itensPublicos ? (
          <>
            <p>
              Confira descrições, unidades e quantidades. A situação por item, o total adquirido e o
              saldo também serão visíveis ao Cliente.
            </p>
            <ul>
              {itensPublicos.map(({ itemId, descricao, quantidade, unidade }) => (
                <li key={itemId}>
                  {descricao}
                  {quantidade ? ` · ${quantidade}` : ""}
                  {unidade ? ` ${unidade}` : ""}
                </li>
              ))}
            </ul>
          </>
        ) : (
          <>
            <p>
              Redija uma descrição pública por linha. Não inclua custos, fornecedor interno,
              comprovantes ou informações privadas. Texto interno não é publicado automaticamente.
            </p>
            <label>
              Linhas públicas{" "}
              <textarea
                value={texto}
                onChange={(e) => atualizarTexto(e.target.value)}
                maxLength={60000}
              />
            </label>
            {descricoes.length > 0 && descricoes.length <= 100 && (
              <fieldset>
                <legend>Quantidades e unidades públicas opcionais</legend>
                <p>
                  Quantidades e unidades permanecem nas descrições únicas que não mudaram. Confira
                  novamente as linhas alteradas ou repetidas.
                </p>
                {linhasEditaveis.map(({ descricao, chave }, indice) => (
                  <div key={chave}>
                    <p>
                      {indice + 1}. {descricao}
                    </p>
                    <label>
                      Quantidade da linha {indice + 1}{" "}
                      <input
                        maxLength={100}
                        value={detalhes[indice]?.quantidade ?? ""}
                        onChange={(e) => {
                          setDetalhes((atual) => ({
                            ...atual,
                            [indice]: {
                              quantidade: e.target.value,
                              unidade: atual[indice]?.unidade ?? "",
                            },
                          }));
                          setConfirmado(null);
                        }}
                      />
                    </label>
                    <label>
                      Unidade da linha {indice + 1}{" "}
                      <input
                        maxLength={100}
                        value={detalhes[indice]?.unidade ?? ""}
                        onChange={(e) => {
                          setDetalhes((atual) => ({
                            ...atual,
                            [indice]: {
                              quantidade: atual[indice]?.quantidade ?? "",
                              unidade: e.target.value,
                            },
                          }));
                          setConfirmado(null);
                        }}
                      />
                    </label>
                  </div>
                ))}
              </fieldset>
            )}
          </>
        )}
        <label>
          <input
            type="checkbox"
            checked={confirmado === fotografia}
            onChange={(e) => setConfirmado(e.target.checked ? fotografia : null)}
          />{" "}
          Revisei cada linha e autorizo sua publicação ao Cliente.
        </label>
        <button type="submit" disabled={confirmado !== fotografia}>
          Publicar versão
        </button>
      </fieldset>
      {pendente === "invalido" && <p role="alert">Tentativa local ilegível. Contate suporte.</p>}
      {pendente && pendente !== "invalido" && (
        <button type="button" disabled={enviar.isPending} onClick={() => registrar(pendente)}>
          Repetir tentativa
        </button>
      )}
      {mensagem && <output>{mensagem}</output>}
    </form>
  );
}

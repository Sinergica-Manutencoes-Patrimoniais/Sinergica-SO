import { useState } from "react";
import { useOperarItemMaterialPortal } from "../application/portal-materiais-queries";
import type {
  ComandoItemPortal,
  ContextoMateriaisPortal,
} from "../domain/comando-item-material-portal";
import {
  type ItemMaterialPortal,
  operarItemMaterialPortal,
} from "../infrastructure/supabase-portal-itens-materiais-adapter";
import type { ListaPortal } from "../infrastructure/supabase-portal-materiais-adapter";

const estados: Record<ItemMaterialPortal["estado"], string> = {
  levantada: "Levantada",
  aguardando_aquisicao: "Aguardando aquisição",
  informada_disponivel: "Disponibilidade informada",
  parcial: "Parcial",
  indisponivel: "Indisponível",
  dispensada: "Dispensada",
  concluida: "Concluída",
};

const campo = {
  recebido: "Recebido",
  faltante: "Faltante",
  parcial: "Parcial",
  errado: "Incorreto",
};

export function ItensMateriaisPortal({
  lista,
  contexto,
}: {
  lista: ListaPortal;
  contexto: ContextoMateriaisPortal;
}) {
  const { enviar, pendente, mensagem, aguardando } = useOperarItemMaterialPortal(
    contexto,
    lista.id,
    operarItemMaterialPortal,
  );
  function registrar(itemId: string, situacao: ComandoItemPortal["situacao"]) {
    if (pendente || aguardando) return;
    enviar({
      requestId: crypto.randomUUID(),
      listaId: lista.id,
      itemId,
      expectedRevision: lista.revisao,
      situacao,
    });
  }

  return (
    <section aria-label="Situação dos materiais por item">
      <ul className="space-y-3">
        {lista.itens?.map((item, posicao) => {
          const linha = lista.linhas[posicao];
          if (!linha) return null;
          return (
            <li key={item.itemId} className="rounded-lg border border-line p-3">
              <p>
                <strong>{linha.descricao}</strong>
                {linha.quantidade ? ` · ${linha.quantidade}` : ""}
                {linha.unidade ? ` ${linha.unidade}` : ""}
                {" · "}
                {estados[item.estado]}
              </p>
              {item.informacao && (
                <p>
                  Informação {lista.responsavel === "cliente" ? "do Cliente" : "da Sinérgica"} ·{" "}
                  {estados[item.informacao]}
                </p>
              )}
              {item.campo && <p>Conferência em campo · {campo[item.campo]}</p>}
              {item.solicitado && (
                <p>Fornecimento solicitado{item.solicitada ? ` · ${item.solicitada}` : ""}</p>
              )}
              {item.adquirida !== null && (
                <p>
                  Adquirida · {item.adquirida} · Pendente · {item.saldo}
                </p>
              )}
              {item.podeDeclarar && (
                <DeclararDisponibilidade
                  key={lista.revisao}
                  descricao={linha.descricao}
                  bloqueado={!!pendente || aguardando}
                  registrar={(situacao) => registrar(item.itemId, situacao)}
                />
              )}
              {item.podeSolicitar && (
                <button
                  type="button"
                  disabled={!!pendente || aguardando}
                  aria-label={`Solicitar fornecimento de ${linha.descricao}`}
                  onClick={() => registrar(item.itemId, null)}
                >
                  Solicitar fornecimento{item.saldo === null ? "" : ` de ${item.saldo}`}
                </button>
              )}
            </li>
          );
        })}
      </ul>
      {pendente === "invalido" && <p role="alert">Tentativa local ilegível. Consulte suporte.</p>}
      {pendente && pendente !== "invalido" && (
        <button type="button" disabled={aguardando} onClick={() => enviar(pendente)}>
          Repetir confirmação por item
        </button>
      )}
      {mensagem && <output>{mensagem}</output>}
    </section>
  );
}

type Disponibilidade = NonNullable<ComandoItemPortal["situacao"]>;

function DeclararDisponibilidade({
  descricao,
  bloqueado,
  registrar,
}: {
  descricao: string;
  bloqueado: boolean;
  registrar: (situacao: Disponibilidade) => void;
}) {
  const [situacao, setSituacao] = useState<Disponibilidade | "">("");
  return (
    <form
      onSubmit={(e) => {
        e.preventDefault();
        if (situacao && !bloqueado) registrar(situacao);
      }}
    >
      <label>
        Disponibilidade de {descricao}{" "}
        <select
          required
          disabled={bloqueado}
          value={situacao}
          onChange={(e) => setSituacao(e.target.value as Disponibilidade | "")}
        >
          <option value="">Selecione</option>
          <option value="informada_disponivel">Disponível</option>
          <option value="parcial">Parcial</option>
          <option value="indisponivel">Indisponível</option>
        </select>
      </label>{" "}
      <button type="submit" disabled={!situacao || bloqueado}>
        Informar disponibilidade
      </button>
    </form>
  );
}

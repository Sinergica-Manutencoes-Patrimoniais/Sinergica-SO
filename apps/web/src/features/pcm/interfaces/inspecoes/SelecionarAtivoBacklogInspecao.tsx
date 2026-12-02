import { Button } from "@sinergica/ui";
import { useState } from "react";
import { usePesquisaEstrutura } from "../../application/pesquisa-estrutura-queries";
import type { AlvoBacklogInspecao } from "../../application/qualidade-queries";
import { supabasePesquisaEstruturaAdapter } from "../../infrastructure/supabase-pesquisa-estrutura-adapter";

export function SelecionarAtivoBacklogInspecao({
  userId,
  clienteId,
  identificacao,
  onSelecionar,
}: {
  userId: string;
  clienteId: string;
  identificacao: string | null;
  onSelecionar: (alvo: AlvoBacklogInspecao | null) => void;
}) {
  const [busca, setBusca] = useState(identificacao?.slice(0, 200) ?? "");
  const [selecionado, setSelecionado] = useState<{ chave: string; nome: string } | null>(null);
  const consulta = usePesquisaEstrutura(supabasePesquisaEstruturaAdapter, {
    usuario: selecionado ? "" : userId,
    clienteId,
    busca: busca.trim(),
    tipo: "",
    contexto: null,
  });
  const ativos = (consulta.data?.pages.flat() ?? []).filter(
    ({ tipo }) => tipo !== "area" && tipo !== "local",
  );
  return (
    <div className="mb-3 space-y-2">
      {selecionado ? (
        <div className="flex items-center justify-between gap-2">
          <p className="text-caption">Ativo selecionado · {selecionado.nome}</p>
          <Button
            variant="secondary"
            onClick={() => {
              setSelecionado(null);
              onSelecionar(null);
            }}
          >
            Trocar ativo
          </Button>
        </div>
      ) : (
        <>
          <label className="block text-caption font-semibold">
            Buscar ativo do Cliente
            <input
              type="search"
              value={busca}
              maxLength={200}
              onChange={(event) => setBusca(event.target.value)}
              className="input w-full"
            />
          </label>
          {consulta.isPending && <output>Buscando ativos…</output>}
          {consulta.isError && <p role="alert">Não foi possível buscar ativos do Cliente.</p>}
          {consulta.isSuccess && ativos.length === 0 && !consulta.hasNextPage && (
            <output>Nenhum ativo encontrado nesta busca.</output>
          )}
          {ativos.length > 0 && (
            <div className="flex flex-wrap gap-2">
              {ativos.map((ativo) => (
                <Button
                  key={ativo.chave}
                  variant="secondary"
                  onClick={() => {
                    const alvoTipo =
                      ativo.tipo === "grupo_quantitativo"
                        ? "grupo"
                        : ativo.tipo === "sistema"
                          ? "sistema"
                          : "componente";
                    setSelecionado(ativo);
                    onSelecionar({ alvoTipo, alvoId: ativo.id });
                  }}
                >
                  {ativo.nome}
                  {ativo.codigo && ativo.codigo !== ativo.nome ? ` · ${ativo.codigo}` : ""}
                </Button>
              ))}
            </div>
          )}
          {consulta.hasNextPage && (
            <Button
              variant="secondary"
              loading={consulta.isFetchingNextPage}
              onClick={() => void consulta.fetchNextPage()}
            >
              Buscar mais ativos
            </Button>
          )}
        </>
      )}
    </div>
  );
}

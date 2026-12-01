import { Button } from "@sinergica/ui";
import { useState } from "react";
import type { MembroInicialVisita } from "../../application/visitas-gateway";
import { useEquipeInicialVisita } from "../../application/visitas-queries";
import { selecionarEquipeNovaVisita } from "../../infrastructure/supabase-visitas-adapter";

export interface PessoaEquipeInicial extends MembroInicialVisita {
  nome: string;
}

export function EquipeNovaVisita({
  userId,
  clienteId,
  equipe,
  adicionar,
  cancelar,
}: {
  userId: string;
  clienteId: string;
  equipe: PessoaEquipeInicial[];
  adicionar: (pessoa: PessoaEquipeInicial) => void;
  cancelar: () => void;
}) {
  const [busca, setBusca] = useState("");
  const [selecionado, setSelecionado] = useState("");
  const [papel, setPapel] = useState("");
  const consulta = useEquipeInicialVisita(
    userId,
    clienteId,
    busca.trim(),
    selecionarEquipeNovaVisita,
  );
  const pessoas = (consulta.data?.pages.flat() ?? []).filter(
    (pessoa) => !equipe.some((membro) => membro.funcionarioId === pessoa.id),
  );
  const pessoa = pessoas.find((opcao) => opcao.id === selecionado);
  const carregando = consulta.isPending || consulta.isPlaceholderData;

  return (
    <fieldset className="space-y-2">
      <legend>Adicionar à equipe</legend>
      <label className="block">
        Buscar funcionário
        <input
          className="input"
          type="search"
          maxLength={120}
          value={busca}
          onChange={(e) => {
            setBusca(e.target.value);
            setSelecionado("");
          }}
        />
      </label>
      {carregando && <output>Buscando funcionários…</output>}
      {consulta.isError && (
        <p role="alert">
          Não foi possível buscar funcionários.{" "}
          <Button variant="secondary" type="button" onClick={() => void consulta.refetch()}>
            Tentar novamente
          </Button>
        </p>
      )}
      {!carregando && !consulta.isError && pessoas.length === 0 && (
        <p>Nenhum funcionário encontrado nesta lista.</p>
      )}
      <label className="block">
        Funcionário
        <select
          className="input"
          value={selecionado}
          disabled={carregando || consulta.isError}
          onChange={(e) => setSelecionado(e.target.value)}
        >
          <option value="">Selecione uma pessoa</option>
          {pessoas.map((opcao) => (
            <option key={opcao.id} value={opcao.id}>
              {opcao.nome}
            </option>
          ))}
        </select>
      </label>
      {consulta.hasNextPage && !carregando && (
        <Button
          variant="secondary"
          type="button"
          disabled={consulta.isFetching}
          onClick={() => void consulta.fetchNextPage()}
        >
          Mais funcionários
        </Button>
      )}
      <label className="block">
        Papel na Visita
        <input
          className="input"
          maxLength={120}
          value={papel}
          onChange={(e) => setPapel(e.target.value)}
        />
      </label>
      <Button
        type="button"
        disabled={!pessoa || !papel.trim() || carregando || consulta.isError}
        onClick={() => {
          if (pessoa)
            adicionar({ funcionarioId: pessoa.id, nome: pessoa.nome, papel: papel.trim() });
        }}
      >
        Incluir na equipe
      </Button>{" "}
      <Button type="button" variant="secondary" onClick={cancelar}>
        Cancelar inclusão
      </Button>
    </fieldset>
  );
}

import { Button, Select } from "@sinergica/ui";
import { useId, useState } from "react";
import { useOrigensPropostaFaturavel } from "../../application/origens-proposta-faturavel-queries";
import type {
  OrigemPropostaFaturavel,
  TipoOrigemProposta,
} from "../../application/origens-proposta-faturavel-queries";
import { listarOrigensPropostaFaturavel } from "../../infrastructure/supabase-origens-proposta-faturavel";

export function SelecionarOrigemProposta({
  usuario,
  cliente,
  tipo,
  selecionada,
  onSelecionar,
  disabled,
}: {
  usuario: string;
  cliente: string;
  tipo: TipoOrigemProposta;
  selecionada: string | undefined;
  onSelecionar: (origem: OrigemPropostaFaturavel | null) => void;
  disabled?: boolean;
}) {
  const [busca, setBusca] = useState("");
  const seletorId = useId();
  const consulta = useOrigensPropostaFaturavel(
    listarOrigensPropostaFaturavel,
    usuario,
    cliente,
    tipo,
    busca.trim(),
  );
  const origens = consulta.isError ? [] : (consulta.data?.pages.flat() ?? []);
  const formato = new Intl.DateTimeFormat("pt-BR", { dateStyle: "short", timeStyle: "short" });
  return (
    <div className="space-y-2">
      <label className="block">
        Buscar pelo número da OS
        <input
          className="input"
          value={busca}
          maxLength={80}
          disabled={disabled}
          onChange={(evento) => {
            setBusca(evento.target.value);
            onSelecionar(null);
          }}
        />
      </label>
      <label className="block" htmlFor={seletorId}>
        OS e proposta aceita
        <Select
          id={seletorId}
          required
          disabled={disabled || consulta.isPending || consulta.isError}
          value={selecionada ?? ""}
          onChange={(evento) =>
            onSelecionar(origens.find((origem) => origem.id === evento.target.value) ?? null)
          }
        >
          <option value="">Selecione a origem</option>
          {origens.map((origem) => (
            <option key={origem.id} value={origem.id}>
              {origem.os_numero} — proposta de {formato.format(new Date(origem.publicada_em))},
              versão {origem.versao}
            </option>
          ))}
        </Select>
      </label>
      {consulta.isPending && <output>Consultando origens…</output>}
      {consulta.isError && (
        <p role="alert">
          Origens indisponíveis ou sem permissão.{" "}
          <Button type="button" variant="secondary" onClick={() => void consulta.refetch()}>
            Reconsultar origens
          </Button>
        </p>
      )}
      {consulta.isSuccess && origens.length === 0 && (
        <p>Nenhuma proposta aceita elegível para esta seleção.</p>
      )}
      {consulta.hasNextPage && (
        <Button
          type="button"
          variant="secondary"
          disabled={consulta.isFetching || disabled}
          onClick={() => void consulta.fetchNextPage()}
        >
          Mais origens
        </Button>
      )}
    </div>
  );
}

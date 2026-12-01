import { AvisoFalhaConsulta, Button, Select } from "@sinergica/ui";
import { useId, useState } from "react";
import type { ClienteFaturavel } from "../application/faturaveis-queries";
import { FilaFaturaveis } from "../interfaces/faturaveis/FilaFaturaveis";

type Props = {
  usuario: string | undefined;
  clientes: ClienteFaturavel[];
  verificando: boolean;
  carregandoMais: boolean;
  onCarregarMais?: () => void;
  onTentarNovamente?: () => void;
};

export function FaturaveisPage({
  usuario,
  clientes,
  verificando,
  carregandoMais,
  onCarregarMais,
  onTentarNovamente,
}: Props) {
  const [clienteId, setClienteId] = useState("");
  const seletorId = useId();
  const cliente = clientes.find((item) => item.id === clienteId);

  if (verificando) return <output>Verificando acesso à fila A Faturar…</output>;
  if (onTentarNovamente) {
    return (
      <AvisoFalhaConsulta onTentarNovamente={onTentarNovamente}>
        Não foi possível verificar o acesso à fila A Faturar.
      </AvisoFalhaConsulta>
    );
  }
  if (!usuario || clientes.length === 0) {
    return <h1 className="text-lg font-semibold text-ink">Acesso restrito</h1>;
  }
  return (
    <div className="space-y-4">
      <label htmlFor={seletorId} className="block max-w-sm space-y-1 text-body font-medium">
        Cliente
        <Select
          id={seletorId}
          value={cliente?.id ?? ""}
          onChange={(event) => setClienteId(event.target.value)}
        >
          <option value="">Selecione o Cliente</option>
          {clientes
            .slice()
            .sort((a, b) => a.nome.localeCompare(b.nome, "pt-BR"))
            .map((item) => (
              <option key={item.id} value={item.id}>
                {item.nome}
              </option>
            ))}
        </Select>
      </label>
      {onCarregarMais && (
        <Button
          type="button"
          variant="secondary"
          disabled={carregandoMais}
          onClick={onCarregarMais}
        >
          {carregandoMais ? "Carregando Clientes…" : "Carregar mais Clientes"}
        </Button>
      )}
      {cliente ? (
        <FilaFaturaveis usuario={usuario} cliente={cliente.id} />
      ) : (
        <p className="text-body text-ink-2">
          Selecione um Cliente para consultar a fila A Faturar.
        </p>
      )}
    </div>
  );
}

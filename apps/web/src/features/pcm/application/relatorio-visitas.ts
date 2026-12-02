export interface VisitaRelatorio {
  id: string;
  clienteId: string;
  dia: string;
  horaInicio: string;
  estado: string;
  natureza: string;
  osIds: string[];
  equipeIds: string[];
}

export interface VisitasRelatorioGateway {
  listar(filtros: {
    inicio: string;
    fim: string;
    clienteId?: string;
    signal?: AbortSignal;
  }): Promise<VisitaRelatorio[]>;
}

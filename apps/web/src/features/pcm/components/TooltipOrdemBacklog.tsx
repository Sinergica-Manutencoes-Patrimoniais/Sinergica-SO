import { Tooltip } from "@sinergica/ui";
import { type ReactNode, useState } from "react";
import type { OperacaoGateway } from "../application/operacao-gateway";
import { mesclarDetalhe, useDetalheOperacao } from "../application/operacao-queries";
import type { OrdemServicoOperacional } from "../domain/ordens-servico";
import { resumoTooltipOrdem } from "../domain/ordens-servico";

/**
 * E00-S32 (defeito do Backlog GUT): a fila do Backlog vem do read model paginado (ADR-0021), que
 * traz só a projeção mínima — sem Descrição nem Observação (`resumoParaOrdem`). O tooltip busca o
 * detalhe do item sob demanda, na primeira vez que o ponteiro ou o foco chegam à linha, e mescla
 * no resumo. Sem `gateway` (fila carregada fora do feed, já com descrição) não busca nada.
 */
export function TooltipOrdemBacklog({
  ordem,
  gateway,
  children,
}: {
  ordem: OrdemServicoOperacional;
  gateway?: OperacaoGateway;
  children: ReactNode;
}) {
  const [interessado, setInteressado] = useState(false);
  const detalhe = useDetalheOperacao(
    gateway as OperacaoGateway,
    ordem.id,
    Boolean(gateway) && interessado,
  );
  const marcarInteresse = () => {
    if (!interessado) setInteressado(true);
  };
  return (
    // `contents`: o invólucro não entra no layout (o `divide-y` da fila continua nas linhas);
    // `pointerover`/`focus` borbulham do conteúdo até aqui.
    <div className="contents" onPointerOver={marcarInteresse} onFocus={marcarInteresse}>
      <Tooltip content={resumoTooltipOrdem(mesclarDetalhe(ordem, detalhe.data))}>
        {children}
      </Tooltip>
    </div>
  );
}

# E01-S212 — Intervalo e equipe na criação da Visita

**Owner** Codex. **Origem** VIS-01 do Caderno de Teste de Negócio de 01/12/2026.

## Aceite

- **AC-1** — Ao criar uma Visita de 08h a 17h com intervalo de 12h a 13h e equipe, o rascunho persiste os horários e os vínculos, e o detalhe mostra o intervalo de uma hora e oito horas líquidas de janela.
- **AC-2** — Fim da Visita anterior ou igual ao início, limite ausente, fim do intervalo anterior ou igual ao início, ou intervalo fora da janela são recusados.
- **AC-3** — A criação, a busca de pessoas e o acesso ao detalhe respeitam a permissão do Cliente. Se um vínculo falhar, a Visita inteira permanece por criar.
- **AC-4** — Criar sem intervalo ou equipe continua disponível. Repetir a mesma tentativa, consultar seu recibo ou cancelá-la preserva o pedido completo, sem duplicar Visita ou vínculos.

O intervalo é opcional, estritamente interno à janela e acompanha seu início em uma reprogramação. A equipe usa o cadastro de funcionários ativos e o papel de cada pessoa na Visita. Esta entrega cobre a criação e a leitura do rascunho. A composição de OS, as regras semanais de capacidade e a integração Auvo seguem seus fluxos próprios.

# E01-S213 — Relatórios da operação com Visita

**AC-1 (REL-01):** Dada uma Visita com três OS vigentes, ao consultar a data civil e a equipe da Visita, o Planejamento mostra as três OS uma vez, inclusive as em execução e finalizadas. Execução usa o mesmo recorte com o status de cada OS.

**AC-2 (REL-01):** Ao finalizar no PCM uma OS sem check-out, o Relatório do Dia conta a finalização no dia civil da transição. Planejado × executado usa as OS da Visita e conserva os agendamentos legados de OS sem vínculo vigente visível.

**AC-3 (REL-02):** Ao gerar o Relatório do Cliente por período, aparecem as OS finalizadas no recorte e as Visitas programadas a partir da data inicial. Visitas canceladas, rascunhos e Visitas fora da concessão do ator não entram.

**AC-4:** O banco mantém o carimbo da finalização durante outras edições e o retira na reabertura. Para OS historicamente finalizadas sem carimbo, a data do check-out continua disponível.

As saídas existentes (tela, PDF, texto e publicação do relatório do Cliente) mantêm seu formato. Motivos de adiamento, novos indicadores e mudanças de acesso ao Portal ficam fora desta correção. Decisão técnica no [ADR-1714](../../docs/adr/1714-relatorios-visita-finalizacao-pcm.md).

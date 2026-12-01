---
name: adr-1706
description: Opções de Cliente para o seletor da fila A Faturar.
alwaysApply: false
---

# Clientes da fila A Faturar

E01-S182 · FIN-01. A fila exige a capacidade `faturavel.efetivar` por Cliente.
A listagem de `pcm.clientes` segue a RLS do PCM, portanto um usuário Financeiro
pode estar autorizado a operar a fila sem conseguir descobrir o Cliente por
essa listagem.

A RPC `financeiro.sso_listar_clientes_faturaveis` devolve apenas ID e nome dos
Clientes autorizados para o usuário da sessão. A consulta usa
`config.sso_autorizar_acao` a cada chamada, inclusive depois de revogar uma
concessão com a sessão ainda ativa. A RPC usa `SECURITY DEFINER` com
`search_path` vazio, execução exclusiva de `authenticated` e páginas de até
100 Clientes por cursor de ID. A visibilidade do menu e o seletor usam o mesmo
resultado. A fila continua autorizando as operações nas RPCs que já utiliza.

A migração é aditiva. O código publicado anteriormente pode continuar em uso.
Se a RPC estiver indisponível, o menu fica oculto e o acesso direto informa
a falha de consulta. O retorno é reverter o frontend e remover a RPC numa
migração posterior.

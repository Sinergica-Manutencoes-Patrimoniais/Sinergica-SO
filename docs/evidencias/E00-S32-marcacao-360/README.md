# Marcação do cliente na faixa da Visão 360

Capturas do `header[aria-label="Contexto do cliente"]` no Chromium do Playwright, contra o Supabase local com seed fictício, depois de criar uma marcação e atribuí-la ao cliente (fluxo do `clientes-marcacoes.spec.ts`). "Antes" é a `main` (1993fa62); "depois" é esta branch.

| Largura | Antes | Depois |
| --- | --- | --- |
| 1280 px | [Captura](antes-1280.png): sem marcação; "Auvo" cortado na borda | [Captura](depois-1280.png): marcação ao lado da situação; faixa em duas linhas, nada cortado |
| 1680 px | [Captura](antes-1680.png): sem marcação | [Captura](depois-1680.png): marcação ao lado da situação, linha única |

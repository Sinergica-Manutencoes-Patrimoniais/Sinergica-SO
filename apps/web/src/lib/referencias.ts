/** Mantém o número canônico no dado e reduz apenas o sufixo de OS gerado pelo Chamado. */
export function numeroOsParaExibicao(numero: string): string {
  return numero.replace(
    /(-OS-)([\da-f]{8})-[\da-f]{4}-[\da-f]{4}-[\da-f]{4}-[\da-f]{12}$/i,
    "$1$2",
  );
}

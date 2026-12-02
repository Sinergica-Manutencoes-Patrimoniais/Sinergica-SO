/** Reduz a referência visual de uma OS do Chamado. O número canônico continua no dado. */
export function numeroOsParaExibicao(numero: string): string {
  return numero.replace(
    /(-OS-)([\da-f]{8})-[\da-f]{4}-[\da-f]{4}-[\da-f]{4}-[\da-f]{8}([\da-f]{4})$/i,
    "$1$2…$3",
  );
}

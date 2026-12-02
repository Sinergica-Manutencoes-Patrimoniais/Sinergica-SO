/** Interpreta moeda pt-BR sem usar ponto flutuante. */
export function valorReaisParaCentavos(
  valor: string,
  limite = 1_000_000_000_000,
  { arredondar = false } = {},
): number | null {
  const texto = valor.trim();
  if (
    texto.length > 24 ||
    !/^(?:0|[1-9]\d*|[1-9]\d{0,2}(?:\.\d{3})+)(?:,\d+)?$/.test(texto) ||
    !Number.isSafeInteger(limite) ||
    limite < 0
  )
    return null;
  const [inteiro = "", decimal = ""] = texto.split(",");
  if (!arredondar && decimal.length > 2) return null;
  const ajuste = decimal[2] && decimal[2] >= "5" ? 1n : 0n;
  const centavos =
    BigInt(inteiro.replace(/\./g, "")) * 100n + BigInt(decimal.slice(0, 2).padEnd(2, "0")) + ajuste;
  return centavos <= BigInt(limite) ? Number(centavos) : null;
}

/** Entrada legível correspondente a centavos já calculados pelo servidor ou domínio. */
export function centavosParaEntradaReais(centavos: string): string {
  if (!/^(?:0|[1-9]\d*)$/.test(centavos)) throw new Error("Centavos inválidos.");
  const valor = BigInt(centavos);
  return `${valor / 100n},${(valor % 100n).toString().padStart(2, "0")}`;
}

const formatadorInteiro = new Intl.NumberFormat("pt-BR");

/** Formata centavos inteiros sem arredondar montantes grandes. */
export function formatarCentavosEmReais(centavos: number | string | bigint): string {
  const valor = BigInt(centavos);
  const absoluto = valor < 0n ? -valor : valor;
  const reais = formatadorInteiro.format(absoluto / 100n);
  const fracao = (absoluto % 100n).toString().padStart(2, "0");
  return `${valor < 0n ? "-" : ""}R$ ${reais},${fracao}`;
}

import { supabase } from "../../../lib/supabase-client";

export async function lerReferenciasOs(clienteId: string, ids: string[], signal: AbortSignal) {
  const numeros = new Map<string, string>();
  for (let i = 0; i < ids.length; i += 50) {
    const { data, error } = await supabase
      .schema("pcm")
      .from("ordens_servico")
      .select("id,numero")
      .eq("client_id", clienteId)
      .is("deleted_at", null)
      .in("id", ids.slice(i, i + 50))
      .abortSignal(signal);
    if (error) throw error;
    for (const linha of data ?? []) {
      if (typeof linha.id === "string" && typeof linha.numero === "string")
        numeros.set(linha.id, linha.numero);
    }
  }
  return numeros;
}
export async function lerNomesTecnicos(ids: string[], signal: AbortSignal) {
  const nomes = new Map<string, string>();
  for (let i = 0; i < ids.length; i += 50) {
    const { data, error } = await supabase
      .schema("pcm")
      .from("funcionarios")
      .select("id,nome")
      .in("id", ids.slice(i, i + 50))
      .abortSignal(signal);
    if (error) throw error;
    for (const linha of data ?? []) {
      if (typeof linha.id === "string" && typeof linha.nome === "string")
        nomes.set(linha.id, linha.nome);
    }
  }
  return nomes;
}

export async function lerNomesAtores(ids: string[], signal: AbortSignal) {
  const nomes = new Map<string, string>();
  for (let i = 0; i < ids.length; i += 50) {
    const { data, error } = await supabase
      .schema("config")
      .from("usuarios")
      .select("user_id,nome")
      .in("user_id", ids.slice(i, i + 50))
      .abortSignal(signal);
    if (error) throw error;
    for (const linha of data ?? []) {
      if (typeof linha.user_id === "string" && typeof linha.nome === "string")
        nomes.set(linha.user_id, linha.nome);
    }
  }
  return nomes;
}

export async function lerNomesRotinas(planoId: string, ids: string[], signal: AbortSignal) {
  const nomes = new Map<string, string>();
  for (let i = 0; i < ids.length; i += 50) {
    const { data, error } = await supabase
      .schema("pcm")
      .from("rotinas_manutencao")
      .select("id,nome")
      .eq("plano_id", planoId)
      .in("id", ids.slice(i, i + 50))
      .abortSignal(signal);
    if (error) throw error;
    for (const linha of data ?? []) {
      if (typeof linha.id === "string" && typeof linha.nome === "string")
        nomes.set(linha.id, linha.nome);
    }
  }
  return nomes;
}

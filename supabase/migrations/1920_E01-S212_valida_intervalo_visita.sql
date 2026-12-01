-- Validação separada para liberar o lock exclusivo adquirido na migration 1919.
alter table pcm.visitas validate constraint visita_intervalo_dentro_da_janela;

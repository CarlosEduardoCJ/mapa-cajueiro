// Ferramentas do módulo Financeiro do painel.
// IMPORTANTE: as regras (vencimento, tolerância, quem fica oculto, valores) ficam no BANCO.
// Aqui só formatamos o que o banco devolve e chamamos as funções autorizadas.
import { supabase } from './supabase.js';
import { mensagemAmigavel } from './erros.js';

// O módulo só aparece onde a variável VITE_FINANCEIRO_HABILITADO = "sim".
// Na prévia da Vercel e na produção ela NÃO existe: as telas ficam desligadas e não falam
// com o banco de produção. Ligar só depois da homologação e com aprovação do responsável.
export const FINANCEIRO_HABILITADO = import.meta.env.VITE_FINANCEIRO_HABILITADO === 'sim';

// ---------- dinheiro (o banco guarda tudo em centavos) ----------
const formatoReais = new Intl.NumberFormat('pt-BR', { style: 'currency', currency: 'BRL' });

export function reais(centavos) {
  if (centavos === null || centavos === undefined) return '—';
  return formatoReais.format(Number(centavos) / 100);
}

// "50" / "50,00" / "1.250,90" → 5000 / 5000 / 125090. Texto inválido → null.
export function paraCentavos(texto) {
  const limpo = String(texto ?? '').trim().replace(/\s|R\$/g, '').replace(/\./g, '').replace(',', '.');
  if (!/^\d+(\.\d{1,2})?$/.test(limpo)) return null;
  return Math.round(Number(limpo) * 100);
}

export function centavosParaTexto(centavos) {
  if (centavos === null || centavos === undefined) return '';
  return (Number(centavos) / 100).toFixed(2).replace('.', ',');
}

// ---------- datas ----------
// Data do banco (AAAA-MM-DD) para DD/MM/AAAA, sem mexer em fuso
export function dataBR(iso) {
  if (!iso) return '—';
  const [a, m, d] = String(iso).slice(0, 10).split('-');
  return `${d}/${m}/${a}`;
}

// Data e hora de um registro (timestamptz) mostradas no horário de Fortaleza
export function dataHoraBR(ts) {
  if (!ts) return '—';
  return new Date(ts).toLocaleString('pt-BR', { timeZone: 'America/Fortaleza', dateStyle: 'short', timeStyle: 'short' });
}

// Hoje no fuso da cobrança (só para preencher campos; quem decide é o banco)
export function hojeFortaleza() {
  return new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Fortaleza' }).format(new Date());
}

// Dia do pagamento informado no formulário → momento enviado ao banco.
// Dia anterior: meio-dia em Fortaleza (evita que o "dia 10" vire 9 ou 11 por causa do fuso).
// Hoje: o horário de agora (meio-dia de hoje ainda pode estar no futuro, e o banco recusa data futura).
export function diaParaMomento(iso) {
  if (iso === hojeFortaleza()) return new Date().toISOString();
  return `${iso}T12:00:00-03:00`;
}

// ---------- situações (calculadas pelo banco em fin_situacao_locais) ----------
export const SITUACOES = {
  em_dia: { rotulo: 'Em dia', cor: '#1E7B34', fundo: '#E3F6E7', explica: 'Pago e dentro do período.' },
  em_tolerancia: { rotulo: 'Em tolerância', cor: '#7A5600', fundo: '#FFF1C2', explica: 'Venceu há até 3 dias. Ainda aparece no site.' },
  suspensa: { rotulo: 'Suspensa', cor: '#9A2B2B', fundo: '#FBE6E6', explica: 'Venceu há mais de 3 dias. Sai do site quando a cobrança estiver ligada.' },
  aguardando_pagamento: { rotulo: 'Aguardando 1º pagamento', cor: '#9A2B2B', fundo: '#FBE6E6', explica: 'Assinatura criada, mas nenhum pagamento confirmado.' },
  cortesia: { rotulo: 'Cortesia', cor: '#1550A8', fundo: '#E4EEFB', explica: 'Período grátis concedido pela equipe.' },
  isento: { rotulo: 'Isento', cor: '#3E4C5E', fundo: '#EDF0F4', explica: 'Não paga (ponto turístico não comercial ou serviço público).' },
  sem_assinatura: { rotulo: 'Sem assinatura', cor: '#3E4C5E', fundo: '#EDF0F4', explica: 'Nunca teve assinatura nem cortesia.' },
  cancelada_no_periodo: { rotulo: 'Cancelada (no período pago)', cor: '#7A5600', fundo: '#FFF1C2', explica: 'Cancelada, mas fica até o fim do período já pago.' },
  encerrada: { rotulo: 'Encerrada', cor: '#3E4C5E', fundo: '#EDF0F4', explica: 'Cancelada e o período pago já acabou.' },
};

export const SITUACOES_COBRANCA = {
  pendente: { rotulo: 'Pendente', cor: '#1550A8', fundo: '#E4EEFB' },
  vencida: { rotulo: 'Vencida', cor: '#9A2B2B', fundo: '#FBE6E6' },
  paga: { rotulo: 'Paga', cor: '#1E7B34', fundo: '#E3F6E7' },
  cancelada: { rotulo: 'Cancelada', cor: '#3E4C5E', fundo: '#EDF0F4' },
  estornada: { rotulo: 'Estornada', cor: '#7A5600', fundo: '#FFF1C2' },
};

export const FORMAS = [
  { valor: 'pix', rotulo: 'Pix' },
  { valor: 'dinheiro', rotulo: 'Dinheiro' },
  { valor: 'transferencia', rotulo: 'Transferência' },
  { valor: 'boleto', rotulo: 'Boleto' },
  { valor: 'cartao', rotulo: 'Cartão' },
  { valor: 'outro', rotulo: 'Outro' },
];

export const PERIODOS = [
  { meses: 1, rotulo: 'Mensal' },
  { meses: 3, rotulo: 'Trimestral' },
  { meses: 6, rotulo: 'Semestral' },
  { meses: 12, rotulo: 'Anual' },
];

// ---------- chave de operação (contra clique duplo e reenvio) ----------
// Cada formulário aberto ganha UMA chave. Tentar de novo usa a MESMA chave:
// o banco reconhece e não duplica. Fechar e abrir o formulário gera outra.
export function chaveNova() {
  if (globalThis.crypto?.randomUUID) return globalThis.crypto.randomUUID();
  return `op-${Date.now()}-${Math.random().toString(36).slice(2, 12)}`;
}

// ---------- chamada às funções do banco ----------
// Devolve { ok, dados, erro, incerto }.
//   ok=true      → o banco confirmou;
//   incerto=true → a resposta não chegou (internet): NÃO sabemos se gravou.
//                  A tela pede para tentar de novo com a mesma chave.
// Mensagens que as funções financeiras escrevem (em português) aparecem como estão;
// erros técnicos viram a mensagem amigável do painel.
export async function chamar(funcao, parametros, acao = 'concluir') {
  let resposta;
  try {
    resposta = await supabase.rpc(funcao, parametros);
  } catch (e) {
    return { ok: false, incerto: true, erro: textoIncerto(acao), bruto: e };
  }
  const { data, error } = resposta;
  if (!error) return { ok: true, dados: data };
  const texto = String(error.message || '');
  if (/failed to fetch|network|load failed|fetch/i.test(texto) && !error.code) {
    return { ok: false, incerto: true, erro: textoIncerto(acao), bruto: error };
  }
  // P0001 = mensagem escrita pelas nossas funções; 42501 = permissão; 23505 = chave já usada
  if (['P0001', '42501', '23505', '22023'].includes(error.code) && texto && !/permission denied/i.test(texto)) {
    return { ok: false, erro: texto, bruto: error };
  }
  return { ok: false, erro: mensagemAmigavel(error, acao), bruto: error };
}

function textoIncerto(acao) {
  return `A resposta do servidor não chegou, então não dá para saber se foi possível ${acao}. ` +
    'Confira a sua internet e clique de novo no mesmo botão: o pedido não será duplicado.';
}

// Leitura simples com o mesmo tratamento de erro
export async function ler(funcao, parametros = {}) {
  const r = await chamar(funcao, parametros, 'carregar os dados');
  return r;
}

// ---------- Asaas (Etapa 3) ----------
// Os botões do Asaas só aparecem onde VITE_ASAAS_HABILITADO = "sim" (homologação).
// A chave do Asaas NUNCA fica no site: a tela pede à Edge Function "asaas-acoes",
// que confere o login (financeiro + código do celular) e fala com o Asaas.
export const ASAAS_HABILITADO = FINANCEIRO_HABILITADO && import.meta.env.VITE_ASAAS_HABILITADO === 'sim';

export const SITUACOES_ASAAS = {
  PENDING: 'Aguardando pagamento', OVERDUE: 'Vencida no Asaas', CONFIRMED: 'Pago (compensando)', RECEIVED: 'Pago',
  RECEIVED_IN_CASH: 'Recebido em dinheiro', REFUNDED: 'Estornado', REFUND_REQUESTED: 'Estorno pedido',
  REFUND_IN_PROGRESS: 'Estorno em andamento', CHARGEBACK_REQUESTED: 'Contestado', CHARGEBACK_DISPUTE: 'Contestação em disputa',
  AWAITING_CHARGEBACK_REVERSAL: 'Contestação ganha (aguardando)',
};

// Devolve { ok, dados, erro, incerto } como chamar(): "incerto" quando a resposta não chegou
export async function acaoAsaas(acao, cobrancaId) {
  let r;
  try {
    r = await supabase.functions.invoke('asaas-acoes', { body: { acao, cobranca_id: cobrancaId } });
  } catch (e) {
    return { ok: false, incerto: true, erro: textoIncerto('falar com o Asaas') };
  }
  if (!r.error) return { ok: true, dados: r.data };
  let corpo = null;
  try { corpo = await r.error.context?.json?.(); } catch { /* sem corpo */ }
  if (!corpo) return { ok: false, incerto: true, erro: textoIncerto('falar com o Asaas') };
  if (corpo.nao_confirmado) return { ok: false, incerto: true, erro: `Não confirmado: ${corpo.erro} Confira e tente de novo; nada é duplicado.` };
  return { ok: false, erro: corpo.erro || 'O pedido foi recusado.' };
}

// ---------- Avisos por WhatsApp (Etapa 4) ----------
// Só aparecem onde VITE_AVISOS_HABILITADO = "sim". Nesta fase, os avisos são SIMULADOS:
// o texto fica registrado e nada é enviado.
export const AVISOS_HABILITADO = FINANCEIRO_HABILITADO && import.meta.env.VITE_AVISOS_HABILITADO === 'sim';
export const TIPOS_AVISO = {
  lembrete: 'Lembrete antes do vencimento', vencimento: 'No dia do vencimento', tolerancia: 'Durante a tolerância',
  suspensao: 'Depois da suspensão', pagamento: 'Pagamento confirmado',
};
export const ESTADOS_AVISO = {
  pendente: 'Na fila', simulada: 'Simulada (não enviada)', enviada: 'Enviada', falhou: 'Falhou',
  cancelada: 'Cancelada', suprimida: 'Não enviada (limite ou desligado)',
};

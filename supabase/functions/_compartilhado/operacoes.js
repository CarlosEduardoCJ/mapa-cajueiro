// Operações da integração, usadas pelo painel (asaas-acoes), pelo webhook e pela rotina.
// Regra de ouro: só o que a API do Asaas CONFIRMA vira pagamento, e quem
// registra é o banco (integ_aplicar_pagamento), com as regras de sempre.

// Envia uma cobrança do banco ao Asaas (ou reaproveita a que já existe lá).
export async function enviarCobranca(db, asaas, cobrancaId) {
  const dados = await db.rpc('integ_dados_cobranca', { p_cobranca_id: cobrancaId });
  if (dados.asaas_payment_id) return { ja_enviada: true, link_pagamento: dados.link_pagamento };

  const reservou = await db.rpc('integ_reservar_envio', { p_cobranca_id: cobrancaId });
  if (!reservou) return { em_andamento: true };

  try {
    // 1. cliente (responsável financeiro). Procura antes de criar: nunca duplica.
    const ct = dados.contato;
    let clienteId = ct.asaas_customer_id;
    if (!clienteId) {
      const existente = await asaas.buscarClientePorReferencia(ct.id);
      const cliente = existente || await asaas.criarCliente({
        name: ct.nome, cpfCnpj: ct.documento, email: ct.email || undefined, mobilePhone: ct.whatsapp || undefined,
        externalReference: ct.id,
        notificationDisabled: true,   // os avisos são do Mapa Cajueiro (Etapa 4); o Asaas não manda os dele
      });
      clienteId = cliente.id;
      await db.rpc('integ_vincular_cliente', { p_contato_id: ct.id, p_customer_id: clienteId });
    }
    // 2. cobrança. A referência externa é o id da nossa cobrança: procura antes de criar.
    const existente = await asaas.buscarCobrancaPorReferencia(cobrancaId);
    const cobranca = existente || await asaas.criarCobranca({
      customer: clienteId,
      billingType: 'UNDEFINED',        // quem paga escolhe Pix ou boleto na página oficial
      value: dados.valor_centavos / 100,
      dueDate: dados.vencimento,
      description: `Mapa Cajueiro: divulgação de ${dados.local_nome} (${dados.meses === 1 ? '1 mês' : `${dados.meses} meses`})`.slice(0, 500),
      externalReference: cobrancaId,
    });
    if (cobranca.customer !== clienteId || Math.round(Number(cobranca.value) * 100) !== dados.valor_centavos) {
      throw new Error('A cobrança encontrada no Asaas não bate com esta (cliente ou valor). Nada foi ligado.');
    }
    let pix = null;
    try { pix = await asaas.pixCopiaECola(cobranca.id); } catch { /* o Pix pode não estar disponível na conta; o link oficial basta */ }
    await db.rpc('integ_vincular_cobranca', {
      p_cobranca_id: cobrancaId, p_payment_id: cobranca.id, p_link: cobranca.invoiceUrl || null,
      p_boleto: cobranca.bankSlipUrl || null, p_pix: pix, p_status: cobranca.status || null,
    });
    return { enviada: true, link_pagamento: cobranca.invoiceUrl || null, pix_copia_cola: pix };
  } catch (e) {
    await db.rpc('integ_erro_cobranca', { p_cobranca_id: cobrancaId, p_erro: e.message }).catch(() => {});
    throw e;
  }
}

// Consulta a cobrança NA API e aplica (nunca confia no conteúdo do aviso)
export async function consultarEAplicar(db, asaas, paymentId, tipoEvento, eventoId = null) {
  const pagamento = await asaas.consultarCobranca(paymentId);
  if (!pagamento || pagamento.id !== paymentId) throw new Error('O Asaas devolveu outra cobrança.');
  return db.rpc('integ_aplicar_pagamento', { p_evento_id: eventoId, p_tipo_evento: tipoEvento, p_pagamento: pagamento });
}

// Processa um aviso já guardado. Se falhar (API fora do ar, tempo esgotado), marca para tentar de novo.
export async function processarEvento(db, asaas, evento) {
  try {
    if (!/^PAYMENT_/.test(evento.tipo) || !evento.asaas_payment_id) {
      await db.rpc('integ_ignorar_evento', { p_evento_id: evento.id, p_motivo: 'aviso que não é de cobrança' });
      return 'ignorado';
    }
    return await consultarEAplicar(db, asaas, evento.asaas_payment_id, evento.tipo, evento.id);
  } catch (e) {
    await db.rpc('integ_falha_evento', { p_evento_id: evento.id, p_erro: e.message }).catch(() => {});
    return 'erro';
  }
}

// Cancela no Asaas uma cobrança que ainda espera pagamento e aplica o resultado
export async function cancelarNoAsaas(db, asaas, paymentId) {
  const atual = await asaas.consultarCobranca(paymentId);
  if (['PENDING', 'OVERDUE'].includes(atual.status) && !atual.deleted) {
    await asaas.apagarCobranca(paymentId);
  }
  return consultarEAplicar(db, asaas, paymentId, 'PAYMENT_DELETED');
}

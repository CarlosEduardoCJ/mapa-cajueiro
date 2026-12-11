// Lê o número oficial de WhatsApp da tabela "configuracoes" (não fica fixo no código).
import { useEffect, useState } from 'react';
import { neon } from './neon.js';

export function useWhatsAppSuporte() {
  const [numero, setNumero] = useState('');

  useEffect(() => {
    if (!neon) return;
    neon
      .from('configuracoes')
      .select('valor')
      .eq('chave', 'whatsapp_suporte')
      .maybeSingle()
      .then(({ data }) => {
        if (typeof data?.valor === 'string') setNumero(data.valor);
      });
  }, []);

  return numero;
}

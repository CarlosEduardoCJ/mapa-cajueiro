# Preparação da migração para Neon

Esta branch é uma etapa de preparação, **não uma versão pronta para produção**. Não alterar as variáveis da hospedagem em produção nem remover o backend atual enquanto os critérios de aceite abaixo não forem cumpridos.

## Esquema e testes

- `neon/migrations/001_preparacao.sql`: esquema PostgreSQL de conteúdo (sem dados ou credenciais), índices e gatilhos de atualização de timestamp. Para banco novo e vazio; não reaplicar no ambiente já preparado.
- `neon/migrations/002_leitura_isolada.sql`: regras de leitura de conteúdo publicado e teste de privilégios com papel NOLOGIN. Não cria acesso HTTP nem autoriza escrita.
- A carga de dados e arquivos é uma operação separada, sem armazenar dados privados, segredos ou senhas no repositório.

## Arquitetura a concluir

O front-end React/Vite, os estilos, os tiles do mapa, os idiomas e as URLs devem permanecer iguais. O serviço de dados, o armazenamento e a autenticação são as partes que precisam de adaptação.

1. Autenticação: usar Better Auth com plugin TOTP autogerenciado no servidor, caso a versão gerenciada não suporte MFA. Manter registro fechado a visitantes. Configurar cadastro administrativo por procedimento seguro, com senha definida pelo responsável e novo enrolamento do autenticador. Não copiar hash de senha nem segredo TOTP pelo chat ou pelo GitHub.
2. Mapear a identidade verificada ao perfil existente, preservando vínculos de autoria. Recriar as três FKs dependentes da identidade e as regras administrativas de autorização, com verificação de sessão e MFA do lado servidor. Recriar gatilhos de autoria e auditoria e validar a rotina de retenção com acesso restrito.
3. Adaptar `src/lib/supabase.js`, `src/lib/AuthContext.jsx`, `src/pages/admin/CodigoLogin.jsx` e `src/pages/admin/Seguranca.jsx` e as demais chamadas de dados e arquivos. Não publicar credenciais SQL, chaves de assinatura ou credenciais S3 com prefixo VITE_. A interface não é a fronteira de segurança.
4. Armazenamento S3: manter o bucket privado até implementar leitura controlada ou CDN de conteúdo público e operações autenticadas de upload/remoção. Preservar caminhos; validar tamanho e tipo de imagem do lado servidor. Não abrir listagem nem escrita pública.
5. Preparar variáveis exclusivas de Preview, gerar build e publicar uma prévia protegida na Vercel. Não mudar a main nem as variáveis de produção antes do aceite.
6. Antes da troca final, sincronizar alterações ocorridas desde a cópia inicial e verificar integridade de tabelas e objetos. Preservar a origem e a publicação anterior para reversão.

## Critérios de aceite

- [ ] Compilação bem-sucedida e teste visual em português, inglês e espanhol, desktop e celular.
- [ ] Mapa, zoom, filtros, posições, fichas e imagens idênticos.
- [ ] Visitante lê apenas conteúdo publicado; não lê histórico/perfis/permissões nem pode gravar.
- [ ] Senha sozinha não libera operações administrativas protegidas; código TOTP correto libera e incorreto bloqueia.
- [ ] Sessão expirada e usuário sem autorização não fazem alterações; cadastro público permanece desativado.
- [ ] CRUD, edição de mapa, upload, remoção de imagens, traduções e backup funcionam.
- [ ] Histórico registra operações e autoria; integridade referencial conferida.
- [ ] Migração final sincronizada e testada com plano de reversão.
- [ ] Somente após confirmar tudo: trocar o backend da produção, revisar monitoramento e desativar o robô antigo quando deixar de ser necessário.

Referências: [Roadmap do Neon Auth](https://neon.com/docs/auth/roadmap), [migração Supabase](https://neon.com/docs/auth/migrate/from-supabase), [plugin 2FA do Better Auth](https://better-auth.com/docs/plugins/2fa).

// Mapa de rotas: quais endereços existem e qual tela cada um mostra.
// Site público: /pt, /en, /es (e /pt/mapa, /en/mapa…). O painel /admin fica só em português.
import { lazy, Suspense } from 'react';
import { Route, Routes } from 'react-router-dom';
import LayoutPublico from './components/LayoutPublico.jsx';
import EntradaIdioma from './pages/EntradaIdioma.jsx';
import Inicio from './pages/Inicio.jsx';
import MapaCidade from './pages/MapaCidade.jsx';
import Contato from './pages/Contato.jsx';
import NaoEncontrado from './pages/NaoEncontrado.jsx';
import PaginaCategoria from './pages/PaginaCategoria.jsx';
import LocalDetalhe from './pages/LocalDetalhe.jsx';
import { EventosLista, EventoDetalhe } from './pages/Eventos.jsx';
import { NoticiasLista, NoticiaDetalhe } from './pages/Noticias.jsx';
import Sobre from './pages/Sobre.jsx';
import Privacidade from './pages/Privacidade.jsx';

// O painel /admin só é carregado quando alguém abre essas telas (deixa o site público mais leve)
const AdminLayout = lazy(() => import('./pages/admin/AdminLayout.jsx'));
const Login = lazy(() => import('./pages/admin/Login.jsx'));
const Dashboard = lazy(() => import('./pages/admin/Dashboard.jsx'));
const Locais = lazy(() => import('./pages/admin/Locais.jsx'));
const LocalForm = lazy(() => import('./pages/admin/LocalForm.jsx'));
const EditorMapa = lazy(() => import('./pages/admin/EditorMapa.jsx'));
const Categorias = lazy(() => import('./pages/admin/Categorias.jsx'));
const SobreAdmin = lazy(() => import('./pages/admin/Sobre.jsx'));
const PaginaInicioAdmin = lazy(() => import('./pages/admin/PaginaInicio.jsx'));
const Usuarios = lazy(() => import('./pages/admin/Usuarios.jsx'));
const Historico = lazy(() => import('./pages/admin/Historico.jsx'));
const Configuracoes = lazy(() => import('./pages/admin/Configuracoes.jsx'));
const Destaques = lazy(() => import('./pages/admin/Destaques.jsx'));
const Backup = lazy(() => import('./pages/admin/Backup.jsx'));
const Seguranca = lazy(() => import('./pages/admin/Seguranca.jsx'));
// Financeiro (assinaturas dos estabelecimentos): só carrega para quem abre
const FinanceiroLayout = lazy(() => import('./pages/admin/financeiro/FinanceiroLayout.jsx'));
const FinResumo = lazy(() => import('./pages/admin/financeiro/Resumo.jsx'));
const FinAssinaturas = lazy(() => import('./pages/admin/financeiro/Assinaturas.jsx'));
const FinLocal = lazy(() => import('./pages/admin/financeiro/LocalFinanceiro.jsx'));
const FinCobrancas = lazy(() => import('./pages/admin/financeiro/Cobrancas.jsx'));
const FinResponsaveis = lazy(() => import('./pages/admin/financeiro/Responsaveis.jsx'));
const FinConfig = lazy(() => import('./pages/admin/financeiro/ConfigFinanceiro.jsx'));
const EventosAdminLista = lazy(() => import('./pages/admin/ConteudoRotas.jsx').then((m) => ({ default: m.EventosAdminLista })));
const EventosAdminForm = lazy(() => import('./pages/admin/ConteudoRotas.jsx').then((m) => ({ default: m.EventosAdminForm })));
const NoticiasAdminLista = lazy(() => import('./pages/admin/ConteudoRotas.jsx').then((m) => ({ default: m.NoticiasAdminLista })));
const NoticiasAdminForm = lazy(() => import('./pages/admin/ConteudoRotas.jsx').then((m) => ({ default: m.NoticiasAdminForm })));

export default function App() {
  return (
    <Suspense fallback={<p style={{ padding: 48, textAlign: 'center', color: '#4A6380' }}>Carregando…</p>}>
      <Routes>
        {/* Raiz: tela de escolha de idioma (ou vai direto para o idioma já escolhido) */}
        <Route index element={<EntradaIdioma />} />

        {/* Site público com idioma no endereço: /pt, /en, /es */}
        <Route path=":lang" element={<LayoutPublico />}>
          <Route index element={<Inicio />} />
          <Route path="mapa" element={<MapaCidade />} />
          <Route path="contato" element={<Contato />} />
          <Route path="hospedagem" element={<PaginaCategoria grupo="hosp" />} />
          <Route path="gastronomia" element={<PaginaCategoria grupo="gastro" />} />
          <Route path="turismo" element={<PaginaCategoria grupo="turismo" />} />
          <Route path="locais/:slug" element={<LocalDetalhe />} />
          <Route path="eventos" element={<EventosLista />} />
          <Route path="eventos/:slug" element={<EventoDetalhe />} />
          <Route path="noticias" element={<NoticiasLista />} />
          <Route path="noticias/:slug" element={<NoticiaDetalhe />} />
          <Route path="sobre" element={<Sobre />} />
          <Route path="privacidade" element={<Privacidade />} />
          <Route path="*" element={<NaoEncontrado />} />
        </Route>

        {/* Painel administrativo (/admin) */}
        <Route path="admin/login" element={<Login />} />
        <Route path="admin" element={<AdminLayout />}>
          <Route index element={<Dashboard />} />
          <Route path="locais" element={<Locais />} />
          <Route path="locais/novo" element={<LocalForm />} />
          <Route path="locais/:id" element={<LocalForm />} />
          <Route path="mapa" element={<EditorMapa />} />
          <Route path="categorias" element={<Categorias />} />
          <Route path="destaques" element={<Destaques />} />
          <Route path="eventos" element={<EventosAdminLista />} />
          <Route path="eventos/novo" element={<EventosAdminForm />} />
          <Route path="eventos/:id" element={<EventosAdminForm />} />
          <Route path="noticias" element={<NoticiasAdminLista />} />
          <Route path="noticias/novo" element={<NoticiasAdminForm />} />
          <Route path="noticias/:id" element={<NoticiasAdminForm />} />
          <Route path="sobre" element={<SobreAdmin />} />
          <Route path="inicio" element={<PaginaInicioAdmin />} />
          <Route path="usuarios" element={<Usuarios />} />
          <Route path="historico" element={<Historico />} />
          <Route path="configuracoes" element={<Configuracoes />} />
          <Route path="backup" element={<Backup />} />
          <Route path="seguranca" element={<Seguranca />} />
          <Route path="financeiro" element={<FinanceiroLayout />}>
            <Route index element={<FinResumo />} />
            <Route path="assinaturas" element={<FinAssinaturas />} />
            <Route path="local/:id" element={<FinLocal />} />
            <Route path="cobrancas" element={<FinCobrancas />} />
            <Route path="responsaveis" element={<FinResponsaveis />} />
            <Route path="configuracoes" element={<FinConfig />} />
          </Route>
        </Route>

        <Route path="*" element={<NaoEncontrado />} />
      </Routes>
    </Suspense>
  );
}

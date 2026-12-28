import { useEffect, useState } from 'react';
import { QueryClientProvider } from '@tanstack/react-query';
import { createQueryClient, useAccount, useDmCampaigns, useRosterSettings } from './api/queries';
import type { Account } from './api/client';
import { setEngineLanguage } from './engine';
import { LangProvider, useTexts } from './i18n/context';
import { resolveLang, type Lang } from './i18n/texts';
import { DashboardPage } from './dashboard/DashboardPage';
import { CreationPage } from './creation/CreationWizard';
import { RebuildPage } from './creation/RebuildPage';
import { RosterFooter, RosterPanel } from './dashboard/RosterPanel';
import { DmPanel } from './dm/DmPanel';
import { NpcCreationPage } from './dm/npcs/NpcCreationPage';
import { dmHref, navigate, rosterHref, useRoute } from './router';
import { DmPage } from './dm/DmPage';
import { MapScreenPage } from './dm/map/MapScreenPage';
import { CodexPage } from './codex/CodexPage';
import { QuizPage } from './quiz/QuizPage';
import { BestiaryPage } from './bestiary/BestiaryPage';
import { CharacterPage } from './sheet/CharacterPage';
import { SettingsPage } from './settings/SettingsPage';
import { AccountPrefsSync } from './settings/AccountPrefsSync';
import { ThemeProvider } from './theme/theme';
import { ButtonLink } from './ui/Button';
import { PendingEvents } from './events/PendingEvents';
import { AppNotices } from './ui/notices';
import { ErrorBoundary } from './ui/ErrorBoundary';
import { ToastProvider, ToastViewport, TooltipProvider } from './ui/primitives';
import { Shell } from './ui/Shell';
import { AppBusyLabel, AppErrorView, Notice } from './ui/status';

// El idioma se resuelve una vez, al cargar, y también el del motor: sus
// rótulos («Mediano») son estado global que hay que fijar antes de calcular.
const LANG: Lang = resolveLang();
document.documentElement.lang = LANG;
setEngineLanguage(LANG);

export function App() {
  // Un cliente por montaje (no un módulo global): así una prueba o un
  // remontaje empiezan con la caché vacía.
  const [queryClient] = useState(createQueryClient);
  return (
    <QueryClientProvider client={queryClient}>
      <ThemeProvider>
        <LangProvider lang={LANG}>
          <TooltipProvider delayDuration={400}>
            {/* Un fallo de los providers mismos queda sin cubrir: son pocos y estables. */}
            <ErrorBoundary reload>
              <Screen />
            </ErrorBoundary>
          </TooltipProvider>
        </LangProvider>
      </ThemeProvider>
    </QueryClientProvider>
  );
}

/**
 * La sesión decide el marco. `loading` y `error` son estados aparte de «sin
 * sesión»: no poder comprobarla no es lo mismo que no tenerla.
 */
function Screen() {
  const t = useTexts();
  const account = useAccount();
  const signedOut = account.data === null;

  // Sin sesión no hay nada que mostrar: se va directo al login, que es a
  // donde lleva también cerrar sesión (el proveedor vuelve a `/`). `replace`
  // para que «atrás» desde el login no caiga de nuevo acá. El cartel de abajo
  // queda por si la navegación tarda o falla.
  useEffect(() => {
    if (signedOut) window.location.replace('/auth/login');
  }, [signedOut]);

  if (account.isPending) {
    return (
      <Shell>
        <AppBusyLabel label={t.loadingSession} />
      </Shell>
    );
  }
  if (account.isError) {
    return (
      <Shell>
        <AppErrorView as="h1" title={t.sessionErrorTitle} message={t.errorBody} onRetry={() => account.refetch()} />
      </Shell>
    );
  }
  if (account.data === null) {
    return (
      <Shell>
        <Notice
          title={t.signedOutTitle}
          body={t.signedOutBody}
          action={<ButtonLink href="/auth/login">{t.signIn}</ButtonLink>}
        />
      </Shell>
    );
  }
  return <Enabled account={account.data} />;
}

/** Con sesión: los ajustes de la cuenta, las rutas y la única columna de
 *  avisos. Los avisos viven acá y no en cada pantalla: dos
 *  viewports fijos en la misma esquina se pisarían, y los de la cola
 *  (`PendingEvents`) tienen que compartir el lugar con los de las acciones. */
function Enabled({ account }: { account: Account }) {
  const { pathname } = useRoute();

  return (
    <ToastProvider>
      <AccountPrefsSync />
      {/* `resetKey` y no `key`: navegar limpia el error sin volver a montar las rutas. */}
      <ErrorBoundary resetKey={pathname}>
        <Routes account={account} />
      </ErrorBoundary>
      <PendingEvents />
      <AppNotices />
      <ToastViewport />
    </ToastProvider>
  );
}

function Routes({ account }: { account: Account }) {
  const t = useTexts();
  const { route } = useRoute();

  switch (route.name) {
    case 'start':
      return <StartPage />;
    case 'roster':
      return (
        <Shell panel={<RosterPanel current="roster" />} footer={<RosterFooter account={account} />}>
          <DashboardPage />
        </Shell>
      );
    case 'dm':
      return <DmPage view={route.view} account={account} />;
    case 'mapScreen':
      return <MapScreenPage campaignId={route.campaignId} />;
    case 'bestiary':
      return (
        <Shell panel={<RosterPanel />} footer={<RosterFooter account={account} />}>
          <BestiaryPage entryId={route.entryId} />
        </Shell>
      );
    case 'settings':
      return (
        <SettingsShell account={account} />
      );
    case 'character':
      return <CharacterPage id={route.id} tab={route.tab} />;
    // La misma página, para que el aviso con «Deshacer» siga al volver a la
    // ficha: React conserva la instancia entre las dos rutas.
    case 'levelUp':
      return <CharacterPage id={route.id} tab={null} levelUp />;
    case 'spellEdit':
      return <CharacterPage id={route.id} tab={null} spellEdit={route.classId} />;
    case 'magicPlans':
      return <CharacterPage id={route.id} tab={null} magicPlans />;
    case 'wildShapeForms':
      return <CharacterPage id={route.id} tab={null} wildShapeForms />;
    case 'portrait':
      return <CharacterPage id={route.id} tab={null} portrait />;
    case 'choices':
      return <CharacterPage id={route.id} tab={null} choices />;
    case 'creation':
      return <CreationPage account={account} />;
    case 'npcCreation':
      return <NpcCreationPage account={account} />;
    case 'rebuild':
      return <RebuildPage id={route.id} account={account} />;
    case 'codex':
      return <CodexPage category={route.category} entryId={route.entryId} />;
    case 'quiz':
      return (
        <Shell panel={<RosterPanel current="quiz" />} footer={<RosterFooter account={account} />}>
          <QuizPage target={route.target} />
        </Shell>
      );
    case 'unknown':
      return (
        <Shell panel={<RosterPanel />} footer={<RosterFooter account={account} />}>
          <Notice title={t.notFoundTitleRoute} />
        </Shell>
      );
  }
}

function StartPage() {
  const t = useTexts();
  const settings = useRosterSettings();
  const startsInDm = settings.data?.startsInDmMode === true;
  const pending = settings.isPending;
  useEffect(() => {
    if (!pending) navigate(startsInDm ? dmHref() : rosterHref(), { replace: true });
  }, [pending, startsInDm]);

  return <AppBusyLabel label={t.settingsLoading} />;
}

/**
 * Los ajustes con el panel del modo del que se vino (`?modo=dm`): son de la
 * cuenta, pero salir de ellos con «atrás» no puede cambiarte de modo.
 */
function SettingsShell({ account }: { account: Account }) {
  const fromDm = new URLSearchParams(window.location.search).get('modo') === 'dm';
  const campaigns = useDmCampaigns({ enabled: fromDm });
  return (
    <Shell
      panel={fromDm ? <DmPanel campaigns={campaigns.data} /> : <RosterPanel />}
      footer={<RosterFooter account={account} current="settings" dm={fromDm} />}
    >
      <SettingsPage />
    </Shell>
  );
}

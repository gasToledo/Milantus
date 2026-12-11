import { useId, useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import { Search } from 'lucide-react';
import { scenarioImageHref, scenariosQuery, type Scenario } from '../../api/scenarios';
import { fold } from '../../codex/entries';
import { useTexts } from '../../i18n/context';
import { Button } from '../../ui/Button';
import { cx } from '../../ui/cx';
import { AppBusyLabel, AppErrorView } from '../../ui/status';
import { ScenarioEditorDialog } from '../scenarios/ScenarioEditorDialog';

/**
 * «Nuevo lugar»: qué escenario va en el punto que se tocó. No es modal: va al
 * costado del mapa para que se siga viendo dónde queda, y tocar otro punto lo
 * mueve.
 */
export function NewPlaceDialog({
  used,
  onAdd,
  onClose,
}: {
  /** Los escenarios que ya están en el mapa: no se pueden elegir de nuevo. */
  used: ReadonlySet<string>;
  onAdd: (place: { scenario: Scenario; tableText: string; hidden: boolean }) => void;
  onClose: () => void;
}) {
  const t = useTexts();
  const titleId = useId();
  const scenarios = useQuery(scenariosQuery);
  const [query, setQuery] = useState('');
  const [chosen, setChosen] = useState<Scenario | null>(null);
  const [tableText, setTableText] = useState('');
  const [hidden, setHidden] = useState(false);
  const [creating, setCreating] = useState(false);
  const search = fold(query.trim());
  const found = (scenarios.data ?? []).filter((s) => fold(s.name).includes(search));
  const tab = 'h-9 flex-1 rounded-[var(--radius-pill)] text-[13px]';

  return (
    <div
      role="dialog"
      aria-labelledby={titleId}
      className="card fade-in z-10 mt-2.5 flex flex-col gap-3.5 p-5 md:absolute md:top-[72px] md:right-6 md:mt-0 md:w-[400px]"
    >
      <h2 id={titleId} className="font-display text-[22px] text-on-surface">
        {t.mapNewPlace}
      </h2>
      <div role="tablist" className="flex rounded-[var(--radius-pill)] border border-hairline p-[3px]">
        <button type="button" role="tab" aria-selected className={cx(tab, 'bg-gold-soft text-gold')}>
          {t.mapFromLibrary}
        </button>
        {/* No tiene contenido propio: abre el editor de siempre y, al guardar,
            el escenario nuevo queda elegido en la otra pestaña. */}
        <button type="button" role="tab" aria-selected={false} onClick={() => setCreating(true)} className={cx(tab, 'text-on-surface-variant hover:text-gold')}>
          {t.mapCreateScenario}
        </button>
      </div>
      <label className="flex h-11 items-center gap-2.5 rounded-[var(--radius-nav)] border border-hairline bg-plaque px-3.5 text-text-muted">
        <Search size={16} aria-hidden="true" />
        <input
          type="search"
          autoFocus
          autoComplete="off"
          aria-label={t.mapSearchScenario}
          placeholder={t.mapSearchScenario}
          value={query}
          onChange={(e) => setQuery(e.target.value)}
          className="min-w-0 flex-1 bg-transparent text-[14px] text-on-surface outline-none placeholder:text-text-muted"
        />
      </label>
      {scenarios.isError ? (
        <AppErrorView title={t.dmScenarioLoadError} onRetry={() => scenarios.refetch()} />
      ) : !scenarios.data ? (
        <AppBusyLabel label={t.dmScenariosLoading} />
      ) : found.length === 0 ? (
        <p role="status" className="text-[14px] text-on-surface-variant">
          {scenarios.data.length === 0 ? t.dmScenariosEmpty : t.catalogNoMatches}
        </p>
      ) : (
        <ul className="flex max-h-[220px] flex-col gap-1 overflow-y-auto">
          {found.map((scenario) => {
            const taken = used.has(scenario.id);
            const on = chosen?.id === scenario.id;
            return (
              <li key={scenario.id}>
                <button
                  type="button"
                  aria-pressed={on}
                  disabled={taken}
                  onClick={() => setChosen(scenario)}
                  className={cx(
                    'flex min-h-[52px] w-full items-center gap-3 rounded-[var(--radius-nav)] border px-2.5 text-left text-on-surface disabled:opacity-60',
                    on ? 'border-gold bg-gold-soft' : 'border-transparent hover:bg-gold-soft',
                  )}
                >
                  <span className={cx('size-9 shrink-0 overflow-hidden rounded-full border-[1.5px] bg-plaque', on ? 'border-gold' : 'border-hairline')}>
                    {scenario.hasImage && <img src={scenarioImageHref(scenario)} alt="" className="h-full w-full object-cover" />}
                  </span>
                  <span className="min-w-0 flex-1">
                    <span className="block text-[14px] break-words">{scenario.name}</span>
                    <span className="block text-[12px] text-on-surface-variant">{taken ? t.mapScenarioUsed : t.mapScenarioUnused}</span>
                  </span>
                </button>
              </li>
            );
          })}
        </ul>
      )}
      <label className="flex flex-col gap-1.5">
        <span className="eyebrow">{t.mapTableTextLabel}</span>
        <textarea
          rows={3}
          value={tableText}
          onChange={(e) => setTableText(e.target.value)}
          className="resize-y rounded-[var(--radius-nav)] border border-hairline bg-plaque px-3 py-2.5 text-[14px] leading-normal text-on-surface"
        />
      </label>
      <fieldset className="flex flex-col gap-1.5">
        <legend className="eyebrow pb-1.5">{t.mapOnTable}</legend>
        {[false, true].map((value) => (
          <label key={String(value)} className="flex min-h-10 cursor-pointer items-center gap-2.5 text-[14px] text-on-surface">
            <input type="radio" name={titleId} checked={hidden === value} onChange={() => setHidden(value)} className="size-[18px] accent-gold" />
            {value ? t.mapAlwaysHidden : t.mapShownWithFog}
          </label>
        ))}
      </fieldset>
      <div className="flex justify-end gap-2 pt-1">
        <Button tone="secondary" className="min-h-11" onClick={onClose}>
          {t.cancel}
        </Button>
        <Button
          className="min-h-11"
          disabled={!chosen}
          onClick={() => chosen && onAdd({ scenario: chosen, tableText: tableText.trim(), hidden })}
        >
          {t.mapAddPlace}
        </Button>
      </div>
      {creating && (
        <ScenarioEditorDialog
          onClose={() => setCreating(false)}
          onSaved={(scenario) => {
            setQuery('');
            setChosen(scenario);
          }}
        />
      )}
    </div>
  );
}

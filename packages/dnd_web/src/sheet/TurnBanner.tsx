import { useEffect, useRef } from 'react';
import { Hourglass, Zap } from 'lucide-react';
import type { TurnStatus } from '../api/client';
import { useTurnStatus } from '../api/queries';
import { useTexts } from '../i18n/context';
import { useWakeLock } from '../ui/wakeLock';

/**
 * El cartel de turno de la ficha propia: «Preparate,
 * seguís vos» o «Es tu turno».
 *
 * Deliberadamente no dice nada más: nunca el orden, nunca cuántos faltan,
 * nunca quién más está en la mesa. Verlo delataría cuántos enemigos hay antes
 * de que aparezcan — la misma frontera que separa al Modo DM del resto.
 *
 * La región viva está **siempre montada**: un lector de pantalla anuncia el
 * cambio solo si la región ya existía cuando el contenido apareció. Vacía no
 * ocupa lugar (`empty:hidden`), y es lo único que se pega arriba al scrollear.
 */
export function TurnBanner({ characterId }: { characterId: string }) {
  const t = useTexts();
  const status = useTurnStatus(characterId, true);
  const turn = status.data ?? 'none';

  // En combate la pantalla no se apaga entre turno y turno.
  useWakeLock(turn !== 'none');

  // Un pulso corto al pasar a «Es tu turno», para quien no está mirando. No con
  // la primera lectura: quien abre la ficha con el turno en curso ya ve el
  // cartel. En el iPhone `vibrate` no existe y queda solo el cartel.
  const previous = useRef<TurnStatus | null>(null);
  const loaded = status.isSuccess;
  useEffect(() => {
    if (!loaded) return;
    if (turn === 'active' && previous.current !== null && previous.current !== 'active') navigator.vibrate?.(200);
    previous.current = turn;
  }, [turn, loaded]);

  // Con otra pestaña al frente, el título dice lo mismo que el cartel.
  useEffect(() => {
    if (turn !== 'next' && turn !== 'active') return;
    const base = document.title;
    document.title = `${turn === 'active' ? t.turnTabActive : t.turnTabNext} · ${base}`;
    return () => {
      document.title = base;
    };
  }, [turn, t]);

  return (
    <div role="status" className="sticky top-[var(--topbar-height)] shell:top-0 z-20 empty:hidden">
      {turn === 'next' && (
        <div className="step-in flex min-h-12 items-center gap-2.5 rounded-[var(--radius-card)] border border-gold bg-gold-soft px-4 py-2 text-[16px] font-semibold text-gold">
          <Hourglass size={20} aria-hidden="true" className="shrink-0" />
          {t.turnNext}
        </div>
      )}
      {turn === 'active' && (
        <div className="step-in flex min-h-12 items-center gap-2.5 rounded-[var(--radius-card)] border border-verdant bg-verdant px-4 py-2 text-[16px] font-semibold text-on-primary">
          <Zap size={20} aria-hidden="true" className="shrink-0" />
          {t.turnActive}
        </div>
      )}
    </div>
  );
}

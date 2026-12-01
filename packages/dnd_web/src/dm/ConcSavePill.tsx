import { useState } from 'react';
import { useTexts } from '../i18n/context';
import { cx } from '../ui/cx';
import { useListMotion } from '../ui/listMotion';

/**
 * La salvación de concentración que debe un jugador, para el DM (lámina
 * «Mesa y Combate: la salvación pendiente»): una sola pill rellena con la
 * próxima CD y «×N» si debe más. Entra con un pop y un anillo que late dos
 * veces, late de nuevo al cambiar la cuenta o la CD y, resuelta la última, se
 * desvanece. El DM solo la lee: se resuelve en la ficha del jugador.
 */
export function ConcSavePill({ saves }: { saves: number[] }) {
  const t = useTexts();
  const n = saves.length;
  const motion = useListMotion(n > 0 ? ['pill'] : [], (k) => k);
  // Lo último que mostró, para salir con su CD; y cuántas veces cambió, para
  // volver a disparar el latido con la otra clase.
  const sig = saves.join(',');
  const [view, setView] = useState({ sig, dc: saves[0] ?? 0, n, bump: 0 });
  if (view.sig !== sig) {
    setView({ sig, dc: saves[0] ?? view.dc, n: n || view.n, bump: n > 0 && view.n > 0 && view.sig !== '' ? view.bump + 1 : view.bump });
  }
  if (n === 0 && motion.gone.length === 0) return null;
  const count = n || view.n;
  return (
    <span
      className={cx(
        'conc-save-pill relative inline-flex min-h-[19px] shrink-0 items-center rounded-[var(--radius-pill)] bg-gold px-2 text-[11px] font-bold whitespace-nowrap text-on-primary tabular-nums',
        view.bump > 0 && (view.bump % 2 ? 'bump-a' : 'bump-b'),
        n === 0 && 'leaving',
      )}
      data-field="concentration-save"
    >
      <span aria-hidden="true" className="conc-save-ring absolute -inset-px rounded-[var(--radius-pill)] border-2 border-gold" />
      {t.concSavePill(saves[0] ?? view.dc)}
      {count > 1 && t.concSavePillCount(count)}
      <span className="sr-only">{count > 1 ? t.concSavePendingMany(count) : t.concSavePendingOne}</span>
    </span>
  );
}

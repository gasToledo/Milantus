import { useState } from 'react';
import { giveGold } from '../api/client';
import { useTexts } from '../i18n/context';
import { AppDialog } from '../ui/AppDialog';
import { Eyebrow } from '../ui/data';
import { isEnter } from '../ui/keys';

/** El tope del servidor (`_maxGoldGrant`): siete cifras no entran en ninguna bolsa. */
const MAX_DIGITS = 6;

/**
 * «Dar oro» desde la Mesa, sin cerrar un capítulo. Se abre desde un personaje,
 * que viene marcado, y se le puede sumar el resto: la misma cantidad para cada
 * uno, como al cerrar un capítulo. Es un **aviso con un regalo en la bandeja**,
 * como `GiveItemDialog`: el oro lo suma cada jugador al aceptarlo.
 */
export function GiveGoldDialog({
  campaignId,
  members,
  initial,
  onSent,
  onClose,
}: {
  campaignId: string;
  members: readonly { memberId: string; name: string }[];
  initial: string;
  onSent: (names: string[]) => void;
  onClose: () => void;
}) {
  const t = useTexts();
  const [gold, setGold] = useState('');
  const [picked, setPicked] = useState<readonly string[]>([initial]);
  const [failed, setFailed] = useState(false);
  const [busy, setBusy] = useState(false);

  const to = members.filter((m) => picked.includes(m.memberId));
  const blocked = busy || to.length === 0 || !Number(gold);

  const give = async () => {
    if (blocked) return;
    setBusy(true);
    try {
      await giveGold(campaignId, to.map((m) => m.memberId), Number(gold));
      onSent(to.map((m) => m.name));
      onClose();
    } catch {
      setFailed(true);
      setBusy(false);
    }
  };

  const check = (label: string, checked: boolean, onChange: (on: boolean) => void) => (
    <label className="flex min-h-9 items-center gap-2.5">
      <input type="checkbox" checked={checked} onChange={(e) => onChange(e.target.checked)} className="size-4 shrink-0 accent-gold" />
      <span className="min-w-0 truncate text-[14px] text-on-surface">{label}</span>
    </label>
  );

  return (
    <AppDialog
      open
      onOpenChange={(open) => !open && onClose()}
      title={t.dmGiveGold}
      actions={[
        { label: t.cancel },
        { label: failed ? t.retry : t.dmGiveItem, primary: true, closes: false, disabled: blocked, onSelect: () => void give() },
      ]}
    >
      <div className="flex flex-col gap-4" data-give-gold>
        <label className="flex flex-col gap-1.5">
          <span className="text-[12px] text-text-muted">{t.dmGoldEach}</span>
          <span className="flex items-center gap-2">
            <input
              value={gold}
              // Solo dígitos, como al cerrar un capítulo.
              onChange={(e) => setGold(e.target.value.replace(/\D/g, '').slice(0, MAX_DIGITS))}
              onKeyDown={(e) => isEnter(e) && void give()}
              inputMode="numeric"
              autoComplete="off"
              placeholder="0"
              data-field="give-gold"
              className="h-[38px] w-[140px] rounded-[var(--radius-nav)] border border-hairline bg-plaque px-3 text-[14px] text-on-surface"
            />
            <em className="text-[13px] text-text-muted not-italic">{t.coinAbbrGold}</em>
          </span>
        </label>
        <div role="group" aria-label={t.dmGiveGoldTo} className="flex flex-col">
          <Eyebrow className="mb-1">{t.dmGiveGoldTo}</Eyebrow>
          {members.length > 1 &&
            check(t.dmGiveGoldAll, to.length === members.length, (on) => setPicked(on ? members.map((m) => m.memberId) : []))}
          {members.map((m) => (
            <div key={m.memberId}>
              {check(m.name, picked.includes(m.memberId), (on) =>
                setPicked((old) => (on ? [...old, m.memberId] : old.filter((id) => id !== m.memberId))),
              )}
            </div>
          ))}
        </div>
        {failed && (
          <p role="alert" className="text-[13px] text-crimson">
            {t.dmGiveGoldError}
          </p>
        )}
      </div>
    </AppDialog>
  );
}

import { useId, useMemo, useState } from 'react';
import { Minus, Plus } from 'lucide-react';
import { grantRenown } from '../api/client';
import { actOn, computeSheet, type Catalog, type CharacterJson, type ComputedSheet } from '../engine';
import { useTexts } from '../i18n/context';
import { withoutForm } from '../sheet/compute';
import { shortRank, StepButton } from '../sheet/RenownCard';
import { signed } from '../sheet/format';
import { AppDialog } from '../ui/AppDialog';
import { Pill } from '../ui/data';
import { Select } from '../ui/primitives';
import { isEnter } from '../ui/keys';

/** Lo más que un aviso mueve (el tope de `adjustRenownEarned`). */
const MAX_AMOUNT = 20;

/**
 * «Renombre de …» desde la Mesa (`AvisoDM` del lienzo): el DM le avisa a un
 * personaje que ganó (o perdió) renombre con una casa. Es un **aviso con una
 * fila en la bandeja** del jugador: el DM no escribe la ficha, el número lo
 * anota él. La vista previa («12 → 14» y el cambio de rango) sale del motor,
 * aplicando la acción sobre una **copia** del personaje: no se guarda nada.
 *
 * El piso de «Cuánto» es lo ganado de esa casa: el motor no deja «Ganado en
 * misiones» bajo 0, así que el DM no puede quitar la base (trasfondo, dotes).
 * Si [grantRenown] falla el diálogo no se cierra, lo elegido se conserva y
 * «Avisar» pasa a «Reintentar».
 */
export function RenownNoticeDialog({
  campaignId,
  member,
  character,
  sheet,
  catalog,
  onSent,
  onClose,
}: {
  campaignId: string;
  member: { memberId: string; name: string };
  character: CharacterJson;
  /** La ficha computada del miembro: solo se abre con al menos una casa. */
  sheet: ComputedSheet;
  catalog: Catalog;
  onSent: (name: string) => void;
  onClose: () => void;
}) {
  const t = useTexts();
  const labelId = useId();
  const whyId = useId();
  const [houseId, setHouseId] = useState(sheet.renown[0]!.houseId);
  const [amount, setAmount] = useState(1);
  const [reason, setReason] = useState('');
  const [failed, setFailed] = useState(false);
  const [busy, setBusy] = useState(false);

  const house = sheet.renown.find((h) => h.houseId === houseId) ?? sheet.renown[0]!;
  const min = -house.earned;

  // La ficha de la copia, con el salto aplicado (sin la forma, como la tarjeta
  // de la Mesa). Si el motor no puede, se muestra la casa como está.
  const after = useMemo(() => {
    if (amount === 0) return house;
    try {
      const { character: next } = actOn(withoutForm(character), catalog, { type: 'adjustRenownEarned', houseId: house.houseId, delta: amount });
      return computeSheet(next, catalog).renown.find((h) => h.houseId === house.houseId) ?? house;
    } catch {
      return house;
    }
  }, [character, catalog, house, amount]);

  const rankChanged = after.rankId !== house.rankId;
  const rankLabel = (name: string | null) => (name === null ? t.renownNoRank : shortRank(t, name));

  const send = async () => {
    if (busy || amount === 0) return;
    setBusy(true);
    try {
      await grantRenown(campaignId, member.memberId, {
        houseId: house.houseId,
        houseName: house.name,
        amount,
        ...(reason.trim() !== '' ? { reason: reason.trim() } : {}),
      });
      onSent(member.name);
      onClose();
    } catch {
      setFailed(true);
      setBusy(false);
    }
  };

  return (
    <AppDialog
      open
      onOpenChange={(open) => !open && onClose()}
      title={t.dmRenownTitle(member.name)}
      actions={[
        { label: t.cancel },
        {
          label: failed ? t.retry : t.dmRenownSend,
          primary: true,
          closes: false,
          disabled: busy || amount === 0,
          onSelect: () => void send(),
        },
      ]}
    >
      <div className="flex flex-col gap-4" data-renown-notice>
        {sheet.renown.length > 1 && (
          <Select
            label={t.dmRenownHouse}
            labelAbove
            className="w-full justify-between"
            value={house.houseId}
            onValueChange={(id) => {
              setHouseId(id);
              setAmount(1);
            }}
            options={sheet.renown.map((h) => ({ value: h.houseId, label: t.renownHouse(h.name) }))}
          />
        )}

        <div className="plaque flex items-center gap-3 px-3.5 py-3">
          <span className="min-w-0 flex-1">
            <b className="block font-semibold">{t.renownHouse(house.name)}</b>
            <small className="block text-[12.5px] text-on-surface-variant">{house.rankName ?? t.renownNoRank}</small>
          </span>
          <span className="font-display text-[22px] leading-none text-gold tabular-nums">{house.total}</span>
        </div>

        <div className="flex flex-col gap-2">
          <span id={labelId} className="text-[13px] text-on-surface-variant">
            {t.dmRenownHowMuch}
          </span>
          <div role="group" aria-labelledby={labelId} className="flex items-center gap-2.5">
            <StepButton label={t.renownSubEarned} icon={Minus} disabled={amount <= min} onClick={() => setAmount((n) => Math.max(min, n - 1))} />
            <output className="num min-w-11 text-center text-[20px]">{amount === 0 ? '0' : signed(amount)}</output>
            <StepButton label={t.renownAddEarned} icon={Plus} disabled={amount >= MAX_AMOUNT} onClick={() => setAmount((n) => Math.min(MAX_AMOUNT, n + 1))} />
            <span className="flex-1 text-right text-[13px] text-on-surface-variant tabular-nums">
              {house.total} → <b className="text-on-surface">{after.total}</b>
            </span>
          </div>
          {rankChanged && (
            <Pill highlighted className="self-start">
              {(after.total > house.total ? t.dmRenownRankUp : t.dmRenownRankDown)(rankLabel(after.rankName))}
            </Pill>
          )}
        </div>

        <div className="flex flex-col gap-2">
          <label htmlFor={whyId} className="text-[13px] text-on-surface-variant">
            {t.dmRenownWhy} <span className="text-text-muted">{t.dmRenownOptional}</span>
          </label>
          <input
            id={whyId}
            value={reason}
            maxLength={200}
            autoComplete="off"
            onChange={(e) => setReason(e.target.value)}
            onKeyDown={(e) => isEnter(e) && void send()}
            data-field="renown-reason"
            className="h-10 rounded-[var(--radius-nav)] border border-hairline bg-plaque px-3 text-[14px] text-on-surface"
          />
        </div>

        {failed && (
          <p role="alert" className="text-[13px] text-crimson">
            {t.dmRenownError}
          </p>
        )}
      </div>
    </AppDialog>
  );
}

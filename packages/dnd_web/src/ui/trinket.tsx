import { useMemo, useState, type ReactNode } from 'react';
import { Dice5 } from 'lucide-react';
import type { Catalog } from '../engine';
import type { Texts } from '../i18n/texts';
import { Button } from './Button';
import { Option, SearchableList } from './wizard';

// La baratija del manual (tabla de 100 filas del catálogo): tirarla o elegirla
// sin tirar. Lo comparten el creador y la pantalla de Elecciones de una ficha
// anterior a la tabla; quien las usa decide dónde se guarda lo elegido. El azar
// es del cliente: el motor solo guarda qué salió.

export interface TrinketRow {
  id: string;
  roll: number;
  name: string;
}

/** Las filas del catálogo, en el orden de la tabla. */
export const trinketRows = (catalog: Catalog): TrinketRow[] =>
  catalog.trinkets
    .map((r) => ({ id: String(r.id), roll: Number(r.roll), name: String(r.name) }))
    .sort((a, b) => a.roll - b.roll);

/** Lo elegido, en una placa: el número de la tirada y el texto. */
export function TrinketShown({ row }: { row: Pick<TrinketRow, 'name'> & { roll?: number } }) {
  return (
    // `step-in`: cada tirada nueva entra como el resto de lo que aparece en un
    // asistente (la clave la pone quien lo usa).
    <div className="step-in plaque flex items-center gap-4 px-4 py-3.5" data-field="trinket">
      {row.roll !== undefined && (
        <span className="font-display num min-w-12 text-center text-[28px] text-gold tabular-nums">{row.roll}</span>
      )}
      <span className="min-w-0 flex-1 text-[15px] leading-snug">{row.name}</span>
    </div>
  );
}

/** Tirar un d100, elegir de la tabla y, con algo elegido, volver a tirar o
 *  quitar. Sin [onRemove] lo elegido queda como está (la pantalla de
 *  Elecciones): cambiarlo después es cosa de la mochila. [extra] suma un botón. */
export function TrinketActions({
  t,
  rows,
  chosen,
  onSet,
  onPick,
  onRemove,
  extra,
}: {
  t: Texts;
  rows: TrinketRow[];
  chosen: boolean;
  onSet: (id: string) => void;
  onPick: () => void;
  onRemove?: () => void;
  extra?: ReactNode;
}) {
  const roll = () => {
    const next = rows.find((r) => r.roll === 1 + Math.floor(Math.random() * 100));
    if (next) onSet(next.id);
  };
  if (chosen && !onRemove) return null;
  return (
    <div className="flex flex-wrap gap-2">
      {chosen ? (
        <>
          <Button tone="secondary" icon={Dice5} onClick={roll}>
            {t.crTrinketReroll}
          </Button>
          <Button tone="secondary" onClick={onRemove}>
            {t.invRemove}
          </Button>
        </>
      ) : (
        <>
          <Button icon={Dice5} onClick={roll}>
            {t.crTrinketRoll}
          </Button>
          <Button tone="secondary" onClick={onPick}>
            {t.crTrinketPick}
          </Button>
          {extra}
        </>
      )}
    </div>
  );
}

/** Elegir de la tabla con buscador por texto o número. Nada se confirma al
 *  tocar una fila: «Listo» la guarda. */
export function TrinketPickerBody({
  t,
  rows,
  initial,
  onChoose,
  onCancel,
}: {
  t: Texts;
  rows: TrinketRow[];
  initial: string | null;
  onChoose: (id: string) => void;
  onCancel: () => void;
}) {
  const [picked, setPicked] = useState<string | null>(initial);
  const current = useMemo(() => rows.find((r) => r.id === picked), [rows, picked]);
  return (
    <>
      <SearchableList
        items={rows}
        textOf={(r) => `${r.roll} ${r.name}`}
        label={t.crTrinketSearch}
        count={t.crTrinketCount(rows.length)}
        height="max-h-[420px]"
      >
        {(r) => (
          <Option
            key={r.id}
            id={r.id}
            selected={picked === r.id}
            title={
              <>
                <span className="font-display num mr-3 inline-block min-w-7 text-[18px] text-gold tabular-nums">{r.roll}</span>
                {r.name}
              </>
            }
            onClick={() => setPicked(r.id)}
          />
        )}
      </SearchableList>
      <div className="flex flex-wrap items-center justify-between gap-3">
        <span className="text-[13px] text-on-surface-variant">
          {current && (
            <>
              {t.crTrinketChosen}: <span className="font-bold text-gold">{current.roll}</span>
            </>
          )}
        </span>
        <span className="flex gap-2">
          <Button tone="secondary" onClick={onCancel}>
            {t.cancel}
          </Button>
          <Button disabled={!current} onClick={() => current && onChoose(current.id)}>
            {t.commonDone}
          </Button>
        </span>
      </div>
    </>
  );
}

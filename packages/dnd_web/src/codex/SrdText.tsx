import { SectionHeading } from '../ui/data';
import type { CodexDetail } from './entries';

type SrdBlock =
  | { kind: 'facts'; facts: [string, string][] }
  | { kind: 'table'; caption: string | null; head: string[]; rows: string[][] }
  | { kind: 'list'; items: string[] }
  | { kind: 'para'; label: string | null; text: string };

// «Activador: …» al principio de una trampa; «Fiebre. …» como rótulo de
// párrafo. Un rótulo de más de cuatro palabras es una oración («Slippery ice
// is Difficult Terrain.»), no un rótulo.
const FACT = /^([A-ZÁÉÍÓÚÑ][^.:,;·]{0,20}): (.+)$/;
const LABEL = /^([A-ZÁÉÍÓÚÑ][^.:,;·]{0,38})\. (.+)$/;

/**
 * Parte el texto del SRD en bloques. El catálogo lo guarda como líneas
 * planas —así se corrige a mano y se traduce por huella—, y estas son sus
 * únicas formas: datos de cabecera, tablas con columnas separadas por « · »
 * (la primera fila es el encabezado y la línea corta de antes, su título),
 * viñetas y párrafos con rótulo.
 */
function srdBlocks(text: string, withFacts: boolean): SrdBlock[] {
  const out: SrdBlock[] = [];
  const lines = text.split('\n').filter((l) => l.trim() !== '');
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i]!;
    const last = out.at(-1);
    if (line.includes(' · ')) {
      const columns = line.split(' · ').length;
      const rows: string[][] = [];
      while (i + 1 < lines.length && lines[i + 1]!.split(' · ').length === columns) rows.push(lines[++i]!.split(' · '));
      let caption: string | null = null;
      if (last?.kind === 'para' && !last.label && last.text.length < 60 && !/[.:]$/.test(last.text)) {
        out.pop();
        caption = last.text;
      }
      out.push({ kind: 'table', caption, head: line.split(' · '), rows });
      continue;
    }
    if (line.startsWith('• ')) {
      if (last?.kind === 'list') last.items.push(line.slice(2));
      else out.push({ kind: 'list', items: [line.slice(2)] });
      continue;
    }
    const fact = withFacts && out.every((b) => b.kind === 'facts') ? FACT.exec(line) : null;
    if (fact) {
      if (last?.kind === 'facts') last.facts.push([fact[1]!, fact[2]!]);
      else out.push({ kind: 'facts', facts: [[fact[1]!, fact[2]!]] });
      continue;
    }
    const label = LABEL.exec(line);
    out.push(
      label && label[1]!.split(' ').length <= 4
        ? { kind: 'para', label: label[1]!, text: label[2]! }
        : { kind: 'para', label: null, text: line },
    );
  }
  return out;
}

/**
 * El texto del SRD de las herramientas del DM y los objetos mágicos: con sus
 * tablas, rótulos y viñetas, en vez de una sola prosa corrida. El tamaño de
 * letra lo hereda: la tarjeta del Códice y el panel lateral usan distinto.
 */
export function SrdTextBody({ srd }: { srd: NonNullable<CodexDetail['srdText']> }) {
  return (
    <div className="flex flex-col gap-6">
      {srd.text && <SrdBlocks blocks={srdBlocks(srd.text, srd.facts === true)} />}
      {srd.sections.map((s) => (
        <section key={s.title}>
          <SectionHeading>{s.title}</SectionHeading>
          <div className="mt-2">
            <SrdBlocks blocks={srdBlocks(s.text, false)} />
          </div>
        </section>
      ))}
    </div>
  );
}

function SrdBlocks({ blocks }: { blocks: SrdBlock[] }) {
  return (
    <div className="flex flex-col gap-3 text-pretty text-on-surface">
      {blocks.map((b, i) => {
        switch (b.kind) {
          case 'facts':
            return (
              <dl key={i} className="grid gap-2.5 [grid-template-columns:repeat(auto-fill,minmax(min(260px,100%),1fr))]">
                {b.facts.map(([label, value]) => (
                  <div key={label} className="plaque px-3.5 py-[11px]">
                    <dt className="plaque-label">{label}</dt>
                    <dd className="mt-1.5 text-[15px] leading-normal">{value}</dd>
                  </div>
                ))}
              </dl>
            );
          case 'table':
            return (
              <div key={i} className="overflow-x-auto">
                <table className="plaque w-full border-separate border-spacing-0 overflow-hidden text-[0.94em] leading-normal tabular-nums">
                  {b.caption && <caption className="mb-2 text-left text-[14px] font-semibold">{b.caption}</caption>}
                  <thead>
                    <tr>
                      {b.head.map((h) => (
                        <th key={h} scope="col" className="plaque-label px-3.5 py-2.5 text-left font-normal">
                          {h}
                        </th>
                      ))}
                    </tr>
                  </thead>
                  <tbody>
                    {b.rows.map((row, r) => (
                      <tr key={r}>
                        {row.map((cell, c) => (
                          <td key={c} className="border-t border-hairline px-3.5 py-2.5 align-top">
                            {cell}
                          </td>
                        ))}
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            );
          case 'list':
            return (
              <ul key={i} className="list-disc pl-5 marker:text-gold">
                {b.items.map((it) => (
                  <li key={it} className="mb-1 last:mb-0">
                    {it}
                  </li>
                ))}
              </ul>
            );
          case 'para':
            return (
              <p key={i}>
                {b.label && <strong className="font-semibold">{b.label}. </strong>}
                {b.text}
              </p>
            );
        }
      })}
    </div>
  );
}

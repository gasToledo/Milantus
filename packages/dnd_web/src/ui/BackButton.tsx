import type { MouseEventHandler } from 'react';
import { ArrowLeft } from 'lucide-react';
import type { Texts } from '../i18n/texts';
import { Link, screenBackHref } from '../router';
import { Tooltip } from './primitives';

/**
 * El «Atrás» de una pantalla de adentro: un botón redondo de 44 px junto al
 * retrato o al título de lo que cierra. Era un enlace de 13 px arriba de todo
 * que pasaba desapercibido. El destino no se lee en el botón sino en el
 * tooltip y el nombre accesible ([label]: «Volver a la Mesa»).
 *
 * [back] y [onClick] son los del `Link`: volver por el historial cuando la
 * pantalla anterior es la que se quiere ver.
 */
export function BackButton({
  href,
  label,
  back = false,
  onClick,
}: {
  href: string;
  label: string;
  back?: boolean;
  onClick?: MouseEventHandler<HTMLAnchorElement>;
}) {
  return (
    <Tooltip content={label}>
      <Link
        back={back}
        href={href}
        onClick={onClick}
        aria-label={label}
        data-action="back"
        className="inline-flex size-11 shrink-0 items-center justify-center self-center rounded-full border border-hairline text-gold transition-colors duration-[120ms] ease-out hover:border-gold hover:bg-plaque"
      >
        <ArrowLeft size={18} aria-hidden="true" />
      </Link>
    </Tooltip>
  );
}

/**
 * El rótulo de un «Atrás» por historial en una ficha del Modo DM, que también
 * se abre desde el combate: `Link back` vuelve al origen real, y el rótulo
 * tiene que nombrarlo. Desde otro lado (un escenario) queda sin destino.
 */
export function backLabelFor(t: Texts, href: string, label: string): string {
  const origin = screenBackHref();
  if (!origin || origin === href) return label;
  return /\/dm\/campanas\/[^/]+\/combate$/.test(origin) ? t.backTo(t.dmSectionCombat) : t.luBack;
}

import { useCallback, useEffect, useState } from 'react';
import type { MapPing } from '../../api/campaignMap';

/** Lo que dura un pulso en pantalla. */
const PING_MS = 8000;

/** El pulso a dibujar: se apaga solo, y uno nuevo reemplaza al anterior. */
export function usePing(): [MapPing | null, (ping: MapPing) => void] {
  const [ping, setPing] = useState<MapPing | null>(null);
  useEffect(() => {
    if (!ping) return;
    const timer = setTimeout(() => setPing(null), PING_MS);
    return () => clearTimeout(timer);
  }, [ping]);
  return [ping, useCallback((next: MapPing) => setPing(next), [])];
}

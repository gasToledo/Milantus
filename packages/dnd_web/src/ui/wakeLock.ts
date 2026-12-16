import { useEffect } from 'react';

/**
 * Mientras [active], le pide al teléfono que no apague la pantalla: en un
 * combate largo se bloqueaba entre turnos y el cartel de turno llegaba tarde.
 * El navegador suelta el pedido solo al ocultar la pestaña, así que se vuelve
 * a pedir al volver a verla. Donde no hay `wakeLock`, o lo niega (batería baja,
 * permisos), todo queda como antes.
 */
export function useWakeLock(active: boolean) {
  useEffect(() => {
    if (!active || !('wakeLock' in navigator)) return;
    let sentinel: WakeLockSentinel | null = null;
    let gone = false;
    const request = () => {
      if (document.visibilityState !== 'visible') return;
      navigator.wakeLock.request('screen').then(
        (s) => {
          if (gone) void s.release();
          else sentinel = s;
        },
        () => {},
      );
    };
    const onVisible = () => request();
    request();
    document.addEventListener('visibilitychange', onVisible);
    return () => {
      gone = true;
      document.removeEventListener('visibilitychange', onVisible);
      void sentinel?.release();
    };
  }, [active]);
}

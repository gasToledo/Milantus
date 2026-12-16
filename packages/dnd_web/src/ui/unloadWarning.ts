import { useEffect } from 'react';

/** Con algo sin guardar, el navegador avisa antes de cerrar o recargar la
 *  pestaña. El «atrás» del navegador no pasa por acá (ver `setLeaveGuard`). */
export function useUnloadWarning(active: boolean) {
  useEffect(() => {
    if (!active) return;
    const warn = (e: BeforeUnloadEvent) => e.preventDefault();
    window.addEventListener('beforeunload', warn);
    return () => window.removeEventListener('beforeunload', warn);
  }, [active]);
}

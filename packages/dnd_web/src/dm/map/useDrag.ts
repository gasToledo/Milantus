// Arrastre con eventos de puntero y no con el nativo de HTML, que no anda con
// el dedo. Lo usan los pines y fichas del mapa y las filas de Personajes.
import { useRef, type MouseEvent, type PointerEvent } from 'react';

/** Hasta acá sigue siendo un toque: un dedo nunca se queda del todo quieto. */
const SLOP = 4;

export interface DragHandlers {
  /** Con lo que se corrió el puntero desde que se apretó. */
  move: (e: PointerEvent, dx: number, dy: number) => void;
  drop: (e: PointerEvent, dx: number, dy: number) => void;
  cancel: () => void;
}

/** Devuelve los manejadores para poner en cada cosa arrastrable. */
export function useDrag() {
  const press = useRef<{ x: number; y: number } | null>(null);
  const dragged = useRef(false);
  return ({ move, drop, cancel }: DragHandlers) => ({
    onPointerDown(e: PointerEvent) {
      if (e.button !== 0) return;
      e.currentTarget.setPointerCapture(e.pointerId);
      press.current = { x: e.clientX, y: e.clientY };
      dragged.current = false;
    },
    onPointerMove(e: PointerEvent) {
      if (!press.current) return;
      const dx = e.clientX - press.current.x;
      const dy = e.clientY - press.current.y;
      if (!dragged.current && Math.hypot(dx, dy) <= SLOP) return;
      dragged.current = true;
      move(e, dx, dy);
    },
    onPointerUp(e: PointerEvent) {
      if (!press.current) return;
      const { x, y } = press.current;
      press.current = null;
      if (dragged.current) drop(e, e.clientX - x, e.clientY - y);
    },
    onPointerCancel() {
      press.current = null;
      cancel();
    },
    // El navegador manda un clic al soltar: después de arrastrar no es un
    // toque. `detail` 0 es el teclado, que nunca se descarta.
    onClickCapture(e: MouseEvent) {
      if (!dragged.current || e.detail === 0) return;
      dragged.current = false;
      e.preventDefault();
      e.stopPropagation();
    },
  });
}

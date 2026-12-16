import type { KeyboardEvent } from 'react';

/**
 * Un Enter que confirma lo escrito, no el que cierra una palabra a medio
 * componer: con un IME (japonés, chino) o el autocompletado de un teclado de
 * celular, ese Enter acepta la palabra y no tiene que guardar. Safari entrega
 * `isComposing` ya en `false` para ese Enter, pero sigue marcándolo con
 * `keyCode` 229; por eso se miran los dos.
 */
export const isEnter = (e: KeyboardEvent) => e.key === 'Enter' && !e.nativeEvent.isComposing && e.keyCode !== 229;

import { useEffect, useId, useMemo, useRef, useState, type FormEvent, type ReactNode } from 'react';
import * as Dialog from '@radix-ui/react-dialog';
import { useTexts } from '../../i18n/context';
import { Button } from '../../ui/Button';

export const MAP_IMAGE_TYPES = 'image/png,image/jpeg,image/webp,image/gif';

const FIELD = 'rounded-[8px] border border-hairline bg-plaque';

/** El marco de «Nuevo mapa» del lienzo. No es `AppDialog`: el lienzo lleva los
 *  botones a la derecha y no la barra de celdas. */
function Frame({ title, onClose, onSubmit, children }: { title: string; onClose: () => void; onSubmit: (e: FormEvent) => void; children: ReactNode }) {
  return (
    <Dialog.Root open onOpenChange={(open) => !open && onClose()}>
      <Dialog.Portal>
        <Dialog.Overlay className="pop-overlay fixed inset-0 z-40 bg-scrim" />
        <Dialog.Content className="pop-dialog card fixed top-1/2 left-1/2 z-50 max-h-[85vh] w-[calc(100vw-32px)] max-w-[440px] -translate-x-1/2 -translate-y-1/2 overflow-y-auto p-5">
          <Dialog.Title className="font-display text-[22px] text-on-surface">{title}</Dialog.Title>
          <Dialog.Description className="sr-only">{title}</Dialog.Description>
          <form onSubmit={onSubmit} className="mt-4 flex flex-col gap-4">
            {children}
          </form>
        </Dialog.Content>
      </Dialog.Portal>
    </Dialog.Root>
  );
}

function NameField({ value, onChange }: { value: string; onChange: (name: string) => void }) {
  const t = useTexts();
  return (
    <label className="flex flex-col gap-1.5">
      <span className="eyebrow">{t.mapName}</span>
      <input
        type="text"
        autoFocus
        autoComplete="off"
        // El tope del servidor.
        maxLength={80}
        value={value}
        onChange={(e) => onChange(e.target.value)}
        data-field="map-name"
        className={`${FIELD} h-11 px-3 text-[14px] text-on-surface`}
      />
    </label>
  );
}

function Actions({ confirm, disabled, onClose }: { confirm: string; disabled: boolean; onClose: () => void }) {
  const t = useTexts();
  return (
    <div className="flex justify-end gap-2 pt-1">
      <Button tone="secondary" className="min-h-11" onClick={onClose}>
        {t.cancel}
      </Button>
      <Button type="submit" className="min-h-11" disabled={disabled}>
        {confirm}
      </Button>
    </div>
  );
}

/** Corre la escritura una sola vez; si falla, el diálogo queda abierto con lo
 *  cargado. El aviso lo da quien escribe. */
function useSubmit(ready: boolean, write: () => Promise<boolean>, onClose: () => void) {
  const [busy, setBusy] = useState(false);
  const submit = async (e: FormEvent) => {
    e.preventDefault();
    if (!ready || busy) return;
    setBusy(true);
    if (await write()) onClose();
    else setBusy(false);
  };
  return { busy, submit: (e: FormEvent) => void submit(e) };
}

export function NewMapDialog({ onCreate, onClose }: { onCreate: (name: string, file: File) => Promise<boolean>; onClose: () => void }) {
  const t = useTexts();
  const labelId = useId();
  const input = useRef<HTMLInputElement>(null);
  const [name, setName] = useState('');
  const [file, setFile] = useState<File | null>(null);
  const preview = useMemo(() => file && URL.createObjectURL(file), [file]);
  useEffect(() => () => void (preview && URL.revokeObjectURL(preview)), [preview]);
  const ready = name.trim() !== '' && file !== null;
  const { busy, submit } = useSubmit(ready, () => onCreate(name.trim(), file!), onClose);

  return (
    <Frame title={t.mapNew} onClose={onClose} onSubmit={submit}>
      <NameField value={name} onChange={setName} />
      <div role="group" aria-labelledby={labelId} className="flex flex-col gap-1.5">
        <span id={labelId} className="eyebrow">
          {t.mapImage}
        </span>
        <div className={`${FIELD} flex items-center gap-3 p-2.5`}>
          <span className="h-11 w-16 shrink-0 overflow-hidden rounded-[6px] bg-hairline">
            {preview && <img src={preview} alt="" className="h-full w-full object-cover" />}
          </span>
          <span className="min-w-0 flex-1 truncate text-[14px] text-on-surface">{file?.name}</span>
          <Button tone="secondary" shape="pill" className="min-h-9" onClick={() => input.current?.click()}>
            {file ? t.luChange : t.mapPickImage}
          </Button>
        </div>
        <input
          ref={input}
          type="file"
          accept={MAP_IMAGE_TYPES}
          data-field="new-map-image"
          className="hidden"
          onChange={(e) => {
            const picked = e.target.files?.[0];
            if (picked) setFile(picked);
            e.target.value = '';
          }}
        />
      </div>
      <Actions confirm={t.mapCreate} disabled={!ready || busy} onClose={onClose} />
    </Frame>
  );
}

export function RenameMapDialog({ initial, onRename, onClose }: { initial: string; onRename: (name: string) => Promise<boolean>; onClose: () => void }) {
  const t = useTexts();
  const [name, setName] = useState(initial);
  const ready = name.trim() !== '';
  const { busy, submit } = useSubmit(ready, () => onRename(name.trim()), onClose);
  return (
    <Frame title={t.mapRename} onClose={onClose} onSubmit={submit}>
      <NameField value={name} onChange={setName} />
      <Actions confirm={t.commonSave} disabled={!ready || busy} onClose={onClose} />
    </Frame>
  );
}

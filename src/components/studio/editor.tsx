'use client';
import { Columns2, Monitor, MoreHorizontal, Smartphone, Tablet } from 'lucide-react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useCallback, useEffect, useRef, useState } from 'react';
import { api, ApiError, errorText, useApi } from '@/lib/client';
import type { ConceptContent } from '@/lib/concepts/schema';
import { SampleBadge } from '../lead';
import { useViewer } from '../shell';
import { Button, buttonClass, cx, Dialog, ErrorNote, Menu, MenuItem, Segmented, Skeleton, Tabs, useToast } from '../ui';
import { Compare } from './compare';
import { DesignTab } from './design-tab';
import { FilesTab } from './files-tab';
import { Preview, type Device } from './preview';
import { ShareDialog } from './share-dialog';
import { previewUrl, type Detail } from './shared';
import { TextTab } from './text-tab';
import { useTr } from '../i18n';

type Patch = { title?: string; direction?: string; language?: string; content?: ConceptContent };
export type Save = (p: Patch, o?: { now?: boolean }) => void;
type Tab = 'design' | 'text' | 'files';
const DELAY = 600;

export function Editor({ id }: { id: string }) {
  const tr = useTr();
  // While a job runs its progress is polled; otherwise the page only reloads after a change.
  const { data, error, mutate } = useApi<Detail>(`/api/concepts/${id}`, { keepPreviousData: false, refreshInterval: (d) => (d?.jobs.some((j) => j.status === 'queued' || j.status === 'running') ? 1500 : 0) });
  if (error && !data) return <ErrorNote onRetry={error.status === 404 ? undefined : () => mutate()}>{error.status === 404 ? <>{tr('This concept does not exist or was deleted.')}{' '}<Link href="/studio" className="underline">{tr('Back to Demo Studio')}</Link></> : tr(error.message)}</ErrorNote>;
  if (!data) return <div className="flex flex-col gap-4"><Skeleton className="h-10 w-80 max-w-full" /><div className="grid gap-4 lg:grid-cols-[20rem_minmax(0,1fr)]"><Skeleton className="h-96" /><Skeleton className="aspect-[16/10]" /></div></div>;
  return <Loaded data={data} reload={() => void mutate()} replace={(d) => void mutate(d, { revalidate: false })} />;
}

function Loaded({ data, reload, replace }: { data: Detail; reload: () => void; replace: (d: Detail) => void }) {
  const tr = useTr();
  const id = data.concept.id;
  const { can } = useViewer();
  const write = can('leads.write');
  const router = useRouter();
  const toast = useToast();
  const [draft, setDraft] = useState(data.concept);
  const [version, setVersion] = useState(data.concept.updated_at);
  const [state, setState] = useState<'saved' | 'waiting' | 'saving' | 'error'>('saved');
  const [fieldErrors, setFieldErrors] = useState<Record<string, string>>({});
  const [tab, setTab] = useState<Tab>('design');
  const [device, setDevice] = useState<Device>('desktop');
  const [view, setView] = useState<'preview' | 'compare'>('preview');
  const [pane, setPane] = useState<'page' | 'edit'>('page');
  const [section, setSection] = useState<{ id: string; n: number } | null>(null);
  const [share, setShare] = useState(false);
  const [removing, setRemoving] = useState(false);
  const pending = useRef<Patch>({});
  const timer = useRef<ReturnType<typeof setTimeout>>(undefined);
  const running = useRef(false);

  /** One request at a time. Whatever is typed meanwhile goes into the next one, so answers cannot arrive out of order. */
  const flush = useCallback(async () => {
    clearTimeout(timer.current);
    if (running.current || !Object.keys(pending.current).length) return;
    running.current = true;
    const sent = pending.current;
    pending.current = {};
    setState('saving');
    let failed = false;
    try {
      const d = await api<Detail>(`/api/concepts/${id}`, { method: 'PATCH', body: sent });
      // Text the server trims or completes comes back only when nobody has typed since.
      if (!Object.keys(pending.current).length) setDraft(sent.content ? (c) => ({ ...d.concept, content: c.content }) : d.concept);
      replace(d);
      setFieldErrors({});
      setVersion(d.concept.updated_at);
      setState(Object.keys(pending.current).length ? 'waiting' : 'saved');
    } catch (e) {
      if (e instanceof ApiError && Array.isArray(e.details)) setFieldErrors(Object.fromEntries((e.details as { path: string; message: string }[]).map((x) => [x.path, x.message])));
      else toast(tr(errorText(e)), { tone: 'error' });
      // Kept, so the next change or another try sends it again. It is not repeated by itself: the same text would fail again.
      failed = !Object.keys(pending.current).length;
      pending.current = { ...sent, ...pending.current };
      setState('error');
    } finally {
      running.current = false;
      if (!failed && Object.keys(pending.current).length) timer.current = setTimeout(() => void flushRef.current(), DELAY);
    }
  }, [id, replace, toast, tr]);
  const flushRef = useRef(flush);
  useEffect(() => { flushRef.current = flush; }, [flush]);
  useEffect(() => {
    const leave = (e: BeforeUnloadEvent) => { if (Object.keys(pending.current).length || running.current) e.preventDefault(); };
    window.addEventListener('beforeunload', leave);
    return () => { window.removeEventListener('beforeunload', leave); void flushRef.current(); };
  }, []);

  const save: Save = (p, o) => {
    if (!write) return;
    setDraft((d) => ({ ...d, ...(p as Partial<typeof d>) }));
    pending.current = { ...pending.current, ...p };
    setState('waiting');
    clearTimeout(timer.current);
    if (o?.now) void flush();
    else timer.current = setTimeout(() => void flushRef.current(), DELAY);
  };
  const showSection = (s: string) => setSection((x) => ({ id: s, n: (x?.n ?? 0) + 1 }));
  const remove = async () => {
    try { pending.current = {}; clearTimeout(timer.current); await api(`/api/concepts/${id}`, { method: 'DELETE' }); toast(tr('Concept deleted.')); router.push('/studio'); } catch (e) { toast(tr(errorText(e)), { tone: 'error' }); }
  };
  const duplicate = async () => {
    try { const r = await api<{ id: string }>(`/api/concepts/${id}/duplicate`, { body: {} }); toast(tr('Copy created. You are now editing the copy.')); router.push(`/studio/${r.id}`); } catch (e) { toast(tr(errorText(e)), { tone: 'error' }); }
  };

  const b = data.business;
  const status = tr({ saved: 'Saved', waiting: 'Saving', saving: 'Saving', error: 'Not saved' }[state]);
  return (
    <div className="flex flex-col gap-4 lg:h-[calc(100dvh-4.5rem)]">
      <header className="flex flex-wrap items-start justify-between gap-x-6 gap-y-3">
        <div className="min-w-0 flex-1 basis-60">
          <p className="mb-1 text-xs text-fg-3"><Link href="/studio" className="hover:text-fg hover:underline">{tr('Demo Studio')}</Link></p>
          <h1 className="truncate text-xl leading-7"><Link href={`/leads/${b.id}`} className="hover:underline">{b.name}</Link></h1>
          <p className="mt-1 flex flex-wrap items-center gap-x-3 gap-y-1 text-xs text-fg-3" aria-live="polite">
            {b.is_sample && <SampleBadge />}
            {write ? <span className={cx(state === 'error' && 'text-bad')}>{status}</span> : <span>{tr('Your role can view this concept but not change it.')}</span>}
            {state === 'error' && <button type="button" className="text-violet-soft hover:underline" onClick={() => void flush()}>{tr('Try again')}</button>}
          </p>
        </div>
        <div className="flex items-center gap-2">
          <a href={previewUrl(id, version)} target="_blank" rel="noreferrer" className={buttonClass()}>{tr('Open full size')}</a>
          {can('concepts.share') && <Button variant="primary" onClick={() => setShare(true)}>{tr('Share')}</Button>}
          {write && (<Menu label={tr('More actions')} trigger={<span className={cx(buttonClass(), 'px-2')}><MoreHorizontal className="size-4" /></span>}>
              {(close) => (<><MenuItem onClick={() => { close(); void duplicate(); }}>{tr('Duplicate')}</MenuItem><MenuItem danger onClick={() => { close(); setRemoving(true); }}>{tr('Delete concept')}</MenuItem></>)}
            </Menu>)}
        </div>
      </header>

      <div className="lg:hidden"><Tabs<'page' | 'edit'> label={tr('View')} value={pane} onChange={setPane} items={[{ id: 'page', label: tr('Page') }, { id: 'edit', label: tr('Edit') }]} /></div>
      <div className="grid min-h-0 flex-1 gap-4 lg:grid-cols-[21rem_minmax(0,1fr)]">
        <aside aria-label={tr('Concept settings')} className={cx('panel flex min-h-0 flex-col overflow-hidden', pane !== 'edit' && 'max-lg:hidden')}>
          <div className="px-4 pt-1"><Tabs<Tab> label={tr('Edit')} value={tab} onChange={setTab} items={[{ id: 'design', label: tr('Design') }, { id: 'text', label: tr('Text') }, { id: 'files', label: tr('Files') }]} /></div>
          <div className="min-h-0 flex-1 overflow-y-auto p-4">
            {tab === 'design' && <DesignTab concept={draft} edited={data.edited} write={write} save={save} />}
            {tab === 'text' && <TextTab content={draft.content} facts={data.facts} claims={data.claims} engine={draft.engine} errors={fieldErrors} write={write} save={save} onSection={showSection} />}
            {tab === 'files' && <FilesTab data={data} write={write} reload={reload} before={flush} />}
          </div>
        </aside>
        <section aria-label={tr('Preview')} className={cx('flex min-h-0 min-w-0 flex-col gap-3', pane !== 'page' && 'max-lg:hidden')}>
          <div className="flex flex-wrap items-center justify-between gap-2">
            <Segmented<Device> label={tr('Screen size')} value={device} onChange={(d) => { setDevice(d); setView('preview'); }} items={[{ id: 'desktop', label: <><Monitor aria-hidden />{tr('Desktop')}</> }, { id: 'tablet', label: <><Tablet aria-hidden />{tr('Tablet')}</> }, { id: 'mobile', label: <><Smartphone aria-hidden />{tr('Phone|device')}</> }]} />
            <Button size="sm" aria-pressed={view === 'compare'} className={cx(view === 'compare' && 'bg-steel')} onClick={() => setView((v) => (v === 'compare' ? 'preview' : 'compare'))}><Columns2 className="size-3.5" />{tr('Compare with today')}</Button>
          </div>
          {view === 'compare' ? <Compare data={data} version={version} device={device} /> : <Preview id={id} version={version} device={device} section={section} />}
        </section>
      </div>
      <ShareDialog open={share} onClose={() => setShare(false)} data={data} before={flush} />
      <Dialog open={removing} onClose={() => setRemoving(false)} title={tr('Delete this concept?')} size="sm" footer={<><Button onClick={() => setRemoving(false)}>{tr('Cancel')}</Button><Button variant="danger" onClick={remove}>{tr('Delete concept')}</Button></>}>
        <p className="text-sm text-fg-2">{tr('Its shared links stop working, and its pictures and presentation are removed. This cannot be undone.')}</p>
      </Dialog>
    </div>
  );
}

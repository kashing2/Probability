'use client';
import { ArrowRight, Check, Download, FileSpreadsheet, TriangleAlert } from 'lucide-react';
import { useRef, useState } from 'react';
import { api, errorText, useApi } from '@/lib/client';
import { ago, num } from '@/lib/format';
import { IMPORT_FIELDS, type ImportField, type Mapping } from '@/lib/import';
import type { ImportResult, Preview, PreviewRow } from '@/server/imports';
import { useViewer } from '../shell';
import { Button, buttonClass, cx, Dialog, ErrorNote, Field, Select } from '../ui';
import { useMembers, useRefresh } from './hooks';
import { TagInput } from './pickers';

const STEPS = ['Choose a file', 'Match columns', 'Check rows', 'Import'];
const label = (f: string) => IMPORT_FIELDS.find((x) => x.id === f)?.label ?? f;

export function ImportWizard({ onClose, onShowTag, onDuplicates }: { onClose: () => void; onShowTag: (tag: string | null) => void; onDuplicates: () => void }) {
  const [step, setStep] = useState(0);
  const [file, setFile] = useState<File | null>(null);
  const [preview, setPreview] = useState<Preview | null>(null);
  const [mapping, setMapping] = useState<Mapping>({});
  const [tags, setTags] = useState<string[]>([]);
  const [assignee, setAssignee] = useState('');
  const [progress, setProgress] = useState<{ done: number; total: number } | null>(null);
  const [result, setResult] = useState<ImportResult | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const members = useMembers();
  const refresh = useRefresh();

  const check = async (f: File, m?: Mapping) => {
    const form = new FormData();
    form.append('file', f);
    if (m) form.append('mapping', JSON.stringify(m));
    return api<Preview>('/api/imports/preview', { form });
  };
  const guard = async (run: () => Promise<void>) => {
    setBusy(true);
    setError(null);
    try { await run(); } catch (e) { setError(errorText(e)); }
    setBusy(false);
  };
  const choose = (f: File | undefined) => f && guard(async () => {
    const p = await check(f);
    setFile(f); setPreview(p); setMapping(p.mapping); setStep(1);
  });
  const verify = () => guard(async () => { setPreview(await check(file!, mapping)); setStep(2); });
  const run = () => guard(async () => {
    setStep(3);
    setProgress({ done: 0, total: preview!.total });
    const form = new FormData();
    form.append('file', file!);
    form.append('mapping', JSON.stringify(mapping));
    form.append('options', JSON.stringify({ tags, assigned_to: assignee || null }));
    // Read as a stream, because the server reports progress line by line.
    const res = await fetch('/api/imports', { method: 'POST', body: form });
    if (!res.ok || !res.body) throw new Error((await res.json().catch(() => null))?.error ?? `The server responded ${res.status}.`);
    const reader = res.body.pipeThrough(new TextDecoderStream()).getReader();
    let rest = '';
    let finished = false;
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      const lines = (rest + value).split('\n');
      rest = lines.pop()!;
      for (const l of lines.filter(Boolean)) {
        const m = JSON.parse(l) as { done?: number; total?: number; result?: ImportResult; error?: string };
        if (m.error) throw new Error(m.error);
        if (m.result) { setResult(m.result); finished = true; } else setProgress({ done: m.done!, total: m.total! });
      }
    }
    void refresh();
    if (!finished) throw new Error('The connection was lost. The import continues on the server. Look at the import history in a minute.');
  });

  const usable = (preview?.counts.ready ?? 0);
  const running = step === 3 && !result && !error;
  const footer =
    step === 1 ? <><Button onClick={() => setStep(0)}>Back</Button><Button variant="primary" busy={busy} disabled={mapping.name === undefined} onClick={verify}>Check rows</Button></>
      : step === 2 ? <><Button onClick={() => setStep(1)}>Back</Button><Button variant="primary" disabled={!usable} onClick={run}>Import {num(usable)} {usable === 1 ? 'row' : 'rows'}</Button></>
        : step === 3 && (result || error) ? <>{result && result.to_review > 0 && <Button onClick={() => { onClose(); onDuplicates(); }}>Review {num(result.to_review)} possible {result.to_review === 1 ? 'duplicate' : 'duplicates'}</Button>}<Button variant="primary" onClick={() => { onClose(); if (result) onShowTag(tags[0] ?? null); }}>{result ? 'Show leads' : 'Close'}</Button></> : undefined;
  return (
    <Dialog open size="lg" onClose={() => { if (!running) onClose(); }} title="Import leads" footer={footer}>
      <ol className="mb-4 flex gap-1.5 text-xs" aria-label="Progress">
        {STEPS.map((s, i) => (
          <li key={s} aria-current={i === step ? 'step' : undefined} className="min-w-0 flex-1">
            <span className={cx('mb-1.5 block h-0.5 rounded-full', i <= step ? 'bg-violet' : 'bg-steel')} />
            <span className={cx('block truncate', i === step ? 'text-fg' : 'text-fg-3 max-sm:hidden')}>{s}</span>
          </li>
        ))}
      </ol>
      {error && step < 3 && <div className="mb-3"><ErrorNote>{error}</ErrorNote></div>}
      {step === 0 && <Upload busy={busy} onFile={choose} />}
      {step === 1 && preview && <MapColumns preview={preview} mapping={mapping} onChange={setMapping} />}
      {step === 2 && preview && (
        <>
          <CheckRows preview={preview} />
          <div className="mt-4 grid gap-3 border-t border-line pt-4 sm:grid-cols-2">
            <Field label="Tag every imported lead" hint="Makes this file easy to find again.">{(id) => <TagInput id={id} value={tags} onChange={setTags} />}</Field>
            <Field label="Assign new leads to">{(id) => <Select id={id} value={assignee} onChange={(e) => setAssignee(e.target.value)}><option value="">Nobody</option>{members.map((m) => <option key={m.id} value={m.id}>{m.name}</option>)}</Select>}</Field>
          </div>
        </>
      )}
      {step === 3 && (result ? <Result r={result} /> : error ? <ErrorNote>{error}</ErrorNote> : progress && (
        <div className="py-8" role="status">
          <div className="mb-2 flex justify-between text-sm"><span>Importing. Keep this window open to see the result.</span><span className="tnum text-fg-2">{num(progress.done)} of {num(progress.total)}</span></div>
          <div className="h-1.5 overflow-hidden rounded-full bg-steel"><div className="h-full rounded-full bg-violet transition-[width] duration-300" style={{ width: `${(progress.done / Math.max(1, progress.total)) * 100}%` }} /></div>
        </div>
      ))}
    </Dialog>
  );
}

function Upload({ busy, onFile }: { busy: boolean; onFile: (f: File | undefined) => void }) {
  const input = useRef<HTMLInputElement>(null);
  const [over, setOver] = useState(false);
  const { data } = useApi<{ items: { id: string; filename: string; total: number; created: number; matched: number; skipped: number; created_at: string; user_name: string | null }[] }>('/api/imports');
  return (
    <>
      <div onDragOver={(e) => { e.preventDefault(); setOver(true); }} onDragLeave={() => setOver(false)} onDrop={(e) => { e.preventDefault(); setOver(false); onFile(e.dataTransfer.files[0]); }}
        className={cx('flex flex-col items-center gap-3 rounded-lg border border-dashed px-4 py-10 text-center transition-colors', over ? 'border-violet-hi bg-violet-tint' : 'border-line-strong bg-coal')}>
        <FileSpreadsheet className="size-6 text-fg-3" aria-hidden />
        <div><p className="text-sm">Drop a CSV or Excel file here</p><p className="mt-1 text-xs text-fg-3">Up to 5 MB and 5,000 rows. Column names can be in English, Malay or Chinese.</p></div>
        <input ref={input} type="file" accept=".csv,.tsv,.txt,.xlsx" className="hidden" onChange={(e) => { onFile(e.target.files?.[0]); e.target.value = ''; }} />
        <div className="flex flex-wrap justify-center gap-2">
          <Button variant="primary" busy={busy} onClick={() => input.current?.click()}>Choose a file</Button>
          <a href="/api/imports/template" download className={buttonClass('ghost')}><Download className="size-3.5" />Empty template</a>
        </div>
      </div>
      {!!data?.items.length && (
        <section className="mt-5">
          <h3 className="mb-1.5 text-xs font-medium text-fg-2">Earlier imports</h3>
          <ul className="divide-y divide-line rounded-lg border border-line">
            {data.items.slice(0, 8).map((i) => (
              <li key={i.id} className="flex flex-wrap items-baseline gap-x-3 px-3 py-2 text-xs">
                <span className="min-w-0 flex-1 truncate text-sm">{i.filename}</span>
                <span className="tnum text-fg-2">{num(i.created)} added, {num(i.matched)} matched{i.skipped ? `, ${num(i.skipped)} skipped` : ''}{i.created + i.matched + i.skipped < i.total ? ` of ${num(i.total)}` : ''}</span>
                <span className="text-fg-3">{ago(i.created_at)}{i.user_name ? ` by ${i.user_name}` : ''}</span>
              </li>
            ))}
          </ul>
        </section>
      )}
    </>
  );
}

function MapColumns({ preview, mapping, onChange }: { preview: Preview; mapping: Mapping; onChange: (m: Mapping) => void }) {
  const fieldOf = (c: number) => (Object.entries(mapping).find(([, i]) => i === c)?.[0] ?? '') as ImportField | '';
  const set = (c: number, f: ImportField | '') => {
    const next = Object.fromEntries(Object.entries(mapping).filter(([k, i]) => i !== c && k !== f)) as Mapping;
    onChange(f ? { ...next, [f]: c } : next);
  };
  const used = Object.keys(mapping).length;
  return (
    <>
      <p className="mb-3 text-sm text-fg-2">{preview.filename}: {num(preview.total)} rows, {preview.encoding === 'Excel' ? 'Excel workbook, first sheet' : `read as ${preview.encoding}`}. {used} of {preview.headers.length} columns are matched. Change any that are wrong. Columns without a match are left out.</p>
      <ul className="divide-y divide-line rounded-lg border border-line">
        {preview.headers.map((h, c) => {
          const f = fieldOf(c);
          return (
            <li key={c} className="grid items-center gap-x-3 gap-y-1.5 px-3 py-2 sm:grid-cols-[minmax(0,1fr)_1rem_13rem]">
              <div className="min-w-0"><p className={cx('truncate text-sm', !f && 'text-fg-2')}>{h}</p><p className="truncate text-xs text-fg-3">{preview.samples[c]!.join(', ') || 'Empty column'}</p></div>
              <ArrowRight className={cx('size-3.5 max-sm:hidden', f ? 'text-violet-hi' : 'text-line-strong')} aria-hidden />
              <Select aria-label={`Field for column ${h}`} value={f} onChange={(e) => set(c, e.target.value as ImportField | '')}>
                <option value="">Leave out</option>
                {IMPORT_FIELDS.map((x) => <option key={x.id} value={x.id}>{x.label}{mapping[x.id] !== undefined && mapping[x.id] !== c ? ' (move here)' : ''}</option>)}
              </Select>
            </li>
          );
        })}
      </ul>
      {mapping.name === undefined && <p role="alert" className="mt-3 text-sm text-warn">Choose the column that holds the business name.</p>}
    </>
  );
}

const SHOW = [['all', 'Needs attention'], ['clean', 'Ready']] as const;
function CheckRows({ preview: p }: { preview: Preview }) {
  const c = p.counts;
  const attention = p.rows.filter((r) => r.error || r.warnings.length || r.duplicate);
  const clean = p.rows.filter((r) => !attention.includes(r));
  const [show, setShow] = useState<'all' | 'clean'>(attention.length ? 'all' : 'clean');
  const rows = show === 'all' ? attention : clean;
  const facts: [number, string][] = [
    [c.existing, 'are already in your list. They fill empty fields there and add nothing twice.'], [c.in_file, 'repeat a business from the same file and are joined with it.'],
    [c.possible, 'look similar to another record. They are added and listed for you to compare.'], [c.warnings, 'have a value that cannot be used. The value is left out, the row is kept.'], [c.no_name, 'have no business name and are skipped.']
  ];
  return (
    <>
      <p className="text-sm"><span className="tnum font-medium">{num(c.ready)}</span> of <span className="tnum">{num(p.total)}</span> rows can be imported.</p>
      <ul className="mt-1.5 flex flex-col gap-0.5 text-sm text-fg-2">{facts.filter(([n]) => n).map(([n, t]) => <li key={t} className="flex gap-2"><span className="tnum min-w-6 shrink-0 text-fg">{num(n)}</span>{t}</li>)}</ul>
      <div className="mt-3 flex gap-1">
        {SHOW.map(([id, t]) => <button key={id} type="button" aria-pressed={show === id} disabled={!(id === 'all' ? attention : clean).length} onClick={() => setShow(id)} className={cx('h-7 rounded px-2 text-xs disabled:opacity-40', show === id ? 'bg-steel text-fg' : 'text-fg-3 hover:text-fg')}>{t}</button>)}
      </div>
      <div className="mt-1.5 max-h-72 overflow-auto rounded-lg border border-line">
        <table className="w-full text-left sm:min-w-[34rem] text-xs">
          <thead className="sticky top-0 z-[1] bg-coal text-fg-3"><tr>{['Row', 'Business', 'Contact', 'What will happen'].map((h) => <th key={h} scope="col" className={cx('border-b border-line px-3 py-2 font-medium', h === 'Contact' && 'max-sm:hidden')}>{h}</th>)}</tr></thead>
          <tbody className="divide-y divide-line">
            {rows.slice(0, 200).map((r) => (
              <tr key={r.row} className="align-top">
                <td className="tnum px-3 py-2 text-fg-3">{r.row}</td>
                <td className="max-w-48 px-3 py-2 max-sm:max-w-28"><span className="line-clamp-2 break-words text-sm">{r.input.name || <span className="text-fg-3">No name</span>}</span></td>
                <td className="max-w-40 truncate px-3 py-2 text-fg-2 max-sm:hidden">{[r.input.phone, r.input.email, r.input.website_url?.replace(/^https?:\/\/(www\.)?|\/$/g, '')].filter(Boolean).join(', ') || <span className="text-fg-3">None</span>}</td>
                <td className="px-3 py-2"><Verdict r={r} /></td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {rows.length > 200 && <p className="mt-1.5 text-xs text-fg-3">Showing the first 200.</p>}
    </>
  );
}
function Verdict({ r }: { r: PreviewRow }) {
  if (r.error) return <span className="text-bad">Skipped. {r.error}</span>;
  const d = r.duplicate;
  return (
    <div className="flex flex-col gap-0.5">
      {d ? <span className="text-fg-2">{d.same ? 'Joined with' : 'Added, similar to'} {d.row ? `row ${d.row}` : d.name} ({d.reasons.join(', ')})</span> : <span className="text-fg-3">Added</span>}
      {r.warnings.map((w) => <span key={w.field} className="flex items-start gap-1.5 text-warn"><TriangleAlert className="mt-0.5 size-3 shrink-0" aria-hidden /><span>{label(w.field)} “{w.value}”: {w.message}</span></span>)}
    </div>
  );
}

function Result({ r }: { r: ImportResult }) {
  const { can } = useViewer();
  return (
    <div role="status">
      <p className="flex items-center gap-2 text-base font-medium"><span className="flex size-5 items-center justify-center rounded-full bg-good text-ink"><Check className="size-3" strokeWidth={3} aria-hidden /></span>Import finished</p>
      <dl className="mt-3 grid grid-cols-3 gap-px overflow-hidden rounded-lg border border-line bg-line">
        {([['Added', r.created], ['Matched existing', r.matched], ['Skipped', r.skipped]] as const).map(([t, n]) => <div key={t} className="bg-graphite px-3 py-2.5"><dt className="text-xs text-fg-3">{t}</dt><dd className="tnum mt-0.5 text-xl font-semibold">{num(n)}</dd></div>)}
      </dl>
      {r.suppressed > 0 && <p className="mt-3 text-sm text-fg-2">{num(r.suppressed)} of the added leads use a contact on your do-not-contact list. They were filed under Do Not Contact.</p>}
      {can('leads.write') && r.to_review > 0 && <p className="mt-3 text-sm text-fg-2">{num(r.to_review)} look similar to another record. Compare them to keep your list clean.</p>}
      {r.errors.length > 0 && (
        <div className="mt-4"><h3 className="mb-1 text-xs font-medium text-fg-2">Skipped rows</h3>
          <ul className="max-h-48 divide-y divide-line overflow-auto rounded-lg border border-line text-xs">{r.errors.map((e) => <li key={e.row} className="flex gap-3 px-3 py-1.5"><span className="tnum w-14 shrink-0 text-fg-3">Row {e.row}</span><span className="min-w-0 flex-1 truncate">{e.name || 'No name'}</span><span className="text-fg-2">{e.message}</span></li>)}</ul>
        </div>
      )}
    </div>
  );
}

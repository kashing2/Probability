'use client';
import { Columns3, Copy, Download, Plus } from 'lucide-react';
import { useRef, useState } from 'react';
import { api, errorText, qs, useApi } from '@/lib/client';
import { klDay } from '@/lib/dates';
import { num } from '@/lib/format';
import type { StageId } from '@/lib/stages';
import type { Business } from '@/lib/types';
import { useViewer } from '../shell';
import { Button, Empty, ErrorNote, PageHeader, Skeleton, useToast } from '../ui';
import { AddChooser, AddLeadDialog } from './add-lead';
import { BulkBar } from './bulk-bar';
import { DuplicatesDialog } from './duplicates';
import { FILTER_KEYS, FilterBar, SearchBox, useUrlFilters, type Filters } from './filters';
import { useMembers, usePreference, useRefresh, useWide } from './hooks';
import { ImportWizard } from './import-wizard';
import { COLUMNS, DEFAULT_COLUMNS, LeadsList, LeadsTable, type RowActions, type SortKey } from './leads-table';
import { Option } from './pickers';
import { Popover } from './popover';
import { useStageMove } from './stage-select';
import { ViewsMenu } from './views-menu';
import { useTr } from '../i18n';

const PAGE = 100;
const EXTRA = ['sort', 'dir', 'page', 'add', 'duplicates'] as const;
type List = { items: Business[]; total: number };

export function LeadsView() {
  const tr = useTr();
  const { can } = useViewer();
  const [params, setParams] = useUrlFilters(EXTRA);
  const { page: pageParam, add, duplicates, ...view } = params;
  const page = Math.max(1, Number(pageParam) || 1);
  const sort = (view.sort as SortKey) || 'score';
  // Any change to the filters goes back to the first page and drops the selection, which could otherwise hide unseen rows.
  const [selected, setSelected] = useState<Set<string>>(new Set());
  const change = (f: Filters) => { setSelected(new Set()); setParams({ ...f }); };
  const { data, error, isLoading, isValidating, mutate } = useApi<List>(`/api/businesses${qs({ ...view, sort, limit: PAGE, offset: (page - 1) * PAGE })}`);
  const { data: dups } = useApi<{ total: number }>('/api/duplicates?limit=1');
  const members = useMembers();
  const wide = useWide();
  const refresh = useRefresh();
  const toast = useToast();
  const [picking, setPicking] = useState(false);
  const [form, setForm] = useState<'one' | 'import' | null>(null);
  const [columns, setColumns] = usePreference<string[]>('scout.leads.columns', DEFAULT_COLUMNS);

  const put = (id: string, b: Partial<Business>) => mutate((d) => d && { ...d, items: d.items.map((x) => (x.id === id ? { ...x, ...b } : x)) }, { revalidate: false });
  const { move, dialog } = useStageMove((saved) => { if (saved) void put(saved.id, saved); else void mutate(); });
  const actions: RowActions = {
    write: can('leads.write'),
    members,
    stage: (b: Business, to: StageId) => { if (to !== b.stage) move(b, to); },
    patch: async (b, body) => {
      // People and tags are shown at once. Text is checked by the server first, because it may be refused or tidied up.
      if ('assigned_to' in body || 'tags' in body) void put(b.id, body as Partial<Business>);
      try {
        void put(b.id, await api<Business>(`/api/businesses/${b.id}`, { method: 'PATCH', body }));
        if ('tags' in body) void refresh();
        return true;
      } catch (e) {
        toast(tr(errorText(e)), { tone: 'error' });
        void put(b.id, b);
        return false;
      }
    }
  };
  const close = (key: 'add' | 'duplicates') => setParams({ ...params, [key]: '' });
  const selectAll = async () => {
    try {
      const r = await api<List>(`/api/businesses${qs({ ...view, sort, limit: 500 })}`);
      setSelected(new Set(r.items.map((b) => b.id)));
    } catch (e) { toast(tr(errorText(e)), { tone: 'error' }); }
  };
  const total = data?.total ?? 0;
  const pages = Math.max(1, Math.ceil(total / PAGE));
  const filtered = FILTER_KEYS.some((k) => view[k]);
  const goto = (n: number) => { setParams({ ...params, page: n > 1 ? String(n) : '' }); document.getElementById('leads-top')?.scrollIntoView({ block: 'nearest' }); };
  const pager = total > 0 && (<footer className="flex h-10 shrink-0 items-center justify-between gap-3 border-t border-line px-3 text-xs text-fg-3">
      <span className="tnum">{tr('{0} to {1} of {2}', num((page - 1) * PAGE + 1), num(Math.min(page * PAGE, total)), num(total))}</span>
      {pages > 1 && <span className="flex items-center gap-1"><Button size="sm" variant="ghost" disabled={page <= 1} onClick={() => goto(page - 1)}>{tr('Previous')}</Button><span className="tnum">{page} / {pages}</span><Button size="sm" variant="ghost" disabled={page >= pages} onClick={() => goto(page + 1)}>{tr('Next')}</Button></span>}
    </footer>);
  const empty = data && !total && (filtered ? <Empty title={tr('No lead matches these filters')} action={<Button onClick={() => change({})}>{tr('Clear filters')}</Button>}>{tr('Try fewer filters or a shorter search.')}</Empty> : (<Empty title={tr('No leads yet')} action={can('leads.write') && <Button variant="primary" onClick={() => setParams({ ...params, add: '1' })}>{tr('Add leads')}</Button>}>{tr('Import a spreadsheet, enter a business yourself, or save results from Discover.')}</Empty>));
  const shell = 'panel flex min-w-0 flex-col overflow-hidden';
  return (
    <div id="leads-top" className={picking && selected.size ? 'max-md:pb-32' : undefined}>
      <PageHeader title={tr('Lead Database')} description={data ? tr(filtered ? (total === 1 ? '{0} lead matches your filters' : '{0} leads match your filters') : total === 1 ? '{0} lead' : '{0} leads', num(total)) : tr('Loading your leads')}
        actions={
          <>
            {!!dups?.total && <Button onClick={() => setParams({ ...params, duplicates: '1' })}><Copy className="size-3.5" />{tr('{0} possible {1}', num(dups.total), dups.total === 1 ? 'duplicate' : 'duplicates')}</Button>}
            {can('leads.export') && total > 0 && <ExportButton query={view} />}
            {can('leads.write') && <Button variant="primary" onClick={() => setParams({ ...params, add: '1' })}><Plus className="size-3.5" />{tr('Add leads')}</Button>}
          </>
        } />
      <div className="mb-3 flex flex-wrap items-center gap-2">
        <SearchBox className="w-64 max-md:w-full" placeholder={tr('Search name, city, phone or domain')} value={view.q ?? ''} onChange={(q) => change({ ...view, q })} />
        <FilterBar filters={view} onChange={change} />
        <span className="ml-auto flex gap-2"><ViewsMenu filters={view} onOpen={change} />{wide ? <ColumnChooser value={columns} onChange={setColumns} /> : can('leads.write') && total > 0 && <Button aria-pressed={picking} onClick={() => { setPicking(!picking); setSelected(new Set()); }}>{picking ? tr('Done') : tr('Select')}</Button>}</span>
      </div>
      {error && <div className="mb-3"><ErrorNote onRetry={() => mutate()}>{tr(error.message)}</ErrorNote></div>}
      {isLoading && !data ? <div className={`${shell} gap-px p-3`} aria-label={tr('Loading')}>{Array.from({ length: 12 }, (_, i) => <Skeleton key={i} className="my-1 h-6" />)}</div> : (<div className={shell} style={wide ? { maxHeight: selected.size ? 'calc(100dvh - 15.75rem)' : 'calc(100dvh - 11.5rem)' } : undefined}>
          {empty || (data && (wide ? <LeadsTable items={data.items} columns={columns} sort={sort} dir={view.dir as 'asc' | 'desc' | undefined} loading={isValidating && isLoading} selected={selected} onSelect={setSelected} actions={actions}
            onSort={(s, d) => setParams({ ...view, sort: s === 'score' && !d ? '' : s, dir: d ?? '' })} /> : <LeadsList items={data.items} actions={actions} selected={picking ? selected : undefined} onSelect={setSelected} />))}
          {pager}
        </div>)}
      {selected.size > 0 && (wide || picking) && can('leads.write') && <BulkBar ids={[...selected]} members={members} total={total} onSelectAll={selectAll} onClear={() => setSelected(new Set())} onDone={() => setSelected(new Set())} />}
      {add && !form && <AddChooser canImport={can('leads.import')} onClose={() => close('add')} onOne={() => setForm('one')} onImport={() => setForm('import')} />}
      {form === 'one' && <AddLeadDialog onClose={() => { setForm(null); close('add'); }} onDuplicates={() => setParams({ ...view, duplicates: '1' })} />}
      {form === 'import' && <ImportWizard onClose={() => { setForm(null); close('add'); }} onShowTag={(tag) => change(tag ? { tag, sort: 'recent' } : { source: 'csv', sort: 'recent' })} onDuplicates={() => setParams({ duplicates: '1' })} />}
      {duplicates && <DuplicatesDialog onClose={() => close('duplicates')} />}
      {dialog}
    </div>
  );
}

function ColumnChooser({ value, onChange }: { value: string[]; onChange: (v: string[]) => void }) {
  const tr = useTr();
  const ref = useRef<HTMLSpanElement>(null);
  const [open, setOpen] = useState(false);
  return (
    <>
      <span ref={ref} className="inline-flex"><Button onClick={() => setOpen(!open)} aria-expanded={open}><Columns3 className="size-3.5" />{tr('Columns')}</Button></span>
      {open && (<Popover anchor={ref} onClose={() => setOpen(false)} label={tr('Columns')} align="end" className="w-56">
          <div className="overflow-y-auto p-1">{COLUMNS.map((c) => <Option key={c.id} checked={value.includes(c.id)} onClick={() => onChange(value.includes(c.id) ? value.filter((v) => v !== c.id) : [...value, c.id])}>{tr(c.label)}</Option>)}</div>
          <button type="button" onClick={() => onChange(DEFAULT_COLUMNS)} className="h-9 w-full border-t border-line px-3 text-left text-xs text-fg-3 hover:text-fg">{tr('Use the standard columns')}</button>
        </Popover>)}
    </>
  );
}

function ExportButton({ query }: { query: Filters }) {
  const tr = useTr();
  const [busy, setBusy] = useState(false);
  const toast = useToast();
  const run = async () => {
    setBusy(true);
    try {
      const res = await fetch(`/api/businesses/export${qs(query)}`);
      if (!res.ok) throw new Error((await res.json().catch(() => null))?.error ?? tr('The export failed.'));
      const url = URL.createObjectURL(await res.blob());
      Object.assign(document.createElement('a'), { href: url, download: `kode-scout-leads-${klDay()}.csv` }).click();
      setTimeout(() => URL.revokeObjectURL(url), 10_000);
      const [rows, omitted] = ['x-rows', 'x-omitted'].map((h) => Number(res.headers.get(h)));
      toast(tr('{0} {1} exported.{2}{3}', num(rows!), rows === 1 ? 'lead' : 'leads', omitted ? tr(' {0} left out, because Google Places data may not be exported.', num(omitted)) : '', res.headers.get('x-truncated') === 'true' ? tr(' The file stops at 50,000 rows. Narrow the filters to get the rest.') : ''));
    } catch (e) { toast(tr(errorText(e)), { tone: 'error' }); }
    setBusy(false);
  };
  return <Button busy={busy} onClick={run}><Download className="size-3.5" />{tr('Export')}</Button>;
}

'use client';
import { useState } from 'react';
import { DAYS, fromCron, toCron, type Schedule } from '@/lib/automation';
import { api, errorText, useApi } from '@/lib/client';
import type { ProviderInfo } from '@/lib/discovery';
import type { Criteria } from '@/lib/query';
import { CriteriaBar } from '../discover/criteria-bar';
import { useViewer } from '../shell';
import { Button, cx, Dialog, ErrorNote, Field, Input, Select, useToast } from '../ui';
import { useTr } from '../i18n';

const BLANK: Criteria = { text: '', country: 'MY', industries: [], trades: [], place: null, presence: 'none_listed', need: null, keyword: '', contactable: true, includeChains: false };

export function ScheduleDialog({ schedule: s, onClose, onSaved }: { schedule: Schedule | null; onClose: () => void; onSaved: () => void }) {
  const tr = useTr();
  const { org } = useViewer();
  const toast = useToast();
  const at = fromCron(s?.cron ?? '0 8 * * 1,2,3,4,5');
  const [name, setName] = useState(s?.name ?? '');
  const [time, setTime] = useState(at?.time ?? '08:00');
  const [days, setDays] = useState<number[]>(at?.days ?? [0, 1, 2, 3, 4]);
  const [criteria, setCriteria] = useState<Criteria>(s?.config.criteria ?? BLANK);
  const [provider, setProvider] = useState(s?.config.provider ?? 'overture');
  const [maxNew, setMaxNew] = useState(s?.config.maxNew ?? 25);
  const [maxAnalyses, setMaxAnalyses] = useState(s?.config.maxAnalyses ?? 10);
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);
  const saved = useApi<{ items: { id: string; name: string; criteria: Criteria }[] }>('/api/searches');
  const providers = useApi<{ items: ProviderInfo[] }>('/api/discover/providers');
  const submit = async () => {
    if (!name.trim()) return setError(tr('Give the schedule a name.'));
    if (!days.length) return setError(tr('Choose at least one day.'));
    setBusy(true); setError('');
    const body = { name, cron: toCron(time, days), config: { provider, criteria, maxNew, maxAnalyses, shortlist: s?.config.shortlist ?? 10 } };
    try { await api(s ? `/api/schedules/${s.id}` : '/api/schedules', { method: s ? 'PATCH' : 'POST', body }); toast(s ? tr('Schedule saved.') : tr('Schedule created.')); onSaved(); } catch (e) { setError(tr(errorText(e))); setBusy(false); }
  };
  return (
    <Dialog open onClose={onClose} title={s ? tr('Edit schedule') : tr('New schedule')} size="lg" footer={<><Button onClick={onClose}>{tr('Cancel')}</Button><Button variant="primary" busy={busy} onClick={submit}>{s ? tr('Save changes') : tr('Create schedule')}</Button></>}>
      <div className="flex flex-col gap-5">
        {error && <ErrorNote>{error}</ErrorNote>}
        <div className="grid gap-4 sm:grid-cols-[minmax(0,1fr)_8rem]">
          <Field label={tr('Name')}>{(id) => <Input id={id} value={name} maxLength={120} autoFocus placeholder={tr('Morning clinics')} onChange={(e) => setName(e.target.value)} />}</Field>
          <Field label={tr('Time')} hint={org.timezone.replace('_', ' ')}>{(id) => <Input id={id} type="time" value={time} onChange={(e) => e.target.value && setTime(e.target.value)} />}</Field>
        </div>
        <fieldset>
          <legend className="mb-1.5 text-xs font-medium text-fg-2">{tr('Days')}</legend>
          <div className="flex flex-wrap gap-1.5">{DAYS.map((d, k) => <button key={d} type="button" aria-pressed={days.includes(k)} onClick={() => setDays((x) => (x.includes(k) ? x.filter((y) => y !== k) : [...x, k]))} className={cx('h-9 min-w-12 rounded-md border px-2 text-xs font-medium transition-colors', days.includes(k) ? 'border-line-strong bg-steel text-fg' : 'border-line text-fg-3 hover:text-fg')}>{tr(d)}</button>)}</div>
        </fieldset>
        <div>
          <div className="mb-2 flex flex-wrap items-end justify-between gap-3">
            <p className="text-xs font-medium text-fg-2">{tr('What to look for')}</p>
            {!!saved.data?.items.length && <Select aria-label={tr('Use a saved search')} value="" className="max-w-56" onChange={(e) => { const x = saved.data!.items.find((i) => i.id === e.target.value); if (x) { setCriteria(x.criteria); if (!name) setName(x.name); } }}><option value="">{tr('Use a saved search')}</option>{saved.data.items.map((x) => <option key={x.id} value={x.id}>{x.name}</option>)}</Select>}
          </div>
          <CriteriaBar value={criteria} onChange={setCriteria} expanded />
        </div>
        <div className="grid gap-4 sm:grid-cols-3">
          <Field label={tr('Data source')}>{(id) => <Select id={id} value={provider} onChange={(e) => setProvider(e.target.value)}>{(providers.data?.items ?? []).map((p) => <option key={p.id} value={p.id} disabled={!p.available}>{tr(p.name)}</option>)}</Select>}</Field>
          <Field label={tr('New leads per run')} hint={tr('1 to 200')}>{(id) => <Input id={id} type="number" min={1} max={200} value={maxNew} onChange={(e) => setMaxNew(Math.max(1, Math.min(200, Number(e.target.value) || 1)))} />}</Field>
          <Field label={tr('Website checks per run')} hint={tr('0 to 50, about a minute each')}>{(id) => <Input id={id} type="number" min={0} max={50} value={maxAnalyses} onChange={(e) => setMaxAnalyses(Math.max(0, Math.min(50, Number(e.target.value) || 0)))} />}</Field>
        </div>
      </div>
    </Dialog>
  );
}

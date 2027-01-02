'use client';
import { useState } from 'react';
import { api, errorText } from '@/lib/client';
import { Progress } from '../analysis/shared';
import { useViewer } from '../shell';
import { Button, buttonClass, useToast } from '../ui';
import { Note, type Detail, type JobRow } from './shared';
import { useTr } from '../i18n';

const active = (j?: JobRow) => j?.status === 'queued' || j?.status === 'running';

/** Things made from the concept: pictures, the presentation, and the brief for building it. */
export function FilesTab({ data, write, reload, before }: { data: Detail; write: boolean; reload: () => void; before: () => Promise<void> }) {
  const tr = useTr();
  const { can } = useViewer();
  const [busy, setBusy] = useState<string | null>(null);
  const toast = useToast();
  const id = data.concept.id;
  const job = (k: JobRow['kind']) => data.jobs.find((j) => j.kind === k);
  const file = (label: string) => data.files.find((f) => f.label === label);
  const run = async (what: 'screenshots' | 'export' | 'factory') => {
    setBusy(what);
    try {
      await before();
      await api(`/api/concepts/${id}/${what}`, { method: 'POST' });
      if (what === 'factory') toast(tr('Build brief sent to KODE FACTORY.'));
      reload();
    } catch (e) { toast(tr(errorText(e)), { tone: 'error' }); } finally { setBusy(null); }
  };
  const shots = ([['desktop', tr('Desktop')], ['desktop-full', tr('Desktop, whole page')], ['mobile', tr('Phone|device')], ['mobile-full', tr('Phone, whole page')]] as const).map(([l, name]) => ({ name, f: file(l) })).filter((x) => x.f);
  const deck = file('presentation'), html = file('html');
  const older = (f?: { created_at: string }) => !!f && new Date(f.created_at) < new Date(data.concept.updated_at);
  const jobNote = (j?: JobRow) => (active(j) ? <Progress job={{ id: j!.id, status: j!.status as 'queued', progress: j!.progress }} /> : j?.status === 'failed' ? <p role="alert" className="text-xs text-bad">{tr('The last attempt failed: {0}', tr(j.error) || tr('unknown reason'))}</p> : null);
  return (
    <div className="flex flex-col gap-6">
      <section>
        <h2 className="text-sm">{tr('Presentation')}</h2>
        <p className="mb-2.5 mt-1 text-xs leading-5 text-fg-3">{tr('A PDF for the meeting: what the website test found, the site today next to the concept, a scope with estimated prices, and next steps. In the language of the concept.')}</p>
        {deck && (<div className="mb-2.5 flex flex-wrap gap-2">
            <a href={`/api/files/${deck.id}`} target="_blank" rel="noreferrer" className={buttonClass('secondary', 'sm')}>{tr('Open PDF')}</a>
            <a href={`/api/files/${deck.id}?download`} className={buttonClass('ghost', 'sm')}>{tr('Download PDF')}</a>
            {html && <a href={`/api/files/${html.id}?download`} className={buttonClass('ghost', 'sm')}>{tr('Download HTML')}</a>}
          </div>)}
        {deck && <p className="mb-2.5 text-xs text-fg-3">{tr('Made {0}.', tr.ago(deck.created_at))}{older(deck) && <span className="text-[#e6c37a]">{tr('The concept has changed since.')}</span>}</p>}
        {jobNote(job('concept_export')) ?? null}
        {write && !active(job('concept_export')) && <Button size="sm" busy={busy === 'export'} onClick={() => run('export')} className="mt-1">{deck ? tr('Make it again') : tr('Make the presentation')}</Button>}
      </section>
      <section className="border-t border-line pt-5">
        <h2 className="text-sm">{tr('Pictures')}</h2>
        <p className="mb-2.5 mt-1 text-xs leading-5 text-fg-3">{tr('The concept on a computer and on a phone, with its label.')}</p>
        {shots.length > 0 && (<ul className="mb-2.5 grid grid-cols-2 gap-2">
            {shots.map(({ name, f }) => (
              <li key={f!.id}><a href={`/api/files/${f!.id}`} target="_blank" rel="noreferrer" className="group block"><img src={`/api/files/${f!.id}`} alt="" loading="lazy" className="aspect-[16/10] w-full rounded border border-line object-cover object-top group-hover:border-line-strong" /><span className="mt-1 block text-xs text-fg-3 group-hover:text-fg">{name}</span></a></li>
            ))}
          </ul>)}
        {shots.length > 0 && older(shots[0]!.f) && <p className="mb-2.5 text-xs text-[#e6c37a]">{tr('The concept has changed since these were taken.')}</p>}
        {jobNote(job('concept_screenshots'))}
        {write && !active(job('concept_screenshots')) && <Button size="sm" busy={busy === 'screenshots'} onClick={() => run('screenshots')} className="mt-1">{shots.length ? tr('Take new pictures') : tr('Take pictures')}</Button>}
      </section>
      <section className="border-t border-line pt-5">
        <h2 className="text-sm">{tr('Build brief')}</h2>
        <p className="mb-2.5 mt-1 text-xs leading-5 text-fg-3">{tr('The facts, text, design settings, scope and open questions as one JSON file, ready for the build team.')}</p>
        <div className="flex flex-wrap gap-2">
          <a href={`/api/concepts/${id}/brief`} download className={buttonClass('secondary', 'sm')}>{tr('Download brief')}</a>
          {data.factory.configured && can('concepts.share') && !data.business.is_sample && <Button size="sm" busy={busy === 'factory'} onClick={() => run('factory')}>{tr('Send to KODE FACTORY')}</Button>}
        </div>
        <div className="mt-2.5">
          {!data.factory.configured ? <Note>{tr('The KODE FACTORY integration is not configured. An administrator can set KODE_FACTORY_URL and KODE_FACTORY_SECRET on the server.')}</Note>
            : data.business.is_sample ? <Note>{tr('Sample data is not sent to KODE FACTORY.')}</Note>
              : data.factory.sent && <p className="text-xs text-fg-3">{tr('Last sent {0}{1}.', tr.dateTime(data.factory.sent.at), data.factory.sent.reference && tr(', reference {0}', data.factory.sent.reference))}</p>}
        </div>
      </section>
    </div>
  );
}

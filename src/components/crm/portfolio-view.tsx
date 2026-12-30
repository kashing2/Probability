'use client';
import { ExternalLink, ImagePlus, Plus, Trash2 } from 'lucide-react';
import { useRef, useState } from 'react';
import { SERVICE_IDS, SERVICE_LABEL } from '@/lib/catalogue';
import { api, errorText, useApi } from '@/lib/client';
import { PERMISSIONS, type PortfolioPermission, type PortfolioProject } from '@/lib/portfolio';
import { INDUSTRIES, industryById, type ServiceId } from '@/lib/taxonomy';
import { useViewer } from '../shell';
import { Badge, Button, Checkbox, cx, Dialog, Empty, ErrorNote, Field, IconButton, Input, PageHeader, Select, Skeleton, Textarea, useToast } from '../ui';

const KEY = '/api/portfolio';
const host = (u: string) => u.replace(/^https?:\/\/(www\.)?|\/$/g, '');
const showable = (p: PortfolioPermission) => p === 'granted' || p === 'own_project';

export function PortfolioView() {
  const { can } = useViewer();
  const { data, error, mutate } = useApi<{ items: PortfolioProject[] }>(KEY);
  const [editing, setEditing] = useState<string | 'new' | null>(null);
  const project = data?.items.find((p) => p.id === editing);
  const unconfirmed = data?.items.filter((p) => p.permission === 'unconfirmed').length ?? 0;
  return (
    <div>
      <PageHeader title="Portfolio" description="Projects you can show to prospects. KODE SCOUT suggests the ones that fit a lead’s trade and needs." actions={can('portfolio.write') && <Button variant="primary" onClick={() => setEditing('new')}><Plus className="size-3.5" />Add project</Button>} />
      {unconfirmed > 0 && <p className="mb-4 rounded-md border border-[#4d3a14] bg-[#1c1608] px-3 py-2 text-sm text-[#e6c37a]">{unconfirmed === 1 ? 'One project has' : `${unconfirmed} projects have`} no confirmed permission. Ask the client before you show it to anyone, then record the answer here.</p>}
      {error && !data ? <ErrorNote onRetry={() => mutate()}>{error.message}</ErrorNote> : !data ? <div className="grid gap-4 lg:grid-cols-2"><Skeleton className="h-72" /><Skeleton className="h-72" /></div>
        : !data.items.length ? <div className="panel"><Empty title="No projects yet" action={can('portfolio.write') && <Button variant="primary" onClick={() => setEditing('new')}>Add project</Button>}>Add work you have delivered, and note whether the client agreed that you may show it.</Empty></div>
          : <ul className="grid gap-4 lg:grid-cols-2">{data.items.map((p) => <li key={p.id} className="min-w-0"><Card p={p} onEdit={can('portfolio.write') ? () => setEditing(p.id) : undefined} /></li>)}</ul>}
      {editing && (editing === 'new' || project) && <Editor key={editing} project={project ?? null} onClose={() => setEditing(null)} onSaved={(id) => { void mutate(); if (editing === 'new') setEditing(id); }} reload={() => void mutate()} />}
    </div>
  );
}

function Card({ p, onEdit }: { p: PortfolioProject; onEdit?: () => void }) {
  const status = PERMISSIONS[p.permission];
  const [first, ...rest] = p.files ?? [];
  return (
    <article className="panel flex h-full flex-col overflow-hidden">
      {first ? (
        <div className="flex gap-px bg-line">
          <a href={`/api/files/${first.id}`} target="_blank" rel="noopener" className="block aspect-[16/9] min-w-0 flex-1 bg-coal"><img src={`/api/files/${first.id}`} alt={first.label || `Screenshot of ${p.name}`} className="size-full object-cover object-top" /></a>
          {rest.length > 0 && <div className="flex w-1/5 flex-col gap-px">{rest.slice(0, 3).map((f) => <a key={f.id} href={`/api/files/${f.id}`} target="_blank" rel="noopener" className="min-h-0 flex-1 bg-coal"><img src={`/api/files/${f.id}`} alt={f.label || `Another screenshot of ${p.name}`} className="size-full object-cover object-top" /></a>)}</div>}
        </div>
      ) : (
        <div className="flex h-24 items-center justify-center border-b border-line bg-coal text-xs text-fg-3">{onEdit ? <button type="button" onClick={onEdit} className="flex h-full w-full items-center justify-center gap-2 hover:text-fg"><ImagePlus className="size-4" aria-hidden />Add screenshots</button> : 'No screenshots yet'}</div>
      )}
      <div className="flex flex-1 flex-col gap-3 p-4">
        <div className="flex items-start gap-3">
          <div className="min-w-0 flex-1">
            <h2 className="truncate text-base">{p.name}</h2>
            {p.url && <a href={p.url} target="_blank" rel="noopener noreferrer" className="inline-flex max-w-full items-center gap-1 truncate text-xs text-fg-3 hover:text-fg">{host(p.url)}<ExternalLink className="size-3 shrink-0" aria-hidden /></a>}
          </div>
          {onEdit && <Button size="sm" onClick={onEdit}>Edit</Button>}
        </div>
        <div className="flex flex-wrap gap-1.5">
          <Badge color={status.color} title={status.help}>{status.label}</Badge>
          {p.case_study_approved ? <Badge color="#3fb27f">Case study approved</Badge> : p.case_study && <Badge color="#e0a13c">Case study is a draft</Badge>}
        </div>
        {p.description && <p className="text-sm text-fg-2">{p.description}</p>}
        <dl className="mt-auto grid grid-cols-[5.5rem_minmax(0,1fr)] gap-x-3 gap-y-1.5 border-t border-line pt-3 text-xs">
          <dt className="text-fg-3">Services</dt><dd className="text-fg-2">{p.services.map((s) => SERVICE_LABEL[s as ServiceId]?.en ?? s).join(', ') || 'Not set'}</dd>
          <dt className="text-fg-3">Relevant to</dt><dd className="text-fg-2">{p.industries.map((i) => industryById.get(i)?.label.en ?? i).join(', ') || 'Not set'}</dd>
          {p.technology.length > 0 && <><dt className="text-fg-3">Built with</dt><dd className="text-fg-2">{p.technology.join(', ')}</dd></>}
          <dt className="text-fg-3">Results</dt><dd className={p.verified_results ? 'whitespace-pre-line text-fg-2' : 'text-fg-3'}>{p.verified_results || 'None verified. Nothing is claimed until someone enters a confirmed result.'}</dd>
        </dl>
      </div>
    </article>
  );
}

const toggle = (list: string[], v: string) => (list.includes(v) ? list.filter((x) => x !== v) : [...list, v]);
const Chips = ({ label, options, value, onChange }: { label: string; options: { id: string; label: string }[]; value: string[]; onChange: (v: string[]) => void }) => (
  <fieldset><legend className="mb-1.5 text-xs font-medium text-fg-2">{label}</legend>
    <div className="flex flex-wrap gap-1">{options.map((o) => { const on = value.includes(o.id); return <button key={o.id} type="button" aria-pressed={on} onClick={() => onChange(toggle(value, o.id))} className={cx('h-7 rounded-md border px-2 text-xs transition-colors max-md:h-9', on ? 'border-violet-hi bg-violet-tint text-fg' : 'border-line-strong text-fg-3 hover:text-fg')}>{o.label}</button>; })}</div>
  </fieldset>
);

function Editor({ project, onClose, onSaved, reload }: { project: PortfolioProject | null; onClose: () => void; onSaved: (id: string) => void; reload: () => void }) {
  const [f, setF] = useState(() => ({
    name: project?.name ?? '', url: project?.url ?? '', description: project?.description ?? '', industries: project?.industries ?? [], services: project?.services ?? [], technology: project?.technology.join(', ') ?? '',
    permission: project?.permission ?? ('unconfirmed' as PortfolioPermission), case_study: project?.case_study ?? '', case_study_approved: project?.case_study_approved ?? false, verified_results: project?.verified_results ?? ''
  }));
  const [state, set] = useState<{ busy?: boolean; error?: string }>({});
  const [removing, setRemoving] = useState(false);
  const toast = useToast();
  const mayApprove = showable(f.permission) && !!f.case_study.trim();
  const save = async () => {
    set({ busy: true });
    try {
      const url = f.url.trim();
      const body = { ...f, url: url && !/^https?:\/\//i.test(url) ? `https://${url}` : url || null, case_study: f.case_study.trim() || null, verified_results: f.verified_results.trim() || null, case_study_approved: f.case_study_approved && mayApprove, technology: f.technology.split(',').map((t) => t.trim()).filter(Boolean) };
      const p = await api<PortfolioProject>(project ? `${KEY}/${project.id}` : KEY, { method: project ? 'PATCH' : 'POST', body });
      toast(project ? 'Project saved.' : 'Project added. You can add screenshots now.');
      onSaved(p.id);
      if (project) onClose();
    } catch (e) { set({ error: errorText(e) }); }
  };
  const remove = async () => {
    try { await api(`${KEY}/${project!.id}`, { method: 'DELETE' }); toast('Project deleted.'); onClose(); reload(); } catch (e) { set({ error: errorText(e) }); setRemoving(false); }
  };
  return (
    <Dialog open size="lg" onClose={onClose} title={project ? project.name : 'Add a project'} footer={removing ? (
      <><p className="mr-auto self-center text-sm text-fg-2">Delete this project and its screenshots?</p><Button onClick={() => setRemoving(false)}>Keep it</Button><Button variant="danger" onClick={remove}>Delete project</Button></>
    ) : <>{project && <Button variant="ghost" className="mr-auto" onClick={() => setRemoving(true)}>Delete</Button>}<Button onClick={onClose}>Cancel</Button><Button variant="primary" busy={state.busy} disabled={!f.name.trim()} onClick={save}>{project ? 'Save' : 'Add project'}</Button></>}>
      <div className="flex flex-col gap-4">
        <div className="grid gap-3 sm:grid-cols-2">
          <Field label="Name">{(id) => <Input id={id} value={f.name} maxLength={200} onChange={(e) => setF({ ...f, name: e.target.value })} />}</Field>
          <Field label="Web address">{(id) => <Input id={id} value={f.url} inputMode="url" placeholder="https://" onChange={(e) => setF({ ...f, url: e.target.value })} />}</Field>
        </div>
        <Field label="What you built" hint="Describe the work itself. Leave out numbers that nobody has confirmed.">{(id) => <Textarea id={id} value={f.description} maxLength={3000} onChange={(e) => setF({ ...f, description: e.target.value })} />}</Field>
        <Field label="May you show it to prospects?" hint={PERMISSIONS[f.permission].help}>{(id) => <Select id={id} value={f.permission} onChange={(e) => setF({ ...f, permission: e.target.value as PortfolioPermission })}>{Object.entries(PERMISSIONS).map(([k, v]) => <option key={k} value={k}>{v.label}</option>)}</Select>}</Field>
        <Chips label="Services" options={SERVICE_IDS.map((s) => ({ id: s, label: SERVICE_LABEL[s].en }))} value={f.services} onChange={(services) => setF({ ...f, services })} />
        <Chips label="Relevant to these trades" options={INDUSTRIES.map((i) => ({ id: i.id, label: i.label.en }))} value={f.industries} onChange={(industries) => setF({ ...f, industries })} />
        <Field label="Built with" hint="Separate with commas.">{(id) => <Input id={id} value={f.technology} onChange={(e) => setF({ ...f, technology: e.target.value })} />}</Field>
        {project ? <Screenshots project={project} reload={reload} /> : <p className="text-xs text-fg-3">Screenshots can be added after the project is saved.</p>}
        <Field label="Case study" hint="A draft stays internal until it is approved.">{(id) => <Textarea id={id} className="min-h-28" value={f.case_study} maxLength={20000} onChange={(e) => setF({ ...f, case_study: e.target.value })} />}</Field>
        <div className="-mt-2"><Checkbox disabled={!mayApprove} checked={f.case_study_approved && mayApprove} onChange={(e) => setF({ ...f, case_study_approved: e.target.checked })} label="Approved for use with prospects" />{!mayApprove && <p className="mt-1 text-xs text-fg-3">{f.case_study.trim() ? 'Record the client’s agreement above first.' : 'Write the case study first.'}</p>}</div>
        <Field label="Verified results" hint="Only results that the client or your own measurements confirm, with their source. Leave empty until then. Nothing is claimed in its place.">{(id) => <Textarea id={id} value={f.verified_results} maxLength={3000} onChange={(e) => setF({ ...f, verified_results: e.target.value })} />}</Field>
        {state.error && <ErrorNote>{state.error}</ErrorNote>}
      </div>
    </Dialog>
  );
}

function Screenshots({ project, reload }: { project: PortfolioProject; reload: () => void }) {
  const input = useRef<HTMLInputElement>(null);
  const [busy, setBusy] = useState(false);
  const toast = useToast();
  const upload = async (files: FileList | null) => {
    if (!files?.length) return;
    setBusy(true);
    for (const file of files) {
      const form = new FormData();
      form.append('file', file);
      await api(`${KEY}/${project.id}/files`, { form }).catch((e) => toast(`${file.name}: ${errorText(e)}`, { tone: 'error' }));
    }
    setBusy(false);
    if (input.current) input.current.value = '';
    reload();
  };
  const remove = async (id: string) => { try { await api(`/api/attachments/${id}`, { method: 'DELETE' }); reload(); } catch (e) { toast(errorText(e), { tone: 'error' }); } };
  return (
    <div>
      <div className="mb-1.5 flex items-center justify-between"><h3 className="text-xs font-medium text-fg-2">Screenshots</h3><Button size="sm" busy={busy} onClick={() => input.current?.click()}><ImagePlus className="size-3.5" />Upload</Button></div>
      <input ref={input} type="file" multiple accept="image/png,image/jpeg,image/webp" className="hidden" onChange={(e) => void upload(e.target.files)} />
      {project.files?.length ? (
        <ul className="grid grid-cols-3 gap-2 sm:grid-cols-4">{project.files.map((f) => <li key={f.id} className="group relative aspect-[4/3] overflow-hidden rounded-md border border-line bg-coal"><img src={`/api/files/${f.id}`} alt={f.label || f.name} className="size-full object-cover object-top" /><IconButton label={`Delete ${f.name}`} onClick={() => remove(f.id)} className="absolute right-1 top-1 size-7 bg-ink/80 [&_svg]:size-3.5"><Trash2 /></IconButton></li>)}</ul>
      ) : <p className="text-xs text-fg-3">PNG, JPEG or WebP. The first one is shown on the card.</p>}
    </div>
  );
}

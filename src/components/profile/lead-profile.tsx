'use client';
import { ExternalLink, Globe, Mail, MapPin, MessageCircle, MoreHorizontal, Pencil, Phone, RotateCw, Tag } from 'lucide-react';
import Link from 'next/link';
import { useRouter, useSearchParams } from 'next/navigation';
import { Suspense, useState, type ReactNode } from 'react';
import { sourceName } from '@/lib/analyst';
import { api, errorText, useApi } from '@/lib/client';
import { industryById } from '@/lib/taxonomy';
import type { Business, Member } from '@/lib/types';
import { LatestAnalysis } from '../analysis/analysis-report';
import { AttachmentsPanel } from '../crm/attachments-panel';
import { DealsPanel } from '../crm/deals-panel';
import { FollowUpsPanel } from '../crm/follow-ups-panel';
import { StageSelect } from '../crm/stage-select';
import { Timeline } from '../crm/timeline';
import { SampleBadge, Score, SiteBadge } from '../lead';
import { useViewer } from '../shell';
import { ConceptsPanel } from '../studio/concepts-panel';
import { Badge, Button, buttonClass, cx, Dialog, ErrorNote, Menu, MenuItem, Panel, Select, Skeleton, Tabs, useToast } from '../ui';
import { AnalystPanel, ServiceBadges } from './analyst-panel';
import { EditDialog } from './edit-dialog';
import { MessagesPanel } from './messages-panel';
import { ScorePanel } from './score-panel';
import { useTr } from '../i18n';

interface Source { id: string; provider: string; external_id: string | null; source_url: string | null; license: string | null; attribution: string | null; retrieved_at: string; expires_at: string | null }
interface Duplicate { id: string; name: string; city: string | null; state: string | null; score: number; reasons: string[]; status: 'open' | 'branch' }
interface Detail { business: Business; sources: Source[]; duplicates: Duplicate[] }
const TABS = ['overview', 'website', 'messages', 'concepts', 'activity', 'sources'] as const;
type Tab = (typeof TABS)[number];

export const LeadProfile = ({ id }: { id: string }) => <Suspense><View id={id} /></Suspense>;

function View({ id }: { id: string }) {
  const tr = useTr();
  const { can, org } = useViewer();
  const router = useRouter();
  const params = useSearchParams();
  const toast = useToast();
  const { data, error, mutate } = useApi<Detail>(`/api/businesses/${id}`);
  const tab = (TABS as readonly string[]).includes(params.get('tab') ?? '') ? (params.get('tab') as Tab) : 'overview';
  const [editing, setEditing] = useState(false);
  const [removing, setRemoving] = useState(false);
  const [busy, setBusy] = useState(false);
  // A new key makes the website panel reload after a check is started from the header.
  const [checks, setChecks] = useState(0);
  if (error) return <ErrorNote onRetry={() => mutate()}>{tr(errorText(error))}</ErrorNote>;
  if (!data) return <div className="flex flex-col gap-4"><Skeleton className="h-8 w-72" /><Skeleton className="h-5 w-96 max-w-full" /><Skeleton className="mt-4 h-96" /></div>;
  const b = data.business;
  const refresh = () => void mutate();
  const go = (t: Tab) => router.replace(t === 'overview' ? `/leads/${id}` : `/leads/${id}?tab=${t}`, { scroll: false });
  const check = async () => {
    setBusy(true);
    try { await api(`/api/businesses/${id}/analyses`, { body: {} }); setChecks((n) => n + 1); go('website'); toast(b.website_url ? tr('Website check queued.') : tr('Looking for a website.')); } catch (e) { toast(tr(errorText(e)), { tone: 'error' }); }
    setBusy(false);
  };
  const remove = async () => {
    setBusy(true);
    try { await api(`/api/businesses/${id}`, { method: 'DELETE' }); toast(tr('Lead deleted.')); router.push('/leads'); } catch (e) { toast(tr(errorText(e)), { tone: 'error' }); setBusy(false); }
  };
  const industry = b.industry ? industryById.get(b.industry)?.label.en : null;
  const write = can('leads.write');
  return (
    <>
      <header className="mb-4 flex flex-wrap items-start justify-between gap-x-6 gap-y-3">
        <div className="min-w-0">
          <p className="mb-1 text-xs text-fg-3"><Link href="/leads" className="hover:text-fg hover:underline">{tr('Lead Database')}</Link></p>
          <h1 className="text-xl leading-7">{b.name}</h1>
          <div className="mt-1.5 flex flex-wrap items-center gap-x-3 gap-y-1.5 text-sm text-fg-3">
            {b.is_sample && <SampleBadge />}
            <span>{tr(industry) || tr('Industry unknown')}</span><span>{tr.place(b)}</span>
            <SiteBadge status={b.website_status} listed={!!b.website_url} />
            {b.do_not_contact && <Badge color="#c65b5b">{tr('Do not contact')}</Badge>}
          </div>
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <StageSelect business={b} onChange={refresh} />
          {write && <Button busy={busy} onClick={check}><RotateCw className="size-3.5" />{b.website_url ? tr('Check website') : tr('Look for a website')}</Button>}
          {write && !b.do_not_contact && <Button variant="primary" onClick={() => go('messages')}>{tr('Draft a message')}</Button>}
          {write && (<Menu label={tr('More actions')} trigger={<span className={cx(buttonClass(), 'px-2')}><MoreHorizontal className="size-4" /></span>}>
              {(close) => (
                <>
                  <MenuItem onClick={() => { close(); setEditing(true); }}><Pencil />{tr('Edit details')}</MenuItem>
                  {can('leads.delete') && <MenuItem danger onClick={() => { close(); setRemoving(true); }}>{tr('Delete lead')}</MenuItem>}
                </>
              )}
            </Menu>)}
        </div>
      </header>
      {data.duplicates.some((d) => d.status === 'open') && (<p className="mb-4 rounded-md border border-[#4d3a14] bg-[#1d170b] px-3 py-2 text-sm text-[#e6c37a]">
          {tr('This may be the same business as')}{' '}{data.duplicates.filter((d) => d.status === 'open').map((d, k) => <span key={d.id}>{k > 0 && ', '}<Link href={`/leads/${d.id}`} className="font-medium underline">{d.name}</Link> ({tr.list(d.reasons)})</span>)}. <Link href="/leads/duplicates" className="font-medium underline">{tr('Review duplicates')}</Link>
        </p>)}
      <div className="flex flex-col gap-5 xl:grid xl:grid-cols-[minmax(0,1fr)_21rem] xl:items-start">
        <div className="flex min-w-0 flex-col gap-4 max-xl:order-2">
          <Tabs<Tab> label={tr('Lead sections')} value={tab} onChange={go} items={[{ id: 'overview', label: tr('Overview') }, { id: 'website', label: tr('Website') }, { id: 'messages', label: tr('Messages') }, { id: 'concepts', label: tr('Concepts') }, { id: 'activity', label: tr('Activity') }, { id: 'sources', label: tr('Sources'), count: data.sources.length }]} />
          {tab === 'overview' && <><AnalystPanel businessId={id} currency={org.currency} canRun={write} /><ScorePanel breakdown={b.score_breakdown} /></>}
          {tab === 'website' && <LatestAnalysis key={checks} businessId={id} canRun={write} />}
          {tab === 'messages' && <MessagesPanel business={b} onChange={refresh} />}
          {tab === 'concepts' && <ConceptsPanel businessId={id} businessName={b.name} />}
          {tab === 'activity' && <Timeline businessId={id} />}
          {tab === 'sources' && <Sources data={data} />}
        </div>
        <aside className="flex min-w-0 flex-col gap-4 max-xl:contents" aria-label={tr('Business details')}>
          <Panel title={tr('Details')} className="max-xl:order-1" action={write && <Button size="sm" variant="ghost" onClick={() => setEditing(true)}>{tr('Edit')}</Button>}>
            <div className="mb-3 flex items-center justify-between gap-3 border-b border-line pb-3">
              <Score value={b.opportunity_score} confidence={b.score_confidence} size="lg" />
              {b.score_confidence !== null && <span className="tnum text-right text-xs text-fg-3">{tr.rich('{0}% evidence{1}confidence', b.score_confidence, <br />)}</span>}
            </div>
            <dl className="flex flex-col gap-2 text-sm">
              <Row icon={<Phone />} label={tr('Phone')}>{b.phone ? <a href={`tel:${b.phone.replace(/\s/g, '')}`} className="tnum hover:underline">{b.phone}</a> : null}</Row>
              <Row icon={<MessageCircle />} label={tr('WhatsApp')}>{b.whatsapp_url ? <Out href={b.whatsapp_url}>{tr('Published link')}</Out> : null}</Row>
              <Row icon={<Mail />} label={tr('Email')}>{b.email ? <a href={`mailto:${b.email}`} className="break-all hover:underline">{b.email}</a> : null}</Row>
              <Row icon={<Globe />} label={tr('Website')}>{b.website_url ? <Out href={b.website_url}>{b.website_domain ?? b.website_url}</Out> : null}</Row>
              {b.socials.map((s) => <Row key={s.url} icon={<ExternalLink />} label={s.network}><Out href={s.url}>{s.network[0]!.toUpperCase() + s.network.slice(1)}</Out></Row>)}
              <Row icon={<MapPin />} label={tr('Address')}>{b.address || b.city ? <span>{b.address ?? tr.place(b)}{b.lat !== null && <> <Link href={`/map?lead=${b.id}`} className="whitespace-nowrap text-violet-soft hover:underline">{tr('Show on map')}</Link></>}</span> : null}</Row>
              {!!b.tags.length && <Row icon={<Tag />} label={tr('Tags')}><span className="flex flex-wrap gap-1">{b.tags.map((t) => <Badge key={t}>{t}</Badge>)}</span></Row>}
            </dl>
            <dl className="mt-3 grid grid-cols-[auto_minmax(0,1fr)] gap-x-4 gap-y-1.5 border-t border-line pt-3 text-xs">
              {b.rating !== null && <><dt className="text-fg-3">{tr('Rating')}</dt><dd className="tnum text-right">{tr('{0} from {1} reviews', b.rating, b.review_count ?? 0)}</dd></>}
              <dt className="text-fg-3">{tr('Website maturity')}</dt><dd className="tnum text-right">{b.digital_maturity === null ? tr('Not measured') : tr('{0} of 100', b.digital_maturity)}</dd>
              <dt className="text-fg-3">{tr('Estimated scope')}</dt><dd className="tnum text-right">{b.scope_low === null ? tr('Unknown') : tr.moneyRange(b.scope_low, b.scope_high, org.currency)}</dd>
              <dt className="text-fg-3">{tr('Added')}</dt><dd className="text-right">{tr.date(b.discovered_at)}</dd>
              <dt className="text-fg-3">{tr('Last confirmed')}</dt><dd className="text-right">{b.verified_at ? tr.ago(b.verified_at) : tr('Not yet')}</dd>
            </dl>
            {!!b.recommended_services.length && <div className="mt-3 border-t border-line pt-3"><p className="mb-1.5 text-xs text-fg-3">{tr('Services that may fit')}</p><ServiceBadges services={b.recommended_services} /></div>}
            <Owner business={b} canEdit={write} onChange={refresh} />
          </Panel>
          {/* On a phone: contact details, then the tabs, then these. */}
          <div className="flex min-w-0 flex-col gap-4 max-xl:order-3">
            <FollowUpsPanel businessId={id} businessName={b.name} />
            <DealsPanel businessId={id} />
            <AttachmentsPanel businessId={id} />
          </div>
        </aside>
      </div>
      {editing && <EditDialog business={b} onClose={() => setEditing(false)} onSaved={refresh} />}
      <Dialog open={removing} onClose={() => setRemoving(false)} title={tr('Delete this lead?')} size="sm" footer={<><Button onClick={() => setRemoving(false)}>{tr('Keep it')}</Button><Button variant="danger" busy={busy} onClick={remove}>{tr('Delete permanently')}</Button></>}>
        <p className="text-sm text-fg-2">{tr('This removes {0} with its timeline, deals, website checks, concepts and files. It cannot be undone. If they asked not to be contacted, mark the lead Do Not Contact instead, so it is not added again.', b.name)}</p>
      </Dialog>
    </>
  );
}

const Out = ({ href, children }: { href: string; children: ReactNode }) => <a href={href} target="_blank" rel="noopener noreferrer nofollow" className="break-all hover:underline">{children}</a>;
/** A missing value is stated, never hidden or guessed. */
const Row = ({ icon, label, children }: { icon: ReactNode; label: string; children: ReactNode }) => {
  const tr = useTr();
  return (
  <div className="flex gap-2.5"><dt className="mt-[3px] text-fg-3 [&_svg]:size-3.5" title={tr(label)}><span className="sr-only">{tr(label)}</span><span aria-hidden>{icon}</span></dt><dd className="min-w-0 flex-1">{children ?? <span className="text-fg-3">{tr('{0} not on record', tr(label))}</span>}</dd></div>
);
};

function Owner({ business: b, canEdit, onChange }: { business: Business; canEdit: boolean; onChange: () => void }) {
  const tr = useTr();
  const { data } = useApi<{ items: Member[] }>('/api/members');
  const toast = useToast();
  return (
    <label className="mt-3 flex items-center justify-between gap-4 border-t border-line pt-3 text-xs text-fg-3">{tr('Assigned to')}
      <Select value={b.assigned_to ?? ''} disabled={!canEdit} className="max-w-44" onChange={async (e) => { try { await api(`/api/businesses/${b.id}`, { method: 'PATCH', body: { assigned_to: e.target.value || null } }); onChange(); } catch (x) { toast(tr(errorText(x)), { tone: 'error' }); } }}>
        <option value="">{tr('Nobody')}</option>{data?.items.map((m) => <option key={m.id} value={m.id}>{m.name}</option>)}
      </Select>
    </label>
  );
}

function Sources({ data }: { data: Detail }) {
  const tr = useTr();
  const b = data.business;
  return (
    <div className="flex flex-col gap-4">
      <Panel title={tr('Where this record comes from')} bodyClass="">
        <ul>
          {data.sources.map((s) => (
            <li key={s.id} className="flex flex-wrap items-baseline justify-between gap-x-6 gap-y-1 border-b border-line px-4 py-3 text-sm last:border-b-0">
              <div className="min-w-0">
                <p className="font-medium">{tr(sourceName(s.provider))}</p>
                <p className="text-xs text-fg-3">{[tr(s.attribution), s.license].filter(Boolean).join(' · ') || tr('No licence recorded')}</p>
              </div>
              <p className="text-xs text-fg-3">{tr('Retrieved {0}{1}', tr.date(s.retrieved_at), s.expires_at ? tr(', must be refreshed by {0}', tr.date(s.expires_at)) : '')}{s.source_url && <> · <Out href={s.source_url}>{tr('Open source')}</Out></>}</p>
            </li>
          ))}
        </ul>
      </Panel>
      <Panel title={tr('How the website status was decided')} bodyClass="">
        {b.website_checks?.length ? (<ol>
            {b.website_checks.map((c, k) => (
              <li key={k} className="flex flex-wrap items-baseline justify-between gap-x-6 gap-y-1 border-b border-line px-4 py-2.5 text-sm last:border-b-0">
                <span className="min-w-0 break-words text-fg-2">{tr(c.detail)}</span><span className="text-xs text-fg-3">{tr('{0}, {1}', tr({ found: 'Found', not_found: 'Not found', error: 'Error', not_run: 'Not run' }[c.result]), tr.date(c.at))}</span>
              </li>
            ))}
          </ol>) : <p className="p-4 text-sm text-fg-3">{tr('No website check has run. Until one does, the status stays unknown.')}</p>}
      </Panel>
      {data.duplicates.some((d) => d.status === 'branch') && (<Panel title={tr('Other branches')}><ul className="flex flex-col gap-1.5 text-sm">{data.duplicates.filter((d) => d.status === 'branch').map((d) => <li key={d.id}><Link href={`/leads/${d.id}`} className="hover:underline">{d.name}</Link> <span className="text-fg-3">{tr.place(d)}</span></li>)}</ul></Panel>)}
    </div>
  );
}

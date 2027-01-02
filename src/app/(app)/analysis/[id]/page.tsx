'use client';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { use, useState } from 'react';
import { AnalysisReport } from '@/components/analysis/analysis-report';
import { isActive, type AnalysisDetail } from '@/components/analysis/shared';
import { SampleBadge } from '@/components/lead';
import { useViewer } from '@/components/shell';
import { Button, buttonClass, PageHeader, useToast } from '@/components/ui';
import { api, errorText, useApi } from '@/lib/client';
import { useTr } from '@/components/i18n';

export default function AnalysisPage({ params }: { params: Promise<{ id: string }> }) {
  const tr = useTr();
  const { id } = use(params);
  const { can } = useViewer();
  const router = useRouter();
  const toast = useToast();
  const [busy, setBusy] = useState(false);
  // Same key as the report, so this shares its request.
  const { data } = useApi<AnalysisDetail>(`/api/analyses/${id}`);
  const again = async () => {
    setBusy(true);
    try {
      const r = await api<{ analysisId: string | null }>(`/api/businesses/${data!.business.id}/analyses`, { body: {} });
      if (r.analysisId) router.push(`/analysis/${r.analysisId}`);
    } catch (e) {
      toast(tr(errorText(e)), { tone: 'error' });
      setBusy(false);
    }
  };
  return (
    <>
      <nav aria-label={tr('Breadcrumb')} className="mb-2 text-xs text-fg-3"><Link href="/analysis" className="hover:text-fg">{tr('Website Analysis')}</Link></nav>
      <PageHeader
        title={<span className="flex flex-wrap items-center gap-2">{data?.business.name ?? tr('Analysis')}{data?.business.is_sample && <SampleBadge />}</span>}
        actions={data && <><Link href={`/leads/${data.business.id}`} className={buttonClass()}>{tr('Open lead')}</Link>{can('leads.write') && <Button busy={busy || isActive(data.analysis)} onClick={again}>{isActive(data.analysis) ? tr('Running') : tr('Run again')}</Button>}</>}
      />
      <AnalysisReport analysisId={id} />
    </>
  );
}

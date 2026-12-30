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

export default function AnalysisPage({ params }: { params: Promise<{ id: string }> }) {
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
      toast(errorText(e), { tone: 'error' });
      setBusy(false);
    }
  };
  return (
    <>
      <nav aria-label="Breadcrumb" className="mb-2 text-xs text-fg-3"><Link href="/analysis" className="hover:text-fg">Website Analysis</Link></nav>
      <PageHeader
        title={<span className="flex flex-wrap items-center gap-2">{data?.business.name ?? 'Analysis'}{data?.business.is_sample && <SampleBadge />}</span>}
        actions={data && <><Link href={`/leads/${data.business.id}`} className={buttonClass()}>Open lead</Link>{can('leads.write') && <Button busy={busy || isActive(data.analysis)} onClick={again}>{isActive(data.analysis) ? 'Running' : 'Run again'}</Button>}</>}
      />
      <AnalysisReport analysisId={id} />
    </>
  );
}

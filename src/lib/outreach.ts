/** Decides whether a business may be contacted now. The same answer guards approval and explains itself in the interface. */
export interface OutreachFacts {
  do_not_contact: boolean;
  dnc_reason: string | null;
  suppressed: string | null;
  is_sample: boolean;
  last_out_at: string | null;
  /** Outgoing contacts since the last reply. */
  unanswered: number;
}
export interface OutreachPolicy {
  allowed: boolean;
  /** Cannot be lifted by waiting. */
  blocked: boolean;
  reason: string | null;
  next_at: string | null;
}
export function outreachPolicy(f: OutreachFacts, rules: { minDaysBetween: number; maxUnanswered: number }, now = new Date()): OutreachPolicy {
  const no = (reason: string, blocked = true, next_at: string | null = null): OutreachPolicy => ({ allowed: false, blocked, reason, next_at });
  if (f.is_sample) return no('This is sample data, not a real business. Drafts are for practice and cannot be approved.');
  if (f.do_not_contact) return no(`Marked Do Not Contact${f.dnc_reason ? `: ${f.dnc_reason}` : '.'}`);
  if (f.suppressed) return no(`On the suppression list: ${f.suppressed}`);
  if (f.unanswered >= rules.maxUnanswered) return no(`${f.unanswered} contacts have had no reply, which is the limit set in Settings. Wait until they reply.`);
  if (f.last_out_at) {
    const next = new Date(new Date(f.last_out_at).getTime() + rules.minDaysBetween * 864e5);
    if (next > now) return no(`Last contacted less than ${rules.minDaysBetween} days ago. The next contact is allowed from the date shown.`, false, next.toISOString());
  }
  return { allowed: true, blocked: false, reason: null, next_at: null };
}

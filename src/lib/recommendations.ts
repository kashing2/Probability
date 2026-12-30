import { daysBetween, klDay } from './dates';
import { date, dateTime } from './format';
import type { OrgSettings } from './settings';
import { stageById, type StageId } from './stages';

/** What the rules need to know about a lead. All of it comes from logged activity; nothing is inferred. */
export interface RecLead {
  id: string;
  name: string;
  stage: StageId;
  stage_changed_at: string;
  opportunity_score: number | null;
  do_not_contact: boolean;
  is_sample: boolean;
  /** Published ways to reach the business. */
  channels: ('phone' | 'whatsapp' | 'email' | 'social')[];
  last_out: { at: string; type: string } | null;
  last_in: { at: string; type: string } | null;
  /** Outgoing contacts since the last reply. */
  unanswered: number;
  first_unanswered_at: string | null;
  next_follow_up: { id: string; at: string; kind: string; title: string } | null;
}
export type RecRule = 'meeting_tomorrow' | 'reply_waiting' | 'proposal_silent' | 'no_next_step' | 'later_due' | 'no_reply' | 'limit_reached' | 'later_undated' | 'never_contacted';
export interface Recommendation {
  id: string;
  rule: RecRule;
  business_id: string;
  business_name: string;
  is_sample: boolean;
  stage: StageId;
  /** The observation, with its dates. */
  reason: string;
  /** What a person could do. Nothing happens by itself. */
  action: string;
  /** Prefills the follow-up form. */
  follow_up?: { kind: string; title: string };
  /** Stage that would fit if the person agrees. */
  move_to?: StageId;
}

export const PROPOSAL_DAYS = 5;
export const LATER_DAYS = 30;
export const HIGH_SCORE = 70;
const MAX_NEW = 5;
/** Outcomes that mean somebody on the other side responded, even when we made the contact. */
export const ANSWERED = ['Spoke to them', 'They replied', 'Meeting held'];

const PRIORITY: RecRule[] = ['meeting_tomorrow', 'reply_waiting', 'proposal_silent', 'no_next_step', 'later_due', 'no_reply', 'limit_reached', 'later_undated', 'never_contacted'];
const CHANNEL: Record<string, string> = { call: 'a call', whatsapp: 'WhatsApp', email: 'email', instagram: 'Instagram', facebook: 'Facebook', meeting: 'a meeting', visit: 'a visit' };
const REACH: Record<string, string> = { phone: 'phone number', whatsapp: 'WhatsApp link', email: 'email address', social: 'social profile' };
const ago = (n: number) => (n === 0 ? 'today' : n === 1 ? 'yesterday' : `${n} days ago`);
const kindFor = (l: RecLead) => (l.channels.includes('phone') ? 'call' : l.channels.includes('whatsapp') ? 'whatsapp' : l.channels.includes('email') ? 'email' : 'task');

/**
 * Daily suggestions from fixed rules. Each lead gets at most one, the most pressing. Do-not-contact leads are skipped,
 * and no rule suggests contacting a business sooner, or more often, than the outreach limits in Settings allow.
 */
export function recommend(leads: RecLead[], outreach: Pick<OrgSettings['outreach'], 'minDaysBetween' | 'maxUnanswered'>, now: Date = new Date(), limit = 25): Recommendation[] {
  const out: (Recommendation & { rank: number; weight: number })[] = [];
  for (const l of leads) {
    if (l.do_not_contact || l.stage === 'dnc' || l.stage === 'won' || l.stage === 'lost') continue;
    const add = (rule: RecRule, weight: number, r: Pick<Recommendation, 'reason' | 'action' | 'follow_up' | 'move_to'>) =>
      out.push({ id: `${rule}:${l.id}`, rule, business_id: l.id, business_name: l.name, is_sample: l.is_sample, stage: l.stage, ...r, rank: PRIORITY.indexOf(rule), weight });
    const since = (iso: string) => daysBetween(iso, now);
    const next = l.next_follow_up;
    const inStage = since(l.stage_changed_at);
    const sinceOut = l.last_out ? since(l.last_out.at) : null;
    const restOver = sinceOut === null || sinceOut >= outreach.minDaysBetween;
    const atLimit = l.unanswered >= outreach.maxUnanswered;
    const replied = (after: string) => !!l.last_in && l.last_in.at > after;

    if (next?.kind === 'meeting' && daysBetween(now, next.at) === 1) {
      add('meeting_tomorrow', 0, { reason: `Meeting tomorrow, ${dateTime(next.at)}: ${next.title}.`, action: 'Read the lead’s findings and confirm the time and place.' });
      continue;
    }
    if (l.stage === 'later' && next && klDay(next.at) <= klDay(now)) {
      add('later_due', -since(next.at), { reason: `You set this lead aside on ${date(l.stage_changed_at)} and planned to return to it on ${date(next.at)}.`, action: 'Decide whether to pick it up again or set a new date.', move_to: 'qualified' });
      continue;
    }
    // A scheduled next step means that somebody already decided. Overdue ones are listed by themselves.
    if (next) continue;
    if (l.last_in && (!l.last_out || l.last_in.at > l.last_out.at) && since(l.last_in.at) >= 1 && l.stage !== 'later') {
      add('reply_waiting', since(l.last_in.at), {
        reason: `They replied by ${CHANNEL[l.last_in.type] ?? l.last_in.type} on ${date(l.last_in.at)}, ${ago(since(l.last_in.at))}. Nothing has been logged since.`,
        action: 'Answer them, then log what was agreed.', follow_up: { kind: kindFor(l), title: 'Answer their reply' }, move_to: ['contacted', 'discovered', 'qualified', 'review'].includes(l.stage) ? 'replied' : undefined
      });
      continue;
    }
    if (atLimit && l.last_out && ['contacted', 'replied', 'interested', 'proposal', 'negotiation'].includes(l.stage)) {
      add('limit_reached', l.unanswered, {
        reason: `${l.unanswered} ${l.unanswered === 1 ? 'contact' : 'contacts'} since ${date(l.first_unanswered_at)} without a logged reply. Your limit is ${outreach.maxUnanswered}.`,
        action: 'Stop for now and set the lead aside with a date.', move_to: 'later'
      });
      continue;
    }
    if (l.stage === 'proposal' && inStage >= PROPOSAL_DAYS && restOver && !replied(l.stage_changed_at)) {
      add('proposal_silent', inStage, {
        reason: `Proposal stage since ${date(l.stage_changed_at)}, ${ago(inStage)}, with no reply logged${l.last_out ? `. Last contact was ${date(l.last_out.at)}` : ''}.`,
        action: 'Ask whether they have questions about the proposal.', follow_up: { kind: kindFor(l), title: 'Ask about the proposal' }
      });
      continue;
    }
    if (['replied', 'interested', 'meeting', 'negotiation'].includes(l.stage) && restOver) {
      add('no_next_step', inStage, {
        reason: `${stageById[l.stage].label} since ${date(l.stage_changed_at)}, and no next step is scheduled.`,
        action: 'Agree on a next step and put a date on it.', follow_up: { kind: l.stage === 'interested' || l.stage === 'replied' ? 'meeting' : kindFor(l), title: l.stage === 'interested' || l.stage === 'replied' ? 'Discuss what they need' : 'Agree on the next step' }
      });
      continue;
    }
    if (l.stage === 'contacted' && l.last_out && !l.unanswered) {
      if (sinceOut! >= 1 && restOver)
        add('no_next_step', sinceOut!, { reason: `Your contact on ${date(l.last_out.at)}, ${ago(sinceOut!)}, got an answer, and no next step is scheduled.`, action: 'Move the lead on, or put a date on the next step.', follow_up: { kind: kindFor(l), title: 'Agree on the next step' }, move_to: 'replied' });
      continue;
    }
    if (l.stage === 'contacted' && l.last_out && sinceOut! >= Math.max(1, outreach.minDaysBetween)) {
      add('no_reply', sinceOut!, {
        reason: `Last contacted by ${CHANNEL[l.last_out.type] ?? l.last_out.type} on ${date(l.last_out.at)}, ${ago(sinceOut!)}. No reply logged. ${l.unanswered} of ${outreach.maxUnanswered} attempts used.`,
        action: 'Try once more, preferably on another channel.', follow_up: { kind: kindFor(l), title: 'Second attempt' }
      });
      continue;
    }
    if (l.stage === 'later' && inStage >= LATER_DAYS) {
      add('later_undated', inStage, { reason: `Set aside on ${date(l.stage_changed_at)}, ${ago(inStage)}, without a date to return to it.`, action: 'Set a date, or mark it as lost.', follow_up: { kind: 'task', title: 'Decide whether to return to this lead' } });
      continue;
    }
    if (['discovered', 'qualified', 'review'].includes(l.stage) && !l.last_out && !l.last_in && (l.opportunity_score ?? 0) >= HIGH_SCORE && l.channels.length)
      add('never_contacted', l.opportunity_score!, {
        reason: `Scores ${l.opportunity_score} of 100 and has not been contacted. Published: ${l.channels.map((c) => REACH[c]).join(', ')}.`,
        action: 'Review the evidence and prepare a first message.', follow_up: { kind: kindFor(l), title: 'First contact' }
      });
  }
  out.sort((a, b) => a.rank - b.rank || b.weight - a.weight || a.business_name.localeCompare(b.business_name));
  let fresh = 0;
  return out
    .filter((r) => r.rule !== 'never_contacted' || ++fresh <= MAX_NEW)
    .slice(0, limit)
    .map(({ rank: _r, weight: _w, ...r }) => r);
}

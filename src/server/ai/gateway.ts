import Anthropic from '@anthropic-ai/sdk';
import { zodOutputFormat } from '@anthropic-ai/sdk/helpers/zod';
import { z } from 'zod';
import { readSettings } from '@/lib/settings';
import { json, withOrg, type Scope } from '../db';
import { env } from '../env';

/**
 * One entry point for every model call. Callers describe the job and a schema; the gateway picks the configured
 * provider, enforces the monthly budget, validates the reply and records what it cost.
 * Without a provider it returns null and callers use the built-in rules engine.
 */
export interface JsonRequest<T> {
  operation: string;
  system: string;
  /** Untrusted business data belongs here, never in `system`. */
  prompt: string;
  schema: z.ZodType<T>;
  maxTokens?: number;
}
export interface AiResult<T> {
  data: T;
  provider: string;
  model: string;
  costUsd: number;
}
export class AiUnavailable extends Error {}

interface ProviderReply {
  data: unknown;
  model: string;
  input: number;
  output: number;
  cacheRead?: number;
  cacheWrite?: number;
}
interface AiConfig {
  key: string;
  model: string;
  baseUrl?: string;
}
type Provider = (c: AiConfig, r: JsonRequest<unknown>) => Promise<ProviderReply>;

/** Used when AI_MODEL is not set. An OpenAI-compatible endpoint has no sensible default. */
const DEFAULT_MODEL: Record<string, string> = { anthropic: 'claude-opus-5-6', gemini: 'gemini-3.5-flash-lite' };
const GEMINI_URL = 'https://generativelanguage.googleapis.com/v1beta/openai';
/** USD per million tokens, first-party prices as of December 2026. Unlisted models need AI_PRICE_* set. */
const PRICES: Record<string, [input: number, output: number]> = {
  'claude-opus-5-6': [4, 20], 'claude-opus-5-5': [4, 20], 'claude-sonnet-5-6': [2, 10], 'claude-sonnet-5-5': [2, 10], 'claude-haiku-5-5': [0.1, 0.5], 'claude-fable-5-2': [8, 40],
  // Google's paid rates as reported by several price trackers in January 2027. Set AI_PRICE_* when they change.
  'gemini-3.5-flash-lite': [0.3, 2.5], 'gemini-3.8-flash': [1.5, 7.5]
};

/** Any endpoint that speaks the OpenAI chat-completions format, including self-hosted models. */
const chat = async (c: AiConfig, r: JsonRequest<unknown>, extra: object = {}): Promise<ProviderReply> => {
  const res = await fetch(`${(c.baseUrl ?? 'https://api.openai.com/v1').replace(/\/$/, '')}/chat/completions`, {
    method: 'POST',
    headers: { 'content-type': 'application/json', authorization: `Bearer ${c.key}` },
    signal: AbortSignal.timeout(90_000),
    body: JSON.stringify({
      model: c.model, ...extra,
      messages: [{ role: 'system', content: r.system }, { role: 'user', content: r.prompt }],
      response_format: { type: 'json_schema', json_schema: { name: 'result', strict: true, schema: z.toJSONSchema(r.schema, { target: 'draft-7' }) } }
    })
  });
  if (!res.ok) {
    // Gemini answers a wrong key with 400, not 401.
    if ([401, 403].includes(res.status) || (res.status === 400 && /api key/i.test(await res.text()))) throw new AiUnavailable('The AI provider rejected the API key.');
    if (res.status === 429) throw new AiUnavailable('The AI provider is rate limiting requests.');
    throw new AiUnavailable(`The AI provider responded ${res.status}.`);
  }
  const j = (await res.json()) as { model?: string; choices?: { message?: { content?: string } }[]; usage?: { prompt_tokens?: number; completion_tokens?: number; total_tokens?: number } };
  let data: unknown;
  try {
    data = JSON.parse(j.choices?.[0]?.message?.content ?? '');
  } catch {
    throw new AiUnavailable('The AI provider did not return JSON.');
  }
  // Gemini bills hidden thinking as output but shows it only in the total.
  const { prompt_tokens: input = 0, completion_tokens: shown = 0, total_tokens: total = 0 } = j.usage ?? {};
  return { data, model: j.model ?? c.model, input, output: Math.max(shown, total - input) };
};

const providers: Record<string, Provider> = {
  async anthropic(c, r) {
    const client = new Anthropic({ apiKey: c.key, baseURL: c.baseUrl, timeout: 90_000, maxRetries: 2 });
    const m = await client.messages.parse({
      model: c.model,
      max_tokens: r.maxTokens ?? 16_000,
      system: r.system,
      messages: [{ role: 'user', content: r.prompt }],
      output_config: { format: zodOutputFormat(r.schema), effort: 'medium' }
    });
    if (m.stop_reason !== 'end_turn' || !m.parsed_output) throw new AiUnavailable(`The model returned no usable answer (${m.stop_reason}).`);
    return {
      data: m.parsed_output, model: m.model, input: m.usage.input_tokens, output: m.usage.output_tokens,
      cacheRead: m.usage.cache_read_input_tokens ?? 0, cacheWrite: m.usage.cache_creation_input_tokens ?? 0
    };
  },
  openai: (c, r) => chat(c, r),
  gemini: (c, r) => chat({ ...c, baseUrl: c.baseUrl ?? GEMINI_URL }, r, { max_tokens: r.maxTokens ?? 16_000 })
};

/** What is configured, without exposing the key. */
export function aiStatus() {
  const c = env.ai;
  if (!c) return { configured: false as const, reason: 'No AI provider key is set. The built-in rules engine is in use.' };
  const model = c.model ?? DEFAULT_MODEL[c.provider];
  if (!providers[c.provider]) return { configured: false as const, reason: `Unknown AI_PROVIDER "${c.provider}".` };
  if (!model) return { configured: false as const, reason: 'AI_MODEL is not set.' };
  const price = c.priceIn !== undefined && c.priceOut !== undefined ? ([c.priceIn, c.priceOut] as [number, number]) : PRICES[model];
  // Without a price the monthly budget could not be enforced, so refuse rather than spend blindly.
  if (!price) return { configured: false as const, reason: `No price is known for "${model}". Set AI_PRICE_INPUT_PER_MTOK and AI_PRICE_OUTPUT_PER_MTOK.` };
  return { configured: true as const, provider: c.provider, model, price };
}

export async function monthSpend(scope: Scope) {
  return withOrg(scope, async (sql) => {
    const [r] = await sql`select coalesce(sum(cost_usd), 0)::float8 as usd, count(*)::int as calls from usage_events
      where provider <> 'overture' and at >= date_trunc('month', now())`;
    return { usd: r!.usd as number, calls: r!.calls as number };
  });
}

export async function recordUsage(scope: Scope, u: { provider: string; operation: string; model?: string; units?: object; costUsd?: number }) {
  await withOrg(scope, (sql) =>
    sql`insert into usage_events (org_id, user_id, provider, operation, model, units, cost_usd)
      values (${scope.orgId}, ${scope.userId}, ${u.provider}, ${u.operation}, ${u.model ?? null}, ${sql.json(json(u.units ?? {}))}, ${u.costUsd ?? 0})`
  );
}

/** Returns null when AI is not configured, switched off or over budget. Throws AiUnavailable when a call fails. */
export async function generateJson<T>(scope: Scope, r: JsonRequest<T>): Promise<AiResult<T> | null> {
  const status = aiStatus();
  if (!status.configured) return null;
  const [org] = await withOrg(scope, (sql) => sql`select settings from organizations where id = ${scope.orgId}`);
  const { ai } = readSettings(org?.settings);
  if (!ai.enabled || (await monthSpend(scope)).usd >= ai.monthlyBudgetUsd) return null;

  const c = env.ai!;
  let reply: ProviderReply;
  try {
    reply = await providers[status.provider]!({ key: c.key, model: status.model, baseUrl: c.baseUrl }, r as JsonRequest<unknown>);
  } catch (e) {
    if (e instanceof AiUnavailable) throw e;
    if (e instanceof Anthropic.RateLimitError) throw new AiUnavailable('The AI provider is rate limiting requests.');
    if (e instanceof Anthropic.AuthenticationError) throw new AiUnavailable('The AI provider rejected the API key.');
    console.error('[ai]', r.operation, e instanceof Error ? e.message : e);
    throw new AiUnavailable('The AI provider could not be reached.');
  }
  const [pin, pout] = status.price;
  const costUsd = (reply.input * pin + (reply.cacheRead ?? 0) * pin * 0.1 + (reply.cacheWrite ?? 0) * pin * 1.25 + reply.output * pout) / 1e6;
  await recordUsage(scope, { provider: status.provider, operation: r.operation, model: reply.model, units: { input: reply.input, output: reply.output }, costUsd });
  const parsed = r.schema.safeParse(reply.data);
  if (!parsed.success) throw new AiUnavailable('The AI answer did not match the expected structure.');
  return { data: parsed.data, provider: status.provider, model: reply.model, costUsd };
}

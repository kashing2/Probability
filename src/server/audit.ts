import { json, type Scope, type Tx } from './db';

/** Append-only record of who did what. Call inside the same transaction as the change. */
export async function audit(sql: Tx, scope: Scope, action: string, entity?: string, entityId?: string, meta: object = {}) {
  await sql`insert into audit_logs (org_id, user_id, action, entity, entity_id, meta)
    values (${scope.orgId}, ${scope.userId}, ${action}, ${entity ?? null}, ${entityId ?? null}, ${sql.json(json(meta))})`;
}

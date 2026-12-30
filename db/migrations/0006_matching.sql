-- Under row-level security the planner may not use the trigram index, because the similarity operator could leak rows it has
-- not checked yet. This function looks names up as the table owner and returns only ids of the caller's own workspace.
-- Below 0.6 a similar name adds nothing to the duplicate score (compareRecords), so nothing is lost by stopping there.
create function similar_businesses(q text) returns setof uuid language sql stable security definer rows 10
  set search_path = public set pg_trgm.similarity_threshold = 0.6 set enable_seqscan = off
  as $$
    -- Names first, workspace second: the other way round, or by a full scan, every lead is read for each lookup.
    with hit as materialized (select id, org_id from businesses where name_norm % q)
    select id from hit where org_id = app_org()
  $$;
revoke all on function similar_businesses(text) from public;
grant execute on function similar_businesses(text) to scout_app;
create index on businesses (org_id, email) where email is not null;
create index on businesses (org_id, name_norm);

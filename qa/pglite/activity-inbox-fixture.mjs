import fs from 'node:fs/promises'
import { createNotificationGroupsFixture, groupMigration } from './notification-groups-fixture.mjs'

export const inboxMigration = '20261130153059_activity_reminder_inbox_v1.sql'
export async function createActivityInboxFixture(db) {
  await createNotificationGroupsFixture(db)
  await db.exec(await fs.readFile(new URL('../../supabase/migrations/' + groupMigration, import.meta.url), 'utf8'))
  await db.exec(`
    alter table public.users add column display_name text,add column username text,add column avatar_url text;
    alter table public.activity_events add column actor_user_id uuid,add column visit_id uuid,
      add column comment_id uuid,add column shared_memory_id uuid,add column cafe_list_id uuid,
      add column friend_request_id uuid,add column dedupe_key text,add column metadata jsonb default '{}';
    alter table private.reflection_reminder_occurrences add column local_occurrence_date date,
      add column timezone_name text default 'UTC',add column created_at timestamptz default now();
    alter table private.reflection_reminder_deliveries add column completed_at timestamptz;
    create table public.visit_companions(visit_id uuid,companion_user_id uuid,added_by uuid);
    create table public.likes(visit_id uuid,user_id uuid,reaction_kind text);
    create function private.can_view_visit_as(p_visit uuid,p_owner uuid) returns boolean language sql stable as $$
      select exists(select 1 from public.visits v where v.id=p_visit and v.upload_state='complete')
        and coalesce(current_setting('test.denied_visit',true),'')<>p_visit::text
    $$;
  `)
  // Keep the actual social list, copy, unread and legacy mark semantics. The
  // fixture replaces only surrounding access tables and external auth context.
  for (const [file, name] of [
    ['20260722030904_alpha_activity_delivery_contract.sql', 'public.list_activity_events_v1'],
    ['20260722030904_alpha_activity_delivery_contract.sql', 'public.activity_unread_count_v1'],
    ['20260722030904_alpha_activity_delivery_contract.sql', 'public.mark_activity_read_v1'],
    ['20260914155145_regression_activity_and_reaction_people.sql', 'private.activity_display_copy_v1'],
  ]) {
    const source = await fs.readFile(new URL('../../supabase/migrations/' + file, import.meta.url), 'utf8')
    const start = source.indexOf('create or replace function ' + name + '(') >= 0
      ? source.indexOf('create or replace function ' + name + '(')
      : source.indexOf('create function ' + name + '(')
    const end = source.indexOf('$$;', start) + 3
    if (start < 0 || end < 3) throw new Error('Missing production function ' + name)
    await db.exec(source.slice(start, end))
  }
}

import fs from 'node:fs/promises'
import { createMugsyFixture } from './mugsy-attention-fixture.mjs'

export const groupMigration = '20261130143355_notification_groups_v1.sql'
export async function createNotificationGroupsFixture(db) {
  await createMugsyFixture(db)
  await db.exec(`
    alter table public.notification_preferences alter column push_enabled set default true;
    alter table public.notification_preferences add column friend_posts boolean not null default true;
    alter table public.notification_preferences add column tags boolean not null default true;
    alter table public.notification_preferences add column collaborative_list_invitations boolean not null default true;
    alter table public.notification_preferences add column likes boolean not null default true;
    alter table public.notification_preferences add column comments boolean not null default true;
    alter table public.notification_preferences add column reactions boolean not null default true;
    alter table public.notification_preferences add column friend_requests boolean not null default true;
    alter table public.notification_preferences add column updated_at timestamptz not null default now();
    alter table public.user_reflection_preferences add column monthly_recaps boolean not null default true;
    alter table public.user_reflection_preferences add column yearly_recaps boolean not null default true;
    alter table public.user_reflection_preferences add column delivery_activated_at timestamptz;
    alter table public.user_reflection_preferences add column updated_at timestamptz not null default now();
  `)
  // Load production function bodies; the fixture never reimplements the policy.
  for (const [file, name] of [
    ['20260722030904_alpha_activity_delivery_contract.sql', 'public.get_notification_preferences_v1'],
    ['20260804204427_tag_only_social_edit_v2.sql', 'public.set_notification_preferences_v1'],
    ['20260804204427_tag_only_social_edit_v2.sql', 'private.activity_kind_push_enabled'],
    ['20260714053353_phase_5_reflection_preferences.sql', 'public.set_reflection_preferences'],
    ['20260914191634_reflection_reminders_v2.sql', 'public.set_reflection_preferences_v2'],
  ]) {
    const source = await fs.readFile(new URL('../../supabase/migrations/' + file, import.meta.url), 'utf8')
    const start = source.indexOf('create or replace function ' + name + '(')
    const end = source.indexOf('$$;', start) + 3
    if (start < 0 || end < 3) throw new Error('Missing fixture source ' + name)
    await db.exec(source.slice(start, end))
  }
  await db.exec(await fs.readFile(new URL('../../supabase/migrations/20261125193209_mugsy_attention_policy.sql', import.meta.url), 'utf8'))
}

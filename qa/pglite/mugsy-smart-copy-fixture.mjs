import fs from 'node:fs/promises'
import { createActivityInboxFixture, inboxMigration } from './activity-inbox-fixture.mjs'
export const smartCopyMigration = '20261130195351_mugsy_smart_copy_v2.sql'
export async function createSmartCopyFixture(db, { smart = true } = {}) {
  await createActivityInboxFixture(db)
  const files = [inboxMigration, '20261130184337_mugsy_rich_owner_preview_v1.sql']
  if (smart) files.push(smartCopyMigration)
  for (const file of files) await db.exec(await fs.readFile(new URL('../../supabase/migrations/' + file, import.meta.url), 'utf8'))
}

// T1.10 - Creates the test accounts and the demo data. LOCAL ONLY.
//
// Run after `supabase db reset` (which loads supabase/seed.sql):
//   node supabase/scripts/seed-accounts.ts      (or: npm run db:seed)
//
// 1. Creates 4 Auth users through the Auth Admin API (random technical email,
//    password = the 6-digit PIN), like the admin-employees function will.
// 2. Runs supabase/scripts/seed-demo.sql with their ids: profiles, assignments,
//    demo shifts, periods.
//
// URL and secret key come from `supabase status` (local stack). The script
// refuses any non-local URL: test accounts must never reach production.

import { execFileSync } from 'node:child_process'
import { getRandomValues } from 'node:crypto'
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

const PIN = '123456' // test PIN for every account (local only)

const ACCOUNTS = ['admin', 'alice', 'bob', 'chloe'] as const
type AccountKey = (typeof ACCOUNTS)[number]

const scriptDir = dirname(fileURLToPath(import.meta.url))

function supabase(args: string[]): string {
  try {
    // shell: true so that the Windows shim (supabase.exe / .cmd) is found
    return execFileSync('supabase', args, {
      encoding: 'utf8',
      shell: true,
      cwd: join(scriptDir, '..', '..'),
      stdio: ['ignore', 'pipe', 'pipe'],
    })
  } catch (error) {
    // the CLI reports SQL errors on stdout: show them
    const { stdout, stderr } = error as { stdout?: string; stderr?: string }
    throw new Error(`supabase ${args[0]} ${args[1] ?? ''} failed:\n${stdout ?? ''}${stderr ?? ''}`)
  }
}

function localStack(): { url: string; secretKey: string } {
  // the CLI may print warnings before the JSON: keep only the JSON object
  const output = supabase(['status', '-o', 'json'])
  const status = JSON.parse(output.slice(output.indexOf('{'), output.lastIndexOf('}') + 1))
  const url: string = status.API_URL
  const secretKey: string = status.SECRET_KEY
  if (!/^http:\/\/(127\.0\.0\.1|localhost)(:\d+)?$/.test(url)) {
    throw new Error(`Refusing to seed a non-local stack: ${url}`)
  }
  return { url, secretKey }
}

// same generator as the admin-employees function (never derived from the number)
function technicalEmail(): string {
  const alphabet = 'abcdefghijkmnpqrstuvwxyz23456789'
  const suffix = getRandomValues(new Uint8Array(6)).reduce((s, b) => s + alphabet[b % 32], '')
  return `u-${suffix}@shifttracker.example.com`
}

async function authAdmin(url: string, secretKey: string, path: string, init: RequestInit = {}) {
  const response = await fetch(`${url}/auth/v1/admin/${path}`, {
    ...init,
    headers: { apikey: secretKey, Authorization: `Bearer ${secretKey}`, 'Content-Type': 'application/json' },
  })
  const body = await response.json()
  if (!response.ok) throw new Error(`Auth Admin API ${path}: ${response.status} ${JSON.stringify(body)}`)
  return body
}

async function main() {
  const { url, secretKey } = localStack()

  const existing = await authAdmin(url, secretKey, 'users?per_page=1')
  if (existing.users.length > 0) {
    throw new Error('Auth users already exist. Run `supabase db reset` first, then this script.')
  }

  const ids = {} as Record<AccountKey, string>
  for (const key of ACCOUNTS) {
    const user = await authAdmin(url, secretKey, 'users', {
      method: 'POST',
      body: JSON.stringify({ email: technicalEmail(), password: PIN, email_confirm: true }),
    })
    ids[key] = user.id
  }

  let sql = readFileSync(join(scriptDir, 'seed-demo.sql'), 'utf8')
  for (const key of ACCOUNTS) sql = sql.replaceAll(`{{${key}}}`, ids[key])

  const dir = mkdtempSync(join(tmpdir(), 'shifttracker-seed-'))
  try {
    const file = join(dir, 'seed-demo.sql')
    writeFileSync(file, sql)
    supabase(['db', 'query', '--file', `"${file}"`])
    process.stdout.write(
      supabase([
        'db', 'query',
        '"select (select count(*) from profiles) as profiles, (select count(*) from assignments) as assignments, (select count(*) from shifts) as shifts, (select count(*) from v_conflicts) as conflicts"',
      ]),
    )
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }

  console.log(`
Test accounts (PIN ${PIN} for all):
  A001  Admin Test      admin     or admin@shifttracker.test
  E001  Alice Tremblay  employee  or 5145550001
  E002  Bob Gagnon      employee  or bob@shifttracker.test
  E003  Chloé Roy       employee`)
}

main().catch((error: unknown) => {
  console.error(error instanceof Error ? error.message : error)
  process.exit(1)
})

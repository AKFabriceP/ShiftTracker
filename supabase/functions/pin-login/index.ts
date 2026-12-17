// T2.2 - pin-login: sign in with an identifier (employee number, email or
// phone) and a 6-digit PIN. Called before any login: verify_jwt = false.
//
// Each employee has a Supabase Auth user whose email is technical and random
// and whose password is the PIN. The real identifiers live in profiles: this
// function translates the identifier into the technical email, then signs in.
//
// Errors are generic (INVALID_CREDENTIALS) so as not to reveal which
// identifiers exist; 5 failures lock the account for 15 minutes.
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { adminClient, publicClient } from '../_shared/clients.ts'
import { preflight } from '../_shared/cors.ts'
import { errorResponse, json } from '../_shared/responses.ts'
import { type Identifier, isValidPin, normalizeIdentifier } from '../_shared/validation.ts'

const MAX_FAILURES = 5
const LOCK_MINUTES = 15
const FAILURE_DELAY_MS = 300 // constant delay on failures: limits timing attacks and bursts

type Profile = {
  id: string
  active: boolean
  pin_failures: number
  locked_until: string | null
}

const PROFILE_COLUMNS = 'id, active, pin_failures, locked_until'

// Two simple lookups rather than one .or() filter: what the user typed never
// becomes PostgREST filter syntax.
async function findProfile(admin: SupabaseClient, identifier: Identifier): Promise<Profile | null> {
  if (identifier.kind === 'email') {
    const { data } = await admin.from('profiles').select(PROFILE_COLUMNS).eq('email', identifier.email).maybeSingle()
    return data
  }
  const byNumber = await admin
    .from('profiles')
    .select(PROFILE_COLUMNS)
    .eq('employee_number', identifier.employeeNumber)
    .maybeSingle()
  if (byNumber.data || !identifier.phone) return byNumber.data
  const byPhone = await admin.from('profiles').select(PROFILE_COLUMNS).eq('phone', identifier.phone).maybeSingle()
  return byPhone.data
}

// 5th failure: lock for 15 minutes and reset the counter
async function recordFailure(admin: SupabaseClient, profile: Profile): Promise<void> {
  const failures = profile.pin_failures + 1
  const update =
    failures >= MAX_FAILURES
      ? { pin_failures: 0, locked_until: new Date(Date.now() + LOCK_MINUTES * 60_000).toISOString() }
      : { pin_failures: failures }
  await admin.from('profiles').update(update).eq('id', profile.id)
}

async function genericFailure(): Promise<Response> {
  await new Promise((resolve) => setTimeout(resolve, FAILURE_DELAY_MS))
  return errorResponse('INVALID_CREDENTIALS', 401)
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return preflight()
  if (req.method !== 'POST') return errorResponse('METHOD_NOT_ALLOWED', 405)

  const body = await req.json().catch(() => ({}))
  const identifier = normalizeIdentifier(body.identifier)
  if (!identifier || !isValidPin(body.pin)) return genericFailure()

  const admin = adminClient()
  const profile = await findProfile(admin, identifier)
  if (!profile || !profile.active) return genericFailure()

  if (profile.locked_until && new Date(profile.locked_until) > new Date()) {
    const minutes = Math.ceil((new Date(profile.locked_until).getTime() - Date.now()) / 60_000)
    return errorResponse('ACCOUNT_LOCKED', 429, { minutes })
  }

  const { data: found, error: userError } = await admin.auth.admin.getUserById(profile.id)
  const email = found?.user?.email
  if (userError || !email) return genericFailure()

  const { data, error } = await publicClient().auth.signInWithPassword({ email, password: body.pin })
  if (error || !data.session) {
    await recordFailure(admin, profile)
    return genericFailure()
  }

  // reset only when needed: profiles is audited, no audit row on every login
  if (profile.pin_failures > 0 || profile.locked_until) {
    await admin.from('profiles').update({ pin_failures: 0, locked_until: null }).eq('id', profile.id)
  }

  return json({
    access_token: data.session.access_token,
    refresh_token: data.session.refresh_token,
  })
})

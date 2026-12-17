// Supabase clients for the Edge Functions (D4).
//   adminClient  secret key: only for auth.admin.* and the PIN failure counter
//   publicClient publishable key, no session: signInWithPassword
//   userClient   publishable key + the caller's Authorization header: acts as
//                the signed-in admin, so auth.uid() (and audit_log.created_by)
//                is the admin inside the admin_* RPCs
//
// Keys: the new keys are injected as JSON dictionaries
// (SUPABASE_PUBLISHABLE_KEYS / SUPABASE_SECRET_KEYS, entry "default");
// the legacy JWT keys (SUPABASE_ANON_KEY / SUPABASE_SERVICE_ROLE_KEY) are the fallback.
import { createClient, type SupabaseClient } from 'npm:@supabase/supabase-js@2'

const url = Deno.env.get('SUPABASE_URL')!

function key(dictionary: string, legacy: string): string {
  const keys = Deno.env.get(dictionary)
  if (keys) {
    const value = JSON.parse(keys).default
    if (value) return value
  }
  const value = Deno.env.get(legacy)
  if (!value) throw new Error(`Missing ${dictionary} / ${legacy}`)
  return value
}

const noSession = { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false }

export function adminClient(): SupabaseClient {
  return createClient(url, key('SUPABASE_SECRET_KEYS', 'SUPABASE_SERVICE_ROLE_KEY'), { auth: noSession })
}

export function publicClient(): SupabaseClient {
  return createClient(url, key('SUPABASE_PUBLISHABLE_KEYS', 'SUPABASE_ANON_KEY'), { auth: noSession })
}

// client acting as the caller: auth.uid() = the caller inside the RPCs
export function userClient(authorization: string): SupabaseClient {
  return createClient(url, key('SUPABASE_PUBLISHABLE_KEYS', 'SUPABASE_ANON_KEY'), {
    auth: noSession,
    global: { headers: { Authorization: authorization } },
  })
}

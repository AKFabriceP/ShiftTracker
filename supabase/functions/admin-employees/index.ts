// T2.3 - admin-employees: the admin manages the accounts.
//   POST { action: 'create',     fields, pin }
//        { action: 'update',     id, fields }
//        { action: 'reset_pin',  id, pin }
//        { action: 'deactivate', id }
//        { action: 'reactivate', id }
//
// D4: the admin client (secret key) is only used for auth.admin.* calls. Every
// write to profiles goes through the admin_* RPCs called with the USER client
// (the admin's JWT): auth.uid() is the admin in the transaction, so
// audit_log.created_by names who acted. The last-admin rule and the
// uniqueness of identifiers are checked in the database, by those RPCs.
import type { PostgrestError, SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { adminClient, userClient } from '../_shared/clients.ts'
import { preflight } from '../_shared/cors.ts'
import { errorResponse, json } from '../_shared/responses.ts'
import { isValidPin } from '../_shared/validation.ts'

const BANNED_FOREVER = '876000h' // 100 years

// Never derived from the employee number: otherwise guessing a PIN would be
// enough to sign in to Supabase Auth directly, bypassing pin-login's lockout.
function technicalEmail(): string {
  const alphabet = 'abcdefghijkmnpqrstuvwxyz23456789'
  const suffix = crypto.getRandomValues(new Uint8Array(6)).reduce((s, b) => s + alphabet[b % 32], '')
  return `u-${suffix}@shifttracker.example.com`
}

const STATUS: Record<string, number> = {
  ACCESS_DENIED: 403,
  NOT_FOUND: 404,
  IDENTIFIER_IN_USE: 409,
  LAST_ADMIN: 409,
}

// RPC errors raised by our SQL carry the code as message (P0001); a bad value
// (unknown role, language...) is a 22xxx / 23514 error -> INVALID_INPUT.
function rpcError(error: PostgrestError): Response {
  if (error.code === 'P0001' && /^[A-Z_]+$/.test(error.message)) {
    return errorResponse(error.message, STATUS[error.message] ?? 400)
  }
  if (error.code?.startsWith('22') || error.code === '23514' || error.code === '23502') {
    return errorResponse('INVALID_INPUT', 400)
  }
  console.error('admin-employees RPC error', error)
  return errorResponse('UNKNOWN', 500)
}

type Body = { action?: string; id?: string; fields?: Record<string, unknown>; pin?: unknown }

// update must not toggle active (deactivate/reactivate also handle the Auth
// ban) nor unlock (reset_pin does)
function editableFields(fields: Record<string, unknown> = {}): Record<string, unknown> {
  const { active: _active, unlock: _unlock, ...rest } = fields
  return rest
}

async function updateProfile(user: SupabaseClient, id: string, fields: Record<string, unknown>) {
  return await user.rpc('admin_update_profile', { p_id: id, p_fields: fields })
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return preflight()
  if (req.method !== 'POST') return errorResponse('METHOD_NOT_ALLOWED', 405)

  // 1-2. the caller must be a signed-in, active admin
  const authorization = req.headers.get('Authorization')
  if (!authorization) return errorResponse('ACCESS_DENIED', 403)
  const user = userClient(authorization)
  const { data: caller } = await user.auth.getUser()
  if (!caller.user) return errorResponse('ACCESS_DENIED', 403)
  const { data: callerProfile } = await user
    .from('profiles')
    .select('role, active')
    .eq('id', caller.user.id)
    .maybeSingle()
  if (callerProfile?.role !== 'admin' || !callerProfile.active) return errorResponse('ACCESS_DENIED', 403)

  const body: Body = await req.json().catch(() => ({}))
  const admin = adminClient()

  // 3. route on action
  switch (body.action) {
    case 'create': {
      if (!isValidPin(body.pin)) return errorResponse('INVALID_PIN', 400)
      const { data: created, error: authError } = await admin.auth.admin.createUser({
        email: technicalEmail(),
        password: body.pin,
        email_confirm: true,
      })
      if (authError || !created.user) {
        console.error('admin-employees createUser', authError)
        return errorResponse('UNKNOWN', 500)
      }
      const { data, error } = await user.rpc('admin_create_profile', {
        p_id: created.user.id,
        p_fields: editableFields(body.fields),
      })
      if (error) {
        await admin.auth.admin.deleteUser(created.user.id) // compensation: no orphan Auth user
        return rpcError(error)
      }
      return json({ profile: data })
    }

    case 'update': {
      if (!body.id) return errorResponse('INVALID_INPUT', 400)
      const { data, error } = await updateProfile(user, body.id, editableFields(body.fields))
      return error ? rpcError(error) : json({ profile: data })
    }

    case 'reset_pin': {
      if (!body.id) return errorResponse('INVALID_INPUT', 400)
      if (!isValidPin(body.pin)) return errorResponse('INVALID_PIN', 400)
      // RPC first: it checks the profile exists (NOT_FOUND) and resets the lockout
      const { data, error } = await updateProfile(user, body.id, { unlock: true })
      if (error) return rpcError(error)
      const { error: authError } = await admin.auth.admin.updateUserById(body.id, { password: body.pin })
      if (authError) {
        console.error('admin-employees reset_pin', authError)
        return errorResponse('UNKNOWN', 500)
      }
      return json({ profile: data })
    }

    case 'deactivate': {
      if (!body.id) return errorResponse('INVALID_INPUT', 400)
      // RPC first: LAST_ADMIN is refused before any ban
      const { data, error } = await updateProfile(user, body.id, { active: false })
      if (error) return rpcError(error)
      const { error: authError } = await admin.auth.admin.updateUserById(body.id, { ban_duration: BANNED_FOREVER })
      if (authError) {
        await updateProfile(user, body.id, { active: true }) // compensation
        console.error('admin-employees deactivate', authError)
        return errorResponse('UNKNOWN', 500)
      }
      return json({ profile: data })
    }

    case 'reactivate': {
      if (!body.id) return errorResponse('INVALID_INPUT', 400)
      const { data, error } = await updateProfile(user, body.id, { active: true })
      if (error) return rpcError(error)
      const { error: authError } = await admin.auth.admin.updateUserById(body.id, { ban_duration: 'none' })
      if (authError) {
        await updateProfile(user, body.id, { active: false }) // compensation
        console.error('admin-employees reactivate', authError)
        return errorResponse('UNKNOWN', 500)
      }
      return json({ profile: data })
    }

    default:
      return errorResponse('INVALID_INPUT', 400)
  }
})

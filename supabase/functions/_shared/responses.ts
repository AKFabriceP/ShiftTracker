// JSON responses with CORS headers. Errors carry only a code, translated by
// the front end (annex D of the plan): { code: 'INVALID_CREDENTIALS' }.
import { corsHeaders } from './cors.ts'

export function json(data: unknown, status = 200): Response {
  return new Response(JSON.stringify(data), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  })
}

// extra: values for the message, e.g. { minutes: 12 } for ACCOUNT_LOCKED
export function errorResponse(code: string, status: number, extra: Record<string, unknown> = {}): Response {
  return json({ code, ...extra }, status)
}

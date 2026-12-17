// CORS headers shared by the Edge Functions.
// ALLOWED_ORIGIN (Edge Function secret) = the front-end URL in production,
// e.g. https://shifttracker.pages.dev. Not set locally: any origin ('*').
// (Custom secrets cannot start with SUPABASE_, a prefix reserved by Supabase.)

export const corsHeaders: Record<string, string> = {
  'Access-Control-Allow-Origin': Deno.env.get('ALLOWED_ORIGIN') ?? '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
}

// answer to the browser's preflight request (OPTIONS)
export function preflight(): Response {
  return new Response('ok', { headers: corsHeaders })
}

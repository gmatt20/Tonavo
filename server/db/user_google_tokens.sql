-- Run once in the Supabase SQL editor for this project.
-- Stores each user's Google OAuth refresh token (from Supabase's Google
-- sign-in) so the server can act on their Calendar without them being
-- actively signed in. RLS is enabled with no policies, so only the
-- service_role key (used server-side) can read or write this table.

create table if not exists public.user_google_tokens (
  user_id uuid primary key references auth.users (id) on delete cascade,
  refresh_token text not null,
  updated_at timestamptz not null default now()
);

alter table public.user_google_tokens enable row level security;

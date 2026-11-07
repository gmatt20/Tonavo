-- Run once in the Supabase SQL editor for this project.
-- Stores each user's conversation journal — what they asked Tonavo and
-- what it did — so the Dashboard's history survives relaunches and can
-- eventually sync to other devices. transcript/summary/undo hold what was
-- actually said and what's on the calendar, so they're written as
-- ciphertext (see app/history/crypto.py) — this table is never meant to
-- hold that content in the clear. is_error/undo_direction are plain status
-- flags, not calendar content, so they're left queryable.
--
-- RLS is enabled with no policies, so only the service_role key (used
-- server-side) can read or write this table — same convention as
-- user_google_tokens.sql.

create table if not exists public.history_entries (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  transcript_encrypted text not null,
  summary_encrypted text not null,
  undo_encrypted text,
  is_error boolean not null default false,
  undo_direction text not null default 'undo' check (undo_direction in ('undo', 'redo')),
  -- Groups entries from the same widget session (AppState's WidgetConversation.id)
  -- so the Dashboard's Conversations page can show a back-and-forth thread
  -- instead of one row per command. Not a foreign key — it's a client-side
  -- UUID with no row of its own, just a shared tag. Null on anything
  -- persisted before this column existed; those render as their own
  -- single-turn thread rather than being lumped together.
  conversation_id uuid
);

-- Idempotent for a table created before this column existed.
alter table public.history_entries add column if not exists conversation_id uuid;

create index if not exists history_entries_user_id_created_at_idx
  on public.history_entries (user_id, created_at desc);

alter table public.history_entries enable row level security;

-- Contact form leads. The Firebase submit function writes with the service role.
-- RLS is on and there are no policies, so the anon and authenticated roles cannot
-- read or write this table. The service role bypasses RLS.

create table public.contact_submissions (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  name text not null,
  email text not null,
  company text,
  service text,
  message text not null,
  phone text,
  hear_about_us text,
  form_type text not null default 'contact',
  sender_ip text,
  email_status text not null default 'pending' check (email_status in ('pending', 'sent', 'failed')),
  email_error text,
  email_sent_at timestamptz
);

create index contact_submissions_email_status_created_at_idx
  on public.contact_submissions (email_status, created_at desc);

alter table public.contact_submissions enable row level security;

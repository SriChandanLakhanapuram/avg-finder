-- Run this once in Supabase Dashboard → SQL Editor.
create table if not exists public.submissions (
  user_id uuid primary key references auth.users(id) on delete cascade,
  semester text not null,
  data jsonb not null check (jsonb_typeof(data) = 'array'),
  created_at timestamptz not null default now()
);

alter table public.submissions enable row level security;
revoke all on public.submissions from anon, authenticated;
grant select on public.submissions to authenticated;
drop policy if exists "students can check their own submission" on public.submissions;
create policy "students can check their own submission"
  on public.submissions for select to authenticated
  using (user_id = auth.uid());

create or replace function public.submit_marks_once(p_semester text, p_rows jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_email text := lower(coalesce(auth.jwt() ->> 'email', ''));
begin
  if auth.uid() is null or v_email !~ '^[a-z]+\.[a-z]+2025@vitstudent\.ac\.in$' then
    raise exception 'Use the required VIT student email format.' using errcode = '42501';
  end if;
  if p_semester <> 'Not included in pasted data' and p_semester !~* '^(Spring|Summer|Fall|Winter) Semester [0-9]{4}[-–][0-9]{2,4}$' then
    raise exception 'Semester could not be verified from the pasted marks.';
  end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 or jsonb_array_length(p_rows) > 100 then
    raise exception 'Submission must contain between 1 and 100 courses.';
  end if;
  if exists (
    select 1 from jsonb_array_elements(p_rows) as parsed(item)
    where coalesce(item ->> 'classnbr', '') !~* '^VL[0-9]{10,}$'
       or coalesce(item ->> 'course_code', '') !~* '^[A-Z]{2,}[A-Z0-9]*[0-9]{2,}$'
       or coalesce(item ->> 'title', '') = ''
       or coalesce(item ->> 'total', '') !~ '^[0-9]+(\.[0-9]+)?$'
       or (item ->> 'total')::numeric < 0
       or (item ->> 'total')::numeric > 100
  ) then
    raise exception 'Some course or mark fields are missing or invalid.';
  end if;
  insert into public.submissions(user_id, semester, data)
  values (auth.uid(), p_semester, p_rows);
  -- user_id is the primary key: a second submission for this account is rejected.
exception when unique_violation then
  raise exception 'This account has already submitted.' using errcode = '23505';
end;
$$;

create or replace function public.class_mark_stats()
returns table (
  semester text,
  classnbr text,
  course_code text,
  title text,
  student_count bigint,
  average numeric,
  stddev numeric
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_email text := lower(coalesce(auth.jwt() ->> 'email', ''));
begin
  if auth.uid() is null or v_email !~ '^[a-z]+\.[a-z]+2025@vitstudent\.ac\.in$' then
    raise exception 'Use the required VIT student email format.' using errcode = '42501';
  end if;
  return query
    select s.semester,
           item ->> 'classnbr',
           item ->> 'course_code',
           item ->> 'title',
           count(*)::bigint,
           avg((item ->> 'total')::numeric),
           stddev_samp((item ->> 'total')::numeric)
    from public.submissions s
    cross join lateral jsonb_array_elements(s.data) as parsed(item)
    group by s.semester, item ->> 'classnbr', item ->> 'course_code', item ->> 'title'
    order by s.semester, item ->> 'classnbr', item ->> 'course_code';
end;
$$;

create or replace function public.class_mark_submission_count()
returns bigint
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_email text := lower(coalesce(auth.jwt() ->> 'email', ''));
  v_count bigint;
begin
  if auth.uid() is null or v_email !~ '^[a-z]+\.[a-z]+2025@vitstudent\.ac\.in$' then
    raise exception 'Use the required VIT student email format.' using errcode = '42501';
  end if;
  select count(*) into v_count from public.submissions;
  return v_count;
end;
$$;

revoke all on function public.submit_marks_once(text, jsonb) from public, anon;
revoke all on function public.class_mark_stats() from public, anon;
revoke all on function public.class_mark_submission_count() from public, anon;
grant execute on function public.submit_marks_once(text, jsonb) to authenticated;
grant execute on function public.class_mark_stats() to authenticated;
grant execute on function public.class_mark_submission_count() to authenticated;

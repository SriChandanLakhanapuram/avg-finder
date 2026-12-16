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

create or replace function public.is_vit_google_user()
returns boolean
language sql
stable
set search_path = ''
as $$
  select lower(coalesce(auth.jwt() ->> 'email', '')) ~ '^[a-z]+\.[a-z]+2025@vitstudent\.ac\.in$'
     and coalesce(auth.jwt() -> 'app_metadata' -> 'providers', '[]'::jsonb) ? 'google'
     and exists (
       select 1
       from jsonb_array_elements(coalesce(auth.jwt() -> 'amr', '[]'::jsonb)) as methods(item)
       where methods.item ->> 'method' = 'oauth'
          or methods.item ->> 'method' like 'oauth_provider/%'
     );
$$;

drop policy if exists "students can check their own submission" on public.submissions;
create policy "students can check their own submission"
  on public.submissions for select to authenticated
  using (user_id = auth.uid() and public.is_vit_google_user());

create or replace function public.submit_marks_once(p_semester text, p_rows jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null or not public.is_vit_google_user() then
    raise exception 'Sign in with an eligible VIT student Google account.' using errcode = '42501';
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
       or coalesce(item ->> 'course_type', '') not in ('', 'Soft Skill', 'Embedded Theory', 'Embedded Lab', 'Theory Only', 'Lab Only', 'Project')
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
begin
  if auth.uid() is null or not public.is_vit_google_user() then
    raise exception 'Sign in with an eligible VIT student Google account.' using errcode = '42501';
  end if;
  return query
    with entries as (
      select s.user_id, s.semester,
             item ->> 'classnbr' as classnbr,
             item ->> 'course_code' as course_code,
             item ->> 'title' as title,
             coalesce(item ->> 'course_type', '') as course_type,
             (item ->> 'total')::numeric as total
      from public.submissions s
      cross join lateral jsonb_array_elements(s.data) as parsed(item)
    ), per_student as (
      select e.user_id, e.semester, e.course_code, e.title,
             max(e.classnbr) filter (where e.course_type = 'Embedded Lab') as lab_class,
             max(e.total) filter (where e.course_type = 'Embedded Lab') as lab_total,
             max(e.classnbr) filter (where e.course_type = 'Embedded Theory') as theory_class,
             max(e.total) filter (where e.course_type = 'Embedded Theory') as theory_total,
             max(e.classnbr) filter (where e.course_type not in ('Embedded Lab', 'Embedded Theory')) as regular_class,
             max(e.total) filter (where e.course_type not in ('Embedded Lab', 'Embedded Theory')) as regular_total
      from entries e
      group by e.user_id, e.semester, e.course_code, e.title
    ), scores as (
      select ps.semester,
             case when ps.lab_total is not null and ps.theory_total is not null
                  then ps.lab_class || ' + ' || ps.theory_class
                  when ps.lab_total is not null then ps.lab_class || ' (Embedded Lab only)'
                  when ps.theory_total is not null then ps.theory_class || ' (Embedded Theory only)'
                  else ps.regular_class end as classnbr,
             ps.course_code,
             case when ps.lab_total is not null and ps.theory_total is not null
                  then ps.title || ' (Embedded)'
                  else ps.title end as title,
             case when ps.lab_total is not null and ps.theory_total is not null
                  then (ps.lab_total + 3 * ps.theory_total) / 4
                  else coalesce(ps.lab_total, ps.theory_total, ps.regular_total) end as total,
             (ps.lab_total is not null or ps.theory_total is not null) as is_embedded,
             (ps.lab_total is not null and ps.theory_total is not null) as has_both_embedded_parts
      from per_student ps
    )
    select scores.semester, scores.classnbr, scores.course_code, scores.title,
           count(*)::bigint, avg(scores.total), stddev_samp(scores.total)
    from scores
    where scores.total is not null
      and (not scores.is_embedded or scores.has_both_embedded_parts)
    group by scores.semester, scores.classnbr, scores.course_code, scores.title
    order by scores.semester, scores.classnbr, scores.course_code;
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
  v_count bigint;
begin
  if auth.uid() is null or not public.is_vit_google_user() then
    raise exception 'Sign in with an eligible VIT student Google account.' using errcode = '42501';
  end if;
  select count(*) into v_count from public.submissions;
  return v_count;
end;
$$;

revoke all on function public.submit_marks_once(text, jsonb) from public, anon;
revoke all on function public.class_mark_stats() from public, anon;
revoke all on function public.class_mark_submission_count() from public, anon;
revoke all on function public.is_vit_google_user() from public, anon;
grant execute on function public.is_vit_google_user() to authenticated;
grant execute on function public.submit_marks_once(text, jsonb) to authenticated;
grant execute on function public.class_mark_stats() to authenticated;
grant execute on function public.class_mark_submission_count() to authenticated;

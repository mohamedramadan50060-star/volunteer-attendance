-- شغّل الملف ده كله في Supabase > SQL Editor
create table roster(
  national_id text primary key,
  name text not null,
  year text,
  faculty text,
  whatsapp text,
  committee text check (committee in ('OC','HR','Media'))
);

create table profiles(
  id uuid primary key references auth.users on delete cascade,
  national_id text unique not null references roster(national_id),
  name text,
  year text,
  faculty text,
  whatsapp text,
  committee text check (committee in ('OC','HR','Media')),
  role text not null default 'member' check (role in ('member','head','high_board')),
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  created_at timestamptz default now()
);

create table registration_requests(
  id uuid primary key references auth.users on delete cascade,
  national_id text unique not null,
  email text,
  name text not null,
  year text,
  faculty text,
  whatsapp text,
  committee text check (committee in ('OC','HR','Media')),
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  reviewed_by uuid references profiles(id) on delete set null,
  reviewed_at timestamptz,
  created_at timestamptz default now()
);

create table events(
  id uuid primary key default gen_random_uuid(),
  name text not null,
  place text,
  start_date date not null,
  end_date date not null,
  late_time time,
  created_by uuid references profiles(id) on delete set null,
  created_at timestamptz default now()
);

create table event_days(
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references events on delete cascade,
  day date not null,
  unique(event_id, day)
);

create table qr_tokens(
  token text primary key,
  day_id uuid not null references event_days on delete cascade,
  expires_at timestamptz not null
);

create table attendance(
  day_id uuid references event_days on delete cascade,
  member_id uuid references profiles on delete cascade,
  scanned_at timestamptz default now(),
  status text not null check (status in ('present','late')),
  primary key(day_id, member_id)
);

create table excused(
  day_id uuid references event_days on delete cascade,
  member_id uuid references profiles on delete cascade,
  reason text not null,
  by uuid references profiles(id) on delete set null,
  primary key(day_id, member_id)
);

-- إضافة بيانات High Board الأساسية في جدول الأعضاء
insert into roster(national_id, name, year, faculty, whatsapp, committee)
values ('30105010201693', 'محمد رمضان عطية', 'الرابعة', 'الزراعة', null, null)
on conflict (national_id) do update
set name = excluded.name, year = excluded.year, faculty = excluded.faculty;

create function my_role() returns text
language sql stable security definer set search_path=public as
$$ select role from profiles where id = (select auth.uid()) and status = 'approved' $$;

create function my_committee() returns text
language sql stable security definer set search_path=public as
$$ select committee from profiles where id = (select auth.uid()) and status = 'approved' $$;

create function is_bootstrap_hb() returns boolean
language sql stable security definer set search_path=public as
$$ select exists (
  select 1 from auth.users
  where id = (select auth.uid())
    and lower(email) = 'mohamed.ramadan50060@gmail.com'
) $$;

alter table roster enable row level security;
alter table profiles enable row level security;
alter table registration_requests enable row level security;
alter table events enable row level security;
alter table event_days enable row level security;
alter table qr_tokens enable row level security;
alter table attendance enable row level security;
alter table excused enable row level security;

create policy r_hb on roster for all to authenticated
  using (my_role() = 'high_board') with check (my_role() = 'high_board');

create policy p_self_sel on profiles for select to authenticated
  using (id = (select auth.uid()));
create policy p_self_upd on profiles for update to authenticated
  using (id = (select auth.uid())) with check (id = (select auth.uid()));
create policy p_staff_sel on profiles for select to authenticated
  using (my_role() = 'high_board' or (my_role() = 'head' and committee = my_committee()));
create policy p_hb on profiles for all to authenticated
  using (my_role() = 'high_board') with check (my_role() = 'high_board');

create policy rr_self_sel on registration_requests for select to authenticated
  using (id = (select auth.uid()));
create policy rr_hb on registration_requests for all to authenticated
  using (my_role() = 'high_board') with check (my_role() = 'high_board');

create policy e_sel on events for select to authenticated
  using (my_role() is not null);
create policy e_hb on events for all to authenticated
  using (my_role() = 'high_board') with check (my_role() = 'high_board');

create policy d_sel on event_days for select to authenticated
  using (my_role() is not null);
create policy d_hb on event_days for all to authenticated
  using (my_role() = 'high_board') with check (my_role() = 'high_board');

create policy a_sel on attendance for select to authenticated
  using (
    member_id = (select auth.uid())
    or my_role() = 'high_board'
    or (my_role() = 'head' and exists (
      select 1 from profiles p where p.id = attendance.member_id and p.committee = my_committee()
    ))
  );
create policy a_hb on attendance for all to authenticated
  using (my_role() = 'high_board') with check (my_role() = 'high_board');

create policy x_sel on excused for select to authenticated
  using (
    member_id = (select auth.uid())
    or my_role() = 'high_board'
    or (my_role() = 'head' and exists (
      select 1 from profiles p where p.id = excused.member_id and p.committee = my_committee()
    ))
  );
create policy x_hb on excused for all to authenticated
  using (my_role() = 'high_board') with check (my_role() = 'high_board');

-- العضو يعدل بياناته بس، مش الدور ولا الحالة ولا الرقم القومي
create function guard_profile() returns trigger
language plpgsql security definer set search_path=public as $$
begin
  if auth.uid() is not null and coalesce(my_role(), '') <> 'high_board'
     and (new.role <> old.role or new.status <> old.status or new.national_id <> old.national_id or new.id <> old.id) then
    raise exception 'غير مسموح';
  end if;
  return new;
end $$;
create trigger t_guard before update on profiles for each row execute function guard_profile();

create function register_profile(p_nid text) returns text
language plpgsql security definer set search_path=public as $$
declare
  r roster;
  v_hb boolean;
begin
  if auth.uid() is null then raise exception 'يجب تسجيل الدخول أولاً'; end if;
  if exists (select 1 from profiles where id = auth.uid()) then
    return 'registered';
  end if;
  select * into r from roster where national_id = p_nid;
  if not found then
    return 'not_in_roster';
  end if;
  v_hb := is_bootstrap_hb();
  insert into profiles(id, national_id, name, year, faculty, whatsapp, committee, role, status)
  values(
    auth.uid(),
    r.national_id,
    r.name,
    r.year,
    r.faculty,
    r.whatsapp,
    r.committee,
    case when v_hb then 'high_board' else 'member' end,
    case when v_hb then 'approved' else 'pending' end
  );
  delete from registration_requests where id = auth.uid();
  return 'registered';
exception when unique_violation then
  raise exception 'هذا الرقم القومي أو الحساب مسجل بالفعل';
end $$;

create function submit_registration_request(
  p_nid text,
  p_name text,
  p_year text,
  p_faculty text,
  p_whatsapp text,
  p_committee text
) returns text
language plpgsql security definer set search_path=public as $$
declare
  v_email text;
begin
  if auth.uid() is null then raise exception 'يجب تسجيل الدخول أولاً'; end if;
  if p_nid !~ '^\d{14}$' then raise exception 'الرقم القومي لازم 14 رقم'; end if;
  if length(trim(coalesce(p_name, ''))) < 2 then raise exception 'اكتب الاسم بالكامل'; end if;
  if p_committee not in ('OC', 'HR', 'Media') then raise exception 'اختر اللجنة'; end if;
  if exists (select 1 from profiles where national_id = p_nid or id = auth.uid()) then
    raise exception 'هذا الرقم القومي أو الحساب مسجل بالفعل';
  end if;
  if exists (select 1 from roster where national_id = p_nid) then
    return register_profile(p_nid);
  end if;
  select email into v_email from auth.users where id = auth.uid();
  insert into registration_requests(id, national_id, email, name, year, faculty, whatsapp, committee, status, reviewed_by, reviewed_at)
  values(auth.uid(), p_nid, v_email, trim(p_name), trim(p_year), trim(p_faculty), trim(p_whatsapp), p_committee, 'pending', null, null)
  on conflict (id) do update
  set national_id = excluded.national_id,
      email = excluded.email,
      name = excluded.name,
      year = excluded.year,
      faculty = excluded.faculty,
      whatsapp = excluded.whatsapp,
      committee = excluded.committee,
      status = 'pending',
      reviewed_by = null,
      reviewed_at = null;
  return 'requested';
exception when unique_violation then
  raise exception 'يوجد طلب مسجل بهذا الرقم القومي بالفعل';
end $$;

create function review_registration_request(p_req_id uuid, p_approve boolean) returns void
language plpgsql security definer set search_path=public as $$
declare
  req registration_requests;
  v_is_hb boolean;
begin
  if coalesce(my_role(), '') <> 'high_board' then raise exception 'غير مسموح'; end if;
  select * into req from registration_requests where id = p_req_id and status = 'pending';
  if not found then raise exception 'الطلب غير موجود أو تمت مراجعته بالفعل'; end if;
  if p_approve then
    insert into roster(national_id, name, year, faculty, whatsapp, committee)
    values(req.national_id, req.name, req.year, req.faculty, req.whatsapp, req.committee)
    on conflict (national_id) do update
    set name = excluded.name,
        year = excluded.year,
        faculty = excluded.faculty,
        whatsapp = excluded.whatsapp,
        committee = excluded.committee;

    select exists (
      select 1 from auth.users where id = req.id and lower(email) = 'mohamed.ramadan50060@gmail.com'
    ) into v_is_hb;

    insert into profiles(id, national_id, name, year, faculty, whatsapp, committee, role, status)
    values(
      req.id,
      req.national_id,
      req.name,
      req.year,
      req.faculty,
      req.whatsapp,
      req.committee,
      case when v_is_hb then 'high_board' else 'member' end,
      'approved'
    )
    on conflict (id) do update
    set national_id = excluded.national_id,
        name = excluded.name,
        year = excluded.year,
        faculty = excluded.faculty,
        whatsapp = excluded.whatsapp,
        committee = excluded.committee,
        status = 'approved';

    update registration_requests
    set status = 'approved', reviewed_by = auth.uid(), reviewed_at = now()
    where id = p_req_id;
  else
    update registration_requests
    set status = 'rejected', reviewed_by = auth.uid(), reviewed_at = now()
    where id = p_req_id;
  end if;
end $$;

create function create_event(p_name text, p_place text, p_start date, p_end date, p_late time) returns uuid
language plpgsql security definer set search_path=public as $$
declare e uuid;
begin
  if coalesce(my_role(), '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  if p_end < p_start or p_end - p_start > 60 then raise exception 'تواريخ غير صحيحة'; end if;
  insert into events(name, place, start_date, end_date, late_time, created_by)
  values(p_name, p_place, p_start, p_end, p_late, auth.uid()) returning id into e;
  insert into event_days(event_id, day)
  select e, g::date from generate_series(p_start::timestamp, p_end::timestamp, '1 day') g;
  return e;
end $$;

create function new_qr(p_day uuid) returns text
language plpgsql security definer set search_path=public as $$
declare t text;
begin
  if coalesce(my_role(), '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  delete from qr_tokens where expires_at < now();
  t := replace(gen_random_uuid()::text, '-', '');
  insert into qr_tokens values(t, p_day, now() + interval '100 seconds');
  return t;
end $$;

create function scan(p_token text) returns text
language plpgsql security definer set search_path=public as $$
declare q qr_tokens; d date; l time; st text; cairo timestamp := now() at time zone 'Africa/Cairo';
begin
  if my_role() is null then raise exception 'حسابك لم يتم اعتماده بعد'; end if;
  select * into q from qr_tokens where token = p_token and expires_at > now();
  if not found then raise exception 'الكود غير صالح أو انتهت صلاحيته'; end if;
  select ed.day, e.late_time into d, l from event_days ed join events e on e.id = ed.event_id where ed.id = q.day_id;
  if d <> cairo::date then raise exception 'هذا الكود ليس لليوم الحالي'; end if;
  st := case when l is not null and cairo::time > l then 'late' else 'present' end;
  insert into attendance(day_id, member_id, status) values(q.day_id, auth.uid(), st);
  return st;
exception when unique_violation then
  raise exception 'تم تسجيل حضورك مسبقًا';
end $$;

create function my_history() returns table(event_name text, place text, day date, status text, scanned_at timestamptz)
language sql stable security definer set search_path=public as $$
  select e.name, e.place, d.day,
    case when a.status is not null then a.status
         when x.member_id is not null then 'excused'
         when d.day < (now() at time zone 'Africa/Cairo')::date then 'absent'
         else 'open' end,
    a.scanned_at
  from event_days d
  join events e on e.id = d.event_id
  left join attendance a on a.day_id = d.id and a.member_id = (select auth.uid())
  left join excused x on x.day_id = d.id and x.member_id = (select auth.uid())
  where d.day <= (now() at time zone 'Africa/Cairo')::date and my_role() is not null
  order by d.day desc, a.scanned_at desc
$$;

create function day_report(p_day uuid) returns table(
  member_id uuid,
  national_id text,
  name text,
  year text,
  faculty text,
  whatsapp text,
  committee text,
  status text,
  scanned_at timestamptz,
  reason text
)
language plpgsql stable security definer set search_path=public as $$
#variable_conflict use_column
declare
  v_role text := my_role();
  v_comm text := case when my_role() = 'head' then my_committee() else null end;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  return query
  select p.id, r.national_id, coalesce(p.name, r.name), coalesce(p.year, r.year), coalesce(p.faculty, r.faculty),
    coalesce(p.whatsapp, r.whatsapp), coalesce(p.committee, r.committee),
    case when a.status is not null then a.status when x.member_id is not null then 'excused' else 'absent' end,
    a.scanned_at, x.reason
  from roster r
  left join profiles p on p.national_id = r.national_id
  left join attendance a on a.day_id = p_day and a.member_id = p.id
  left join excused x on x.day_id = p_day and x.member_id = p.id
  where (v_role = 'high_board' or coalesce(p.committee, r.committee) = v_comm)
  order by 7, 3;
end $$;

create function set_excused(p_day uuid, p_member uuid, p_reason text) returns void
language plpgsql security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_target_comm text;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  if v_role = 'head' then
    select committee into v_target_comm from profiles where id = p_member;
    if v_target_comm is distinct from my_committee() then
      raise exception 'غير مسموح بتسجيل عذر للجنة أخرى';
    end if;
  end if;
  insert into excused values(p_day, p_member, p_reason, auth.uid())
  on conflict (day_id, member_id) do update set reason = excluded.reason, by = excluded.by;
end $$;

create function team_dashboard() returns jsonb
language plpgsql stable security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_comm text := case when my_role() = 'head' then my_committee() else null end;
  v_today date := (now() at time zone 'Africa/Cairo')::date;
  v_result jsonb;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;

  with scoped_members as (
    select
      r.national_id,
      p.id as profile_id,
      coalesce(p.name, r.name) as name,
      coalesce(p.year, r.year) as year,
      coalesce(p.faculty, r.faculty) as faculty,
      coalesce(p.whatsapp, r.whatsapp) as whatsapp,
      coalesce(p.committee, r.committee, 'بدون لجنة') as committee,
      coalesce(p.role, 'member') as role,
      case when p.id is null then 'unregistered' else p.status end as account_status
    from roster r
    left join profiles p on p.national_id = r.national_id
    where v_role = 'high_board' or coalesce(p.committee, r.committee) = v_comm
  ),
  active_days as (
    select ed.id as day_id, ed.event_id, ed.day, e.name as event_name, e.place, e.start_date, e.end_date
    from event_days ed
    join events e on e.id = ed.event_id
    where ed.day <= v_today
  ),
  grid as (
    select
      m.national_id,
      m.profile_id,
      m.name,
      m.committee,
      m.faculty,
      m.year,
      m.account_status,
      d.day_id,
      d.event_id,
      d.event_name,
      d.day,
      case
        when a.status is not null then a.status
        when x.member_id is not null then 'excused'
        when d.day < v_today then 'absent'
        else 'open'
      end as st
    from scoped_members m
    cross join active_days d
    left join attendance a on a.day_id = d.day_id and a.member_id = m.profile_id
    left join excused x on x.day_id = d.day_id and x.member_id = m.profile_id
  ),
  summary_agg as (
    select
      (select count(*) from scoped_members) as total_roster,
      (select count(*) from scoped_members where account_status = 'approved') as approved_accounts,
      (select count(*) from scoped_members where account_status = 'pending') as pending_accounts,
      (select count(*) from scoped_members where account_status = 'unregistered') as unregistered_members,
      (select count(*) from registration_requests where status = 'pending' and (v_role = 'high_board' or committee = v_comm)) as pending_requests,
      (select count(*) from events) as total_events,
      (select count(*) from active_days) as total_days,
      count(*) filter (where st = 'present') as total_present,
      count(*) filter (where st = 'late') as total_late,
      count(*) filter (where st = 'excused') as total_excused,
      count(*) filter (where st = 'absent') as total_absent,
      count(*) filter (where st in ('present','late','excused','absent')) as total_closed
    from grid
  ),
  comm_agg as (
    select
      m.committee,
      count(distinct m.national_id) as members,
      count(distinct m.national_id) filter (where m.account_status = 'approved') as approved,
      count(*) filter (where g.st = 'present') as present,
      count(*) filter (where g.st = 'late') as late,
      count(*) filter (where g.st = 'excused') as excused,
      count(*) filter (where g.st = 'absent') as absent,
      case
        when count(*) filter (where g.st in ('present','late','excused','absent')) = 0 then 0
        else round(
          100.0 * count(*) filter (where g.st in ('present','late'))
          / count(*) filter (where g.st in ('present','late','excused','absent'))
        )::int
      end as rate
    from scoped_members m
    left join grid g on g.national_id = m.national_id
    group by m.committee
    order by m.committee
  ),
  event_agg as (
    select
      e.id,
      e.name,
      e.place,
      e.start_date,
      e.end_date,
      count(distinct ad.day_id) as active_days,
      count(*) filter (where g.st = 'present') as present,
      count(*) filter (where g.st = 'late') as late,
      count(*) filter (where g.st = 'excused') as excused,
      count(*) filter (where g.st = 'absent') as absent,
      case
        when count(*) filter (where g.st in ('present','late','excused','absent')) = 0 then 0
        else round(
          100.0 * count(*) filter (where g.st in ('present','late'))
          / count(*) filter (where g.st in ('present','late','excused','absent'))
        )::int
      end as rate
    from events e
    join active_days ad on ad.event_id = e.id
    left join grid g on g.day_id = ad.day_id
    group by e.id, e.name, e.place, e.start_date, e.end_date
    order by e.start_date desc
  ),
  member_agg as (
    select
      m.national_id,
      m.name,
      m.committee,
      m.faculty,
      m.year,
      m.account_status,
      count(*) filter (where g.st = 'present') as present,
      count(*) filter (where g.st = 'late') as late,
      count(*) filter (where g.st = 'excused') as excused,
      count(*) filter (where g.st = 'absent') as absent,
      case
        when count(*) filter (where g.st in ('present','late','excused','absent')) = 0 then 0
        else round(
          100.0 * count(*) filter (where g.st in ('present','late'))
          / count(*) filter (where g.st in ('present','late','excused','absent'))
        )::int
      end as rate
    from scoped_members m
    left join grid g on g.national_id = m.national_id
    group by m.national_id, m.name, m.committee, m.faculty, m.year, m.account_status
    order by rate desc, present desc, m.name asc
  )
  select jsonb_build_object(
    'scope', coalesce(v_comm, 'ALL'),
    'summary', (select to_jsonb(s) from summary_agg s),
    'committees', coalesce((select jsonb_agg(to_jsonb(c)) from comm_agg c), '[]'::jsonb),
    'events', coalesce((select jsonb_agg(to_jsonb(ev)) from event_agg ev), '[]'::jsonb),
    'members', coalesce((select jsonb_agg(to_jsonb(mb)) from member_agg mb), '[]'::jsonb)
  ) into v_result;

  return v_result;
end $$;

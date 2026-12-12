-- شغّل الملف ده في Supabase > SQL Editor لترقية قاعدة البيانات إلى v4 بدون مسح أي بيانات
alter table events add column if not exists start_time time;
alter table events add column if not exists end_time time;
alter table events add column if not exists grace_minutes int not null default 15;
alter table events drop constraint if exists events_grace_minutes_check;
alter table events add constraint events_grace_minutes_check check (grace_minutes in (0, 15, 30));
alter table events add column if not exists certificate_enabled boolean not null default false;

alter table event_days add column if not exists certificate_enabled boolean not null default false;

alter table attendance add column if not exists late_reason text;

create table if not exists late_requests(
  day_id uuid references event_days on delete cascade,
  member_id uuid references profiles on delete cascade,
  reason text not null,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  reviewed_by uuid references profiles(id) on delete set null,
  reviewed_at timestamptz,
  created_at timestamptz default now(),
  primary key(day_id, member_id)
);

create index if not exists idx_late_requests_member_id on late_requests(member_id);
create index if not exists idx_late_requests_reviewed_by on late_requests(reviewed_by);

alter table late_requests enable row level security;

drop policy if exists lr_sel on late_requests;
drop policy if exists lr_del on late_requests;
create policy lr_sel on late_requests for select to authenticated
  using (
    member_id = (select auth.uid())
    or my_role() = 'high_board'
    or (my_role() = 'head' and exists (select 1 from profiles p where p.id = late_requests.member_id and p.committee = my_committee()))
  );
create policy lr_del on late_requests for delete to authenticated using (my_role() = 'high_board');

drop function if exists create_event(text, text, date, date, time, text, boolean);
create or replace function create_event(
  p_name text,
  p_place text,
  p_start date,
  p_end date,
  p_start_time time default null,
  p_end_time time default null,
  p_grace int default 15,
  p_target text default 'ALL',
  p_checkout boolean default false,
  p_cert boolean default false
) returns uuid
language plpgsql security definer set search_path=public as $$
declare
  e uuid;
  v_role text := my_role();
  v_target text := coalesce(p_target, 'ALL');
  v_grace int := coalesce(p_grace, 15);
  v_cert boolean := case when my_role() = 'high_board' then coalesce(p_cert, false) else false end;
  v_late time;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  if v_role = 'head' then v_target := coalesce(my_committee(), 'ALL'); end if;
  if v_target not in ('ALL', 'OC', 'HR', 'Media', 'BOARD') then raise exception 'تحديد الفئة المستهدفة غير صحيح'; end if;
  if v_grace not in (0, 15, 30) then raise exception 'وقت السماح لازم يكون 0 أو 15 أو 30 دقيقة'; end if;
  if p_end < p_start or p_end - p_start > 60 then raise exception 'تواريخ غير صحيحة'; end if;
  if p_start_time is not null and p_end_time is not null and p_end_time <= p_start_time then
    raise exception 'وقت نهاية الفاعلية لازم يكون بعد وقت البداية';
  end if;

  v_late := case when p_start_time is not null then (p_start_time + make_interval(mins => v_grace))::time else null end;

  insert into events(name, place, start_date, end_date, start_time, end_time, grace_minutes, late_time, target_scope, track_checkout, certificate_enabled, created_by)
  values(p_name, p_place, p_start, p_end, p_start_time, p_end_time, v_grace, v_late, v_target, coalesce(p_checkout, false), v_cert, auth.uid())
  returning id into e;

  insert into event_days(event_id, day, certificate_enabled)
  select e, g::date, v_cert from generate_series(p_start::timestamp, p_end::timestamp, '1 day') g;
  return e;
end $$;

create or replace function toggle_day_certificate(p_day uuid, p_enabled boolean) returns void
language plpgsql security definer set search_path=public as $$
begin
  if coalesce(my_role(), '') <> 'high_board' then raise exception 'غير مسموح — للـ High Board فقط'; end if;
  update event_days set certificate_enabled = coalesce(p_enabled, false) where id = p_day;
end $$;

drop function if exists scan(text, text);
create or replace function scan(p_token text, p_device_id text default null) returns text
language plpgsql security definer set search_path=public as $$
declare
  q qr_tokens;
  d date;
  v_start_time time;
  l time;
  v_grace int;
  v_scope text;
  st text;
  v_role text := my_role();
  v_comm text := my_committee();
  v_dev text := nullif(trim(coalesce(p_device_id, '')), '');
  v_late_reason text;
  cairo timestamp := now() at time zone 'Africa/Cairo';
  v_start_ts timestamp;
  v_late_ts timestamp;
  v_lock_ts timestamp;
begin
  if v_role is null then raise exception 'حسابك لم يتم اعتماده بعد'; end if;
  select * into q from qr_tokens where token = p_token and expires_at > now();
  if not found then raise exception 'الكود غير صالح أو انتهت صلاحيته'; end if;

  select ed.day, e.start_time, e.late_time, e.grace_minutes, e.target_scope
  into d, v_start_time, l, v_grace, v_scope
  from event_days ed join events e on e.id = ed.event_id where ed.id = q.day_id;

  if d <> cairo::date then raise exception 'هذا الكود ليس لليوم الحالي'; end if;
  if not member_in_event(v_role, v_comm, v_scope) then
    raise exception 'هذه الفاعلية غير مخصصة للجنتك أو فئتك';
  end if;

  if v_dev is not null and exists (
    select 1 from attendance where day_id = q.day_id and device_id = v_dev and member_id <> auth.uid()
  ) then
    raise exception 'تم استخدام هذا الجهاز لتسجيل حضور متطوع آخر اليوم';
  end if;

  if q.kind = 'out' then
    update attendance
    set checked_out_at = now()
    where day_id = q.day_id and member_id = auth.uid() and checked_out_at is null;
    if not found then
      if exists (select 1 from attendance where day_id = q.day_id and member_id = auth.uid()) then
        raise exception 'تم تسجيل انصرافك مسبقًا';
      else
        raise exception 'يجب تسجيل الحضور أولاً قبل مسح كود الانصراف';
      end if;
    end if;
    return 'checked_out';
  end if;

  if v_start_time is not null then
    v_start_ts := (d + v_start_time)::timestamp;
    v_late_ts := v_start_ts + make_interval(mins => coalesce(v_grace, 0));
    v_lock_ts := v_start_ts + interval '60 minutes';
    if cairo > v_lock_ts then
      select reason into v_late_reason
      from late_requests where day_id = q.day_id and member_id = auth.uid() and status = 'approved';
      if not found then
        raise exception 'LATE_LOCKED:%', q.day_id::text;
      end if;
      st := 'late';
    elsif cairo > v_late_ts then
      st := 'late';
    else
      st := 'present';
    end if;
  else
    st := case when l is not null and cairo::time > l then 'late' else 'present' end;
  end if;

  insert into attendance(day_id, member_id, status, device_id, late_reason)
  values(q.day_id, auth.uid(), st, v_dev, v_late_reason);
  return st;
exception when unique_violation then
  raise exception 'تم تسجيل حضورك مسبقًا';
end $$;

create or replace function submit_late_request(p_day uuid, p_reason text) returns void
language plpgsql security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_comm text := my_committee();
  v_scope text;
begin
  if v_role is null then raise exception 'حسابك غير مفعل'; end if;
  if length(trim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب التأخير بوضوح'; end if;
  select e.target_scope into v_scope from event_days ed join events e on e.id = ed.event_id where ed.id = p_day;
  if not found then raise exception 'اليوم غير موجود'; end if;
  if not member_in_event(v_role, v_comm, v_scope) then raise exception 'هذه الفاعلية غير مخصصة لك'; end if;
  if exists (select 1 from attendance where day_id = p_day and member_id = auth.uid()) then
    raise exception 'تم تسجيل حضورك لهذا اليوم بالفعل';
  end if;
  insert into late_requests(day_id, member_id, reason, status, reviewed_by, reviewed_at)
  values(p_day, auth.uid(), trim(p_reason), 'pending', null, null)
  on conflict (day_id, member_id) do update
  set reason = excluded.reason, status = 'pending', reviewed_by = null, reviewed_at = null;
end $$;

create or replace function review_late_request(p_day uuid, p_member uuid, p_approve boolean) returns void
language plpgsql security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_target_comm text;
  v_reason text;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  if v_role = 'head' then
    select committee into v_target_comm from profiles where id = p_member;
    if v_target_comm is distinct from my_committee() then
      raise exception 'غير مسموح بمراجعة طلبات لجنة أخرى';
    end if;
  end if;
  select reason into v_reason from late_requests where day_id = p_day and member_id = p_member and status = 'pending';
  if not found then raise exception 'الطلب غير موجود أو تمت مراجعته'; end if;
  if p_approve then
    update late_requests set status = 'approved', reviewed_by = auth.uid(), reviewed_at = now()
    where day_id = p_day and member_id = p_member;
    insert into attendance(day_id, member_id, status, late_reason)
    values(p_day, p_member, 'late', v_reason)
    on conflict (day_id, member_id) do update set status = 'late', late_reason = excluded.late_reason;
    delete from excused where day_id = p_day and member_id = p_member;
  else
    update late_requests set status = 'rejected', reviewed_by = auth.uid(), reviewed_at = now()
    where day_id = p_day and member_id = p_member;
  end if;
end $$;

drop function if exists my_upcoming();
create or replace function my_upcoming() returns table(
  day_id uuid,
  event_id uuid,
  event_name text,
  place text,
  day date,
  start_time time,
  end_time time,
  grace_minutes int,
  late_time time,
  target_scope text,
  track_checkout boolean,
  certificate_enabled boolean
)
language sql stable security definer set search_path=public as $$
  select
    d.id, e.id, e.name, e.place, d.day, e.start_time, e.end_time, e.grace_minutes,
    e.late_time, e.target_scope, e.track_checkout, d.certificate_enabled
  from event_days d
  join events e on e.id = d.event_id
  where d.day > (now() at time zone 'Africa/Cairo')::date
    and my_role() is not null
    and member_in_event(my_role(), my_committee(), e.target_scope)
  order by d.day asc, e.start_time asc nulls last, e.name asc
$$;

drop function if exists my_history();
create or replace function my_history() returns table(
  day_id uuid,
  event_id uuid,
  event_name text,
  place text,
  day date,
  start_time time,
  end_time time,
  grace_minutes int,
  late_time time,
  target_scope text,
  track_checkout boolean,
  certificate_enabled boolean,
  status text,
  scanned_at timestamptz,
  checked_out_at timestamptz,
  hours numeric,
  points int,
  excuse_status text,
  excuse_reason text,
  late_reason text,
  late_request_status text
)
language sql stable security definer set search_path=public as $$
  select
    d.id,
    e.id,
    e.name,
    e.place,
    d.day,
    e.start_time,
    e.end_time,
    e.grace_minutes,
    e.late_time,
    e.target_scope,
    e.track_checkout,
    d.certificate_enabled,
    case when a.status is not null then a.status
         when x.member_id is not null then 'excused'
         when d.day < (now() at time zone 'Africa/Cairo')::date then 'absent'
         when d.day = (now() at time zone 'Africa/Cairo')::date
              and e.end_time is not null
              and (now() at time zone 'Africa/Cairo')::time > e.end_time then 'absent'
         else 'open' end,
    a.scanned_at,
    a.checked_out_at,
    case when a.checked_out_at is not null and a.scanned_at is not null
         then round(extract(epoch from (a.checked_out_at - a.scanned_at)) / 3600.0, 2)
         else 0 end,
    calc_points(
      case when a.status = 'present' then 1 else 0 end,
      case when a.status = 'late' then 1 else 0 end,
      case when a.status is null and x.member_id is null
           and (d.day < (now() at time zone 'Africa/Cairo')::date
                or (d.day = (now() at time zone 'Africa/Cairo')::date and e.end_time is not null and (now() at time zone 'Africa/Cairo')::time > e.end_time))
           then 1 else 0 end,
      case when a.checked_out_at is not null and a.scanned_at is not null
           then round(extract(epoch from (a.checked_out_at - a.scanned_at)) / 3600.0, 2)
           else 0 end
    ),
    xr.status,
    coalesce(x.reason, xr.reason),
    a.late_reason,
    lr.status
  from event_days d
  join events e on e.id = d.event_id
  left join attendance a on a.day_id = d.id and a.member_id = (select auth.uid())
  left join excused x on x.day_id = d.id and x.member_id = (select auth.uid())
  left join excuse_requests xr on xr.day_id = d.id and xr.member_id = (select auth.uid())
  left join late_requests lr on lr.day_id = d.id and lr.member_id = (select auth.uid())
  where d.day <= (now() at time zone 'Africa/Cairo')::date
    and my_role() is not null
    and member_in_event(my_role(), my_committee(), e.target_scope)
  order by d.day desc, a.scanned_at desc
$$;

drop function if exists day_report(uuid);
create or replace function day_report(p_day uuid) returns table(
  member_id uuid,
  national_id text,
  name text,
  year text,
  faculty text,
  whatsapp text,
  committee text,
  role text,
  status text,
  scanned_at timestamptz,
  checked_out_at timestamptz,
  hours numeric,
  reason text,
  excuse_request_status text,
  excuse_request_reason text,
  late_reason text,
  late_request_status text,
  late_request_reason text
)
language plpgsql stable security definer set search_path=public as $$
#variable_conflict use_column
declare
  v_role text := my_role();
  v_comm text := case when my_role() = 'head' then my_committee() else null end;
  v_scope text;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  select e.target_scope into v_scope from event_days ed join events e on e.id = ed.event_id where ed.id = p_day;
  return query
  select
    p.id,
    r.national_id,
    coalesce(p.name, r.name),
    coalesce(p.year, r.year),
    coalesce(p.faculty, r.faculty),
    coalesce(p.whatsapp, r.whatsapp),
    coalesce(p.committee, r.committee),
    coalesce(p.role, 'member'),
    case when a.status is not null then a.status when x.member_id is not null then 'excused' else 'absent' end,
    a.scanned_at,
    a.checked_out_at,
    case when a.checked_out_at is not null and a.scanned_at is not null
         then round(extract(epoch from (a.checked_out_at - a.scanned_at)) / 3600.0, 2)
         else 0 end,
    x.reason,
    xr.status,
    xr.reason,
    a.late_reason,
    lr.status,
    lr.reason
  from roster r
  left join profiles p on p.national_id = r.national_id
  left join attendance a on a.day_id = p_day and a.member_id = p.id
  left join excused x on x.day_id = p_day and x.member_id = p.id
  left join excuse_requests xr on xr.day_id = p_day and xr.member_id = p.id
  left join late_requests lr on lr.day_id = p_day and lr.member_id = p.id
  where (v_role = 'high_board' or coalesce(p.committee, r.committee) = v_comm)
    and member_in_event(coalesce(p.role, 'member'), coalesce(p.committee, r.committee), v_scope)
  order by 7 nulls last, 3;
end $$;

create or replace function event_report(p_event uuid) returns jsonb
language plpgsql stable security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_comm text := case when my_role() = 'head' then my_committee() else null end;
  v_today date := (now() at time zone 'Africa/Cairo')::date;
  v_ev jsonb;
  v_scope text;
  v_days jsonb;
  v_members jsonb;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;

  select to_jsonb(e), e.target_scope into v_ev, v_scope
  from events e where e.id = p_event;
  if v_ev is null then raise exception 'الفاعلية غير موجودة'; end if;
  if v_role = 'head' and v_scope not in ('ALL', coalesce(v_comm, '')) then
    raise exception 'غير مسموح بعرض كشف فاعلية لجنة أخرى';
  end if;

  select coalesce(jsonb_agg(jsonb_build_object('id', ed.id, 'day', ed.day, 'certificate_enabled', ed.certificate_enabled) order by ed.day), '[]'::jsonb)
  into v_days
  from event_days ed where ed.event_id = p_event;

  with scoped as (
    select
      r.national_id,
      p.id as profile_id,
      coalesce(p.name, r.name) as name,
      coalesce(p.year, r.year) as year,
      coalesce(p.faculty, r.faculty) as faculty,
      coalesce(p.whatsapp, r.whatsapp) as whatsapp,
      coalesce(p.committee, r.committee, case when p.role = 'high_board' then 'High Board' else 'بدون لجنة' end) as committee,
      coalesce(p.role, 'member') as role,
      case when p.id is null then 'unregistered' else p.status end as account_status
    from roster r
    left join profiles p on p.national_id = r.national_id
    where (v_role = 'high_board' or coalesce(p.committee, r.committee) = v_comm)
      and member_in_event(coalesce(p.role, 'member'), coalesce(p.committee, r.committee), v_scope)
  ),
  per_day as (
    select
      s.national_id, s.name, s.year, s.faculty, s.whatsapp, s.committee, s.account_status,
      ed.id as day_id, ed.day,
      case
        when a.status is not null then a.status
        when x.member_id is not null then 'excused'
        when ed.day < v_today then 'absent'
        when ed.day = v_today and e.end_time is not null and (now() at time zone 'Africa/Cairo')::time > e.end_time then 'absent'
        when ed.day = v_today then 'open'
        else 'upcoming'
      end as st,
      a.scanned_at,
      a.checked_out_at,
      case when a.checked_out_at is not null and a.scanned_at is not null
           then round(extract(epoch from (a.checked_out_at - a.scanned_at)) / 3600.0, 2)
           else 0 end as hrs,
      coalesce(x.reason, a.late_reason) as reason
    from scoped s
    cross join event_days ed
    join events e on e.id = ed.event_id
    left join attendance a on a.day_id = ed.id and a.member_id = s.profile_id
    left join excused x on x.day_id = ed.id and x.member_id = s.profile_id
    where ed.event_id = p_event
  ),
  agg as (
    select
      national_id, name, year, faculty, whatsapp, committee, account_status,
      count(*) filter (where st = 'present') as present,
      count(*) filter (where st = 'late') as late,
      count(*) filter (where st = 'excused') as excused,
      count(*) filter (where st = 'absent') as absent,
      coalesce(round(sum(hrs), 2), 0) as hours,
      calc_points(count(*) filter (where st = 'present'), count(*) filter (where st = 'late'), count(*) filter (where st = 'absent'), coalesce(sum(hrs), 0)) as points,
      case
        when count(*) filter (where st in ('present','late','excused','absent')) = 0 then 0
        else round(100.0 * count(*) filter (where st in ('present','late')) / count(*) filter (where st in ('present','late','excused','absent')))::int
      end as rate,
      jsonb_object_agg(
        day_id::text,
        jsonb_build_object('status', st, 'scanned_at', scanned_at, 'checked_out_at', checked_out_at, 'hours', hrs, 'reason', reason)
      ) as days_map
    from per_day
    group by national_id, name, year, faculty, whatsapp, committee, account_status
    order by committee, name
  )
  select coalesce(jsonb_agg(to_jsonb(a)), '[]'::jsonb) into v_members from agg a;

  return jsonb_build_object('event', v_ev, 'days', v_days, 'members', v_members);
end $$;

drop function if exists team_dashboard(date, date);
create or replace function team_dashboard(p_from date default null, p_to date default null) returns jsonb
language plpgsql stable security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_comm text := case when my_role() = 'head' then my_committee() else null end;
  v_today date := (now() at time zone 'Africa/Cairo')::date;
  v_from date := coalesce(p_from, date '2000-01-01');
  v_to date := least(coalesce(p_to, v_today), v_today);
  v_result jsonb;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;

  with scoped_members as (
    select
      r.national_id, p.id as profile_id,
      coalesce(p.name, r.name) as name,
      coalesce(p.year, r.year) as year,
      coalesce(p.faculty, r.faculty) as faculty,
      coalesce(p.whatsapp, r.whatsapp) as whatsapp,
      coalesce(p.committee, r.committee, case when p.role = 'high_board' then 'High Board' else 'بدون لجنة' end) as committee,
      coalesce(p.role, 'member') as role,
      case when p.id is null then 'unregistered' else p.status end as account_status
    from roster r
    left join profiles p on p.national_id = r.national_id
    where v_role = 'high_board' or coalesce(p.committee, r.committee) = v_comm
  ),
  active_days as (
    select ed.id as day_id, ed.event_id, ed.day, e.name as event_name, e.place, e.start_date, e.end_date, e.end_time, e.target_scope, e.track_checkout
    from event_days ed
    join events e on e.id = ed.event_id
    where ed.day between v_from and v_to
  ),
  grid as (
    select
      m.national_id, m.profile_id, m.name, m.committee, m.faculty, m.year, m.whatsapp, m.account_status,
      d.day_id, d.event_id, d.event_name, d.day,
      case
        when a.status is not null then a.status
        when x.member_id is not null then 'excused'
        when d.day < v_today then 'absent'
        when d.day = v_today and d.end_time is not null and (now() at time zone 'Africa/Cairo')::time > d.end_time then 'absent'
        else 'open'
      end as st,
      case when a.checked_out_at is not null and a.scanned_at is not null
           then round(extract(epoch from (a.checked_out_at - a.scanned_at)) / 3600.0, 2)
           else 0 end as hrs
    from scoped_members m
    join active_days d on member_in_event(m.role, m.committee, d.target_scope)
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
      (select count(*) from excuse_requests xr join profiles p on p.id = xr.member_id
       where xr.status = 'pending' and (v_role = 'high_board' or p.committee = v_comm)) as pending_excuses,
      (select count(*) from late_requests lr join profiles p on p.id = lr.member_id
       where lr.status = 'pending' and (v_role = 'high_board' or p.committee = v_comm)) as pending_late,
      (select count(distinct event_id) from active_days) as total_events,
      (select count(*) from active_days) as total_days,
      count(*) filter (where st = 'present') as total_present,
      count(*) filter (where st = 'late') as total_late,
      count(*) filter (where st = 'excused') as total_excused,
      count(*) filter (where st = 'absent') as total_absent,
      count(*) filter (where st in ('present','late','excused','absent')) as total_closed,
      coalesce(round(sum(hrs), 1), 0) as total_hours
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
      coalesce(round(sum(g.hrs), 1), 0) as hours,
      case
        when count(*) filter (where g.st in ('present','late','excused','absent')) = 0 then 0
        else round(100.0 * count(*) filter (where g.st in ('present','late')) / count(*) filter (where g.st in ('present','late','excused','absent')))::int
      end as rate
    from scoped_members m
    left join grid g on g.national_id = m.national_id
    group by m.committee
    order by m.committee
  ),
  event_agg as (
    select
      e.id, e.name, e.place, e.target_scope, e.track_checkout, e.start_date, e.end_date,
      count(distinct ad.day_id) as active_days,
      count(*) filter (where g.st = 'present') as present,
      count(*) filter (where g.st = 'late') as late,
      count(*) filter (where g.st = 'excused') as excused,
      count(*) filter (where g.st = 'absent') as absent,
      coalesce(round(sum(g.hrs), 1), 0) as hours,
      case
        when count(*) filter (where g.st in ('present','late','excused','absent')) = 0 then 0
        else round(100.0 * count(*) filter (where g.st in ('present','late')) / count(*) filter (where g.st in ('present','late','excused','absent')))::int
      end as rate
    from events e
    join active_days ad on ad.event_id = e.id
    left join grid g on g.day_id = ad.day_id
    where v_role = 'high_board' or e.target_scope in ('ALL', v_comm)
    group by e.id, e.name, e.place, e.target_scope, e.track_checkout, e.start_date, e.end_date
    order by e.start_date desc
  ),
  member_agg as (
    select
      m.national_id, m.name, m.committee, m.faculty, m.year, m.whatsapp, m.role, m.account_status,
      count(*) filter (where g.st = 'present') as present,
      count(*) filter (where g.st = 'late') as late,
      count(*) filter (where g.st = 'excused') as excused,
      count(*) filter (where g.st = 'absent') as absent,
      coalesce(round(sum(g.hrs), 1), 0) as hours,
      calc_points(count(*) filter (where g.st = 'present'), count(*) filter (where g.st = 'late'), count(*) filter (where g.st = 'absent'), coalesce(sum(g.hrs), 0)) as points,
      case
        when count(*) filter (where g.st in ('present','late','excused','absent')) = 0 then 0
        else round(100.0 * count(*) filter (where g.st in ('present','late')) / count(*) filter (where g.st in ('present','late','excused','absent')))::int
      end as rate
    from scoped_members m
    left join grid g on g.national_id = m.national_id
    group by m.national_id, m.name, m.committee, m.faculty, m.year, m.whatsapp, m.role, m.account_status
    order by points desc, rate desc, present desc, hours desc, m.name asc
  )
  select jsonb_build_object(
    'scope', coalesce(v_comm, 'ALL'),
    'from', v_from,
    'to', v_to,
    'summary', (select to_jsonb(s) from summary_agg s),
    'committees', coalesce((select jsonb_agg(to_jsonb(c)) from comm_agg c), '[]'::jsonb),
    'events', coalesce((select jsonb_agg(to_jsonb(ev)) from event_agg ev), '[]'::jsonb),
    'members', coalesce((select jsonb_agg(to_jsonb(mb)) from member_agg mb), '[]'::jsonb)
  ) into v_result;

  return v_result;
end $$;

revoke execute on function create_event(text, text, date, date, time, time, int, text, boolean, boolean) from public, anon;
revoke execute on function toggle_day_certificate(uuid, boolean) from public, anon;
revoke execute on function scan(text, text) from public, anon;
revoke execute on function submit_late_request(uuid, text) from public, anon;
revoke execute on function review_late_request(uuid, uuid, boolean) from public, anon;
revoke execute on function my_upcoming() from public, anon;
revoke execute on function my_history() from public, anon;
revoke execute on function day_report(uuid) from public, anon;
revoke execute on function event_report(uuid) from public, anon;
revoke execute on function team_dashboard(date, date) from public, anon;

grant execute on function create_event(text, text, date, date, time, time, int, text, boolean, boolean) to authenticated;
grant execute on function toggle_day_certificate(uuid, boolean) to authenticated;
grant execute on function scan(text, text) to authenticated;
grant execute on function submit_late_request(uuid, text) to authenticated;
grant execute on function review_late_request(uuid, uuid, boolean) to authenticated;
grant execute on function my_upcoming() to authenticated;
grant execute on function my_history() to authenticated;
grant execute on function day_report(uuid) to authenticated;
grant execute on function event_report(uuid) to authenticated;
grant execute on function team_dashboard(date, date) to authenticated;

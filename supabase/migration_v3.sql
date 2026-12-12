-- شغّل الملف ده في Supabase > SQL Editor لترقية قاعدة البيانات إلى v3 بدون مسح أي بيانات
create or replace function calc_points(p_present bigint, p_late bigint, p_absent bigint, p_hours numeric) returns int
language sql immutable as $$
  select greatest(0, (coalesce(p_present, 0) * 10 + coalesce(p_late, 0) * 5 - coalesce(p_absent, 0) * 5 + round(coalesce(p_hours, 0) * 3))::int)
$$;

create or replace function my_upcoming() returns table(
  day_id uuid,
  event_id uuid,
  event_name text,
  place text,
  day date,
  late_time time,
  target_scope text,
  track_checkout boolean
)
language sql stable security definer set search_path=public as $$
  select
    d.id,
    e.id,
    e.name,
    e.place,
    d.day,
    e.late_time,
    e.target_scope,
    e.track_checkout
  from event_days d
  join events e on e.id = d.event_id
  where d.day > (now() at time zone 'Africa/Cairo')::date
    and my_role() is not null
    and member_in_event(my_role(), my_committee(), e.target_scope)
  order by d.day asc, e.name asc
$$;

drop function if exists my_history();
create or replace function my_history() returns table(
  day_id uuid,
  event_id uuid,
  event_name text,
  place text,
  day date,
  target_scope text,
  track_checkout boolean,
  status text,
  scanned_at timestamptz,
  checked_out_at timestamptz,
  hours numeric,
  points int,
  excuse_status text,
  excuse_reason text
)
language sql stable security definer set search_path=public as $$
  select
    d.id,
    e.id,
    e.name,
    e.place,
    d.day,
    e.target_scope,
    e.track_checkout,
    case when a.status is not null then a.status
         when x.member_id is not null then 'excused'
         when d.day < (now() at time zone 'Africa/Cairo')::date then 'absent'
         else 'open' end,
    a.scanned_at,
    a.checked_out_at,
    case when a.checked_out_at is not null and a.scanned_at is not null
         then round(extract(epoch from (a.checked_out_at - a.scanned_at)) / 3600.0, 2)
         else 0 end,
    calc_points(
      case when a.status = 'present' then 1 else 0 end,
      case when a.status = 'late' then 1 else 0 end,
      case when a.status is null and x.member_id is null and d.day < (now() at time zone 'Africa/Cairo')::date then 1 else 0 end,
      case when a.checked_out_at is not null and a.scanned_at is not null
           then round(extract(epoch from (a.checked_out_at - a.scanned_at)) / 3600.0, 2)
           else 0 end
    ),
    xr.status,
    coalesce(x.reason, xr.reason)
  from event_days d
  join events e on e.id = d.event_id
  left join attendance a on a.day_id = d.id and a.member_id = (select auth.uid())
  left join excused x on x.day_id = d.id and x.member_id = (select auth.uid())
  left join excuse_requests xr on xr.day_id = d.id and xr.member_id = (select auth.uid())
  where d.day <= (now() at time zone 'Africa/Cairo')::date
    and my_role() is not null
    and member_in_event(my_role(), my_committee(), e.target_scope)
  order by d.day desc, a.scanned_at desc
$$;

create or replace function scan_member_card(p_day uuid, p_card_code text, p_kind text default 'in') returns jsonb
language plpgsql security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_my_comm text := my_committee();
  v_member_id uuid;
  v_m_name text;
  v_m_comm text;
  v_m_role text;
  v_m_status text;
  d date;
  l time;
  v_scope text;
  v_checkout boolean;
  st text;
  cairo timestamp := now() at time zone 'Africa/Cairo';
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  if p_kind not in ('in', 'out') then raise exception 'نوع التسجيل غير صحيح'; end if;

  begin
    v_member_id := replace(trim(coalesce(p_card_code, '')), 'VA:', '')::uuid;
  exception when others then
    raise exception 'كود الكارنيه غير صالح';
  end;

  select name, committee, role, status into v_m_name, v_m_comm, v_m_role, v_m_status
  from profiles where id = v_member_id;
  if not found then raise exception 'الكارنيه غير مسجل'; end if;
  if v_m_status <> 'approved' then raise exception 'حساب المتطوع غير مفعل بعد'; end if;
  if v_role = 'head' and v_m_comm is distinct from v_my_comm then
    raise exception 'هذا المتطوع (% ) يتبع لجنة أخرى', v_m_name;
  end if;

  select ed.day, e.late_time, e.target_scope, e.track_checkout into d, l, v_scope, v_checkout
  from event_days ed join events e on e.id = ed.event_id where ed.id = p_day;
  if not found then raise exception 'يوم الفاعلية غير موجود'; end if;
  if d <> cairo::date then raise exception 'المسح متاح ليوم الفاعلية الحالي فقط'; end if;
  if not member_in_event(v_m_role, v_m_comm, v_scope) then
    raise exception 'هذه الفاعلية غير مخصصة لفئة هذا المتطوع';
  end if;

  if p_kind = 'out' then
    if not v_checkout then raise exception 'تسجيل الانصراف غير مفعل لهذه الفاعلية'; end if;
    update attendance set checked_out_at = now()
    where day_id = p_day and member_id = v_member_id and checked_out_at is null;
    if not found then
      if exists (select 1 from attendance where day_id = p_day and member_id = v_member_id) then
        raise exception 'تم تسجيل انصراف % مسبقًا', v_m_name;
      else
        raise exception 'يجب تسجيل حضور % أولاً قبل الانصراف', v_m_name;
      end if;
    end if;
    return jsonb_build_object('action', 'checked_out', 'name', v_m_name);
  end if;

  st := case when l is not null and cairo::time > l then 'late' else 'present' end;
  insert into attendance(day_id, member_id, status) values(p_day, v_member_id, st);
  delete from excused where day_id = p_day and member_id = v_member_id;
  update excuse_requests set status = 'approved', reviewed_by = auth.uid(), reviewed_at = now()
  where day_id = p_day and member_id = v_member_id and status = 'pending';
  return jsonb_build_object('action', st, 'name', v_m_name);
exception when unique_violation then
  raise exception 'تم تسجيل حضور % مسبقًا اليوم', v_m_name;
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

  select coalesce(jsonb_agg(jsonb_build_object('id', ed.id, 'day', ed.day) order by ed.day), '[]'::jsonb)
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
      s.national_id,
      s.name,
      s.year,
      s.faculty,
      s.whatsapp,
      s.committee,
      s.account_status,
      ed.id as day_id,
      ed.day,
      case
        when a.status is not null then a.status
        when x.member_id is not null then 'excused'
        when ed.day < v_today then 'absent'
        when ed.day = v_today then 'open'
        else 'upcoming'
      end as st,
      a.scanned_at,
      a.checked_out_at,
      case when a.checked_out_at is not null and a.scanned_at is not null
           then round(extract(epoch from (a.checked_out_at - a.scanned_at)) / 3600.0, 2)
           else 0 end as hrs,
      x.reason
    from scoped s
    cross join event_days ed
    left join attendance a on a.day_id = ed.id and a.member_id = s.profile_id
    left join excused x on x.day_id = ed.id and x.member_id = s.profile_id
    where ed.event_id = p_event
  ),
  agg as (
    select
      national_id,
      name,
      year,
      faculty,
      whatsapp,
      committee,
      account_status,
      count(*) filter (where st = 'present') as present,
      count(*) filter (where st = 'late') as late,
      count(*) filter (where st = 'excused') as excused,
      count(*) filter (where st = 'absent') as absent,
      coalesce(round(sum(hrs), 2), 0) as hours,
      calc_points(
        count(*) filter (where st = 'present'),
        count(*) filter (where st = 'late'),
        count(*) filter (where st = 'absent'),
        coalesce(sum(hrs), 0)
      ) as points,
      case
        when count(*) filter (where st in ('present','late','excused','absent')) = 0 then 0
        else round(
          100.0 * count(*) filter (where st in ('present','late'))
          / count(*) filter (where st in ('present','late','excused','absent'))
        )::int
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
    where v_role = 'high_board' or coalesce(p.committee, r.committee) = v_comm
  ),
  active_days as (
    select ed.id as day_id, ed.event_id, ed.day, e.name as event_name, e.place, e.start_date, e.end_date, e.target_scope, e.track_checkout
    from event_days ed
    join events e on e.id = ed.event_id
    where ed.day between v_from and v_to
  ),
  grid as (
    select
      m.national_id,
      m.profile_id,
      m.name,
      m.committee,
      m.faculty,
      m.year,
      m.whatsapp,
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
      e.target_scope,
      e.track_checkout,
      e.start_date,
      e.end_date,
      count(distinct ad.day_id) as active_days,
      count(*) filter (where g.st = 'present') as present,
      count(*) filter (where g.st = 'late') as late,
      count(*) filter (where g.st = 'excused') as excused,
      count(*) filter (where g.st = 'absent') as absent,
      coalesce(round(sum(g.hrs), 1), 0) as hours,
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
    where v_role = 'high_board' or e.target_scope in ('ALL', v_comm)
    group by e.id, e.name, e.place, e.target_scope, e.track_checkout, e.start_date, e.end_date
    order by e.start_date desc
  ),
  member_agg as (
    select
      m.national_id,
      m.name,
      m.committee,
      m.faculty,
      m.year,
      m.whatsapp,
      m.role,
      m.account_status,
      count(*) filter (where g.st = 'present') as present,
      count(*) filter (where g.st = 'late') as late,
      count(*) filter (where g.st = 'excused') as excused,
      count(*) filter (where g.st = 'absent') as absent,
      coalesce(round(sum(g.hrs), 1), 0) as hours,
      calc_points(
        count(*) filter (where g.st = 'present'),
        count(*) filter (where g.st = 'late'),
        count(*) filter (where g.st = 'absent'),
        coalesce(sum(g.hrs), 0)
      ) as points,
      case
        when count(*) filter (where g.st in ('present','late','excused','absent')) = 0 then 0
        else round(
          100.0 * count(*) filter (where g.st in ('present','late'))
          / count(*) filter (where g.st in ('present','late','excused','absent'))
        )::int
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

revoke execute on function calc_points(bigint, bigint, bigint, numeric) from public, anon;
revoke execute on function my_upcoming() from public, anon;
revoke execute on function my_history() from public, anon;
revoke execute on function scan_member_card(uuid, text, text) from public, anon;
revoke execute on function event_report(uuid) from public, anon;
revoke execute on function team_dashboard(date, date) from public, anon;

grant execute on function calc_points(bigint, bigint, bigint, numeric) to authenticated;
grant execute on function my_upcoming() to authenticated;
grant execute on function my_history() to authenticated;
grant execute on function scan_member_card(uuid, text, text) to authenticated;
grant execute on function event_report(uuid) to authenticated;
grant execute on function team_dashboard(date, date) to authenticated;

-- ترقية قاعدة البيانات إلى v7: الكالندر ومواقف الحضور (RSVP 24h) + الإرسال التلقائي بعد ساعة من نهاية الفاعلية + الرسائل الجماعية + تطوير السجل الرقابي
alter table audit_logs add column if not exists actor_role text;
alter table audit_logs add column if not exists actor_committee text;
alter table audit_logs add column if not exists target_committee text;

create table if not exists event_dispatches(
  event_id uuid not null references events(id) on delete cascade,
  kind text not null check (kind in ('reminder', 'thanks', 'missed', 'rsvp_24h')),
  sent_by uuid references profiles(id) on delete set null,
  mode text not null default 'manual' check (mode in ('manual', 'auto')),
  recipient_count int not null default 0,
  sent_at timestamptz default now(),
  primary key(event_id, kind)
);

create table if not exists event_rsvps(
  day_id uuid not null references event_days(id) on delete cascade,
  member_id uuid not null references profiles(id) on delete cascade,
  status text not null check (status in ('going', 'late', 'absent')),
  reason text,
  submitted_before_24h boolean not null default true,
  created_at timestamptz default now(),
  updated_at timestamptz default now(),
  primary key(day_id, member_id)
);

create table if not exists broadcast_logs(
  id uuid primary key default gen_random_uuid(),
  sender_id uuid references profiles(id) on delete set null,
  sender_name text,
  sender_role text,
  target_scope text not null,
  title text not null,
  body text not null,
  recipient_count int not null default 0,
  created_at timestamptz default now()
);

create index if not exists idx_event_rsvps_member_id on event_rsvps(member_id);
create index if not exists idx_event_rsvps_day_id on event_rsvps(day_id);
create index if not exists idx_broadcast_logs_created_at on broadcast_logs(created_at desc);
create index if not exists idx_broadcast_logs_sender_id on broadcast_logs(sender_id);
create index if not exists idx_event_dispatches_sent_by on event_dispatches(sent_by);
create index if not exists idx_notifications_event_id on notifications(event_id);
create index if not exists idx_notifications_day_id on notifications(day_id);

alter table event_dispatches enable row level security;
alter table event_rsvps enable row level security;
alter table broadcast_logs enable row level security;

drop policy if exists edsp_sel on event_dispatches;
create policy edsp_sel on event_dispatches for select to authenticated
  using (my_role() in ('head', 'high_board'));

drop policy if exists rsvp_sel on event_rsvps;
create policy rsvp_sel on event_rsvps for select to authenticated
  using (
    member_id = (select auth.uid())
    or my_role() = 'high_board'
    or (my_role() = 'head' and exists (
      select 1 from profiles p where p.id = event_rsvps.member_id and p.committee = my_committee()
    ))
  );

drop policy if exists bl_sel on broadcast_logs;
create policy bl_sel on broadcast_logs for select to authenticated
  using (my_role() in ('head', 'high_board'));

create or replace function member_in_event(p_role text, p_comm text, p_scope text) returns boolean
language sql immutable set search_path=public as $$
  select case coalesce(p_scope, 'ALL')
    when 'ALL' then true
    when 'BOARD' then (coalesce(p_role, 'member') in ('head', 'high_board') or p_comm = 'High Board')
    when 'High Board' then (p_comm = 'High Board' or coalesce(p_role, 'member') = 'high_board')
    else p_comm = p_scope
  end
$$;

-- تحديث السجل الرقابي ليسجل الدور واللجنة بدقة + دعم إضافي
create or replace function log_audit(
  p_action text,
  p_target text default null,
  p_details text default null
) returns void
language plpgsql security definer set search_path=public as $$
declare
  v_name text;
  v_role text;
  v_comm text;
  v_t_comm text;
begin
  select name, role, committee into v_name, v_role, v_comm from profiles where id = auth.uid();
  if p_target is not null then
    select committee into v_t_comm from profiles where name = p_target limit 1;
  end if;
  insert into audit_logs(actor_id, actor_name, actor_role, actor_committee, action, target_name, target_committee, details)
  values(auth.uid(), coalesce(v_name, 'النظام الآلي'), coalesce(v_role, 'system'), v_comm, p_action, p_target, v_t_comm, p_details);
end $$;

-- إضافة سجل رقابي لإنشاء الفاعلية وتعديل الشهادة واستيراد الـ Roster بالجملة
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
  v_dl text;
  v_cnt int := 0;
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
  v_dl := case when v_late is not null then left(v_late::text, 5) else null end;

  insert into events(name, place, start_date, end_date, start_time, end_time, grace_minutes, late_time, target_scope, track_checkout, certificate_enabled, created_by)
  values(trim(p_name), trim(coalesce(p_place, '')), p_start, p_end, p_start_time, p_end_time, v_grace, v_late, v_target, coalesce(p_checkout, false), v_cert, auth.uid())
  returning id into e;

  insert into event_days(event_id, day, certificate_enabled)
  select e, g::date, v_cert from generate_series(p_start::timestamp, p_end::timestamp, '1 day') g;

  with ins as (
    insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id)
    select p.id, 'reminder', m.out_title, m.out_body, 'scan', 'home', '🗓️ تأكيد الحضور أو مسح QR', e
    from profiles p
    cross join lateral format_personal_message('reminder', p.id, p.name, p.committee, trim(p_name), trim(coalesce(p_place, '')), v_dl, 0, null) m
    where p.status = 'approved' and member_in_event(p.role, p.committee, v_target)
    returning id
  )
  select count(*) into v_cnt from ins;

  insert into event_dispatches(event_id, kind, sent_by, mode, recipient_count)
  values(e, 'reminder', auth.uid(), 'manual', v_cnt)
  on conflict (event_id, kind) do update set recipient_count = excluded.recipient_count, sent_at = now();

  perform log_audit('إنشاء فاعلية جديدة', trim(p_name), p_start::text || ' ← ' || p_end::text || ' • الفئة: ' || v_target);
  return e;
end $$;

create or replace function toggle_day_certificate(p_day uuid, p_enabled boolean) returns void
language plpgsql security definer set search_path=public as $$
declare
  v_ev_name text;
  v_day date;
begin
  if coalesce(my_role(), '') <> 'high_board' then raise exception 'غير مسموح'; end if;
  select e.name, ed.day into v_ev_name, v_day from event_days ed join events e on e.id = ed.event_id where ed.id = p_day;
  update event_days set certificate_enabled = coalesce(p_enabled, false) where id = p_day;
  perform log_audit(
    case when coalesce(p_enabled, false) then 'تفعيل شهادة يوم' else 'إيقاف شهادة يوم' end,
    v_ev_name,
    'التاريخ: ' || coalesce(v_day::text, '')
  );
end $$;

create or replace function import_roster_batch(p_rows jsonb) returns int
language plpgsql security definer set search_path=public as $$
declare
  v_cnt int := 0;
begin
  if coalesce(my_role(), '') <> 'high_board' then raise exception 'غير مسموح'; end if;
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' then raise exception 'بيانات الاستيراد غير صالحة'; end if;

  with src as (
    select
      trim(coalesce(x->>'national_id', '')) as national_id,
      trim(coalesce(x->>'name', '')) as name,
      nullif(trim(coalesce(x->>'year', '')), '') as year,
      nullif(trim(coalesce(x->>'faculty', '')), '') as faculty,
      nullif(trim(coalesce(x->>'whatsapp', '')), '') as whatsapp,
      nullif(trim(coalesce(x->>'committee', '')), '') as committee
    from jsonb_array_elements(p_rows) x
    where trim(coalesce(x->>'national_id', '')) ~ '^\d{14}$'
      and length(trim(coalesce(x->>'name', ''))) >= 2
      and (nullif(trim(coalesce(x->>'committee', '')), '') is null
           or trim(x->>'committee') in ('OC', 'HR', 'Media', 'High Board'))
  ),
  up as (
    insert into roster(national_id, name, year, faculty, whatsapp, committee)
    select national_id, name, year, faculty, whatsapp, committee from src
    on conflict (national_id) do update
    set name = excluded.name,
        year = excluded.year,
        faculty = excluded.faculty,
        whatsapp = excluded.whatsapp,
        committee = excluded.committee
    returning national_id
  )
  select count(*) into v_cnt from up;

  perform log_audit('استيراد شيت Roster (Excel)', 'قاعدة البيانات', 'عدد الأعضاء المستوردين/المحدّثين: ' || v_cnt::text);
  return v_cnt;
end $$;

-- تسجيل موقف العضو من الفاعلية القادمة (قبل 24 ساعة للتأخير/الغياب)
create or replace function set_event_rsvp(
  p_day uuid,
  p_status text,
  p_reason text default null
) returns text
language plpgsql security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_comm text := my_committee();
  v_name text;
  v_day date;
  v_start_time time;
  v_scope text;
  v_ev_id uuid;
  v_ev_name text;
  v_created_at timestamptz;
  v_start_ts timestamp;
  v_hours_left numeric;
  v_before_24 boolean;
  v_short_notice boolean;
  v_clean_reason text := nullif(trim(coalesce(p_reason, '')), '');
  cairo timestamp := now() at time zone 'Africa/Cairo';
begin
  if v_role is null then raise exception 'حسابك غير مفعل'; end if;
  if p_status not in ('going', 'late', 'absent') then raise exception 'اختيار الموقف غير صحيح'; end if;

  select ed.day, e.start_time, e.target_scope, e.id, e.name, e.created_at
  into v_day, v_start_time, v_scope, v_ev_id, v_ev_name, v_created_at
  from event_days ed join events e on e.id = ed.event_id where ed.id = p_day;
  if not found then raise exception 'يوم الفاعلية غير موجود'; end if;
  if not member_in_event(v_role, v_comm, v_scope) then
    raise exception 'هذه الفاعلية غير مخصصة لك أو للجنتك';
  end if;

  v_start_ts := (v_day + coalesce(v_start_time, time '09:00:00'))::timestamp;
  v_hours_left := extract(epoch from (v_start_ts - cairo)) / 3600.0;
  v_before_24 := (v_hours_left >= 24.0);
  v_short_notice := ((v_created_at at time zone 'Africa/Cairo') > (v_start_ts - interval '24 hours'));

  if v_hours_left <= 0 then
    raise exception 'بدأت الفاعلية بالفعل — انتهى وقت تسجيل الموقف المسبق';
  end if;

  if p_status in ('late', 'absent') then
    if length(coalesce(v_clean_reason, '')) < 3 then
      raise exception 'اكتب سبب التأخير أو الغياب بوضوح (3 أحرف على الأقل)';
    end if;
    if not v_before_24 and not v_short_notice then
      raise exception 'انتهى ميعاد تسجيل عذر الغياب أو التأخير (يجب التفاعل قبل بداية الفاعلية بـ 24 ساعة على الأقل حتى يُقبل منك)';
    end if;
  end if;

  insert into event_rsvps(day_id, member_id, status, reason, submitted_before_24h, updated_at)
  values(p_day, auth.uid(), p_status, case when p_status = 'going' then null else v_clean_reason end, v_before_24, now())
  on conflict (day_id, member_id) do update
  set status = excluded.status,
      reason = excluded.reason,
      submitted_before_24h = excluded.submitted_before_24h,
      updated_at = now();

  select name into v_name from profiles where id = auth.uid();

  if p_status = 'absent' then
    insert into excuse_requests(day_id, member_id, reason, status, reviewed_by, reviewed_at)
    values(p_day, auth.uid(), v_clean_reason, 'pending', null, null)
    on conflict (day_id, member_id) do update
    set reason = excluded.reason, status = 'pending', reviewed_by = null, reviewed_at = null;

    insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id, day_id)
    select p.id, 'request', '❌ اعتذار مسبق (RSVP) — ' || coalesce(v_name, 'عضو'),
      'أعلن ' || coalesce(v_name, 'عضو') || ' (لجنة ' || coalesce(v_comm, 'الفريق') || ') عدم حضوره لـ «' || v_ev_name || '» (' || v_day::text || ') قبل الميعاد بـ 24+ ساعة. السبب: ' || v_clean_reason,
      'report', 'report', '📋 مراجعة طلب العذر الآن', v_ev_id, p_day
    from profiles p where p.status = 'approved' and (p.role = 'high_board' or (p.role = 'head' and p.committee = v_comm));
  elsif p_status = 'late' then
    delete from excuse_requests where day_id = p_day and member_id = auth.uid() and status = 'pending';

    insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id, day_id)
    select p.id, 'request', '⏱️ تنبيه تأخير مسبق (RSVP) — ' || coalesce(v_name, 'عضو'),
      'سجّل ' || coalesce(v_name, 'عضو') || ' (لجنة ' || coalesce(v_comm, 'الفريق') || ') أنه سيحضر متأخراً في «' || v_ev_name || '» (' || v_day::text || '). السبب: ' || v_clean_reason,
      'events', 'events', '🗓️ فتح مواقف الحضور', v_ev_id, p_day
    from profiles p where p.status = 'approved' and (p.role = 'high_board' or (p.role = 'head' and p.committee = v_comm));
  else
    delete from excuse_requests where day_id = p_day and member_id = auth.uid() and status = 'pending';
  end if;

  return p_status;
end $$;

-- تحديث my_upcoming لإرجاع موقف العضو وساعات البداية المتبقية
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
  certificate_enabled boolean,
  excuse_status text,
  excuse_reason text,
  rsvp_status text,
  rsvp_reason text,
  rsvp_at timestamptz,
  hours_until_start numeric
)
language sql stable security definer set search_path=public as $$
  select
    d.id, e.id, e.name, e.place, d.day, e.start_time, e.end_time, e.grace_minutes,
    e.late_time, e.target_scope, e.track_checkout, d.certificate_enabled,
    case when x.member_id is not null then 'approved' else xr.status end,
    coalesce(x.reason, xr.reason),
    rv.status,
    rv.reason,
    rv.updated_at,
    round((extract(epoch from ((d.day + coalesce(e.start_time, time '09:00:00'))::timestamp - (now() at time zone 'Africa/Cairo'))) / 3600.0)::numeric, 1)
  from event_days d
  join events e on e.id = d.event_id
  left join excused x on x.day_id = d.id and x.member_id = (select auth.uid())
  left join excuse_requests xr on xr.day_id = d.id and xr.member_id = (select auth.uid())
  left join event_rsvps rv on rv.day_id = d.id and rv.member_id = (select auth.uid())
  where d.day >= (now() at time zone 'Africa/Cairo')::date
    and (d.day + coalesce(e.start_time, time '23:59:00'))::timestamp > (now() at time zone 'Africa/Cairo')
    and my_role() is not null
    and member_in_event(my_role(), my_committee(), e.target_scope)
  order by d.day asc, e.start_time asc nulls last, e.name asc
$$;

-- كشف مواقف الأعضاء (الذين سجلوا والذين لم يسجلوا) للهيد (لجنته) والهاي بورد (الكل)
create or replace function event_rsvp_list(p_day uuid) returns jsonb
language plpgsql stable security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_comm text := case when my_role() = 'head' then my_committee() else null end;
  v_day_row record;
  v_members jsonb;
  v_summary jsonb;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;

  select ed.id as day_id, ed.day, e.id as event_id, e.name as event_name, e.place,
         e.start_time, e.end_time, e.target_scope
  into v_day_row
  from event_days ed join events e on e.id = ed.event_id where ed.id = p_day;
  if not found then raise exception 'اليوم غير موجود'; end if;

  if v_role = 'head' and v_day_row.target_scope not in ('ALL', coalesce(v_comm, '')) then
    raise exception 'غير مسموح بعرض مواقف فاعلية لجنة أخرى';
  end if;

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
      case when p.id is null then 'unregistered' else p.status end as account_status,
      coalesce(rv.status, 'none') as rsvp_status,
      rv.reason as rsvp_reason,
      coalesce(rv.submitted_before_24h, true) as submitted_before_24h,
      rv.updated_at as rsvp_at,
      case when x.member_id is not null then 'approved' else xr.status end as excuse_status
    from roster r
    left join profiles p on p.national_id = r.national_id
    left join event_rsvps rv on rv.day_id = p_day and rv.member_id = p.id
    left join excused x on x.day_id = p_day and x.member_id = p.id
    left join excuse_requests xr on xr.day_id = p_day and xr.member_id = p.id
    where (v_role = 'high_board' or coalesce(p.committee, r.committee) = v_comm)
      and member_in_event(coalesce(p.role, 'member'), coalesce(p.committee, r.committee), v_day_row.target_scope)
    order by
      case coalesce(rv.status, 'none') when 'going' then 1 when 'late' then 2 when 'absent' then 3 else 4 end,
      coalesce(p.committee, r.committee),
      coalesce(p.name, r.name)
  )
  select
    jsonb_build_object(
      'total', count(*),
      'responded', count(*) filter (where rsvp_status <> 'none'),
      'going', count(*) filter (where rsvp_status = 'going'),
      'late', count(*) filter (where rsvp_status = 'late'),
      'absent', count(*) filter (where rsvp_status = 'absent'),
      'no_response', count(*) filter (where rsvp_status = 'none')
    ),
    coalesce(jsonb_agg(to_jsonb(scoped)), '[]'::jsonb)
  into v_summary, v_members
  from scoped;

  return jsonb_build_object(
    'day', to_jsonb(v_day_row),
    'summary', v_summary,
    'members', v_members
  );
end $$;

-- إرسال رسالة جماعية (High Board لكل الفريق أو لجنة، وHead للجنته فقط)
create or replace function send_broadcast(
  p_target text,
  p_title text,
  p_body text
) returns jsonb
language plpgsql security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_comm text := my_committee();
  v_sender_name text;
  v_target text := coalesce(nullif(trim(p_target), ''), 'ALL');
  v_title text := trim(coalesce(p_title, ''));
  v_body text := trim(coalesce(p_body, ''));
  v_cnt int := 0;
  v_bid uuid;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  if length(v_title) < 2 then raise exception 'اكتب عنوان الرسالة الجماعية'; end if;
  if length(v_body) < 3 then raise exception 'اكتب نص الرسالة الجماعية'; end if;

  if v_role = 'head' then
    if v_comm is null then raise exception 'حسابك غير مرتبط بلجنة'; end if;
    v_target := v_comm;
  else
    if v_target not in ('ALL', 'OC', 'HR', 'Media', 'High Board', 'BOARD') then
      raise exception 'تحديد الفئة المستهدفة غير صحيح';
    end if;
  end if;

  select name into v_sender_name from profiles where id = auth.uid();

  insert into broadcast_logs(sender_id, sender_name, sender_role, target_scope, title, body, recipient_count)
  values(auth.uid(), coalesce(v_sender_name, 'الإدارة'), v_role, v_target, v_title, v_body, 0)
  returning id into v_bid;

  with rec as (
    select p.id, p.name, p.committee
    from profiles p
    where p.status = 'approved'
      and member_in_event(p.role, p.committee, v_target)
  ),
  ins as (
    insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id)
    select
      r.id,
      'broadcast',
      '📢 ' || v_title,
      'أهلاً يا ' || coalesce(r.name, 'بطل') || ' 👋 (لجنة ' || coalesce(r.committee, 'الفريق') || ')' || E'\n\n' ||
      v_body || E'\n\n— ' || coalesce(v_sender_name, 'الإدارة') || ' (' || case when v_role = 'high_board' then 'High Board' else 'Head ' || coalesce(v_comm, '') end || ')',
      'history',
      'home',
      '🏠 فتح الرئيسية',
      null
    from rec r
    returning id
  )
  select count(*) into v_cnt from ins;

  update broadcast_logs set recipient_count = v_cnt where id = v_bid;

  perform log_audit('إرسال رسالة جماعية', 'الفئة: ' || v_target, v_title || ' • المستلمون: ' || v_cnt::text);
  return jsonb_build_object('id', v_bid, 'count', v_cnt, 'target', v_target);
end $$;

-- التوصيل التلقائي بعد ساعة من انتهاء الفاعلية (الشكر + الافتقاد) وقبل 24 ساعة للتفاعل مع الكالندر
create or replace function process_auto_event_messages() returns jsonb
language plpgsql security definer set search_path=public as $$
declare
  cairo timestamp := now() at time zone 'Africa/Cairo';
  v_ev record;
  v_cnt int;
  v_total_thanks int := 0;
  v_total_missed int := 0;
  v_total_rsvp24 int := 0;
  v_queued jsonb := '[]'::jsonb;
begin
  -- قفل معاملات سريع يمنع التكرار عند تزامن فتح أكثر من عضو في نفس اللحظة
  if not pg_try_advisory_xact_lock(7070707) then
    return jsonb_build_object('skipped', true);
  end if;

  -- 1) فاعليات انتهى موعدها منذ ساعة فأكثر ولم يُرسل لها شكر أو افتقاد
  for v_ev in
    select e.*
    from events e
    where e.end_date >= (cairo::date - 7)
      and ((e.end_date + coalesce(e.end_time, time '23:59:00'))::timestamp + interval '1 hour') <= cairo
  loop
    insert into event_dispatches(event_id, kind, sent_by, mode, recipient_count)
    values(v_ev.id, 'thanks', null, 'auto', 0)
    on conflict (event_id, kind) do nothing;

    if found then
      with rec as (
        select distinct p.id as uid, p.name, p.committee
        from attendance a
        join event_days ed on ed.id = a.day_id and ed.event_id = v_ev.id
        join profiles p on p.id = a.member_id and p.status = 'approved'
      ),
      ins as (
        insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id)
        select r.uid, 'thanks', m.out_title, m.out_body, 'history', 'home', '📜 عرض سجل الحضور والشهادات', v_ev.id
        from rec r
        cross join lateral format_personal_message('thanks', r.uid, r.name, r.committee, v_ev.name, null, null, 0, null) m
        returning id
      )
      select count(*) into v_cnt from ins;

      update event_dispatches set recipient_count = v_cnt where event_id = v_ev.id and kind = 'thanks';
      v_total_thanks := v_total_thanks + v_cnt;
      v_queued := v_queued || jsonb_build_array(jsonb_build_object('kind', 'event_thanks_push', 'eventId', v_ev.id));
      if v_cnt > 0 then
        insert into audit_logs(actor_name, actor_role, action, target_name, details)
        values('النظام التلقائي', 'system', 'إرسال شكر تلقائي بعد الفاعلية بساعة', v_ev.name, 'المستلمون: ' || v_cnt::text);
      end if;
    end if;

    insert into event_dispatches(event_id, kind, sent_by, mode, recipient_count)
    values(v_ev.id, 'missed', null, 'auto', 0)
    on conflict (event_id, kind) do nothing;

    if found then
      with rec as (
        select p.id as uid, p.name, p.committee
        from profiles p
        where p.status = 'approved'
          and member_in_event(p.role, p.committee, v_ev.target_scope)
          and not exists (
            select 1 from attendance a join event_days ed on ed.id = a.day_id
            where ed.event_id = v_ev.id and a.member_id = p.id
          )
          and not exists (
            select 1 from excused x join event_days ed on ed.id = x.day_id
            where ed.event_id = v_ev.id and x.member_id = p.id
          )
      ),
      ins as (
        insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id)
        select r.uid, 'missed', m.out_title, m.out_body, 'history', 'home', '📅 عرض الفاعليات القادمة', v_ev.id
        from rec r
        cross join lateral format_personal_message('missed', r.uid, r.name, r.committee, v_ev.name, null, null, 0, null) m
        returning id
      )
      select count(*) into v_cnt from ins;

      update event_dispatches set recipient_count = v_cnt where event_id = v_ev.id and kind = 'missed';
      v_total_missed := v_total_missed + v_cnt;
      v_queued := v_queued || jsonb_build_array(jsonb_build_object('kind', 'event_missed_push', 'eventId', v_ev.id));
      if v_cnt > 0 then
        insert into audit_logs(actor_name, actor_role, action, target_name, details)
        values('النظام التلقائي', 'system', 'إرسال افتقاد تلقائي بعد الفاعلية بساعة', v_ev.name, 'المستلمون: ' || v_cnt::text);
      end if;
    end if;
  end loop;

  -- 2) تنبيه تلقائي للأعضاء الذين لم يسجلوا موقفهم في فاعلية قادمة دخلت نافذة التذكير قبل 24 ساعة من البداية (من 48 إلى 24 ساعة قبل البدء)
  for v_ev in
    select e.*,
      (select ed.id from event_days ed where ed.event_id = e.id order by ed.day asc limit 1) as first_day_id
    from events e
    where (e.start_date + coalesce(e.start_time, time '09:00:00'))::timestamp > (cairo + interval '24 hours')
      and (e.start_date + coalesce(e.start_time, time '09:00:00'))::timestamp <= (cairo + interval '48 hours')
  loop
    if v_ev.first_day_id is null then continue; end if;

    insert into event_dispatches(event_id, kind, sent_by, mode, recipient_count)
    values(v_ev.id, 'rsvp_24h', null, 'auto', 0)
    on conflict (event_id, kind) do nothing;

    if found then
      with rec as (
        select p.id as uid, p.name, p.committee
        from profiles p
        where p.status = 'approved'
          and member_in_event(p.role, p.committee, v_ev.target_scope)
          and not exists (
            select 1 from event_rsvps rv
            where rv.day_id = v_ev.first_day_id and rv.member_id = p.id
          )
      ),
      ins as (
        insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id, day_id)
        select
          r.uid,
          'reminder',
          '⏳ سجّل موقف حضورك في «' || v_ev.name || '» قبل 24 ساعة',
          'أهلاً يا ' || coalesce(r.name, 'بطل') || ' (لجنة ' || coalesce(r.committee, 'الفريق') || ') ⚠️ لم تسجل موقفك من فاعلية «' || v_ev.name || '» (' || v_ev.start_date::text || ') بعد! لازم تختار (هحضر / هحضر متأخر بعذر / مش هحضر بسبب) قبل بداية الفاعلية بـ 24 ساعة حتى يُقبل منك.',
          'calendar',
          'home',
          '🗓️ افتح الكالندر وسجّل موقفك',
          v_ev.id,
          v_ev.first_day_id
        from rec r
        returning id
      )
      select count(*) into v_cnt from ins;

      update event_dispatches set recipient_count = v_cnt where event_id = v_ev.id and kind = 'rsvp_24h';
      v_total_rsvp24 := v_total_rsvp24 + v_cnt;
      v_queued := v_queued || jsonb_build_array(jsonb_build_object('kind', 'rsvp_24h_push', 'eventId', v_ev.id));
    end if;
  end loop;

  return jsonb_build_object(
    'thanks', v_total_thanks,
    'missed', v_total_missed,
    'rsvp24', v_total_rsvp24,
    'queued', v_queued
  );
end $$;

-- تحديث get_push_targets لدعم: الإرسال اليدوي الموثق في event_dispatches + تنبيه من لم يسجل موقفه + الرسالة الجماعية + سحب إشعارات Auto Push
create or replace function get_push_targets(
  p_kind text,
  p_event_id uuid default null,
  p_target_user_id uuid default null
) returns table(
  endpoint text,
  p256dh text,
  auth text,
  title text,
  body text,
  url text
)
language plpgsql security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_comm text := my_committee();
  v_ev events;
  v_today date := (now() at time zone 'Africa/Cairo')::date;
  v_dl text;
  v_cnt int := 0;
  v_first_day uuid;
begin
  if auth.uid() is null then raise exception 'غير مسموح'; end if;

  if p_kind in ('new_registration', 'new_excuse', 'new_late') then
    return query
    select distinct on (ps.endpoint)
      ps.endpoint, ps.p256dh, ps.auth,
      n.title, n.body, '/?notif=' || n.id::text
    from profiles p
    join push_subscriptions ps on ps.user_id = p.id
    join lateral (
      select n1.id, n1.title, n1.body
      from notifications n1
      where n1.user_id = p.id and n1.kind = 'request'
      order by n1.created_at desc
      limit 1
    ) n on true
    where p.status = 'approved'
      and (p.role = 'high_board' or (p_kind in ('new_excuse', 'new_late') and p.role = 'head' and p.committee = v_comm));
    return;
  end if;

  -- سحب Push لرسائل تم توليدها تلقائياً أو عند إنشاء الفاعلية بدون تكرار في notifications
  if p_kind in ('event_created_push', 'event_thanks_push', 'event_missed_push', 'rsvp_24h_push') and p_event_id is not null then
    return query
    select distinct on (ps.endpoint) ps.endpoint, ps.p256dh, ps.auth, n.title, n.body, '/?notif=' || n.id::text
    from notifications n
    join push_subscriptions ps on ps.user_id = n.user_id
    where n.event_id = p_event_id
      and n.created_at >= now() - interval '10 minutes'
      and (
        (p_kind = 'event_thanks_push' and n.kind = 'thanks')
        or (p_kind = 'event_missed_push' and n.kind = 'missed')
        or (p_kind in ('event_created_push', 'rsvp_24h_push') and n.kind = 'reminder')
      );
    return;
  end if;

  if coalesce(v_role, '') not in ('head', 'high_board') then
    raise exception 'غير مسموح';
  end if;

  if p_kind = 'broadcast' then
    return query
    with latest_b as (
      select bl.title, bl.target_scope, bl.created_at
      from broadcast_logs bl
      where bl.sender_id = auth.uid()
      order by bl.created_at desc limit 1
    )
    select distinct on (ps.endpoint) ps.endpoint, ps.p256dh, ps.auth, n.title, n.body, '/?notif=' || n.id::text
    from notifications n
    join push_subscriptions ps on ps.user_id = n.user_id
    cross join latest_b lb
    where n.kind = 'broadcast'
      and n.title = '📢 ' || lb.title
      and n.created_at >= lb.created_at - interval '1 minute';
    return;
  end if;

  if p_kind in ('excuse_approved', 'excuse_rejected', 'late_approved', 'late_rejected', 'late_penalty') and p_target_user_id is not null then
    return query
    select ps.endpoint, ps.p256dh, ps.auth, n.title, n.body, '/?notif=' || n.id::text
    from push_subscriptions ps
    join lateral (
      select n1.id, n1.title, n1.body
      from notifications n1
      where n1.user_id = p_target_user_id and n1.kind = p_kind
      order by n1.created_at desc
      limit 1
    ) n on true
    where ps.user_id = p_target_user_id;
    return;
  end if;

  if p_kind = 'user_approved' and p_target_user_id is not null then
    insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label)
    select p.id, 'info',
      '🎉 مبروك يا ' || split_part(coalesce(p.name, 'بطل'), ' ', 1) || '! تم تفعيل حسابك',
      'أهلاً يا ' || coalesce(p.name, 'بطل') || ' في تطبيق فريق المتطوعين (لجنة ' || coalesce(p.committee, 'الفريق') || '). يمكنك الآن مسح QR الحضور وعرض كارنيهك الرقمي!',
      'card', 'home', '🪪 عرض كارنيهي الرقمي'
    from profiles p where p.id = p_target_user_id;

    return query
    select ps.endpoint, ps.p256dh, ps.auth, n.title, n.body, '/?notif=' || n.id::text
    from push_subscriptions ps
    join lateral (
      select n1.id, n1.title, n1.body from notifications n1
      where n1.user_id = p_target_user_id order by n1.created_at desc limit 1
    ) n on true
    where ps.user_id = p_target_user_id;
    return;
  end if;

  if p_kind = 'user_warning' and p_target_user_id is not null then
    return query
    with target as (
      select p.id, p.name, p.committee,
        (
          select count(*) from event_days ed
          join events e on e.id = ed.event_id
          left join attendance a on a.day_id = ed.id and a.member_id = p.id
          left join excused x on x.day_id = ed.id and x.member_id = p.id
          where ed.day < v_today and member_in_event(p.role, p.committee, e.target_scope)
            and a.member_id is null and x.member_id is null
        ) as abs_cnt
      from profiles p where p.id = p_target_user_id
    ),
    ins as (
      insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label)
      select t.id, 'warning', m.out_title, m.out_body, 'history', 'home', '📊 مراجعة سجلي وحضوري'
      from target t
      cross join lateral format_personal_message('warning', t.id, t.name, t.committee, null, null, null, t.abs_cnt, null) m
      returning id, user_id, title, body
    )
    select ps.endpoint, ps.p256dh, ps.auth, i.title, i.body, '/?notif=' || i.id::text
    from ins i join push_subscriptions ps on ps.user_id = i.user_id;
    return;
  end if;

  if p_event_id is not null then
    select * into v_ev from events where id = p_event_id;
    if not found then return; end if;
    if v_role = 'head' and v_ev.target_scope not in ('ALL', coalesce(v_comm, '')) then
      raise exception 'غير مسموح بإرسال إشعار لفاعلية لجنة أخرى';
    end if;
    v_dl := case when v_ev.late_time is not null then left(v_ev.late_time::text, 5) else null end;

    if p_kind = 'event_reminder' then
      insert into event_dispatches(event_id, kind, sent_by, mode, recipient_count)
      values(p_event_id, 'reminder', auth.uid(), 'manual', 0)
      on conflict (event_id, kind) do update set sent_by = auth.uid(), mode = 'manual', sent_at = now();

      return query
      with rec as (
        select p.id as uid, p.name, p.committee
        from profiles p
        where p.status = 'approved'
          and member_in_event(p.role, p.committee, v_ev.target_scope)
          and (v_role = 'high_board' or p.committee = v_comm)
      ),
      ins as (
        insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id)
        select r.uid, 'reminder', m.out_title, m.out_body, 'scan', 'home', '📷 افتح مسح QR الآن', p_event_id
        from rec r
        cross join lateral format_personal_message('reminder', r.uid, r.name, r.committee, v_ev.name, v_ev.place, v_dl, 0, null) m
        returning id, user_id, title, body
      )
      select ps.endpoint, ps.p256dh, ps.auth, i.title, i.body, '/?notif=' || i.id::text
      from ins i join push_subscriptions ps on ps.user_id = i.user_id;

      select count(*) into v_cnt from notifications
      where event_id = p_event_id and kind = 'reminder' and created_at = now();
      update event_dispatches set recipient_count = v_cnt where event_id = p_event_id and kind = 'reminder';
      perform log_audit('إرسال تذكير فاعلية', v_ev.name, 'المستلمون: ' || v_cnt::text);
      return;
    end if;

    if p_kind = 'event_rsvp_remind' then
      select ed.id into v_first_day from event_days ed where ed.event_id = p_event_id order by ed.day asc limit 1;
      if v_first_day is null then return; end if;

      insert into event_dispatches(event_id, kind, sent_by, mode, recipient_count)
      values(p_event_id, 'rsvp_24h', auth.uid(), 'manual', 0)
      on conflict (event_id, kind) do update set sent_by = auth.uid(), mode = 'manual', sent_at = now();

      return query
      with rec as (
        select p.id as uid, p.name, p.committee
        from profiles p
        where p.status = 'approved'
          and member_in_event(p.role, p.committee, v_ev.target_scope)
          and (v_role = 'high_board' or p.committee = v_comm)
          and not exists (
            select 1 from event_rsvps rv where rv.day_id = v_first_day and rv.member_id = p.id
          )
      ),
      ins as (
        insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id, day_id)
        select
          r.uid, 'reminder',
          '⏳ سجّل موقف حضورك في «' || v_ev.name || '» قبل 24 ساعة',
          'أهلاً يا ' || coalesce(r.name, 'بطل') || ' (لجنة ' || coalesce(r.committee, 'الفريق') || ') ⚠️ لم تسجل موقفك من فاعلية «' || v_ev.name || '» (' || v_ev.start_date::text || ') بعد! لازم تختار (هحضر / هحضر متأخر بعذر / مش هحضر بسبب) قبل بداية الفاعلية بـ 24 ساعة حتى يُقبل منك.',
          'calendar', 'home', '🗓️ افتح الكالندر وسجّل موقفك', p_event_id, v_first_day
        from rec r
        returning id, user_id, title, body
      )
      select ps.endpoint, ps.p256dh, ps.auth, i.title, i.body, '/?notif=' || i.id::text
      from ins i join push_subscriptions ps on ps.user_id = i.user_id;

      select count(*) into v_cnt from notifications
      where event_id = p_event_id and day_id = v_first_day and kind = 'reminder' and created_at = now();
      update event_dispatches set recipient_count = v_cnt where event_id = p_event_id and kind = 'rsvp_24h';
      perform log_audit('تنبيه من لم يسجل موقفه (24 ساعة)', v_ev.name, 'المستلمون: ' || v_cnt::text);
      return;
    end if;

    if p_kind = 'event_thanks' then
      insert into event_dispatches(event_id, kind, sent_by, mode, recipient_count)
      values(p_event_id, 'thanks', auth.uid(), 'manual', 0)
      on conflict (event_id, kind) do update set sent_by = auth.uid(), mode = 'manual', sent_at = now();

      return query
      with rec as (
        select distinct p.id as uid, p.name, p.committee
        from attendance a
        join event_days ed on ed.id = a.day_id and ed.event_id = p_event_id
        join profiles p on p.id = a.member_id and p.status = 'approved'
        where v_role = 'high_board' or p.committee = v_comm
      ),
      ins as (
        insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id)
        select r.uid, 'thanks', m.out_title, m.out_body, 'history', 'home', '📜 عرض سجل الحضور والشهادات', p_event_id
        from rec r
        cross join lateral format_personal_message('thanks', r.uid, r.name, r.committee, v_ev.name, null, null, 0, null) m
        returning id, user_id, title, body
      )
      select ps.endpoint, ps.p256dh, ps.auth, i.title, i.body, '/?notif=' || i.id::text
      from ins i join push_subscriptions ps on ps.user_id = i.user_id;

      select count(*) into v_cnt from notifications
      where event_id = p_event_id and kind = 'thanks' and created_at = now();
      update event_dispatches set recipient_count = v_cnt where event_id = p_event_id and kind = 'thanks';
      perform log_audit('إرسال رسالة شكر للحاضرين', v_ev.name, 'المستلمون: ' || v_cnt::text);
      return;
    end if;

    if p_kind = 'event_missed' then
      insert into event_dispatches(event_id, kind, sent_by, mode, recipient_count)
      values(p_event_id, 'missed', auth.uid(), 'manual', 0)
      on conflict (event_id, kind) do update set sent_by = auth.uid(), mode = 'manual', sent_at = now();

      return query
      with rec as (
        select p.id as uid, p.name, p.committee
        from profiles p
        where p.status = 'approved'
          and member_in_event(p.role, p.committee, v_ev.target_scope)
          and (v_role = 'high_board' or p.committee = v_comm)
          and not exists (
            select 1 from attendance a join event_days ed on ed.id = a.day_id
            where ed.event_id = p_event_id and a.member_id = p.id
          )
          and not exists (
            select 1 from excused x join event_days ed on ed.id = x.day_id
            where ed.event_id = p_event_id and x.member_id = p.id
          )
      ),
      ins as (
        insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id)
        select r.uid, 'missed', m.out_title, m.out_body, 'history', 'home', '📅 عرض الفاعليات القادمة', p_event_id
        from rec r
        cross join lateral format_personal_message('missed', r.uid, r.name, r.committee, v_ev.name, null, null, 0, null) m
        returning id, user_id, title, body
      )
      select ps.endpoint, ps.p256dh, ps.auth, i.title, i.body, '/?notif=' || i.id::text
      from ins i join push_subscriptions ps on ps.user_id = i.user_id;

      select count(*) into v_cnt from notifications
      where event_id = p_event_id and kind = 'missed' and created_at = now();
      update event_dispatches set recipient_count = v_cnt where event_id = p_event_id and kind = 'missed';
      perform log_audit('إرسال رسالة تشجيع للغائبين', v_ev.name, 'المستلمون: ' || v_cnt::text);
      return;
    end if;
  end if;

  if p_kind = 'warn_3_absences' then
    return query
    with absent_counts as (
      select p.id as uid, p.name, p.committee, count(*) as abs_cnt
      from profiles p
      join event_days ed on ed.day < v_today
      join events e on e.id = ed.event_id
      left join attendance a on a.day_id = ed.id and a.member_id = p.id
      left join excused x on x.day_id = ed.id and x.member_id = p.id
      where p.status = 'approved'
        and member_in_event(p.role, p.committee, e.target_scope)
        and (v_role = 'high_board' or p.committee = v_comm)
        and a.member_id is null and x.member_id is null
      group by p.id, p.name, p.committee
      having count(*) >= 3
    ),
    ins as (
      insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label)
      select ac.uid, 'warning', m.out_title, m.out_body, 'history', 'home', '📊 مراجعة سجلي وحضوري'
      from absent_counts ac
      cross join lateral format_personal_message('warning', ac.uid, ac.name, ac.committee, null, null, null, ac.abs_cnt, null) m
      returning id, user_id, title, body
    )
    select ps.endpoint, ps.p256dh, ps.auth, i.title, i.body, '/?notif=' || i.id::text
    from ins i join push_subscriptions ps on ps.user_id = i.user_id;

    perform log_audit('إرسال تحذير جماعي (3+ غيابات)', 'المتغيبون', null);
    return;
  end if;
end $$;

-- إضافة عدّاد مستلمي الإشعارات داخل الاستدعاء المباشر عند عدم استخدام Push
create or replace function dispatch_event_message(
  p_kind text,
  p_event_id uuid
) returns int
language plpgsql security definer set search_path=public as $$
declare
  v_cnt int := 0;
begin
  perform get_push_targets(p_kind, p_event_id, null);
  select recipient_count into v_cnt
  from event_dispatches
  where event_id = p_event_id
    and kind = case p_kind
      when 'event_reminder' then 'reminder'
      when 'event_thanks' then 'thanks'
      when 'event_missed' then 'missed'
      when 'event_rsvp_remind' then 'rsvp_24h'
      else p_kind
    end;
  return coalesce(v_cnt, 0);
end $$;

revoke execute on function guard_profile() from public, anon, authenticated;
revoke execute on function my_role() from public, anon;
revoke execute on function my_committee() from public, anon;
revoke execute on function is_bootstrap_hb() from public, anon;
revoke execute on function create_event(text, text, date, date, time, time, int, text, boolean, boolean) from public, anon;
revoke execute on function toggle_day_certificate(uuid, boolean) from public, anon;
revoke execute on function import_roster_batch(jsonb) from public, anon;
revoke execute on function set_event_rsvp(uuid, text, text) from public, anon;
revoke execute on function my_upcoming() from public, anon;
revoke execute on function event_rsvp_list(uuid) from public, anon;
revoke execute on function send_broadcast(text, text, text) from public, anon;
revoke execute on function process_auto_event_messages() from public, anon;
revoke execute on function get_push_targets(text, uuid, uuid) from public, anon;
revoke execute on function dispatch_event_message(text, uuid) from public, anon;

grant execute on function my_role() to authenticated;
grant execute on function my_committee() to authenticated;
grant execute on function is_bootstrap_hb() to authenticated;
grant execute on function create_event(text, text, date, date, time, time, int, text, boolean, boolean) to authenticated;
grant execute on function toggle_day_certificate(uuid, boolean) to authenticated;
grant execute on function import_roster_batch(jsonb) to authenticated;
grant execute on function set_event_rsvp(uuid, text, text) to authenticated;
grant execute on function my_upcoming() to authenticated;
grant execute on function event_rsvp_list(uuid) to authenticated;
grant execute on function send_broadcast(text, text, text) to authenticated;
grant execute on function process_auto_event_messages() to authenticated;
grant execute on function get_push_targets(text, uuid, uuid) to authenticated;
grant execute on function dispatch_event_message(text, uuid) to authenticated;

-- ترقية قاعدة البيانات إلى v12:
-- جعل مدة غلق التسجيل المسبق للفاعلية (RSVP) قابلة للتحديد من High Board و Head (0 = حتى البداية، أو 6/12/24/48 أو أي عدد ساعات محدد)

alter table events add column if not exists rsvp_cutoff_hours int not null default 24;
alter table events drop constraint if exists chk_events_rsvp_cutoff;
alter table events add constraint chk_events_rsvp_cutoff check (rsvp_cutoff_hours >= 0 and rsvp_cutoff_hours <= 168);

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
  p_cert boolean default false,
  p_rsvp_cutoff int default 24
) returns uuid
language plpgsql security definer set search_path=public as $$
declare
  e uuid;
  v_role text := my_role();
  v_target text := coalesce(p_target, 'ALL');
  v_grace int := coalesce(p_grace, 15);
  v_cutoff int := coalesce(p_rsvp_cutoff, 24);
  v_cert boolean := case when my_role() = 'high_board' then coalesce(p_cert, false) else false end;
  v_late time;
  v_cnt int := 0;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  if v_role = 'head' then v_target := coalesce(my_committee(), 'ALL'); end if;
  if v_target not in ('ALL', 'OC', 'HR', 'Media', 'BOARD') then raise exception 'تحديد الفئة المستهدفة غير صحيح'; end if;
  if v_grace not in (0, 15, 30) then raise exception 'وقت السماح لازم يكون 0 أو 15 أو 30 دقيقة'; end if;
  if v_cutoff < 0 or v_cutoff > 168 then raise exception 'عدد ساعات غلق التسجيل لازم يكون بين 0 و 168 ساعة'; end if;
  if p_end < p_start or p_end - p_start > 60 then raise exception 'تواريخ غير صحيحة'; end if;
  if p_start_time is not null and p_end_time is not null and p_end_time <= p_start_time then
    raise exception 'وقت نهاية الفاعلية لازم يكون بعد وقت البداية';
  end if;

  v_late := case when p_start_time is not null then (p_start_time + make_interval(mins => v_grace))::time else null end;
  insert into events(name, place, start_date, end_date, start_time, end_time, grace_minutes, late_time, target_scope, track_checkout, certificate_enabled, rsvp_cutoff_hours, created_by)
  values(trim(p_name), trim(coalesce(p_place, '')), p_start, p_end, p_start_time, p_end_time, v_grace, v_late, v_target, coalesce(p_checkout, false), v_cert, v_cutoff, auth.uid())
  returning id into e;

  insert into event_days(event_id, day, certificate_enabled)
  select e, g::date, v_cert from generate_series(p_start::timestamp, p_end::timestamp, '1 day') g;

  with ins as (
    insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id)
    select p.id, 'reminder', m.out_title, m.out_body, 'scan', 'home', '🗓️ تأكيد الحضور أو مسح QR', e
    from profiles p
    cross join lateral format_personal_message('reminder', p.id, p.name, p.committee, trim(p_name), trim(coalesce(p_place, '')),
      case when v_late is not null then left(v_late::text, 5) else null end, 0, null) m
    where p.status = 'approved' and member_in_event(p.role, p.committee, v_target)
    returning id
  )
  select count(*) into v_cnt from ins;

  insert into event_dispatches(event_id, kind, sent_by, mode, recipient_count)
  values(e, 'reminder', auth.uid(), 'manual', v_cnt)
  on conflict (event_id, kind) do update set recipient_count = excluded.recipient_count, sent_at = now();

  perform log_audit('إنشاء فاعلية جديدة', trim(p_name), p_start::text || ' ← ' || p_end::text || ' • الفئة: ' || v_target || ' • غلق RSVP قبل ' || v_cutoff::text || ' س');
  return e;
end $$;

create or replace function update_event(
  p_id uuid,
  p_name text,
  p_place text,
  p_start date,
  p_end date,
  p_start_time time default null,
  p_end_time time default null,
  p_grace int default 15,
  p_target text default 'ALL',
  p_checkout boolean default false,
  p_cert boolean default false,
  p_rsvp_cutoff int default 24
) returns void
language plpgsql security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_ev events;
  v_target text := coalesce(p_target, 'ALL');
  v_grace int := coalesce(p_grace, 15);
  v_cutoff int := coalesce(p_rsvp_cutoff, 24);
  v_cert boolean;
  v_late time;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  select * into v_ev from events where id = p_id;
  if not found then raise exception 'الفاعلية غير موجودة'; end if;

  if v_role = 'head' then
    if v_ev.target_scope is distinct from my_committee() then
      raise exception 'غير مسموح بتعديل فاعلية لجنة أخرى';
    end if;
    v_target := v_ev.target_scope;
    v_cert := v_ev.certificate_enabled;
  else
    v_cert := coalesce(p_cert, false);
  end if;

  if v_target not in ('ALL', 'OC', 'HR', 'Media', 'BOARD') then raise exception 'تحديد الفئة المستهدفة غير صحيح'; end if;
  if v_grace not in (0, 15, 30) then raise exception 'وقت السماح لازم يكون 0 أو 15 أو 30 دقيقة'; end if;
  if v_cutoff < 0 or v_cutoff > 168 then raise exception 'عدد ساعات غلق التسجيل لازم يكون بين 0 و 168 ساعة'; end if;
  if p_end < p_start or p_end - p_start > 60 then raise exception 'تواريخ غير صحيحة'; end if;
  if p_start_time is not null and p_end_time is not null and p_end_time <= p_start_time then
    raise exception 'وقت نهاية الفاعلية لازم يكون بعد وقت البداية';
  end if;

  v_late := case when p_start_time is not null then (p_start_time + make_interval(mins => v_grace))::time else null end;

  if exists (
    select 1 from event_days ed
    where ed.event_id = p_id and (ed.day < p_start or ed.day > p_end)
      and (exists (select 1 from attendance a where a.day_id = ed.id)
           or exists (select 1 from excused x where x.day_id = ed.id))
  ) then
    raise exception 'لا يمكن تقليص التواريخ لوجود حضور أو عذر مسجل في الأيام المستبعدة';
  end if;

  delete from event_days where event_id = p_id and (day < p_start or day > p_end);

  insert into event_days(event_id, day, certificate_enabled)
  select p_id, g::date, v_cert
  from generate_series(p_start::timestamp, p_end::timestamp, '1 day') g
  on conflict (event_id, day) do nothing;

  if v_role = 'high_board' and v_cert is distinct from v_ev.certificate_enabled then
    update event_days set certificate_enabled = v_cert where event_id = p_id;
  end if;

  update events
  set name = trim(p_name),
      place = trim(coalesce(p_place, '')),
      start_date = p_start,
      end_date = p_end,
      start_time = p_start_time,
      end_time = p_end_time,
      grace_minutes = v_grace,
      late_time = v_late,
      target_scope = v_target,
      track_checkout = coalesce(p_checkout, false),
      certificate_enabled = v_cert,
      rsvp_cutoff_hours = v_cutoff
  where id = p_id;

  perform log_audit('تعديل فاعلية', trim(p_name), p_start::text || ' ← ' || p_end::text || ' • غلق RSVP قبل ' || v_cutoff::text || ' س');
end $$;

-- حذف التوقيع القديم (بدون p_rsvp_cutoff) إن وجد لتجنب التباس overloading
drop function if exists create_event(text, text, date, date, time, time, int, text, boolean, boolean);
drop function if exists update_event(uuid, text, text, date, date, time, time, int, text, boolean, boolean);

drop function if exists my_upcoming();
create function my_upcoming() returns table(
  day_id uuid, event_id uuid, event_name text, place text, day date, start_time time, end_time time,
  grace_minutes int, late_time time, target_scope text, track_checkout boolean, certificate_enabled boolean,
  excuse_status text, excuse_reason text, rsvp_status text, rsvp_reason text, rsvp_at timestamptz,
  hours_until_start numeric, rsvp_cutoff_hours int, rsvp_open boolean
)
language sql stable security definer set search_path=public as $$
  select
    d.id, e.id, e.name, e.place, d.day, e.start_time, e.end_time, e.grace_minutes,
    e.late_time, e.target_scope, e.track_checkout, d.certificate_enabled,
    case when x.member_id is not null then 'approved' else xr.status end,
    coalesce(x.reason, xr.reason),
    rv.status, rv.reason, rv.updated_at,
    round((extract(epoch from ((d.day + coalesce(e.start_time, time '09:00:00'))::timestamp - (now() at time zone 'Africa/Cairo'))) / 3600.0)::numeric, 1),
    coalesce(e.rsvp_cutoff_hours, 24),
    (
      extract(epoch from ((d.day + coalesce(e.start_time, time '09:00:00'))::timestamp - (now() at time zone 'Africa/Cairo'))) > 0
      and (
        coalesce(e.rsvp_cutoff_hours, 24) = 0
        or (extract(epoch from ((d.day + coalesce(e.start_time, time '09:00:00'))::timestamp - (now() at time zone 'Africa/Cairo'))) / 3600.0) >= coalesce(e.rsvp_cutoff_hours, 24)
        or ((e.created_at at time zone 'Africa/Cairo') > ((d.day + coalesce(e.start_time, time '09:00:00'))::timestamp - make_interval(hours => coalesce(e.rsvp_cutoff_hours, 24))))
      )
    )
  from event_days d join events e on e.id = d.event_id
  left join excused x on x.day_id = d.id and x.member_id = (select auth.uid())
  left join excuse_requests xr on xr.day_id = d.id and xr.member_id = (select auth.uid())
  left join event_rsvps rv on rv.day_id = d.id and rv.member_id = (select auth.uid())
  where d.day >= (now() at time zone 'Africa/Cairo')::date
    and (d.day + coalesce(e.start_time, time '23:59:00'))::timestamp > (now() at time zone 'Africa/Cairo')
    and my_role() is not null and member_in_event(my_role(), my_committee(), e.target_scope)
  order by d.day asc, e.start_time asc nulls last, e.name asc
$$;

create or replace function set_event_rsvp(p_day uuid, p_status text, p_reason text default null) returns text
language plpgsql security definer set search_path=public as $$
declare
  v_role text := my_role(); v_comm text := my_committee(); v_name text;
  v_day date; v_start_time time; v_scope text; v_ev_id uuid; v_ev_name text; v_created_at timestamptz;
  v_cutoff int := 24;
  v_start_ts timestamp; v_hours_left numeric; v_before_cutoff boolean; v_short_notice boolean;
  v_clean_reason text := nullif(trim(coalesce(p_reason, '')), '');
  cairo timestamp := now() at time zone 'Africa/Cairo';
  v_cutoff_msg text;
begin
  if v_role is null then raise exception 'حسابك غير مفعل'; end if;
  if p_status not in ('going', 'late', 'absent') then raise exception 'اختيار الموقف غير صحيح'; end if;
  select ed.day, e.start_time, e.target_scope, e.id, e.name, e.created_at, coalesce(e.rsvp_cutoff_hours, 24)
  into v_day, v_start_time, v_scope, v_ev_id, v_ev_name, v_created_at, v_cutoff
  from event_days ed join events e on e.id = ed.event_id where ed.id = p_day;
  if not found then raise exception 'يوم الفاعلية غير موجود'; end if;
  if not member_in_event(v_role, v_comm, v_scope) then raise exception 'هذه الفاعلية غير مخصصة لك أو للجنتك'; end if;

  v_start_ts := (v_day + coalesce(v_start_time, time '09:00:00'))::timestamp;
  v_hours_left := extract(epoch from (v_start_ts - cairo)) / 3600.0;
  if v_hours_left <= 0 then
    raise exception 'بدأت الفاعلية بالفعل — انتهى وقت تسجيل الموقف المسبق';
  end if;

  v_before_cutoff := (v_cutoff = 0 or v_hours_left >= v_cutoff);
  v_short_notice := (v_cutoff > 0 and (v_created_at at time zone 'Africa/Cairo') > (v_start_ts - make_interval(hours => v_cutoff)));

  if not v_before_cutoff and not v_short_notice then
    raise exception 'انتهى ميعاد التسجيل في الفاعلية (يُغلق التسجيل قبل بداية الفاعلية بـ % ساعة)', v_cutoff;
  end if;

  if p_status in ('late', 'absent') and length(coalesce(v_clean_reason, '')) < 3 then
    raise exception 'اكتب سبب التأخير أو الغياب بوضوح (3 أحرف على الأقل)';
  end if;

  insert into event_rsvps(day_id, member_id, status, reason, submitted_before_24h, updated_at)
  values(p_day, auth.uid(), p_status, case when p_status = 'going' then null else v_clean_reason end, v_before_cutoff, now())
  on conflict (day_id, member_id) do update
  set status = excluded.status, reason = excluded.reason, submitted_before_24h = excluded.submitted_before_24h, updated_at = now();

  v_cutoff_msg := case when v_cutoff = 0 then 'قبل البداية' else 'قبل البداية بـ ' || v_cutoff::text || ' س' end;
  select name into v_name from profiles where id = auth.uid();

  if p_status = 'absent' then
    insert into excuse_requests(day_id, member_id, reason, status, reviewed_by, reviewed_at)
    values(p_day, auth.uid(), v_clean_reason, 'pending', null, null)
    on conflict (day_id, member_id) do update set reason = excluded.reason, status = 'pending', reviewed_by = null, reviewed_at = null;

    insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id, day_id)
    select p.id, 'request', '❌ اعتذار مسبق (RSVP) — ' || coalesce(v_name, 'عضو'),
      'أعلن ' || coalesce(v_name, 'عضو') || ' (لجنة ' || coalesce(v_comm, 'الفريق') || ') عدم حضوره لـ «' || v_ev_name || '» (' || v_day::text || ' — ' || v_cutoff_msg || '). السبب: ' || v_clean_reason,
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

create or replace function event_rsvp_list(p_day uuid) returns jsonb
language plpgsql stable security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_comm text := case when my_role() = 'head' then my_committee() else null end;
  v_day_row record; v_members jsonb; v_summary jsonb;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  select ed.id as day_id, ed.day, e.id as event_id, e.name as event_name, e.place, e.start_time, e.end_time, e.target_scope, coalesce(e.rsvp_cutoff_hours, 24) as rsvp_cutoff_hours
  into v_day_row from event_days ed join events e on e.id = ed.event_id where ed.id = p_day;
  if not found then raise exception 'اليوم غير موجود'; end if;
  if v_role = 'head' and v_day_row.target_scope not in ('ALL', 'BOARD', coalesce(v_comm, '')) then
    raise exception 'غير مسموح بعرض مواقف فاعلية لجنة أخرى';
  end if;

  with scoped as (
    select
      r.national_id, p.id as profile_id,
      coalesce(nullif(trim(p.name), ''), r.name) as name,
      coalesce(nullif(trim(p.year), ''), r.year) as year,
      coalesce(nullif(trim(p.faculty), ''), r.faculty) as faculty,
      coalesce(nullif(trim(p.whatsapp), ''), nullif(trim(r.whatsapp), '')) as whatsapp,
      coalesce(p.committee, r.committee, 'بدون لجنة') as committee,
      coalesce(p.role, 'member') as role,
      case when p.id is null then 'unregistered' else p.status end as account_status,
      coalesce(rv.status, 'none') as rsvp_status, rv.reason as rsvp_reason,
      coalesce(rv.submitted_before_24h, true) as submitted_before_24h,
      rv.updated_at as rsvp_at,
      case when x.member_id is not null then 'approved' else xr.status end as excuse_status
    from roster r
    left join profiles p on p.national_id = r.national_id
    left join event_rsvps rv on rv.day_id = p_day and rv.member_id = p.id
    left join excused x on x.day_id = p_day and x.member_id = p.id
    left join excuse_requests xr on xr.day_id = p_day and xr.member_id = p.id
    where is_evaluated_member(p.role, coalesce(p.committee, r.committee))
      and (v_role = 'high_board' or coalesce(p.committee, r.committee) = v_comm)
      and member_in_event(coalesce(p.role, 'member'), coalesce(p.committee, r.committee), v_day_row.target_scope)
    order by
      case coalesce(rv.status, 'none') when 'absent' then 1 when 'late' then 2 when 'going' then 3 else 4 end,
      coalesce(p.committee, r.committee), coalesce(p.name, r.name)
  )
  select jsonb_build_object(
    'total', count(*),
    'responded', count(*) filter (where rsvp_status <> 'none'),
    'going', count(*) filter (where rsvp_status = 'going'),
    'late', count(*) filter (where rsvp_status = 'late'),
    'absent', count(*) filter (where rsvp_status = 'absent'),
    'no_response', count(*) filter (where rsvp_status = 'none')
  ), coalesce(jsonb_agg(to_jsonb(scoped)), '[]'::jsonb) into v_summary, v_members from scoped;
  return jsonb_build_object('day', to_jsonb(v_day_row), 'summary', v_summary, 'members', v_members);
end $$;

create or replace function process_auto_event_messages() returns jsonb
language plpgsql security definer set search_path=public as $$
declare
  cairo timestamp := now() at time zone 'Africa/Cairo';
  v_ev record; v_cnt int; v_cutoff int; v_cutoff_lbl text;
  v_total_thanks int := 0; v_total_missed int := 0; v_total_rsvp24 int := 0; v_queued jsonb := '[]'::jsonb;
begin
  if not pg_try_advisory_xact_lock(7070707) then return jsonb_build_object('skipped', true); end if;

  for v_ev in
    select e.* from events e
    where e.end_date >= (cairo::date - 7)
      and ((e.end_date + coalesce(e.end_time, time '23:59:00'))::timestamp + interval '1 hour') <= cairo
  loop
    insert into event_dispatches(event_id, kind, sent_by, mode, recipient_count)
    values(v_ev.id, 'thanks', null, 'auto', 0) on conflict (event_id, kind) do nothing;
    if found then
      with rec as (
        select distinct p.id as uid, p.name, p.committee
        from attendance a join event_days ed on ed.id = a.day_id and ed.event_id = v_ev.id
        join profiles p on p.id = a.member_id and p.status = 'approved'
        where is_evaluated_member(p.role, p.committee)
      ),
      ins as (
        insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id)
        select r.uid, 'thanks', m.out_title, m.out_body, 'history', 'home', '📜 عرض سجل الحضور والشهادات', v_ev.id
        from rec r cross join lateral format_personal_message('thanks', r.uid, r.name, r.committee, v_ev.name, null, null, 0, null) m
        returning id
      ) select count(*) into v_cnt from ins;
      update event_dispatches set recipient_count = v_cnt where event_id = v_ev.id and kind = 'thanks';
      v_total_thanks := v_total_thanks + v_cnt;
      v_queued := v_queued || jsonb_build_array(jsonb_build_object('kind', 'event_thanks_push', 'eventId', v_ev.id));
      if v_cnt > 0 then
        insert into audit_logs(actor_name, actor_role, action, target_name, details)
        values('النظام التلقائي', 'system', 'إرسال شكر تلقائي بعد الفاعلية بساعة', v_ev.name, 'المستلمون: ' || v_cnt::text);
      end if;
    end if;

    insert into event_dispatches(event_id, kind, sent_by, mode, recipient_count)
    values(v_ev.id, 'missed', null, 'auto', 0) on conflict (event_id, kind) do nothing;
    if found then
      with rec as (
        select p.id as uid, p.name, p.committee from profiles p
        where p.status = 'approved' and is_evaluated_member(p.role, p.committee)
          and member_in_event(p.role, p.committee, v_ev.target_scope)
          and not exists (select 1 from attendance a join event_days ed on ed.id = a.day_id where ed.event_id = v_ev.id and a.member_id = p.id)
          and not exists (select 1 from excused x join event_days ed on ed.id = x.day_id where ed.event_id = v_ev.id and x.member_id = p.id)
      ),
      ins as (
        insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id)
        select r.uid, 'missed', m.out_title, m.out_body, 'history', 'home', '📅 عرض الفاعليات القادمة', v_ev.id
        from rec r cross join lateral format_personal_message('missed', r.uid, r.name, r.committee, v_ev.name, null, null, 0, null) m
        returning id
      ) select count(*) into v_cnt from ins;
      update event_dispatches set recipient_count = v_cnt where event_id = v_ev.id and kind = 'missed';
      v_total_missed := v_total_missed + v_cnt;
      v_queued := v_queued || jsonb_build_array(jsonb_build_object('kind', 'event_missed_push', 'eventId', v_ev.id));
      if v_cnt > 0 then
        insert into audit_logs(actor_name, actor_role, action, target_name, details)
        values('النظام التلقائي', 'system', 'إرسال افتقاد تلقائي بعد الفاعلية بساعة', v_ev.name, 'المستلمون: ' || v_cnt::text);
      end if;
    end if;
  end loop;

  for v_ev in
    select e.*, (select ed.id from event_days ed where ed.event_id = e.id order by ed.day asc limit 1) as first_day_id
    from events e
    where (e.start_date + coalesce(e.start_time, time '09:00:00'))::timestamp > (cairo + make_interval(hours => coalesce(e.rsvp_cutoff_hours, 24)))
      and (e.start_date + coalesce(e.start_time, time '09:00:00'))::timestamp <= (cairo + make_interval(hours => coalesce(e.rsvp_cutoff_hours, 24) + 24))
  loop
    if v_ev.first_day_id is null then continue; end if;
    v_cutoff := coalesce(v_ev.rsvp_cutoff_hours, 24);
    v_cutoff_lbl := case when v_cutoff = 0 then 'قبل بداية الفاعلية' else 'قبل بداية الفاعلية بـ ' || v_cutoff::text || ' ساعة' end;

    insert into event_dispatches(event_id, kind, sent_by, mode, recipient_count)
    values(v_ev.id, 'rsvp_24h', null, 'auto', 0) on conflict (event_id, kind) do nothing;
    if found then
      with rec as (
        select p.id as uid, p.name, p.committee from profiles p
        where p.status = 'approved' and is_evaluated_member(p.role, p.committee)
          and member_in_event(p.role, p.committee, v_ev.target_scope)
          and not exists (select 1 from event_rsvps rv where rv.day_id = v_ev.first_day_id and rv.member_id = p.id)
      ),
      ins as (
        insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id, day_id)
        select r.uid, 'reminder', '⏳ سجّل موقف حضورك في «' || v_ev.name || '»',
          'أهلاً يا ' || coalesce(r.name, 'بطل') || ' (لجنة ' || coalesce(r.committee, 'الفريق') || ') ⚠️ لم تسجل موقفك من فاعلية «' || v_ev.name || '» (' || v_ev.start_date::text || ') بعد! لازم تختار (هحضر / هحضر متأخر بعذر / مش هحضر بسبب) ' || v_cutoff_lbl || ' حتى لا يُغلق التسجيل.',
          'calendar', 'home', '🗓️ افتح الكالندر وسجّل موقفك', v_ev.id, v_ev.first_day_id
        from rec r returning id
      ) select count(*) into v_cnt from ins;
      update event_dispatches set recipient_count = v_cnt where event_id = v_ev.id and kind = 'rsvp_24h';
      v_total_rsvp24 := v_total_rsvp24 + v_cnt;
      v_queued := v_queued || jsonb_build_array(jsonb_build_object('kind', 'rsvp_24h_push', 'eventId', v_ev.id));
    end if;
  end loop;

  return jsonb_build_object('thanks', v_total_thanks, 'missed', v_total_missed, 'rsvp24', v_total_rsvp24, 'queued', v_queued);
end $$;

create or replace function get_push_targets(
  p_kind text,
  p_event_id uuid default null,
  p_target_user_id uuid default null
) returns table(
  endpoint text, p256dh text, auth text, title text, body text, url text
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
  v_cutoff_lbl text;
begin
  if auth.uid() is null then raise exception 'غير مسموح'; end if;

  if p_kind in ('new_registration', 'new_excuse', 'new_late', 'new_complaint') then
    return query
    select distinct on (ps.endpoint)
      ps.endpoint, ps.p256dh, ps.auth, n.title, n.body, '/?notif=' || n.id::text
    from profiles p
    join push_subscriptions ps on ps.user_id = p.id
    join lateral (
      select n1.id, n1.title, n1.body
      from notifications n1
      where n1.user_id = p.id
        and n1.kind = 'request'
        and n1.created_at >= now() - interval '2 minutes'
        and (
          (p_kind = 'new_complaint' and (n1.action_tab = 'complaints' or n1.title like '%شكوى%' or n1.title like '%اقتراح%'))
          or (p_kind = 'new_registration' and n1.action_tab = 'admin')
          or (p_kind in ('new_excuse', 'new_late') and n1.action_tab = 'report')
        )
      order by n1.created_at desc limit 1
    ) n on true
    where p.status = 'approved'
      and (
        p.role = 'high_board'
        or (p_kind in ('new_excuse', 'new_late', 'new_complaint') and p.role = 'head' and p.committee = v_comm)
      );
    return;
  end if;

  if p_kind in ('event_created_push', 'event_thanks_push', 'event_missed_push', 'rsvp_24h_push') and p_event_id is not null then
    return query
    select distinct on (ps.endpoint) ps.endpoint, ps.p256dh, ps.auth, n.title, n.body, '/?notif=' || n.id::text
    from notifications n join push_subscriptions ps on ps.user_id = n.user_id
    where n.event_id = p_event_id and n.created_at >= now() - interval '10 minutes'
      and (
        (p_kind = 'event_thanks_push' and n.kind = 'thanks')
        or (p_kind = 'event_missed_push' and n.kind = 'missed')
        or (p_kind in ('event_created_push', 'rsvp_24h_push') and n.kind = 'reminder')
      );
    return;
  end if;

  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;

  if p_kind = 'broadcast' then
    return query
    with latest_b as (select bl.id from broadcast_logs bl where bl.sender_id = auth.uid() order by bl.created_at desc limit 1)
    select distinct on (ps.endpoint) ps.endpoint, ps.p256dh, ps.auth, n.title, n.body, '/?notif=' || n.id::text
    from notifications n join push_subscriptions ps on ps.user_id = n.user_id cross join latest_b lb
    where n.broadcast_id = lb.id;
    return;
  end if;

  if p_kind in ('excuse_approved', 'excuse_rejected', 'late_approved', 'late_rejected', 'late_penalty') and p_target_user_id is not null then
    return query
    select ps.endpoint, ps.p256dh, ps.auth, n.title, n.body, '/?notif=' || n.id::text
    from push_subscriptions ps
    join lateral (select n1.id, n1.title, n1.body from notifications n1 where n1.user_id = p_target_user_id and n1.kind = p_kind order by n1.created_at desc limit 1) n on true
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
    join lateral (select n1.id, n1.title, n1.body from notifications n1 where n1.user_id = p_target_user_id order by n1.created_at desc limit 1) n on true
    where ps.user_id = p_target_user_id;
    return;
  end if;

  if p_kind = 'user_warning' and p_target_user_id is not null then
    return query
    with target as (
      select p.id, p.name, p.committee,
        (
          select count(*) from event_days ed join events e on e.id = ed.event_id
          left join attendance a on a.day_id = ed.id and a.member_id = p.id
          left join excused x on x.day_id = ed.id and x.member_id = p.id
          where ed.day < v_today and is_evaluated_member(p.role, p.committee)
            and member_in_event(p.role, p.committee, e.target_scope)
            and a.member_id is null and x.member_id is null
        ) as abs_cnt
      from profiles p where p.id = p_target_user_id and is_evaluated_member(p.role, p.committee)
    ),
    ins as (
      insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label)
      select t.id, 'warning', m.out_title, m.out_body, 'history', 'home', '📊 مراجعة سجلي وحضوري'
      from target t cross join lateral format_personal_message('warning', t.id, t.name, t.committee, null, null, null, t.abs_cnt, null) m
      returning id, user_id, title, body
    )
    select ps.endpoint, ps.p256dh, ps.auth, i.title, i.body, '/?notif=' || i.id::text
    from ins i join push_subscriptions ps on ps.user_id = i.user_id;
    return;
  end if;

  if p_event_id is not null then
    select * into v_ev from events where id = p_event_id;
    if not found then return; end if;
    if v_role = 'head' and v_ev.target_scope not in ('ALL', 'BOARD', coalesce(v_comm, '')) then
      raise exception 'غير مسموح بإرسال إشعار لفاعلية لجنة أخرى';
    end if;
    v_dl := case when v_ev.late_time is not null then left(v_ev.late_time::text, 5) else null end;

    if p_kind = 'event_reminder' then
      insert into event_dispatches(event_id, kind, sent_by, mode, recipient_count)
      values(p_event_id, 'reminder', auth.uid(), 'manual', 0)
      on conflict (event_id, kind) do update set sent_by = auth.uid(), mode = 'manual', sent_at = now();

      return query
      with rec as (
        select p.id as uid, p.name, p.committee from profiles p
        where p.status = 'approved' and member_in_event(p.role, p.committee, v_ev.target_scope)
          and (v_role = 'high_board' or p.committee = v_comm)
      ),
      ins as (
        insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id)
        select r.uid, 'reminder', m.out_title, m.out_body, 'scan', 'home', '📷 افتح مسح QR الآن', p_event_id
        from rec r cross join lateral format_personal_message('reminder', r.uid, r.name, r.committee, v_ev.name, v_ev.place, v_dl, 0, null) m
        returning id, user_id, title, body
      )
      select ps.endpoint, ps.p256dh, ps.auth, i.title, i.body, '/?notif=' || i.id::text
      from ins i join push_subscriptions ps on ps.user_id = i.user_id;

      select count(*) into v_cnt from notifications where event_id = p_event_id and kind = 'reminder' and created_at = now();
      update event_dispatches set recipient_count = v_cnt where event_id = p_event_id and kind = 'reminder';
      perform log_audit('إرسال تذكير فاعلية', v_ev.name, 'المستلمون: ' || v_cnt::text);
      return;
    end if;

    if p_kind = 'event_rsvp_remind' then
      select ed.id into v_first_day from event_days ed where ed.event_id = p_event_id order by ed.day asc limit 1;
      if v_first_day is null then return; end if;

      v_cutoff_lbl := case
        when coalesce(v_ev.rsvp_cutoff_hours, 24) = 0 then 'قبل بداية الفاعلية'
        else 'قبل بداية الفاعلية بـ ' || coalesce(v_ev.rsvp_cutoff_hours, 24)::text || ' ساعة'
      end;

      insert into event_dispatches(event_id, kind, sent_by, mode, recipient_count)
      values(p_event_id, 'rsvp_24h', auth.uid(), 'manual', 0)
      on conflict (event_id, kind) do update set sent_by = auth.uid(), mode = 'manual', sent_at = now();

      return query
      with rec as (
        select p.id as uid, p.name, p.committee from profiles p
        where p.status = 'approved' and is_evaluated_member(p.role, p.committee)
          and member_in_event(p.role, p.committee, v_ev.target_scope)
          and (v_role = 'high_board' or p.committee = v_comm)
          and not exists (select 1 from event_rsvps rv where rv.day_id = v_first_day and rv.member_id = p.id)
      ),
      ins as (
        insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id, day_id)
        select r.uid, 'reminder', '⏳ سجّل موقف حضورك في «' || v_ev.name || '»',
          'أهلاً يا ' || coalesce(r.name, 'بطل') || ' (لجنة ' || coalesce(r.committee, 'الفريق') || ') ⚠️ لم تسجل موقفك من فاعلية «' || v_ev.name || '» (' || v_ev.start_date::text || ') بعد! لازم تختار (هحضر / هحضر متأخر بعذر / مش هحضر بسبب) ' || v_cutoff_lbl || ' حتى لا يُغلق التسجيل.',
          'calendar', 'home', '🗓️ افتح الكالندر وسجّل موقفك', p_event_id, v_first_day
        from rec r returning id, user_id, title, body
      )
      select ps.endpoint, ps.p256dh, ps.auth, i.title, i.body, '/?notif=' || i.id::text
      from ins i join push_subscriptions ps on ps.user_id = i.user_id;

      select count(*) into v_cnt from notifications where event_id = p_event_id and day_id = v_first_day and kind = 'reminder' and created_at = now();
      update event_dispatches set recipient_count = v_cnt where event_id = p_event_id and kind = 'rsvp_24h';
      perform log_audit('تنبيه من لم يسجل موقفه (' || v_cutoff_lbl || ')', v_ev.name, 'المستلمون: ' || v_cnt::text);
      return;
    end if;

    if p_kind = 'event_thanks' then
      insert into event_dispatches(event_id, kind, sent_by, mode, recipient_count)
      values(p_event_id, 'thanks', auth.uid(), 'manual', 0)
      on conflict (event_id, kind) do update set sent_by = auth.uid(), mode = 'manual', sent_at = now();

      return query
      with rec as (
        select distinct p.id as uid, p.name, p.committee
        from attendance a join event_days ed on ed.id = a.day_id and ed.event_id = p_event_id
        join profiles p on p.id = a.member_id and p.status = 'approved'
        where is_evaluated_member(p.role, p.committee) and (v_role = 'high_board' or p.committee = v_comm)
      ),
      ins as (
        insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id)
        select r.uid, 'thanks', m.out_title, m.out_body, 'history', 'home', '📜 عرض سجل الحضور والشهادات', p_event_id
        from rec r cross join lateral format_personal_message('thanks', r.uid, r.name, r.committee, v_ev.name, null, null, 0, null) m
        returning id, user_id, title, body
      )
      select ps.endpoint, ps.p256dh, ps.auth, i.title, i.body, '/?notif=' || i.id::text
      from ins i join push_subscriptions ps on ps.user_id = i.user_id;

      select count(*) into v_cnt from notifications where event_id = p_event_id and kind = 'thanks' and created_at = now();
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
        select p.id as uid, p.name, p.committee from profiles p
        where p.status = 'approved' and is_evaluated_member(p.role, p.committee)
          and member_in_event(p.role, p.committee, v_ev.target_scope)
          and (v_role = 'high_board' or p.committee = v_comm)
          and not exists (select 1 from attendance a join event_days ed on ed.id = a.day_id where ed.event_id = p_event_id and a.member_id = p.id)
          and not exists (select 1 from excused x join event_days ed on ed.id = x.day_id where ed.event_id = p_event_id and x.member_id = p.id)
      ),
      ins as (
        insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id)
        select r.uid, 'missed', m.out_title, m.out_body, 'history', 'home', '📅 عرض الفاعليات القادمة', p_event_id
        from rec r cross join lateral format_personal_message('missed', r.uid, r.name, r.committee, v_ev.name, null, null, 0, null) m
        returning id, user_id, title, body
      )
      select ps.endpoint, ps.p256dh, ps.auth, i.title, i.body, '/?notif=' || i.id::text
      from ins i join push_subscriptions ps on ps.user_id = i.user_id;

      select count(*) into v_cnt from notifications where event_id = p_event_id and kind = 'missed' and created_at = now();
      update event_dispatches set recipient_count = v_cnt where event_id = p_event_id and kind = 'missed';
      perform log_audit('إرسال رسالة تشجيع للغائبين', v_ev.name, 'المستلمون: ' || v_cnt::text);
      return;
    end if;
  end if;

  if p_kind = 'warn_3_absences' then
    return query
    with absent_counts as (
      select p.id as uid, p.name, p.committee, count(*) as abs_cnt
      from profiles p join event_days ed on ed.day < v_today join events e on e.id = ed.event_id
      left join attendance a on a.day_id = ed.id and a.member_id = p.id
      left join excused x on x.day_id = ed.id and x.member_id = p.id
      where p.status = 'approved' and is_evaluated_member(p.role, p.committee)
        and member_in_event(p.role, p.committee, e.target_scope)
        and (v_role = 'high_board' or p.committee = v_comm)
        and a.member_id is null and x.member_id is null
      group by p.id, p.name, p.committee having count(*) >= 3
    ),
    ins as (
      insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label)
      select ac.uid, 'warning', m.out_title, m.out_body, 'history', 'home', '📊 مراجعة سجلي وحضوري'
      from absent_counts ac cross join lateral format_personal_message('warning', ac.uid, ac.name, ac.committee, null, null, null, ac.abs_cnt, null) m
      returning id, user_id, title, body
    )
    select ps.endpoint, ps.p256dh, ps.auth, i.title, i.body, '/?notif=' || i.id::text
    from ins i join push_subscriptions ps on ps.user_id = i.user_id;

    perform log_audit('إرسال تحذير جماعي (3+ غيابات)', 'المتغيبون', null);
    return;
  end if;
end $$;

revoke execute on function create_event(text, text, date, date, time, time, int, text, boolean, boolean, int) from public, anon;
grant execute on function create_event(text, text, date, date, time, time, int, text, boolean, boolean, int) to authenticated;

revoke execute on function update_event(uuid, text, text, date, date, time, time, int, text, boolean, boolean, int) from public, anon;
grant execute on function update_event(uuid, text, text, date, date, time, time, int, text, boolean, boolean, int) to authenticated;

revoke execute on function my_upcoming() from public, anon;
grant execute on function my_upcoming() to authenticated;

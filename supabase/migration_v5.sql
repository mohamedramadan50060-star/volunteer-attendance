-- شغّل الملف ده في Supabase > SQL Editor لترقية قاعدة البيانات إلى v5 بدون مسح أي بيانات
create table if not exists push_subscriptions(
  endpoint text primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  p256dh text not null,
  auth text not null,
  device_id text,
  updated_at timestamptz default now()
);

create table if not exists audit_logs(
  id uuid primary key default gen_random_uuid(),
  actor_id uuid references profiles(id) on delete set null,
  actor_name text,
  action text not null,
  target_name text,
  details text,
  created_at timestamptz default now()
);

create index if not exists idx_push_subscriptions_user_id on push_subscriptions(user_id);
create index if not exists idx_audit_logs_actor_id on audit_logs(actor_id);
create index if not exists idx_audit_logs_created_at on audit_logs(created_at desc);

alter table push_subscriptions enable row level security;
alter table audit_logs enable row level security;

drop policy if exists ps_sel on push_subscriptions;
drop policy if exists ps_del on push_subscriptions;
create policy ps_sel on push_subscriptions for select to authenticated
  using (user_id = (select auth.uid()) or my_role() = 'high_board');
create policy ps_del on push_subscriptions for delete to authenticated
  using (user_id = (select auth.uid()) or my_role() = 'high_board');

drop policy if exists al_sel on audit_logs;
create policy al_sel on audit_logs for select to authenticated
  using (my_role() = 'high_board');

create or replace function log_audit(p_action text, p_target text default null, p_details text default null) returns void
language plpgsql security definer set search_path=public as $$
declare
  v_name text;
begin
  select name into v_name from profiles where id = auth.uid();
  insert into audit_logs(actor_id, actor_name, action, target_name, details)
  values(auth.uid(), coalesce(v_name, 'النظام'), p_action, p_target, p_details);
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
  p_cert boolean default false
) returns void
language plpgsql security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_ev events;
  v_target text := coalesce(p_target, 'ALL');
  v_grace int := coalesce(p_grace, 15);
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
      certificate_enabled = v_cert
  where id = p_id;

  perform log_audit('تعديل فاعلية', trim(p_name), p_start::text || ' ← ' || p_end::text);
end $$;

create or replace function delete_event(p_id uuid) returns void
language plpgsql security definer set search_path=public as $$
declare
  v_name text;
begin
  if coalesce(my_role(), '') <> 'high_board' then raise exception 'غير مسموح'; end if;
  select name into v_name from events where id = p_id;
  if not found then raise exception 'الفاعلية غير موجودة'; end if;
  delete from events where id = p_id;
  perform log_audit('حذف فاعلية', v_name, null);
end $$;

create or replace function bulk_manual_attendance(p_day uuid, p_members uuid[], p_status text) returns int
language plpgsql security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_my_comm text := my_committee();
  v_scope text;
  v_ev_name text;
  v_m uuid;
  v_m_comm text;
  v_m_role text;
  v_count int := 0;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  if p_status not in ('present', 'late', 'checkout') then raise exception 'حالة غير صحيحة'; end if;
  if p_members is null or array_length(p_members, 1) is null then raise exception 'اختر عضو واحد على الأقل'; end if;

  select e.target_scope, e.name into v_scope, v_ev_name
  from event_days ed join events e on e.id = ed.event_id where ed.id = p_day;
  if not found then raise exception 'اليوم غير موجود'; end if;

  foreach v_m in array p_members loop
    select committee, role into v_m_comm, v_m_role from profiles where id = v_m;
    if not found then continue; end if;
    if v_role = 'head' and v_m_comm is distinct from v_my_comm then continue; end if;
    if not member_in_event(v_m_role, v_m_comm, v_scope) then continue; end if;

    if p_status = 'checkout' then
      update attendance set checked_out_at = now()
      where day_id = p_day and member_id = v_m and checked_out_at is null;
      if found then v_count := v_count + 1; end if;
    else
      insert into attendance(day_id, member_id, status) values(p_day, v_m, p_status)
      on conflict (day_id, member_id) do update set status = excluded.status;
      delete from excused where day_id = p_day and member_id = v_m;
      update excuse_requests set status = 'approved', reviewed_by = auth.uid(), reviewed_at = now()
      where day_id = p_day and member_id = v_m and status = 'pending';
      v_count := v_count + 1;
    end if;
  end loop;

  perform log_audit('تسجيل حضور جماعي', v_ev_name, 'الحالة: ' || p_status || ' • العدد: ' || v_count::text);
  return v_count;
end $$;

create or replace function delete_attendance(p_day uuid, p_member uuid) returns void
language plpgsql security definer set search_path=public as $$
declare
  v_m_name text;
  v_ev_name text;
begin
  if coalesce(my_role(), '') <> 'high_board' then raise exception 'غير مسموح'; end if;
  select name into v_m_name from profiles where id = p_member;
  select e.name into v_ev_name from event_days ed join events e on e.id = ed.event_id where ed.id = p_day;
  delete from attendance where day_id = p_day and member_id = p_member;
  perform log_audit('مسح تسجيل حضور', v_m_name, 'الفاعلية: ' || coalesce(v_ev_name, ''));
end $$;

create or replace function upsert_roster_member(
  p_nid text,
  p_name text,
  p_year text,
  p_faculty text,
  p_whatsapp text,
  p_committee text
) returns void
language plpgsql security definer set search_path=public as $$
declare
  v_comm text := nullif(trim(coalesce(p_committee, '')), '');
begin
  if coalesce(my_role(), '') <> 'high_board' then raise exception 'غير مسموح'; end if;
  if p_nid !~ '^\d{14}$' then raise exception 'الرقم القومي لازم 14 رقم'; end if;
  if length(trim(coalesce(p_name, ''))) < 2 then raise exception 'اكتب الاسم بالكامل'; end if;
  if v_comm is not null and v_comm not in ('OC', 'HR', 'Media', 'High Board') then
    raise exception 'اللجنة غير صحيحة';
  end if;

  insert into roster(national_id, name, year, faculty, whatsapp, committee)
  values(p_nid, trim(p_name), nullif(trim(coalesce(p_year, '')), ''), nullif(trim(coalesce(p_faculty, '')), ''), nullif(trim(coalesce(p_whatsapp, '')), ''), v_comm)
  on conflict (national_id) do update
  set name = excluded.name,
      year = excluded.year,
      faculty = excluded.faculty,
      whatsapp = excluded.whatsapp,
      committee = excluded.committee;

  update profiles
  set name = trim(p_name),
      year = nullif(trim(coalesce(p_year, '')), ''),
      faculty = nullif(trim(coalesce(p_faculty, '')), ''),
      whatsapp = nullif(trim(coalesce(p_whatsapp, '')), ''),
      committee = v_comm
  where national_id = p_nid;

  perform log_audit('إضافة/تعديل عضو Roster', trim(p_name), 'قومي: ' || p_nid || ' • لجنة: ' || coalesce(v_comm, 'بدون'));
end $$;

create or replace function delete_roster_member(p_nid text) returns void
language plpgsql security definer set search_path=public as $$
declare
  v_name text;
begin
  if coalesce(my_role(), '') <> 'high_board' then raise exception 'غير مسموح'; end if;
  if exists (select 1 from profiles where national_id = p_nid) then
    raise exception 'العضو مسجل بحساب في التطبيق — احذف حسابه من قائمة الحسابات أولاً';
  end if;
  select name into v_name from roster where national_id = p_nid;
  if not found then raise exception 'العضو غير موجود في قاعدة البيانات'; end if;
  delete from roster where national_id = p_nid;
  perform log_audit('حذف عضو من Roster', v_name, 'قومي: ' || p_nid);
end $$;

create or replace function admin_update_profile(p_id uuid, p_role text, p_status text, p_committee text) returns void
language plpgsql security definer set search_path=public as $$
declare
  v_old profiles;
  v_comm text := nullif(trim(coalesce(p_committee, '')), '');
begin
  if coalesce(my_role(), '') <> 'high_board' then raise exception 'غير مسموح'; end if;
  select * into v_old from profiles where id = p_id;
  if not found then raise exception 'الحساب غير موجود'; end if;
  if p_role not in ('member', 'head', 'high_board') then raise exception 'الدور غير صحيح'; end if;
  if p_status not in ('pending', 'approved', 'rejected') then raise exception 'الحالة غير صحيحة'; end if;
  if v_comm is not null and v_comm not in ('OC', 'HR', 'Media', 'High Board') then raise exception 'اللجنة غير صحيحة'; end if;

  update profiles set role = p_role, status = p_status, committee = v_comm where id = p_id;
  update roster set committee = v_comm where national_id = v_old.national_id;

  perform log_audit(
    'تعديل حساب عضو',
    v_old.name,
    'الدور: ' || v_old.role || '←' || p_role || ' | الحالة: ' || v_old.status || '←' || p_status || ' | اللجنة: ' || coalesce(v_comm, 'بدون')
  );
end $$;

create or replace function admin_delete_profile(p_id uuid) returns void
language plpgsql security definer set search_path=public as $$
declare
  v_name text;
  v_nid text;
begin
  if coalesce(my_role(), '') <> 'high_board' then raise exception 'غير مسموح'; end if;
  if p_id = auth.uid() then raise exception 'لا يمكنك حذف حسابك الحالي'; end if;
  select name, national_id into v_name, v_nid from profiles where id = p_id;
  if not found then raise exception 'الحساب غير موجود'; end if;
  delete from profiles where id = p_id;
  perform log_audit('حذف حساب من التطبيق', v_name, 'قومي: ' || coalesce(v_nid, ''));
end $$;

-- إضافة Audit Log للدوال الحالية الحساسة
create or replace function manual_attendance(p_day uuid, p_member uuid, p_status text) returns void
language plpgsql security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_target_comm text;
  v_target_role text;
  v_target_name text;
  v_scope text;
  v_ev_name text;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  if p_status not in ('present', 'late', 'checkout') then raise exception 'حالة غير صحيحة'; end if;
  select committee, role, name into v_target_comm, v_target_role, v_target_name from profiles where id = p_member;
  if not found then raise exception 'العضو غير مسجل بالتطبيق بعد'; end if;
  if v_role = 'head' and v_target_comm is distinct from my_committee() then
    raise exception 'غير مسموح بتعديل حضور لجنة أخرى';
  end if;
  select e.target_scope, e.name into v_scope, v_ev_name from event_days ed join events e on e.id = ed.event_id where ed.id = p_day;
  if not member_in_event(v_target_role, v_target_comm, v_scope) then
    raise exception 'هذه الفاعلية غير مخصصة لهذا العضو';
  end if;

  if p_status = 'checkout' then
    update attendance set checked_out_at = now()
    where day_id = p_day and member_id = p_member and checked_out_at is null;
    if not found then raise exception 'لم يسجل العضو حضوره أو تم تسجيل انصرافه بالفعل'; end if;
    perform log_audit('انصراف يدوي', v_target_name, 'الفاعلية: ' || coalesce(v_ev_name, ''));
    return;
  end if;

  insert into attendance(day_id, member_id, status) values(p_day, p_member, p_status)
  on conflict (day_id, member_id) do update set status = excluded.status;
  delete from excused where day_id = p_day and member_id = p_member;
  update excuse_requests set status = 'approved', reviewed_by = auth.uid(), reviewed_at = now()
  where day_id = p_day and member_id = p_member and status = 'pending';

  perform log_audit('حضور يدوي', v_target_name, 'الفاعلية: ' || coalesce(v_ev_name, '') || ' • ' || p_status);
end $$;

create or replace function set_excused(p_day uuid, p_member uuid, p_reason text) returns void
language plpgsql security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_target_comm text;
  v_target_name text;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  select committee, name into v_target_comm, v_target_name from profiles where id = p_member;
  if v_role = 'head' and v_target_comm is distinct from my_committee() then
    raise exception 'غير مسموح بتسجيل عذر للجنة أخرى';
  end if;
  insert into excused values(p_day, p_member, p_reason, auth.uid())
  on conflict (day_id, member_id) do update set reason = excluded.reason, by = excluded.by;
  update excuse_requests set status = 'approved', reviewed_by = auth.uid(), reviewed_at = now()
  where day_id = p_day and member_id = p_member and status = 'pending';
  perform log_audit('تسجيل عذر', v_target_name, p_reason);
end $$;

create or replace function review_excuse_request(p_day uuid, p_member uuid, p_approve boolean) returns void
language plpgsql security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_target_comm text;
  v_target_name text;
  v_reason text;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  select committee, name into v_target_comm, v_target_name from profiles where id = p_member;
  if v_role = 'head' and v_target_comm is distinct from my_committee() then
    raise exception 'غير مسموح بمراجعة أعذار لجنة أخرى';
  end if;
  select reason into v_reason from excuse_requests where day_id = p_day and member_id = p_member and status = 'pending';
  if not found then raise exception 'طلب العذر غير موجود أو تمت مراجعته'; end if;
  if p_approve then
    insert into excused(day_id, member_id, reason, by) values(p_day, p_member, v_reason, auth.uid())
    on conflict (day_id, member_id) do update set reason = excluded.reason, by = excluded.by;
    update excuse_requests set status = 'approved', reviewed_by = auth.uid(), reviewed_at = now()
    where day_id = p_day and member_id = p_member;
    perform log_audit('قبول طلب عذر', v_target_name, v_reason);
  else
    update excuse_requests set status = 'rejected', reviewed_by = auth.uid(), reviewed_at = now()
    where day_id = p_day and member_id = p_member;
    perform log_audit('رفض طلب عذر', v_target_name, v_reason);
  end if;
end $$;

create or replace function review_late_request(p_day uuid, p_member uuid, p_approve boolean) returns void
language plpgsql security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_target_comm text;
  v_target_name text;
  v_reason text;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  select committee, name into v_target_comm, v_target_name from profiles where id = p_member;
  if v_role = 'head' and v_target_comm is distinct from my_committee() then
    raise exception 'غير مسموح بمراجعة طلبات لجنة أخرى';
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
    perform log_audit('موافقة تسجيل متأخر', v_target_name, v_reason);
  else
    update late_requests set status = 'rejected', reviewed_by = auth.uid(), reviewed_at = now()
    where day_id = p_day and member_id = p_member;
    perform log_audit('رفض تسجيل متأخر', v_target_name, v_reason);
  end if;
end $$;

create or replace function update_national_id(p_target_id uuid, p_new_nid text) returns void
language plpgsql security definer set search_path=public as $$
declare
  v_old_nid text;
  v_name text;
begin
  if auth.uid() is null then raise exception 'يجب تسجيل الدخول أولاً'; end if;
  if p_target_id <> auth.uid() and coalesce(my_role(), '') <> 'high_board' then
    raise exception 'غير مسموح';
  end if;
  if p_new_nid !~ '^\d{14}$' then
    raise exception 'الرقم القومي لازم 14 رقم';
  end if;
  select national_id, name into v_old_nid, v_name from profiles where id = p_target_id;
  if not found then raise exception 'الحساب غير موجود'; end if;
  if v_old_nid = p_new_nid then return; end if;
  if exists (select 1 from profiles where national_id = p_new_nid and id <> p_target_id) then
    raise exception 'الرقم القومي الجديد مسجل لحساب آخر بالفعل';
  end if;
  if exists (select 1 from roster where national_id = p_new_nid) then
    raise exception 'الرقم القومي الجديد موجود بالفعل في قاعدة البيانات لعضو آخر';
  end if;
  perform set_config('app.bypass_nid_guard', '1', true);
  update roster set national_id = p_new_nid where national_id = v_old_nid;
  perform log_audit('تعديل الرقم القومي', v_name, v_old_nid || ' ← ' || p_new_nid);
end $$;

create or replace function review_registration_request(p_req_id uuid, p_approve boolean) returns void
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
    set name = excluded.name, year = excluded.year, faculty = excluded.faculty,
        whatsapp = excluded.whatsapp, committee = excluded.committee;

    select exists (
      select 1 from auth.users where id = req.id and lower(email) = 'mohamed.ramadan50060@gmail.com'
    ) into v_is_hb;

    insert into profiles(id, national_id, name, year, faculty, whatsapp, committee, role, status)
    values(req.id, req.national_id, req.name, req.year, req.faculty, req.whatsapp,
      case when v_is_hb then coalesce(req.committee, 'High Board') else req.committee end,
      case when v_is_hb then 'high_board' else 'member' end, 'approved')
    on conflict (id) do update
    set national_id = excluded.national_id, name = excluded.name, year = excluded.year,
        faculty = excluded.faculty, whatsapp = excluded.whatsapp, committee = excluded.committee, status = 'approved';

    update registration_requests set status = 'approved', reviewed_by = auth.uid(), reviewed_at = now() where id = p_req_id;
    perform log_audit('قبول طلب انضمام وإضافة للـ Roster', req.name, 'لجنة: ' || coalesce(req.committee, '—'));
  else
    update registration_requests set status = 'rejected', reviewed_by = auth.uid(), reviewed_at = now() where id = p_req_id;
    perform log_audit('رفض طلب انضمام', req.name, 'قومي: ' || req.national_id);
  end if;
end $$;

-- دوال Web Push (VAPID)
create or replace function save_push_subscription(p_endpoint text, p_p256dh text, p_auth text, p_device_id text default null) returns void
language plpgsql security definer set search_path=public as $$
begin
  if auth.uid() is null then raise exception 'يجب تسجيل الدخول أولاً'; end if;
  insert into push_subscriptions(endpoint, user_id, p256dh, auth, device_id, updated_at)
  values(p_endpoint, auth.uid(), p_p256dh, p_auth, nullif(trim(coalesce(p_device_id, '')), ''), now())
  on conflict (endpoint) do update
  set user_id = auth.uid(),
      p256dh = excluded.p256dh,
      auth = excluded.auth,
      device_id = excluded.device_id,
      updated_at = now();
end $$;

create or replace function remove_push_subscription(p_endpoint text) returns void
language plpgsql security definer set search_path=public as $$
begin
  if auth.uid() is null then return; end if;
  delete from push_subscriptions where endpoint = p_endpoint and user_id = auth.uid();
end $$;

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
begin
  if auth.uid() is null then raise exception 'غير مسموح'; end if;

  -- طلب جديد من أي مستخدم (إشعار فوري للإدارة / الهيد)
  if p_kind in ('new_registration', 'new_excuse', 'new_late') then
    return query
    select ps.endpoint, ps.p256dh, ps.auth,
      case p_kind
        when 'new_registration' then '🔔 طلب انضمام جديد'
        when 'new_excuse' then '📩 طلب اعتذار جديد'
        else '⏰ طلب تسجيل متأخر'
      end,
      case p_kind
        when 'new_registration' then 'يوجد متطوع جديد ينتظر المراجعة والإضافة في تبويب الإدارة'
        when 'new_excuse' then 'قام عضو بتقديم عذر جديد وينتظر المراجعة في تبويب الحضور'
        else 'عضو يطلب الموافقة على التسجيل بعد مرور ساعة على الفاعلية'
      end,
      '/'
    from push_subscriptions ps
    join profiles p on p.id = ps.user_id and p.status = 'approved'
    where p.role = 'high_board'
       or (p_kind in ('new_excuse', 'new_late') and p.role = 'head' and p.committee = v_comm);
    return;
  end if;

  if coalesce(v_role, '') not in ('head', 'high_board') then
    raise exception 'غير مسموح';
  end if;

  -- إشعار لعضو محدد (قبول/رفض أو تحذير 3 غيابات)
  if p_kind in ('user_approved', 'user_warning') and p_target_user_id is not null then
    return query
    select ps.endpoint, ps.p256dh, ps.auth,
      case when p_kind = 'user_warning' then '⚠️ تنبيه هام من فريق المتطوعين' else '✅ تم تحديث حالة طلبك' end,
      case when p_kind = 'user_warning'
        then 'أهلاً ' || coalesce(p.name, 'بطل') || '، برجاء الالتزام بالحضور حتى لا تحصل على Warning Message من الـ Board وحتى لا تتعرض للفلترة من التيم.'
        else 'مبروك يا ' || coalesce(p.name, 'بطل') || '! تم اعتماد حسابك/طلبك في تطبيق فريق المتطوعين 🎉'
      end,
      '/'
    from push_subscriptions ps
    join profiles p on p.id = ps.user_id
    where ps.user_id = p_target_user_id;
    return;
  end if;

  -- إشعارات مرتبطة بفاعلية (تذكير / شكر / تشجيع الغائب)
  if p_event_id is not null then
    select * into v_ev from events where id = p_event_id;
    if not found then return; end if;

    if p_kind = 'event_reminder' then
      return query
      select ps.endpoint, ps.p256dh, ps.auth,
        '⏰ تذكير بفاعلية: ' || v_ev.name,
        'يا ' || coalesce(p.name, 'بطل') || '، عندك فاعلية «' || v_ev.name || '»' ||
        case when coalesce(v_ev.place, '') <> '' then ' في ' || v_ev.place else '' end ||
        case when v_ev.late_time is not null then ' — روح اعمل اسكان قبل الساعة ' || left(v_ev.late_time::text, 5) || ' علشان متتأخرش!' else ' — مستنيينك!' end,
        '/'
      from push_subscriptions ps
      join profiles p on p.id = ps.user_id and p.status = 'approved'
      where member_in_event(p.role, p.committee, v_ev.target_scope)
        and (v_role = 'high_board' or p.committee = v_comm);
      return;
    end if;

    if p_kind = 'event_thanks' then
      return query
      select distinct on (ps.endpoint) ps.endpoint, ps.p256dh, ps.auth,
        '🌟 شكراً لحضورك «' || v_ev.name || '»',
        case
          when p.committee = 'OC' then 'شكراً يا ' || p.name || ' 🌟 مجهودك وتنظيمك في «' || v_ev.name || '» كبطل من أبطال OC فرق جداً مع التيم!'
          when p.committee = 'HR' then 'شكراً يا ' || p.name || ' 💜 متابعتك وانضباطك في «' || v_ev.name || '» بيحافظ دايماً على روح لجنة HR!'
          when p.committee = 'Media' then 'شكراً يا ' || p.name || ' 📸 عدستك وإبداعك في «' || v_ev.name || '» يا بطل Media هما اللي بيخلدوا لحظاتنا!'
          else 'شكراً يا ' || p.name || ' 👑 حضورك ومشاركتك المميزة في «' || v_ev.name || '» فرقت جداً مع الفريق!'
        end,
        '/'
      from attendance a
      join event_days ed on ed.id = a.day_id and ed.event_id = p_event_id
      join profiles p on p.id = a.member_id and p.status = 'approved'
      join push_subscriptions ps on ps.user_id = p.id
      where v_role = 'high_board' or p.committee = v_comm;
      return;
    end if;

    if p_kind = 'event_missed' then
      return query
      select ps.endpoint, ps.p256dh, ps.auth,
        '💙 مفتقدينك في «' || v_ev.name || '»',
        'مفتقدينك جداً يا ' || p.name || ' 💙 وجودك في لجنة ' || coalesce(p.committee, 'الفريق') || ' بيفرق معانا جداً، مستنيينك تشاركنا في الفاعليات الجاية!',
        '/'
      from profiles p
      join push_subscriptions ps on ps.user_id = p.id
      where p.status = 'approved'
        and member_in_event(p.role, p.committee, v_ev.target_scope)
        and (v_role = 'high_board' or p.committee = v_comm)
        and not exists (
          select 1 from attendance a join event_days ed on ed.id = a.day_id
          where ed.event_id = p_event_id and a.member_id = p.id
        );
      return;
    end if;
  end if;

  -- تحذير جماعي لكل من وصل لـ 3 غيابات فأكثر بدون عذر
  if p_kind = 'warn_3_absences' then
    return query
    with absent_counts as (
      select p.id as uid, p.name, count(*) as abs_cnt
      from profiles p
      join event_days ed on ed.day < v_today
      join events e on e.id = ed.event_id
      left join attendance a on a.day_id = ed.id and a.member_id = p.id
      left join excused x on x.day_id = ed.id and x.member_id = p.id
      where p.status = 'approved'
        and member_in_event(p.role, p.committee, e.target_scope)
        and (v_role = 'high_board' or p.committee = v_comm)
        and a.member_id is null and x.member_id is null
      group by p.id, p.name
      having count(*) >= 3
    )
    select ps.endpoint, ps.p256dh, ps.auth,
      '⚠️ تنبيه غياب (' || ac.abs_cnt || ' مرات)',
      'تنبيه هام يا ' || ac.name || ' ⚠️ وصلت إلى ' || ac.abs_cnt || ' غيابات بدون عذر! برجاء الاهتمام حتى لا تحصل على Warning Message من الـ Board وحتى لا تتعرض للفلترة من التيم.',
      '/'
    from absent_counts ac
    join push_subscriptions ps on ps.user_id = ac.uid;
    return;
  end if;
end $$;

revoke execute on function log_audit(text, text, text) from public, anon, authenticated;
revoke execute on function update_event(uuid, text, text, date, date, time, time, int, text, boolean, boolean) from public, anon;
revoke execute on function delete_event(uuid) from public, anon;
revoke execute on function bulk_manual_attendance(uuid, uuid[], text) from public, anon;
revoke execute on function delete_attendance(uuid, uuid) from public, anon;
revoke execute on function upsert_roster_member(text, text, text, text, text, text) from public, anon;
revoke execute on function delete_roster_member(text) from public, anon;
revoke execute on function admin_update_profile(uuid, text, text, text) from public, anon;
revoke execute on function admin_delete_profile(uuid) from public, anon;
revoke execute on function save_push_subscription(text, text, text, text) from public, anon;
revoke execute on function remove_push_subscription(text) from public, anon;
revoke execute on function get_push_targets(text, uuid, uuid) from public, anon;

grant execute on function update_event(uuid, text, text, date, date, time, time, int, text, boolean, boolean) to authenticated;
grant execute on function delete_event(uuid) to authenticated;
grant execute on function bulk_manual_attendance(uuid, uuid[], text) to authenticated;
grant execute on function delete_attendance(uuid, uuid) to authenticated;
grant execute on function upsert_roster_member(text, text, text, text, text, text) to authenticated;
grant execute on function delete_roster_member(text) to authenticated;
grant execute on function admin_update_profile(uuid, text, text, text) to authenticated;
grant execute on function admin_delete_profile(uuid) to authenticated;
grant execute on function save_push_subscription(text, text, text, text) to authenticated;
grant execute on function remove_push_subscription(text) to authenticated;
grant execute on function get_push_targets(text, uuid, uuid) to authenticated;

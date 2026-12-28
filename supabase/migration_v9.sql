-- ترقية قاعدة البيانات إلى v9:
-- 1) مزامنة profiles <-> roster تلقائياً + حقل updated_at لحفظ أحدث أرقام الواتساب والبيانات
-- 2) حل مشكلة إعادة التسجيل بعد الحذف (حذف auth.users + registration_requests اليتيمة)
-- 3) نسيان كلمة المرور مع التحقق بالرقم القومي + البريد الإلكتروني
-- 4) حذف الإشعارات (منفرد / المقروءة / الكل)
-- 5) استبعاد High Board من تقييم الفريق والغياب والإنذارات (إشراف ومراقبة فقط)
-- 6) جدول الاقتراحات والشكاوي المجهولة الهوية (complaints)
-- 7) أعياد الميلاد التلقائية من الرقم القومي (team_birthdays)
-- 8) تفعيل Supabase Realtime للتحديث التفاعلي اللحظي

-- 1. إضافة updated_at ومزامنة profiles -> roster
alter table roster add column if not exists updated_at timestamptz default now();
alter table profiles add column if not exists updated_at timestamptz default now();

create or replace function touch_updated_at() returns trigger
language plpgsql security definer set search_path=public as $$
begin
  new.updated_at := now();
  return new;
end $$;

drop trigger if exists t_roster_touch on roster;
create trigger t_roster_touch before update on roster
for each row execute function touch_updated_at();

create or replace function sync_profile_to_roster() returns trigger
language plpgsql security definer set search_path=public as $$
begin
  insert into roster(national_id, name, year, faculty, whatsapp, committee, updated_at)
  values(
    new.national_id,
    new.name,
    nullif(trim(coalesce(new.year, '')), ''),
    nullif(trim(coalesce(new.faculty, '')), ''),
    nullif(trim(coalesce(new.whatsapp, '')), ''),
    new.committee,
    now()
  )
  on conflict (national_id) do update
  set name = coalesce(nullif(trim(excluded.name), ''), roster.name),
      year = coalesce(nullif(trim(excluded.year), ''), roster.year),
      faculty = coalesce(nullif(trim(excluded.faculty), ''), roster.faculty),
      whatsapp = coalesce(nullif(trim(excluded.whatsapp), ''), roster.whatsapp),
      committee = coalesce(excluded.committee, roster.committee),
      updated_at = now();
  return new;
end $$;

drop trigger if exists t_profiles_touch on profiles;
create trigger t_profiles_touch before update on profiles
for each row execute function touch_updated_at();

drop trigger if exists t_profiles_sync_roster on profiles;
create trigger t_profiles_sync_roster after insert or update on profiles
for each row execute function sync_profile_to_roster();

-- مزامنة البيانات الحالية فوراً بين profiles و roster حتى لا يضيع أي رقم واتساب أو تحديث
update roster r
set
  name = coalesce(nullif(trim(p.name), ''), r.name),
  year = coalesce(nullif(trim(p.year), ''), r.year),
  faculty = coalesce(nullif(trim(p.faculty), ''), r.faculty),
  whatsapp = coalesce(nullif(trim(p.whatsapp), ''), r.whatsapp),
  committee = coalesce(p.committee, r.committee),
  updated_at = greatest(coalesce(r.updated_at, now()), coalesce(p.updated_at, p.created_at, now()))
from profiles p
where p.national_id = r.national_id;

insert into roster(national_id, name, year, faculty, whatsapp, committee, updated_at)
select
  p.national_id, p.name, p.year, p.faculty, p.whatsapp, p.committee, coalesce(p.updated_at, p.created_at, now())
from profiles p
where not exists (select 1 from roster r where r.national_id = p.national_id);

-- تنظيف طلبات التسجيل اليتيمة والحسابات المعلقة التي حُذفت سابقاً ولم يُحذف auth.users الخاص بها
delete from registration_requests rr
where rr.status <> 'pending'
  and not exists (select 1 from profiles p where p.id = rr.id);

delete from auth.users u
where not exists (select 1 from profiles p where p.id = u.id)
  and not exists (select 1 from registration_requests rr where rr.id = u.id and rr.status = 'pending');

-- 2. سياسة حذف الإشعارات للمستخدم
drop policy if exists n_del on notifications;
create policy n_del on notifications for delete to authenticated
  using (user_id = (select auth.uid()));

-- 3. جدول الاقتراحات والشكاوي المجهولة الهوية (بدون حفظ هوية المرسل نهائياً)
create table if not exists complaints(
  id uuid primary key default gen_random_uuid(),
  committee text not null,
  hb_only boolean not null default false,
  kind text not null default 'complaint' check (kind in ('complaint', 'suggestion')),
  title text not null,
  body text not null,
  status text not null default 'new' check (status in ('new', 'reviewed', 'resolved')),
  admin_note text,
  reviewed_by_name text,
  reviewed_at timestamptz,
  created_at timestamptz default now()
);

create index if not exists idx_complaints_committee_created on complaints(committee, created_at desc);
create index if not exists idx_complaints_status on complaints(status);

alter table complaints enable row level security;

drop policy if exists cmp_sel on complaints;
create policy cmp_sel on complaints for select to authenticated
  using (
    my_role() = 'high_board'
    or (my_role() = 'head' and committee = my_committee() and hb_only = false)
  );

-- 4. دالة تحديد هل العضو يخضع للتقييم (الأعضاء والهيدات باللجان الأساسية فقط - بدون High Board)
create or replace function is_evaluated_member(p_role text, p_comm text) returns boolean
language sql immutable set search_path=public as $$
  select coalesce(p_role, 'member') <> 'high_board'
     and coalesce(p_comm, '') <> 'High Board'
$$;

-- 5. تفعيل Realtime على الجداول التفاعلية
do $$
declare
  tbl text;
  tbls text[] := array[
    'notifications', 'broadcast_logs', 'broadcast_reactions',
    'events', 'event_days', 'attendance', 'excused',
    'excuse_requests', 'late_requests', 'registration_requests',
    'profiles', 'roster', 'event_rsvps', 'complaints'
  ];
begin
  foreach tbl in array tbls loop
    if not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = tbl
    ) then
      execute format('alter publication supabase_realtime add table public.%I', tbl);
    end if;
  end loop;
end $$;

-- 6. حذف الإشعارات
create or replace function delete_notification(p_id uuid) returns void
language sql security definer set search_path=public as $$
  delete from notifications where id = p_id and user_id = (select auth.uid())
$$;

create or replace function delete_all_notifications(p_only_read boolean default false) returns int
language plpgsql security definer set search_path=public as $$
declare v_cnt int := 0;
begin
  if auth.uid() is null then raise exception 'غير مسموح'; end if;
  delete from notifications
  where user_id = auth.uid()
    and (not p_only_read or is_read = true);
  get diagnostics v_cnt = row_count;
  return v_cnt;
end $$;

-- 7. نسيان كلمة المرور وإعادة تعيينها بعد تأكيد الرقم القومي + البريد الإلكتروني
create or replace function reset_password_with_nid(
  p_email text,
  p_nid text,
  p_new_password text
) returns boolean
language plpgsql security definer set search_path=public, extensions as $$
declare
  v_email text := lower(trim(coalesce(p_email, '')));
  v_nid text := trim(coalesce(p_nid, ''));
  v_uid uuid;
  v_match_name text;
begin
  if v_email = '' or v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
    raise exception 'أدخل البريد الإلكتروني بشكل صحيح';
  end if;
  if v_nid !~ '^\d{14}$' then
    raise exception 'الرقم القومي لازم 14 رقم';
  end if;
  if length(coalesce(p_new_password, '')) < 6 then
    raise exception 'كلمة المرور الجديدة لازم 6 أحرف على الأقل';
  end if;

  select u.id into v_uid
  from auth.users u
  where lower(u.email) = v_email
  limit 1;

  if v_uid is null then
    raise exception 'البريد الإلكتروني غير مسجل في النظام';
  end if;

  select p.name into v_match_name
  from profiles p
  where p.id = v_uid and p.national_id = v_nid;

  if v_match_name is null then
    select rr.name into v_match_name
    from registration_requests rr
    where rr.id = v_uid and rr.national_id = v_nid;
  end if;

  if v_match_name is null then
    raise exception 'الرقم القومي غير مطابق لهذا البريد الإلكتروني';
  end if;

  update auth.users
  set encrypted_password = extensions.crypt(p_new_password, extensions.gen_salt('bf', 10)),
      updated_at = now()
  where id = v_uid;

  insert into audit_logs(actor_id, actor_name, actor_role, action, target_name, details)
  values(v_uid, v_match_name, 'member', 'إعادة تعيين كلمة المرور', v_match_name, 'تم التحقق بالرقم القومي');

  return true;
end $$;

-- 8. إصلاح حذف الحساب وحذف الـ Roster بحيث يتيح إعادة التسجيل فوراً بدون "موجود بالفعل"
create or replace function admin_delete_profile(p_id uuid) returns void
language plpgsql security definer set search_path=public as $$
declare
  v_name text;
  v_nid text;
begin
  if coalesce(my_role(), '') <> 'high_board' then raise exception 'غير مسموح'; end if;
  if p_id = auth.uid() then raise exception 'لا يمكنك حذف حسابك الحالي'; end if;

  select name, national_id into v_name, v_nid from profiles where id = p_id;
  if not found then
    -- إن كان طلباً معلقاً أو حساباً في auth فقط
    select name, national_id into v_name, v_nid from registration_requests where id = p_id;
  end if;

  delete from registration_requests where id = p_id or (v_nid is not null and national_id = v_nid);
  delete from profiles where id = p_id;
  delete from auth.users where id = p_id;

  perform log_audit('حذف حساب من التطبيق', coalesce(v_name, 'حساب'), 'قومي: ' || coalesce(v_nid, '—'));
end $$;

drop function if exists delete_roster_member(text);
create or replace function delete_roster_member(p_nid text, p_force boolean default false) returns void
language plpgsql security definer set search_path=public as $$
declare
  v_name text;
  v_uid uuid;
begin
  if coalesce(my_role(), '') <> 'high_board' then raise exception 'غير مسموح'; end if;
  select id into v_uid from profiles where national_id = p_nid limit 1;

  if v_uid is not null and not coalesce(p_force, false) then
    raise exception 'العضو مسجل بحساب في التطبيق — احذف حسابه من قائمة الحسابات أولاً';
  end if;

  if v_uid is not null and v_uid = auth.uid() then
    raise exception 'لا يمكنك حذف حسابك الحالي';
  end if;

  select name into v_name from roster where national_id = p_nid;
  if not found and v_uid is null then raise exception 'العضو غير موجود في قاعدة البيانات'; end if;

  if v_uid is not null then
    delete from profiles where id = v_uid;
    delete from auth.users where id = v_uid;
  end if;

  -- تنظيف أي طلبات تسجيل قديمة مرتبطة بنفس الرقم القومي أو auth.users اليتيمة لها
  delete from auth.users u
  where exists (
    select 1 from registration_requests rr
    where rr.id = u.id and rr.national_id = p_nid
  ) and not exists (select 1 from profiles p where p.id = u.id);

  delete from registration_requests where national_id = p_nid;
  delete from roster where national_id = p_nid;

  perform log_audit(
    case when p_force then 'حذف عضو وحسابه نهائياً' else 'حذف عضو من Roster' end,
    coalesce(v_name, 'عضو'),
    'قومي: ' || p_nid
  );
end $$;

create or replace function submit_registration_request(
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
  if p_committee is not null and p_committee not in ('OC', 'HR', 'Media', 'High Board') then
    raise exception 'اختر اللجنة';
  end if;
  if exists (select 1 from profiles where national_id = p_nid or id = auth.uid()) then
    raise exception 'هذا الرقم القومي أو الحساب مسجل بالفعل';
  end if;
  if exists (select 1 from roster where national_id = p_nid) then
    return register_profile(p_nid);
  end if;

  -- مسح أي طلب قديم لنفس الرقم القومي ليس له حساب فعلي في profiles
  delete from registration_requests rr
  where rr.national_id = p_nid
    and rr.id <> auth.uid()
    and not exists (select 1 from profiles p where p.id = rr.id);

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

  insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label)
  select p.id, 'request', '🔔 طلب انضمام جديد — ' || trim(p_name),
    'سجّل ' || trim(p_name) || ' (لجنة ' || coalesce(p_committee, '—') || ' • كلية ' || coalesce(trim(p_faculty), '—') || ') لأول مرة وينتظر إضافته وقبوله من تبويب الإدارة.',
    'admin', 'admin', '👥 مراجعة وقبول الطلب'
  from profiles p where p.status = 'approved' and p.role = 'high_board';

  return 'requested';
exception when unique_violation then
  raise exception 'يوجد طلب مسجل بهذا الرقم القومي بالفعل';
end $$;

-- 9. دليل قاعدة البيانات المحدّث لحظياً للتصدير والعرض (يدمج أحدث تحديثات profiles + roster)
create or replace function roster_directory() returns jsonb
language plpgsql stable security definer set search_path=public as $$
begin
  if coalesce(my_role(), '') <> 'high_board' then raise exception 'غير مسموح'; end if;
  return coalesce((
    select jsonb_agg(row_to_json(t)) from (
      select
        r.national_id,
        coalesce(nullif(trim(p.name), ''), r.name) as name,
        coalesce(nullif(trim(p.year), ''), r.year) as year,
        coalesce(nullif(trim(p.faculty), ''), r.faculty) as faculty,
        coalesce(nullif(trim(p.whatsapp), ''), nullif(trim(r.whatsapp), '')) as whatsapp,
        coalesce(p.committee, r.committee) as committee,
        coalesce(p.role, 'member') as role,
        case when p.id is null then 'unregistered' else p.status end as account_status,
        greatest(coalesce(r.updated_at, r.created_at), coalesce(p.updated_at, p.created_at), r.created_at) as updated_at
      from roster r
      left join profiles p on p.national_id = r.national_id
      order by coalesce(nullif(trim(p.name), ''), r.name) asc
    ) t
  ), '[]'::jsonb);
end $$;

-- 10. استبعاد High Board من تقييم الفريق والغيابات والإنذارات (دورهم الإشراف والمراقبة فقط)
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
      coalesce(nullif(trim(p.name), ''), r.name) as name,
      coalesce(nullif(trim(p.year), ''), r.year) as year,
      coalesce(nullif(trim(p.faculty), ''), r.faculty) as faculty,
      coalesce(nullif(trim(p.whatsapp), ''), nullif(trim(r.whatsapp), '')) as whatsapp,
      coalesce(p.committee, r.committee, 'بدون لجنة') as committee,
      coalesce(p.role, 'member') as role,
      case when p.id is null then 'unregistered' else p.status end as account_status
    from roster r
    left join profiles p on p.national_id = r.national_id
    where is_evaluated_member(p.role, coalesce(p.committee, r.committee))
      and (v_role = 'high_board' or coalesce(p.committee, r.committee) = v_comm)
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
      coalesce(a.late_excused, false) as late_excused,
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
      (select count(*) from profiles where role = 'high_board' or committee = 'High Board') as supervisors_count,
      (select count(*) from registration_requests where status = 'pending' and (v_role = 'high_board' or committee = v_comm)) as pending_requests,
      (select count(*) from excuse_requests xr join profiles p on p.id = xr.member_id
       where xr.status = 'pending' and (v_role = 'high_board' or p.committee = v_comm)) as pending_excuses,
      (select count(*) from late_requests lr join profiles p on p.id = lr.member_id
       where lr.status = 'pending' and (v_role = 'high_board' or p.committee = v_comm)) as pending_late,
      (select count(*) from complaints cmp
       where cmp.status = 'new' and (v_role = 'high_board' or (cmp.committee = v_comm and cmp.hb_only = false))) as pending_complaints,
      (select count(distinct event_id) from active_days) as total_events,
      (select count(*) from active_days) as total_days,
      count(*) filter (where st = 'present') as total_present,
      count(*) filter (where st = 'late') as total_late,
      count(*) filter (where st = 'late' and late_excused) as total_late_excused,
      count(*) filter (where st = 'late' and not late_excused) as total_late_unexcused,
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
      count(*) filter (where g.st = 'late' and g.late_excused) as late_excused,
      count(*) filter (where g.st = 'late' and not g.late_excused) as late_unexcused,
      count(*) filter (where g.st = 'excused') as excused,
      count(*) filter (where g.st = 'absent') as absent,
      coalesce(round(sum(g.hrs), 1), 0) as hours,
      case
        when count(*) filter (where g.st in ('present','late','excused','absent')) = 0 then 0
        else round(
          100.0 * (
            count(*) filter (where g.st = 'present' or (g.st = 'late' and g.late_excused))
            + 0.5 * count(*) filter (where g.st = 'late' and not g.late_excused)
          ) / count(*) filter (where g.st in ('present','late','excused','absent'))
        )::int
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
        else round(
          100.0 * (
            count(*) filter (where g.st = 'present' or (g.st = 'late' and g.late_excused))
            + 0.5 * count(*) filter (where g.st = 'late' and not g.late_excused)
          ) / count(*) filter (where g.st in ('present','late','excused','absent'))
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
      m.national_id, m.name, m.committee, m.faculty, m.year, m.whatsapp, m.role, m.account_status,
      count(*) filter (where g.st = 'present') as present,
      count(*) filter (where g.st = 'late') as late,
      count(*) filter (where g.st = 'late' and g.late_excused) as late_excused,
      count(*) filter (where g.st = 'late' and not g.late_excused) as late_unexcused,
      count(*) filter (where g.st = 'excused') as excused,
      count(*) filter (where g.st = 'absent') as absent,
      coalesce(round(sum(g.hrs), 1), 0) as hours,
      calc_points(
        count(*) filter (where g.st = 'present'),
        count(*) filter (where g.st = 'late' and g.late_excused),
        count(*) filter (where g.st = 'late' and not g.late_excused),
        count(*) filter (where g.st = 'absent'),
        coalesce(sum(g.hrs), 0)
      ) as points,
      case
        when count(*) filter (where g.st in ('present','late','excused','absent')) = 0 then 0
        else round(
          100.0 * (
            count(*) filter (where g.st = 'present' or (g.st = 'late' and g.late_excused))
            + 0.5 * count(*) filter (where g.st = 'late' and not g.late_excused)
          ) / count(*) filter (where g.st in ('present','late','excused','absent'))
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

create or replace function day_report(p_day uuid) returns table(
  member_id uuid, national_id text, name text, year text, faculty text, whatsapp text,
  committee text, role text, status text, scanned_at timestamptz, checked_out_at timestamptz,
  hours numeric, reason text, excuse_request_status text, excuse_request_reason text,
  late_reason text, late_excused boolean, late_request_status text, late_request_reason text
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
    p.id, r.national_id,
    coalesce(nullif(trim(p.name), ''), r.name),
    coalesce(nullif(trim(p.year), ''), r.year),
    coalesce(nullif(trim(p.faculty), ''), r.faculty),
    coalesce(nullif(trim(p.whatsapp), ''), nullif(trim(r.whatsapp), '')),
    coalesce(p.committee, r.committee),
    coalesce(p.role, 'member'),
    case when a.status is not null then a.status when x.member_id is not null then 'excused' else 'absent' end,
    a.scanned_at, a.checked_out_at,
    case when a.checked_out_at is not null and a.scanned_at is not null
         then round(extract(epoch from (a.checked_out_at - a.scanned_at)) / 3600.0, 2) else 0 end,
    x.reason, xr.status, xr.reason, a.late_reason, coalesce(a.late_excused, false), lr.status, lr.reason
  from roster r
  left join profiles p on p.national_id = r.national_id
  left join attendance a on a.day_id = p_day and a.member_id = p.id
  left join excused x on x.day_id = p_day and x.member_id = p.id
  left join excuse_requests xr on xr.day_id = p_day and xr.member_id = p.id
  left join late_requests lr on lr.day_id = p_day and lr.member_id = p.id
  where is_evaluated_member(p.role, coalesce(p.committee, r.committee))
    and (v_role = 'high_board' or coalesce(p.committee, r.committee) = v_comm)
    and member_in_event(coalesce(p.role, 'member'), coalesce(p.committee, r.committee), v_scope)
  order by 7 nulls last, 3;
end $$;

create or replace function event_report(p_event uuid) returns jsonb
language plpgsql stable security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_comm text := case when my_role() = 'head' then my_committee() else null end;
  v_today date := (now() at time zone 'Africa/Cairo')::date;
  v_ev jsonb; v_scope text; v_days jsonb; v_members jsonb;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  select to_jsonb(e), e.target_scope into v_ev, v_scope from events e where e.id = p_event;
  if v_ev is null then raise exception 'الفاعلية غير موجودة'; end if;
  if v_role = 'head' and v_scope not in ('ALL', coalesce(v_comm, '')) then
    raise exception 'غير مسموح بعرض كشف فاعلية لجنة أخرى';
  end if;

  select coalesce(jsonb_agg(jsonb_build_object('id', ed.id, 'day', ed.day, 'certificate_enabled', ed.certificate_enabled) order by ed.day), '[]'::jsonb)
  into v_days from event_days ed where ed.event_id = p_event;

  with scoped as (
    select
      r.national_id, p.id as profile_id,
      coalesce(nullif(trim(p.name), ''), r.name) as name,
      coalesce(nullif(trim(p.year), ''), r.year) as year,
      coalesce(nullif(trim(p.faculty), ''), r.faculty) as faculty,
      coalesce(nullif(trim(p.whatsapp), ''), nullif(trim(r.whatsapp), '')) as whatsapp,
      coalesce(p.committee, r.committee, 'بدون لجنة') as committee,
      coalesce(p.role, 'member') as role,
      case when p.id is null then 'unregistered' else p.status end as account_status
    from roster r
    left join profiles p on p.national_id = r.national_id
    where is_evaluated_member(p.role, coalesce(p.committee, r.committee))
      and (v_role = 'high_board' or coalesce(p.committee, r.committee) = v_comm)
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
      coalesce(a.late_excused, false) as late_excused, a.scanned_at, a.checked_out_at,
      case when a.checked_out_at is not null and a.scanned_at is not null
           then round(extract(epoch from (a.checked_out_at - a.scanned_at)) / 3600.0, 2) else 0 end as hrs,
      coalesce(x.reason, a.late_reason) as reason
    from scoped s cross join event_days ed join events e on e.id = ed.event_id
    left join attendance a on a.day_id = ed.id and a.member_id = s.profile_id
    left join excused x on x.day_id = ed.id and x.member_id = s.profile_id
    where ed.event_id = p_event
  ),
  agg as (
    select
      national_id, name, year, faculty, whatsapp, committee, account_status,
      count(*) filter (where st = 'present') as present,
      count(*) filter (where st = 'late') as late,
      count(*) filter (where st = 'late' and late_excused) as late_excused,
      count(*) filter (where st = 'late' and not late_excused) as late_unexcused,
      count(*) filter (where st = 'excused') as excused,
      count(*) filter (where st = 'absent') as absent,
      coalesce(round(sum(hrs), 2), 0) as hours,
      calc_points(
        count(*) filter (where st = 'present'),
        count(*) filter (where st = 'late' and late_excused),
        count(*) filter (where st = 'late' and not late_excused),
        count(*) filter (where st = 'absent'),
        coalesce(sum(hrs), 0)
      ) as points,
      case
        when count(*) filter (where st in ('present','late','excused','absent')) = 0 then 0
        else round(
          100.0 * (
            count(*) filter (where st = 'present' or (st = 'late' and late_excused))
            + 0.5 * count(*) filter (where st = 'late' and not late_excused)
          ) / count(*) filter (where st in ('present','late','excused','absent'))
        )::int
      end as rate,
      jsonb_object_agg(
        day_id::text,
        jsonb_build_object('status', st, 'late_excused', late_excused, 'scanned_at', scanned_at, 'checked_out_at', checked_out_at, 'hours', hrs, 'reason', reason)
      ) as days_map
    from per_day
    group by national_id, name, year, faculty, whatsapp, committee, account_status
    order by committee, name
  )
  select coalesce(jsonb_agg(to_jsonb(a)), '[]'::jsonb) into v_members from agg a;
  return jsonb_build_object('event', v_ev, 'days', v_days, 'members', v_members);
end $$;

create or replace function event_rsvp_list(p_day uuid) returns jsonb
language plpgsql stable security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_comm text := case when my_role() = 'head' then my_committee() else null end;
  v_day_row record; v_members jsonb; v_summary jsonb;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  select ed.id as day_id, ed.day, e.id as event_id, e.name as event_name, e.place, e.start_time, e.end_time, e.target_scope
  into v_day_row from event_days ed join events e on e.id = ed.event_id where ed.id = p_day;
  if not found then raise exception 'اليوم غير موجود'; end if;
  if v_role = 'head' and v_day_row.target_scope not in ('ALL', coalesce(v_comm, '')) then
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
      rv.updated_at as rsvp_at, xr.status as excuse_status
    from roster r
    left join profiles p on p.national_id = r.national_id
    left join event_rsvps rv on rv.day_id = p_day and rv.member_id = p.id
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
    'going', count(*) filter (where rsvp_status = 'going'),
    'late', count(*) filter (where rsvp_status = 'late'),
    'absent', count(*) filter (where rsvp_status = 'absent'),
    'no_response', count(*) filter (where rsvp_status = 'none')
  ), coalesce(jsonb_agg(to_jsonb(scoped)), '[]'::jsonb) into v_summary, v_members from scoped;
  return jsonb_build_object('day', to_jsonb(v_day_row), 'summary', v_summary, 'members', v_members);
end $$;

-- عدم احتساب High Board في الغيابات الآلية أو تحذيرات الـ 3 غيابات
create or replace function my_history() returns table(
  day_id uuid, event_id uuid, event_name text, place text, day date, start_time time, end_time time,
  grace_minutes int, late_time time, target_scope text, track_checkout boolean, certificate_enabled boolean,
  status text, scanned_at timestamptz, checked_out_at timestamptz, hours numeric, points int,
  excuse_status text, excuse_reason text, late_reason text, late_excused boolean, late_request_status text
)
language sql stable security definer set search_path=public as $$
  select
    d.id, e.id, e.name, e.place, d.day, e.start_time, e.end_time, e.grace_minutes, e.late_time,
    e.target_scope, e.track_checkout, d.certificate_enabled,
    case
      when not is_evaluated_member(my_role(), my_committee()) then coalesce(a.status, 'open')
      when a.status is not null then a.status
      when x.member_id is not null then 'excused'
      when d.day < (now() at time zone 'Africa/Cairo')::date then 'absent'
      when d.day = (now() at time zone 'Africa/Cairo')::date and e.end_time is not null and (now() at time zone 'Africa/Cairo')::time > e.end_time then 'absent'
      else 'open'
    end,
    a.scanned_at, a.checked_out_at,
    case when a.checked_out_at is not null and a.scanned_at is not null
         then round(extract(epoch from (a.checked_out_at - a.scanned_at)) / 3600.0, 2) else 0 end,
    case when not is_evaluated_member(my_role(), my_committee()) then 0 else calc_points(
      case when a.status = 'present' then 1 else 0 end,
      case when a.status = 'late' and coalesce(a.late_excused, false) then 1 else 0 end,
      case when a.status = 'late' and not coalesce(a.late_excused, false) then 1 else 0 end,
      case when a.status is null and x.member_id is null
           and (d.day < (now() at time zone 'Africa/Cairo')::date
                or (d.day = (now() at time zone 'Africa/Cairo')::date and e.end_time is not null and (now() at time zone 'Africa/Cairo')::time > e.end_time))
           then 1 else 0 end,
      case when a.checked_out_at is not null and a.scanned_at is not null
           then round(extract(epoch from (a.checked_out_at - a.scanned_at)) / 3600.0, 2) else 0 end
    ) end,
    case when x.member_id is not null then 'approved' else xr.status end,
    coalesce(x.reason, xr.reason), a.late_reason, coalesce(a.late_excused, false), lr.status
  from event_days d join events e on e.id = d.event_id
  left join attendance a on a.day_id = d.id and a.member_id = (select auth.uid())
  left join excused x on x.day_id = d.id and x.member_id = (select auth.uid())
  left join excuse_requests xr on xr.day_id = d.id and xr.member_id = (select auth.uid())
  left join late_requests lr on lr.day_id = d.id and lr.member_id = (select auth.uid())
  where d.day <= (now() at time zone 'Africa/Cairo')::date
    and my_role() is not null
    and member_in_event(my_role(), my_committee(), e.target_scope)
  order by d.day desc, a.scanned_at desc
$$;

create or replace function process_auto_event_messages() returns jsonb
language plpgsql security definer set search_path=public as $$
declare
  cairo timestamp := now() at time zone 'Africa/Cairo';
  v_ev record; v_cnt int;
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
    where (e.start_date + coalesce(e.start_time, time '09:00:00'))::timestamp > (cairo + interval '24 hours')
      and (e.start_date + coalesce(e.start_time, time '09:00:00'))::timestamp <= (cairo + interval '48 hours')
  loop
    if v_ev.first_day_id is null then continue; end if;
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
        select r.uid, 'reminder', '⏳ سجّل موقف حضورك في «' || v_ev.name || '» قبل 24 ساعة',
          'أهلاً يا ' || coalesce(r.name, 'بطل') || ' (لجنة ' || coalesce(r.committee, 'الفريق') || ') ⚠️ لم تسجل موقفك من فاعلية «' || v_ev.name || '» (' || v_ev.start_date::text || ') بعد! لازم تختار (هحضر / هحضر متأخر بعذر / مش هحضر بسبب) قبل بداية الفاعلية بـ 24 ساعة حتى يُقبل منك.',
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

-- 11. صفحة أعياد الميلاد التلقائية من الرقم القومي المصري (14 رقم) للـ High Board و Heads
create or replace function team_birthdays() returns jsonb
language plpgsql stable security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_comm text := case when my_role() = 'head' then my_committee() else null end;
  v_today date := (now() at time zone 'Africa/Cairo')::date;
  v_cur_year int := extract(year from v_today)::int;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;

  return coalesce((
    select jsonb_agg(row_to_json(t)) from (
      with parsed as (
        select
          r.national_id,
          coalesce(nullif(trim(p.name), ''), r.name) as name,
          coalesce(p.committee, r.committee, 'بدون لجنة') as committee,
          coalesce(p.role, 'member') as role,
          coalesce(nullif(trim(p.faculty), ''), r.faculty) as faculty,
          coalesce(nullif(trim(p.year), ''), r.year) as year,
          coalesce(nullif(trim(p.whatsapp), ''), nullif(trim(r.whatsapp), '')) as whatsapp,
          (case when left(r.national_id, 1) = '2' then 1900 else 2000 end + substring(r.national_id, 2, 2)::int) as birth_year,
          substring(r.national_id, 4, 2)::int as birth_month,
          substring(r.national_id, 6, 2)::int as birth_day
        from roster r
        left join profiles p on p.national_id = r.national_id
        where r.national_id ~ '^[23]\d{13}$'
          and substring(r.national_id, 4, 2)::int between 1 and 12
          and substring(r.national_id, 6, 2)::int between 1 and 31
          and (v_role = 'high_board' or coalesce(p.committee, r.committee) = v_comm)
      ),
      calc as (
        select *,
          make_date(
            v_cur_year,
            birth_month,
            least(birth_day, extract(day from (date_trunc('month', make_date(v_cur_year, birth_month, 1)) + interval '1 month - 1 day'))::int)
          ) as this_yr_bday
        from parsed
      ),
      upcoming as (
        select *,
          case
            when this_yr_bday >= v_today then this_yr_bday
            else make_date(
              v_cur_year + 1,
              birth_month,
              least(birth_day, extract(day from (date_trunc('month', make_date(v_cur_year + 1, birth_month, 1)) + interval '1 month - 1 day'))::int)
            )
          end as next_bday
        from calc
      )
      select
        national_id, name, committee, role, faculty, year, whatsapp,
        birth_year, birth_month, birth_day,
        next_bday::text as next_birthday,
        (next_bday - v_today)::int as days_until,
        (extract(year from next_bday)::int - birth_year) as age_turning
      from upcoming
      order by (next_bday - v_today) asc, birth_month asc, birth_day asc, name asc
    ) t
  ), '[]'::jsonb);
end $$;

-- 12. منظومة الاقتراحات والشكاوي المجهولة الهوية
create or replace function submit_complaint(
  p_kind text,
  p_title text,
  p_body text,
  p_hb_only boolean default false
) returns uuid
language plpgsql security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_comm text := coalesce(my_committee(), 'عام');
  v_kind text := case when p_kind = 'suggestion' then 'suggestion' else 'complaint' end;
  v_title text := trim(coalesce(p_title, ''));
  v_body text := trim(coalesce(p_body, ''));
  v_hb_only boolean := coalesce(p_hb_only, false);
  v_id uuid;
  v_lbl text;
begin
  if v_role is null then raise exception 'حسابك غير مفعل'; end if;
  if length(v_title) < 3 then raise exception 'اكتب عنواناً واضحاً (3 أحرف على الأقل)'; end if;
  if length(v_body) < 5 then raise exception 'اكتب التفاصيل بوضوح (5 أحرف على الأقل)'; end if;

  -- بدون حفظ auth.uid() أو أي بيانات شخصية لضمان السرية الكاملة 100%
  insert into complaints(committee, hb_only, kind, title, body, status)
  values(v_comm, v_hb_only, v_kind, v_title, v_body, 'new')
  returning id into v_id;

  v_lbl := case when v_kind = 'suggestion' then '💡 اقتراح جديد' else '📩 شكوى جديدة' end;

  insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label)
  select
    p.id,
    'request',
    v_lbl || ' (مجهول الهوية) — لجنة ' || v_comm,
    'ورد ' || case when v_kind = 'suggestion' then 'اقتراح' else 'شكوى مجهولة الهوية' end ||
    ' من لجنة ' || v_comm || ': «' || v_title || '»' || E'\n\nافتح تبويب الاقتراحات والشكاوي للمراجعة والرد.',
    'complaints',
    'complaints',
    '📩 فتح الاقتراحات والشكاوي'
  from profiles p
  where p.status = 'approved'
    and (
      p.role = 'high_board'
      or (not v_hb_only and p.role = 'head' and p.committee = v_comm)
    );

  return v_id;
end $$;

create or replace function list_complaints() returns jsonb
language plpgsql stable security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_comm text := my_committee();
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;

  return coalesce((
    select jsonb_agg(row_to_json(t)) from (
      select id, committee, hb_only, kind, title, body, status, admin_note, reviewed_by_name, reviewed_at, created_at
      from complaints
      where v_role = 'high_board'
         or (v_role = 'head' and committee = v_comm and hb_only = false)
      order by
        case status when 'new' then 0 when 'reviewed' then 1 else 2 end,
        created_at desc
    ) t
  ), '[]'::jsonb);
end $$;

create or replace function check_my_complaints(p_ids uuid[]) returns jsonb
language sql stable security definer set search_path=public as $$
  select coalesce((
    select jsonb_agg(row_to_json(t)) from (
      select id, committee, hb_only, kind, title, body, status, admin_note, reviewed_at, created_at
      from complaints
      where my_role() is not null
        and id = any(coalesce(p_ids, array[]::uuid[]))
      order by created_at desc
    ) t
  ), '[]'::jsonb)
$$;

create or replace function update_complaint_status(
  p_id uuid,
  p_status text,
  p_admin_note text default null
) returns void
language plpgsql security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_comm text := my_committee();
  v_cmp complaints;
  v_actor text;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  if p_status not in ('new', 'reviewed', 'resolved') then raise exception 'حالة غير صحيحة'; end if;

  select * into v_cmp from complaints where id = p_id;
  if not found then raise exception 'السجل غير موجود'; end if;

  if v_role = 'head' and (v_cmp.committee is distinct from v_comm or v_cmp.hb_only) then
    raise exception 'غير مسموح بتعديل شكوى لجنة أخرى';
  end if;

  select name into v_actor from profiles where id = auth.uid();

  update complaints
  set status = p_status,
      admin_note = coalesce(nullif(trim(coalesce(p_admin_note, '')), ''), admin_note),
      reviewed_by_name = coalesce(v_actor, 'الإدارة'),
      reviewed_at = now()
  where id = p_id;

  perform log_audit(
    case p_status when 'reviewed' then 'مراجعة شكوى/اقتراح' when 'resolved' then 'حل شكوى/اقتراح' else 'إعادة فتح شكوى' end,
    'لجنة ' || v_cmp.committee,
    v_cmp.title
  );
end $$;

create or replace function delete_complaint(p_id uuid) returns void
language plpgsql security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_comm text := my_committee();
  v_cmp complaints;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  select * into v_cmp from complaints where id = p_id;
  if not found then raise exception 'السجل غير موجود'; end if;
  if v_role = 'head' and (v_cmp.committee is distinct from v_comm or v_cmp.hb_only) then
    raise exception 'غير مسموح بمسح شكوى لجنة أخرى';
  end if;
  delete from complaints where id = p_id;
  perform log_audit('مسح شكوى/اقتراح', 'لجنة ' || v_cmp.committee, v_cmp.title);
end $$;

-- 13. تحديث get_push_targets لدعم الشكاوى واستبعاد High Board من الغيابات والإنذارات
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
        select r.uid, 'reminder', '⏳ سجّل موقف حضورك في «' || v_ev.name || '» قبل 24 ساعة',
          'أهلاً يا ' || coalesce(r.name, 'بطل') || ' (لجنة ' || coalesce(r.committee, 'الفريق') || ') ⚠️ لم تسجل موقفك من فاعلية «' || v_ev.name || '» (' || v_ev.start_date::text || ') بعد! لازم تختار (هحضر / هحضر متأخر بعذر / مش هحضر بسبب) قبل بداية الفاعلية بـ 24 ساعة حتى يُقبل منك.',
          'calendar', 'home', '🗓️ افتح الكالندر وسجّل موقفك', p_event_id, v_first_day
        from rec r returning id, user_id, title, body
      )
      select ps.endpoint, ps.p256dh, ps.auth, i.title, i.body, '/?notif=' || i.id::text
      from ins i join push_subscriptions ps on ps.user_id = i.user_id;

      select count(*) into v_cnt from notifications where event_id = p_event_id and day_id = v_first_day and kind = 'reminder' and created_at = now();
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

-- صلاحيات الدوال الجديدة
create or replace function cleanup_push_endpoints(p_endpoints text[]) returns void
language plpgsql security definer set search_path=public as $$
begin
  if auth.uid() is null or p_endpoints is null or array_length(p_endpoints, 1) is null then return; end if;
  delete from push_subscriptions where endpoint = any(p_endpoints);
end $$;

revoke execute on function cleanup_push_endpoints(text[]) from public, anon;
grant execute on function cleanup_push_endpoints(text[]) to authenticated;
revoke execute on function is_evaluated_member(text, text) from public, anon;
revoke execute on function touch_updated_at() from public, anon, authenticated;
revoke execute on function sync_profile_to_roster() from public, anon, authenticated;
revoke execute on function delete_notification(uuid) from public, anon;
revoke execute on function delete_all_notifications(boolean) from public, anon;
revoke execute on function delete_roster_member(text, boolean) from public, anon;
revoke execute on function roster_directory() from public, anon;
revoke execute on function team_birthdays() from public, anon;
revoke execute on function submit_complaint(text, text, text, boolean) from public, anon;
revoke execute on function list_complaints() from public, anon;
revoke execute on function check_my_complaints(uuid[]) from public, anon;
revoke execute on function update_complaint_status(uuid, text, text) from public, anon;
revoke execute on function delete_complaint(uuid) from public, anon;

-- reset_password_with_nid متاح قبل تسجيل الدخول (anon) وبعده (authenticated) بعد التحقق الصارم بالبريد والرقم القومي
revoke execute on function reset_password_with_nid(text, text, text) from public;
grant execute on function reset_password_with_nid(text, text, text) to anon, authenticated;

grant execute on function is_evaluated_member(text, text) to authenticated;
grant execute on function delete_notification(uuid) to authenticated;
grant execute on function delete_all_notifications(boolean) to authenticated;
grant execute on function delete_roster_member(text, boolean) to authenticated;
grant execute on function roster_directory() to authenticated;
grant execute on function team_birthdays() to authenticated;
grant execute on function submit_complaint(text, text, text, boolean) to authenticated;
grant execute on function list_complaints() to authenticated;
grant execute on function check_my_complaints(uuid[]) to authenticated;
grant execute on function update_complaint_status(uuid, text, text) to authenticated;
grant execute on function delete_complaint(uuid) to authenticated;

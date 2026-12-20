-- شغّل الملف ده كله في Supabase > SQL Editor لإنشاء قاعدة البيانات من البداية
create table roster(
  national_id text primary key,
  name text not null,
  year text,
  faculty text,
  whatsapp text,
  committee text check (committee in ('OC','HR','Media','High Board'))
);

create table profiles(
  id uuid primary key references auth.users on delete cascade,
  national_id text unique not null references roster(national_id) on update cascade,
  name text,
  year text,
  faculty text,
  whatsapp text,
  committee text check (committee in ('OC','HR','Media','High Board')),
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
  committee text check (committee in ('OC','HR','Media','High Board')),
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
  start_time time,
  end_time time,
  grace_minutes int not null default 15 check (grace_minutes in (0, 15, 30)),
  late_time time,
  target_scope text not null default 'ALL' check (target_scope in ('ALL','OC','HR','Media','BOARD')),
  track_checkout boolean not null default false,
  certificate_enabled boolean not null default false,
  created_by uuid references profiles(id) on delete set null,
  created_at timestamptz default now()
);

create table event_days(
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references events on delete cascade,
  day date not null,
  certificate_enabled boolean not null default false,
  unique(event_id, day)
);

create table qr_tokens(
  token text primary key,
  day_id uuid not null references event_days on delete cascade,
  kind text not null default 'in' check (kind in ('in','out')),
  expires_at timestamptz not null
);

create table attendance(
  day_id uuid references event_days on delete cascade,
  member_id uuid references profiles on delete cascade,
  scanned_at timestamptz default now(),
  checked_out_at timestamptz,
  status text not null check (status in ('present','late')),
  device_id text,
  late_reason text,
  primary key(day_id, member_id)
);

create table excused(
  day_id uuid references event_days on delete cascade,
  member_id uuid references profiles on delete cascade,
  reason text not null,
  by uuid references profiles(id) on delete set null,
  primary key(day_id, member_id)
);

create table excuse_requests(
  day_id uuid references event_days on delete cascade,
  member_id uuid references profiles on delete cascade,
  reason text not null,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  reviewed_by uuid references profiles(id) on delete set null,
  reviewed_at timestamptz,
  created_at timestamptz default now(),
  primary key(day_id, member_id)
);

create table late_requests(
  day_id uuid references event_days on delete cascade,
  member_id uuid references profiles on delete cascade,
  reason text not null,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  reviewed_by uuid references profiles(id) on delete set null,
  reviewed_at timestamptz,
  created_at timestamptz default now(),
  primary key(day_id, member_id)
);

create table push_subscriptions(
  endpoint text primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  p256dh text not null,
  auth text not null,
  device_id text,
  updated_at timestamptz default now()
);

create table audit_logs(
  id uuid primary key default gen_random_uuid(),
  actor_id uuid references profiles(id) on delete set null,
  actor_name text,
  action text not null,
  target_name text,
  details text,
  created_at timestamptz default now()
);

-- فهارس لتسريع الاستعلامات
create index idx_attendance_member_id on attendance(member_id);
create index idx_events_created_by on events(created_by);
create index idx_excused_member_id on excused(member_id);
create index idx_excused_by on excused(by);
create index idx_qr_tokens_day_id on qr_tokens(day_id);
create index idx_reg_requests_reviewed_by on registration_requests(reviewed_by);
create index idx_excuse_requests_member_id on excuse_requests(member_id);
create index idx_excuse_requests_reviewed_by on excuse_requests(reviewed_by);
create index idx_late_requests_member_id on late_requests(member_id);
create index idx_late_requests_reviewed_by on late_requests(reviewed_by);
create index idx_push_subscriptions_user_id on push_subscriptions(user_id);
create index idx_audit_logs_actor_id on audit_logs(actor_id);
create index idx_audit_logs_created_at on audit_logs(created_at desc);

-- بيانات High Board الأساسية
insert into roster(national_id, name, year, faculty, whatsapp, committee)
values ('30105010201693', 'محمد رمضان عطية', 'الرابعة', 'الزراعة', null, 'High Board')
on conflict (national_id) do update
set name = excluded.name, year = excluded.year, faculty = excluded.faculty, committee = excluded.committee;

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

create function member_in_event(p_role text, p_comm text, p_scope text) returns boolean
language sql immutable as $$
  select case
    when coalesce(p_scope, 'ALL') = 'ALL' then true
    when p_scope = 'BOARD' then (coalesce(p_role, 'member') in ('head', 'high_board') or p_comm = 'High Board')
    else p_comm = p_scope
  end
$$;

alter table roster enable row level security;
alter table profiles enable row level security;
alter table registration_requests enable row level security;
alter table events enable row level security;
alter table event_days enable row level security;
alter table qr_tokens enable row level security;
alter table attendance enable row level security;
alter table excused enable row level security;
alter table excuse_requests enable row level security;
alter table late_requests enable row level security;
alter table push_subscriptions enable row level security;
alter table audit_logs enable row level security;

-- سياسات موحدة بدون تكرار لكل عملية
create policy r_hb_all on roster for all to authenticated
  using (my_role() = 'high_board') with check (my_role() = 'high_board');

create policy p_sel on profiles for select to authenticated
  using (
    id = (select auth.uid())
    or my_role() = 'high_board'
    or (my_role() = 'head' and committee = my_committee())
  );
create policy p_ins on profiles for insert to authenticated
  with check (my_role() = 'high_board');
create policy p_upd on profiles for update to authenticated
  using (id = (select auth.uid()) or my_role() = 'high_board')
  with check (id = (select auth.uid()) or my_role() = 'high_board');
create policy p_del on profiles for delete to authenticated
  using (my_role() = 'high_board');

create policy rr_sel on registration_requests for select to authenticated
  using (id = (select auth.uid()) or my_role() = 'high_board');
create policy rr_ins on registration_requests for insert to authenticated
  with check (my_role() = 'high_board');
create policy rr_upd on registration_requests for update to authenticated
  using (my_role() = 'high_board') with check (my_role() = 'high_board');
create policy rr_del on registration_requests for delete to authenticated
  using (my_role() = 'high_board');

create policy e_sel on events for select to authenticated
  using (my_role() is not null);
create policy e_ins on events for insert to authenticated
  with check (my_role() = 'high_board');
create policy e_upd on events for update to authenticated
  using (my_role() = 'high_board') with check (my_role() = 'high_board');
create policy e_del on events for delete to authenticated
  using (my_role() = 'high_board');

create policy d_sel on event_days for select to authenticated
  using (my_role() is not null);
create policy d_ins on event_days for insert to authenticated
  with check (my_role() = 'high_board');
create policy d_upd on event_days for update to authenticated
  using (my_role() = 'high_board') with check (my_role() = 'high_board');
create policy d_del on event_days for delete to authenticated
  using (my_role() = 'high_board');

create policy a_sel on attendance for select to authenticated
  using (
    member_id = (select auth.uid())
    or my_role() = 'high_board'
    or (my_role() = 'head' and exists (
      select 1 from profiles p where p.id = attendance.member_id and p.committee = my_committee()
    ))
  );
create policy a_ins on attendance for insert to authenticated
  with check (my_role() = 'high_board');
create policy a_upd on attendance for update to authenticated
  using (my_role() = 'high_board') with check (my_role() = 'high_board');
create policy a_del on attendance for delete to authenticated
  using (my_role() = 'high_board');

create policy x_sel on excused for select to authenticated
  using (
    member_id = (select auth.uid())
    or my_role() = 'high_board'
    or (my_role() = 'head' and exists (
      select 1 from profiles p where p.id = excused.member_id and p.committee = my_committee()
    ))
  );
create policy x_ins on excused for insert to authenticated
  with check (my_role() = 'high_board');
create policy x_upd on excused for update to authenticated
  using (my_role() = 'high_board') with check (my_role() = 'high_board');
create policy x_del on excused for delete to authenticated
  using (my_role() = 'high_board');

create policy xr_sel on excuse_requests for select to authenticated
  using (
    member_id = (select auth.uid())
    or my_role() = 'high_board'
    or (my_role() = 'head' and exists (
      select 1 from profiles p where p.id = excuse_requests.member_id and p.committee = my_committee()
    ))
  );
create policy xr_del on excuse_requests for delete to authenticated
  using (my_role() = 'high_board');

create policy lr_sel on late_requests for select to authenticated
  using (
    member_id = (select auth.uid())
    or my_role() = 'high_board'
    or (my_role() = 'head' and exists (
      select 1 from profiles p where p.id = late_requests.member_id and p.committee = my_committee()
    ))
  );
create policy lr_del on late_requests for delete to authenticated
  using (my_role() = 'high_board');

create policy ps_sel on push_subscriptions for select to authenticated
  using (user_id = (select auth.uid()) or my_role() = 'high_board');
create policy ps_del on push_subscriptions for delete to authenticated
  using (user_id = (select auth.uid()) or my_role() = 'high_board');

create policy al_sel on audit_logs for select to authenticated
  using (my_role() = 'high_board');

create function log_audit(p_action text, p_target text default null, p_details text default null) returns void
language plpgsql security definer set search_path=public as $$
declare
  v_name text;
begin
  select name into v_name from profiles where id = auth.uid();
  insert into audit_logs(actor_id, actor_name, action, target_name, details)
  values(auth.uid(), coalesce(v_name, 'النظام'), p_action, p_target, p_details);
end $$;

-- قفل الدور والحالة واللجنة والرقم القومي على التعديل المباشر لغير High Board
create function guard_profile() returns trigger
language plpgsql security definer set search_path=public as $$
begin
  if current_setting('app.bypass_nid_guard', true) = '1' then
    return new;
  end if;
  if auth.uid() is not null and coalesce(my_role(), '') <> 'high_board'
     and (
       new.role is distinct from old.role
       or new.status is distinct from old.status
       or new.committee is distinct from old.committee
       or new.national_id is distinct from old.national_id
       or new.id is distinct from old.id
     ) then
    raise exception 'غير مسموح بتعديل الصلاحية أو اللجنة';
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
    case when v_hb then coalesce(r.committee, 'High Board') else r.committee end,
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
  if p_committee is not null and p_committee not in ('OC', 'HR', 'Media', 'High Board') then
    raise exception 'اختر اللجنة';
  end if;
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
      case when v_is_hb then coalesce(req.committee, 'High Board') else req.committee end,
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
    perform log_audit('قبول طلب انضمام وإضافة للـ Roster', req.name, 'لجنة: ' || coalesce(req.committee, '—'));
  else
    update registration_requests
    set status = 'rejected', reviewed_by = auth.uid(), reviewed_at = now()
    where id = p_req_id;
    perform log_audit('رفض طلب انضمام', req.name, 'قومي: ' || req.national_id);
  end if;
end $$;

create function update_national_id(p_target_id uuid, p_new_nid text) returns void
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

create function create_event(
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

create function toggle_day_certificate(p_day uuid, p_enabled boolean) returns void
language plpgsql security definer set search_path=public as $$
begin
  if coalesce(my_role(), '') <> 'high_board' then raise exception 'غير مسموح — للـ High Board فقط'; end if;
  update event_days set certificate_enabled = coalesce(p_enabled, false) where id = p_day;
end $$;

create function new_qr(p_day uuid, p_kind text default 'in') returns text
language plpgsql security definer set search_path=public as $$
declare
  t text;
  v_role text := my_role();
  v_scope text;
  v_checkout boolean;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  if p_kind not in ('in', 'out') then raise exception 'نوع الكود غير صحيح'; end if;
  select e.target_scope, e.track_checkout into v_scope, v_checkout
  from event_days ed join events e on e.id = ed.event_id where ed.id = p_day;
  if not found then raise exception 'يوم الفاعلية غير موجود'; end if;
  if p_kind = 'out' and not v_checkout then raise exception 'تسجيل الانصراف غير مفعل لهذه الفاعلية'; end if;
  if v_role = 'head' and v_scope not in ('ALL', my_committee()) then
    raise exception 'غير مسموح بعرض QR لفاعلية لجنة أخرى';
  end if;
  delete from qr_tokens where expires_at < now();
  t := replace(gen_random_uuid()::text, '-', '');
  insert into qr_tokens(token, day_id, kind, expires_at) values(t, p_day, p_kind, now() + interval '45 seconds');
  return t;
end $$;

create function scan(p_token text, p_device_id text default null) returns text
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

create function submit_late_request(p_day uuid, p_reason text) returns void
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

create function review_late_request(p_day uuid, p_member uuid, p_approve boolean) returns void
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

create function manual_attendance(p_day uuid, p_member uuid, p_status text) returns void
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

create function submit_excuse_request(p_day uuid, p_reason text) returns void
language plpgsql security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_comm text := my_committee();
  v_scope text;
begin
  if v_role is null then raise exception 'حسابك غير مفعل'; end if;
  if length(trim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب الاعتذار بوضوح'; end if;
  select e.target_scope into v_scope from event_days ed join events e on e.id = ed.event_id where ed.id = p_day;
  if not found then raise exception 'اليوم غير موجود'; end if;
  if not member_in_event(v_role, v_comm, v_scope) then raise exception 'هذه الفاعلية غير مخصصة لك'; end if;
  if exists (select 1 from attendance where day_id = p_day and member_id = auth.uid()) then
    raise exception 'تم تسجيل حضورك لهذا اليوم بالفعل';
  end if;
  if exists (select 1 from excused where day_id = p_day and member_id = auth.uid()) then
    raise exception 'تم اعتماد عذرك لهذا اليوم بالفعل';
  end if;
  insert into excuse_requests(day_id, member_id, reason, status, reviewed_by, reviewed_at)
  values(p_day, auth.uid(), trim(p_reason), 'pending', null, null)
  on conflict (day_id, member_id) do update
  set reason = excluded.reason, status = 'pending', reviewed_by = null, reviewed_at = null;
end $$;

create function review_excuse_request(p_day uuid, p_member uuid, p_approve boolean) returns void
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

create function calc_points(p_present bigint, p_late bigint, p_absent bigint, p_hours numeric) returns int
language sql immutable as $$
  select greatest(0, (coalesce(p_present, 0) * 10 + coalesce(p_late, 0) * 5 - coalesce(p_absent, 0) * 5 + round(coalesce(p_hours, 0) * 3))::int)
$$;

create function my_upcoming() returns table(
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

create function my_history() returns table(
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

create function scan_member_card(p_day uuid, p_card_code text, p_kind text default 'in') returns jsonb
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
    raise exception 'هذا المتطوع (%) يتبع لجنة أخرى', v_m_name;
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

create function event_report(p_event uuid) returns jsonb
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

create function day_report(p_day uuid) returns table(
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

create function set_excused(p_day uuid, p_member uuid, p_reason text) returns void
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

create function team_dashboard(p_from date default null, p_to date default null) returns jsonb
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
    select ed.id as day_id, ed.event_id, ed.day, e.name as event_name, e.place, e.start_date, e.end_date, e.end_time, e.target_scope, e.track_checkout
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

create function update_event(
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

create function delete_event(p_id uuid) returns void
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

create function bulk_manual_attendance(p_day uuid, p_members uuid[], p_status text) returns int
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

create function delete_attendance(p_day uuid, p_member uuid) returns void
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

create function upsert_roster_member(
  p_nid text, p_name text, p_year text, p_faculty text, p_whatsapp text, p_committee text
) returns void
language plpgsql security definer set search_path=public as $$
declare
  v_comm text := nullif(trim(coalesce(p_committee, '')), '');
begin
  if coalesce(my_role(), '') <> 'high_board' then raise exception 'غير مسموح'; end if;
  if p_nid !~ '^\d{14}$' then raise exception 'الرقم القومي لازم 14 رقم'; end if;
  if length(trim(coalesce(p_name, ''))) < 2 then raise exception 'اكتب الاسم بالكامل'; end if;
  if v_comm is not null and v_comm not in ('OC', 'HR', 'Media', 'High Board') then raise exception 'اللجنة غير صحيحة'; end if;

  insert into roster(national_id, name, year, faculty, whatsapp, committee)
  values(p_nid, trim(p_name), nullif(trim(coalesce(p_year, '')), ''), nullif(trim(coalesce(p_faculty, '')), ''), nullif(trim(coalesce(p_whatsapp, '')), ''), v_comm)
  on conflict (national_id) do update
  set name = excluded.name, year = excluded.year, faculty = excluded.faculty, whatsapp = excluded.whatsapp, committee = excluded.committee;

  update profiles
  set name = trim(p_name), year = nullif(trim(coalesce(p_year, '')), ''),
      faculty = nullif(trim(coalesce(p_faculty, '')), ''), whatsapp = nullif(trim(coalesce(p_whatsapp, '')), ''), committee = v_comm
  where national_id = p_nid;

  perform log_audit('إضافة/تعديل عضو Roster', trim(p_name), 'قومي: ' || p_nid || ' • لجنة: ' || coalesce(v_comm, 'بدون'));
end $$;

create function delete_roster_member(p_nid text) returns void
language plpgsql security definer set search_path=public as $$
declare v_name text;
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

create function admin_update_profile(p_id uuid, p_role text, p_status text, p_committee text) returns void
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

  perform log_audit('تعديل حساب عضو', v_old.name,
    'الدور: ' || v_old.role || '←' || p_role || ' | الحالة: ' || v_old.status || '←' || p_status || ' | اللجنة: ' || coalesce(v_comm, 'بدون'));
end $$;

create function admin_delete_profile(p_id uuid) returns void
language plpgsql security definer set search_path=public as $$
declare v_name text; v_nid text;
begin
  if coalesce(my_role(), '') <> 'high_board' then raise exception 'غير مسموح'; end if;
  if p_id = auth.uid() then raise exception 'لا يمكنك حذف حسابك الحالي'; end if;
  select name, national_id into v_name, v_nid from profiles where id = p_id;
  if not found then raise exception 'الحساب غير موجود'; end if;
  delete from profiles where id = p_id;
  perform log_audit('حذف حساب من التطبيق', v_name, 'قومي: ' || coalesce(v_nid, ''));
end $$;

create function save_push_subscription(p_endpoint text, p_p256dh text, p_auth text, p_device_id text default null) returns void
language plpgsql security definer set search_path=public as $$
begin
  if auth.uid() is null then raise exception 'يجب تسجيل الدخول أولاً'; end if;
  insert into push_subscriptions(endpoint, user_id, p256dh, auth, device_id, updated_at)
  values(p_endpoint, auth.uid(), p_p256dh, p_auth, nullif(trim(coalesce(p_device_id, '')), ''), now())
  on conflict (endpoint) do update
  set user_id = auth.uid(), p256dh = excluded.p256dh, auth = excluded.auth, device_id = excluded.device_id, updated_at = now();
end $$;

create function remove_push_subscription(p_endpoint text) returns void
language plpgsql security definer set search_path=public as $$
begin
  if auth.uid() is null then return; end if;
  delete from push_subscriptions where endpoint = p_endpoint and user_id = auth.uid();
end $$;

create function get_push_targets(
  p_kind text, p_event_id uuid default null, p_target_user_id uuid default null
) returns table(endpoint text, p256dh text, auth text, title text, body text, url text)
language plpgsql security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_comm text := my_committee();
  v_ev events;
  v_today date := (now() at time zone 'Africa/Cairo')::date;
begin
  if auth.uid() is null then raise exception 'غير مسموح'; end if;

  if p_kind in ('new_registration', 'new_excuse', 'new_late') then
    return query
    select ps.endpoint, ps.p256dh, ps.auth,
      case p_kind when 'new_registration' then '🔔 طلب انضمام جديد' when 'new_excuse' then '📩 طلب اعتذار جديد' else '⏰ طلب تسجيل متأخر' end,
      case p_kind when 'new_registration' then 'يوجد متطوع جديد ينتظر المراجعة والإضافة في تبويب الإدارة'
        when 'new_excuse' then 'قام عضو بتقديم عذر جديد وينتظر المراجعة في تبويب الحضور'
        else 'عضو يطلب الموافقة على التسجيل بعد مرور ساعة على الفاعلية' end,
      '/'
    from push_subscriptions ps
    join profiles p on p.id = ps.user_id and p.status = 'approved'
    where p.role = 'high_board' or (p_kind in ('new_excuse', 'new_late') and p.role = 'head' and p.committee = v_comm);
    return;
  end if;

  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;

  if p_kind in ('user_approved', 'user_warning') and p_target_user_id is not null then
    return query
    select ps.endpoint, ps.p256dh, ps.auth,
      case when p_kind = 'user_warning' then '⚠️ تنبيه هام من فريق المتطوعين' else '✅ تم تحديث حالة طلبك' end,
      case when p_kind = 'user_warning'
        then 'أهلاً ' || coalesce(p.name, 'بطل') || '، برجاء الالتزام بالحضور حتى لا تحصل على Warning Message من الـ Board وحتى لا تتعرض للفلترة من التيم.'
        else 'مبروك يا ' || coalesce(p.name, 'بطل') || '! تم اعتماد حسابك/طلبك في تطبيق فريق المتطوعين 🎉' end,
      '/'
    from push_subscriptions ps join profiles p on p.id = ps.user_id where ps.user_id = p_target_user_id;
    return;
  end if;

  if p_event_id is not null then
    select * into v_ev from events where id = p_event_id;
    if not found then return; end if;

    if p_kind = 'event_reminder' then
      return query
      select ps.endpoint, ps.p256dh, ps.auth, '⏰ تذكير بفاعلية: ' || v_ev.name,
        'يا ' || coalesce(p.name, 'بطل') || '، عندك فاعلية «' || v_ev.name || '»' ||
        case when coalesce(v_ev.place, '') <> '' then ' في ' || v_ev.place else '' end ||
        case when v_ev.late_time is not null then ' — روح اعمل اسكان قبل الساعة ' || left(v_ev.late_time::text, 5) || ' علشان متتأخرش!' else ' — مستنيينك!' end, '/'
      from push_subscriptions ps join profiles p on p.id = ps.user_id and p.status = 'approved'
      where member_in_event(p.role, p.committee, v_ev.target_scope) and (v_role = 'high_board' or p.committee = v_comm);
      return;
    end if;

    if p_kind = 'event_thanks' then
      return query
      select distinct on (ps.endpoint) ps.endpoint, ps.p256dh, ps.auth, '🌟 شكراً لحضورك «' || v_ev.name || '»',
        case when p.committee = 'OC' then 'شكراً يا ' || p.name || ' 🌟 مجهودك وتنظيمك في «' || v_ev.name || '» كبطل من أبطال OC فرق جداً مع التيم!'
          when p.committee = 'HR' then 'شكراً يا ' || p.name || ' 💜 متابعتك وانضباطك في «' || v_ev.name || '» بيحافظ دايماً على روح لجنة HR!'
          when p.committee = 'Media' then 'شكراً يا ' || p.name || ' 📸 عدستك وإبداعك في «' || v_ev.name || '» يا بطل Media هما اللي بيخلدوا لحظاتنا!'
          else 'شكراً يا ' || p.name || ' 👑 حضورك ومشاركتك المميزة في «' || v_ev.name || '» فرقت جداً مع الفريق!' end, '/'
      from attendance a join event_days ed on ed.id = a.day_id and ed.event_id = p_event_id
      join profiles p on p.id = a.member_id and p.status = 'approved' join push_subscriptions ps on ps.user_id = p.id
      where v_role = 'high_board' or p.committee = v_comm;
      return;
    end if;

    if p_kind = 'event_missed' then
      return query
      select ps.endpoint, ps.p256dh, ps.auth, '💙 مفتقدينك في «' || v_ev.name || '»',
        'مفتقدينك جداً يا ' || p.name || ' 💙 وجودك في لجنة ' || coalesce(p.committee, 'الفريق') || ' بيفرق معانا جداً، مستنيينك تشاركنا في الفاعليات الجاية!', '/'
      from profiles p join push_subscriptions ps on ps.user_id = p.id
      where p.status = 'approved' and member_in_event(p.role, p.committee, v_ev.target_scope)
        and (v_role = 'high_board' or p.committee = v_comm)
        and not exists (select 1 from attendance a join event_days ed on ed.id = a.day_id where ed.event_id = p_event_id and a.member_id = p.id);
      return;
    end if;
  end if;

  if p_kind = 'warn_3_absences' then
    return query
    with absent_counts as (
      select p.id as uid, p.name, count(*) as abs_cnt from profiles p
      join event_days ed on ed.day < v_today join events e on e.id = ed.event_id
      left join attendance a on a.day_id = ed.id and a.member_id = p.id
      left join excused x on x.day_id = ed.id and x.member_id = p.id
      where p.status = 'approved' and member_in_event(p.role, p.committee, e.target_scope)
        and (v_role = 'high_board' or p.committee = v_comm) and a.member_id is null and x.member_id is null
      group by p.id, p.name having count(*) >= 3
    )
    select ps.endpoint, ps.p256dh, ps.auth, '⚠️ تنبيه غياب (' || ac.abs_cnt || ' مرات)',
      'تنبيه هام يا ' || ac.name || ' ⚠️ وصلت إلى ' || ac.abs_cnt || ' غيابات بدون عذر! برجاء الاهتمام حتى لا تحصل على Warning Message من الـ Board وحتى لا تتعرض للفلترة من التيم.', '/'
    from absent_counts ac join push_subscriptions ps on ps.user_id = ac.uid;
    return;
  end if;
end $$;

-- سحب صلاحية الاستدعاء المباشر من الزوار (anon) ومنحها للمسجلين فقط
revoke execute on function register_profile(text) from public, anon;
revoke execute on function submit_registration_request(text, text, text, text, text, text) from public, anon;
revoke execute on function review_registration_request(uuid, boolean) from public, anon;
revoke execute on function update_national_id(uuid, text) from public, anon;
revoke execute on function create_event(text, text, date, date, time, time, int, text, boolean, boolean) from public, anon;
revoke execute on function toggle_day_certificate(uuid, boolean) from public, anon;
revoke execute on function new_qr(uuid, text) from public, anon;
revoke execute on function scan(text, text) from public, anon;
revoke execute on function submit_late_request(uuid, text) from public, anon;
revoke execute on function review_late_request(uuid, uuid, boolean) from public, anon;
revoke execute on function manual_attendance(uuid, uuid, text) from public, anon;
revoke execute on function submit_excuse_request(uuid, text) from public, anon;
revoke execute on function review_excuse_request(uuid, uuid, boolean) from public, anon;
revoke execute on function my_history() from public, anon;
revoke execute on function day_report(uuid) from public, anon;
revoke execute on function set_excused(uuid, uuid, text) from public, anon;
revoke execute on function calc_points(bigint, bigint, bigint, numeric) from public, anon;
revoke execute on function my_upcoming() from public, anon;
revoke execute on function scan_member_card(uuid, text, text) from public, anon;
revoke execute on function event_report(uuid) from public, anon;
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
revoke execute on function team_dashboard(date, date) from public, anon;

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
grant execute on function calc_points(bigint, bigint, bigint, numeric) to authenticated;
grant execute on function my_upcoming() to authenticated;
grant execute on function scan_member_card(uuid, text, text) to authenticated;
grant execute on function event_report(uuid) to authenticated;
grant execute on function register_profile(text) to authenticated;
grant execute on function submit_registration_request(text, text, text, text, text, text) to authenticated;
grant execute on function review_registration_request(uuid, boolean) to authenticated;
grant execute on function update_national_id(uuid, text) to authenticated;
grant execute on function create_event(text, text, date, date, time, time, int, text, boolean, boolean) to authenticated;
grant execute on function toggle_day_certificate(uuid, boolean) to authenticated;
grant execute on function new_qr(uuid, text) to authenticated;
grant execute on function scan(text, text) to authenticated;
grant execute on function submit_late_request(uuid, text) to authenticated;
grant execute on function review_late_request(uuid, uuid, boolean) to authenticated;
grant execute on function manual_attendance(uuid, uuid, text) to authenticated;
grant execute on function submit_excuse_request(uuid, text) to authenticated;
grant execute on function review_excuse_request(uuid, uuid, boolean) to authenticated;
grant execute on function my_history() to authenticated;
grant execute on function day_report(uuid) to authenticated;
grant execute on function set_excused(uuid, uuid, text) to authenticated;
grant execute on function team_dashboard(date, date) to authenticated;

-- شغّل الملف ده كله في Supabase > SQL Editor لإنشاء قاعدة البيانات من البداية
create table roster(
  national_id text primary key,
  name text not null,
  year text,
  faculty text,
  whatsapp text,
  committee text check (committee in ('OC','HR','Media','High Board')),
  created_at timestamptz default now(),
  updated_at timestamptz default now()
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
  updated_at timestamptz default now(),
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
  rsvp_cutoff_hours int not null default 24 check (rsvp_cutoff_hours >= 0 and rsvp_cutoff_hours <= 168),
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
  late_excused boolean not null default false,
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
  actor_role text,
  actor_committee text,
  action text not null,
  target_name text,
  target_committee text,
  details text,
  created_at timestamptz default now()
);

create table notifications(
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references profiles(id) on delete cascade,
  kind text not null default 'info',
  title text not null,
  body text not null,
  action_type text,
  action_tab text,
  action_label text,
  event_id uuid references events(id) on delete cascade,
  day_id uuid references event_days(id) on delete cascade,
  broadcast_id uuid references broadcast_logs(id) on delete cascade,
  expires_at timestamptz,
  is_read boolean not null default false,
  read_at timestamptz,
  created_at timestamptz default now()
);

create table event_dispatches(
  event_id uuid not null references events(id) on delete cascade,
  kind text not null check (kind in ('reminder', 'thanks', 'missed', 'rsvp_24h')),
  sent_by uuid references profiles(id) on delete set null,
  mode text not null default 'manual' check (mode in ('manual', 'auto')),
  recipient_count int not null default 0,
  sent_at timestamptz default now(),
  primary key(event_id, kind)
);

create table event_rsvps(
  day_id uuid not null references event_days(id) on delete cascade,
  member_id uuid not null references profiles(id) on delete cascade,
  status text not null check (status in ('going', 'late', 'absent')),
  reason text,
  submitted_before_24h boolean not null default true,
  created_at timestamptz default now(),
  updated_at timestamptz default now(),
  primary key(day_id, member_id)
);

create table broadcast_logs(
  id uuid primary key default gen_random_uuid(),
  sender_id uuid references profiles(id) on delete set null,
  sender_name text,
  sender_role text,
  target_scope text not null,
  title text not null,
  body text not null,
  recipient_count int not null default 0,
  expires_at timestamptz,
  updated_at timestamptz default now(),
  created_at timestamptz default now()
);

create table broadcast_reactions(
  broadcast_id uuid not null references broadcast_logs(id) on delete cascade,
  user_id uuid not null references profiles(id) on delete cascade,
  reaction text not null check (reaction in ('like', 'love', 'clap', 'fire', 'check')),
  created_at timestamptz default now(),
  updated_at timestamptz default now(),
  primary key(broadcast_id, user_id)
);

create index idx_broadcast_reactions_user_id on broadcast_reactions(user_id);
create index idx_notifications_broadcast_id on notifications(broadcast_id);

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
create index idx_notifications_user_created on notifications(user_id, created_at desc);
create index idx_notifications_user_unread on notifications(user_id, is_read) where is_read = false;
create index idx_event_rsvps_member_id on event_rsvps(member_id);
create index idx_event_rsvps_day_id on event_rsvps(day_id);
create index idx_broadcast_logs_created_at on broadcast_logs(created_at desc);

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
language sql immutable set search_path=public as $$
  select case
    when coalesce(p_scope, 'ALL') = 'ALL' then true
    when p_scope = 'BOARD' then (coalesce(p_role, 'member') in ('head', 'high_board') or p_comm = 'High Board')
    when p_scope = 'High Board' then (p_comm = 'High Board' or coalesce(p_role, 'member') = 'high_board')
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
alter table notifications enable row level security;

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

create policy n_sel on notifications for select to authenticated
  using (user_id = (select auth.uid()));
create policy n_upd on notifications for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

alter table event_dispatches enable row level security;
alter table event_rsvps enable row level security;
alter table broadcast_logs enable row level security;

create policy edsp_sel on event_dispatches for select to authenticated
  using (my_role() in ('head', 'high_board'));
create policy rsvp_sel on event_rsvps for select to authenticated
  using (
    member_id = (select auth.uid())
    or my_role() = 'high_board'
    or (my_role() = 'head' and exists (
      select 1 from profiles p where p.id = event_rsvps.member_id and p.committee = my_committee()
    ))
  );
create policy bl_sel on broadcast_logs for select to authenticated
  using (my_role() in ('head', 'high_board'));
alter table broadcast_reactions enable row level security;
create table complaints(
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

create index idx_complaints_committee_created on complaints(committee, created_at desc);
create index idx_complaints_status on complaints(status);

alter table complaints enable row level security;
create policy cmp_sel on complaints for select to authenticated
  using (my_role() = 'high_board' or (my_role() = 'head' and committee = my_committee() and hb_only = false));
create policy qrt_deny on qr_tokens for all to authenticated
  using (false) with check (false);

create policy n_del on notifications for delete to authenticated
  using (user_id = (select auth.uid()));

create function is_evaluated_member(p_role text, p_comm text) returns boolean
language sql immutable set search_path=public as $$
  select coalesce(p_role, 'member') <> 'high_board' and coalesce(p_comm, '') <> 'High Board'
$$;

create policy br_sel on broadcast_reactions for select to authenticated
  using (my_role() is not null);

create function log_audit(p_action text, p_target text default null, p_details text default null) returns void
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

create function touch_updated_at() returns trigger
language plpgsql security definer set search_path=public as $$
begin new.updated_at := now(); return new; end $$;
create trigger t_roster_touch before update on roster for each row execute function touch_updated_at();

create function sync_profile_to_roster() returns trigger
language plpgsql security definer set search_path=public as $$
begin
  insert into roster(national_id, name, year, faculty, whatsapp, committee, updated_at)
  values(new.national_id, new.name, nullif(trim(coalesce(new.year, '')), ''), nullif(trim(coalesce(new.faculty, '')), ''), nullif(trim(coalesce(new.whatsapp, '')), ''), new.committee, now())
  on conflict (national_id) do update
  set name = coalesce(nullif(trim(excluded.name), ''), roster.name),
      year = coalesce(nullif(trim(excluded.year), ''), roster.year),
      faculty = coalesce(nullif(trim(excluded.faculty), ''), roster.faculty),
      whatsapp = coalesce(nullif(trim(excluded.whatsapp), ''), roster.whatsapp),
      committee = coalesce(excluded.committee, roster.committee),
      updated_at = now();
  return new;
end $$;
create trigger t_profiles_touch before update on profiles for each row execute function touch_updated_at();
create trigger t_profiles_sync_roster after insert or update on profiles for each row execute function sync_profile_to_roster();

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

create function official_faculty(p_raw text, p_nid text default null) returns text
language plpgsql immutable set search_path=public as $$
declare
  nf text := lower(regexp_replace(
    translate(coalesce(p_raw, ''), 'أإآٱىة٠١٢٣٤٥٦٧٨٩', 'اااايه0123456789'),
    '\s+', ' ', 'g'
  ));
  is_male boolean := case when coalesce(p_nid, '') ~ '^\d{14}$' then (substring(p_nid, 13, 1)::int % 2 = 1) else null end;
begin
  nf := trim(nf);
  if nf in ('', 'لا يوجد', 'لا يوجود', 'غير محدد', 'غير محددة', 'none', 'null') then return null; end if;
  if nf ~ 'تجاره\s*حاليا' then return 'الاعمال'; end if;
  if nf ~ '(حاسبات|علوم بيانات|علوم البيانات|computer science|\bcs\b)' then return 'حاسبات و علوم البيانات'; end if;
  if nf ~ '(اقتصاد|سياسي|سياسه|political|polic|economic)' then return 'اقتصاد و علوم سياسية'; end if;
  if nf ~ '(علوم رياض|علوم الرياض|علوك الرياض|تربيه رياض|رياضه بنات)' then
    if nf ~ 'بنات' then return 'علوم الرياضة بنات'; end if;
    if nf ~ 'بنين' then return 'علوم الرياضة بنين'; end if;
    if is_male is true then return 'علوم الرياضة بنين'; end if;
    if is_male is false then return 'علوم الرياضة بنات'; end if;
    return 'علوم الرياضة بنين';
  end if;
  if nf ~ '(طفوله|مبكره|مبكرا)' then return 'تربية للطفولة المبكرة'; end if;
  if nf ~ 'نوعيه' then return 'تربية نوعية'; end if;
  if nf ~ '(تربيه|education)' then return 'التربية'; end if;
  if nf ~ '(اسنان|dent)' then return 'طب الاسنان'; end if;
  if nf ~ '(بيطر|vet)' then return 'طب بيطري'; end if;
  if nf ~ '(^طب$|طب بشري|الطب البشري|كليه الطب|medicin)' then return 'طب بشري'; end if;
  if nf ~ '(صيدل|pharm)' then return 'الصيدلة'; end if;
  if nf ~ '(تمريض|nurs)' then return 'تمريض'; end if;
  if nf ~ '(سياحه|فنادق|tourism|hotel)' then return 'السياحة و الفنادق'; end if;
  if nf ~ '(اعمال|تجار|نظم ومعلومات|business|commerc)' then return 'الاعمال'; end if;
  if nf ~ '(سابا باشا|سبا باشا)' then return 'زراعة سابا باشا'; end if;
  if nf ~ '(زراع|agricult)' then return 'زراعة الشاطبي'; end if;
  if nf ~ '(هندس|engineer)' then return 'الهندسة'; end if;
  if nf ~ '(حقوق|law)' then return 'الحقوق'; end if;
  if nf ~ '(فنون|fine art)' then return 'فنون جميلة'; end if;
  if nf ~ '(اداب|جيوماتكس|لغات شرقيه|اعلام|arts)' then return 'الاداب'; end if;
  if nf ~ '(علوم|science)' then return 'العلوم'; end if;
  return null;
end $$;

create function official_year(p_raw text, p_fac text default null) returns text
language plpgsql immutable set search_path=public as $$
declare
  ny text := lower(regexp_replace(
    translate(coalesce(p_raw, ''), 'أإآٱىة٠١٢٣٤٥٦٧٨٩', 'اااايه0123456789'),
    '\s+', ' ', 'g'
  ));
begin
  ny := trim(ny);
  if ny in ('', 'لا يوجد', 'لا يوجود', 'غير محدد', 'غير محددة', 'اعلام', 'none', 'null') then return null; end if;
  if ny ~ '(اعدادي|اعداديه|prep)' then
    if coalesce(p_fac, '') in ('الهندسة', 'فنون جميلة') then return 'إعدادي'; end if;
    return null;
  end if;
  if ny ~ '(خامس|fifth|5|بكالوريوس|بكالريوس|رابع|رابغ|fourth|4)' then return 'الفرقة الرابعة'; end if;
  if ny ~ '^(الفرقه\s*)?(ثاني|تاني|التاني|الثاني)' then return 'الفرقة الثانية'; end if;
  if ny ~ '(ثالث|تالت|third|3)' then return 'الفرقة الثالثة'; end if;
  if ny ~ '(ثاني|تاني|ثاتي|second|2)' then return 'الفرقة الثانية'; end if;
  if ny ~ '(اول|first|1)' then return 'الفرقة الأولى'; end if;
  return null;
end $$;

create function is_arabic_full_name(p_name text) returns boolean
language sql immutable set search_path=public as $$
  select trim(coalesce(p_name, '')) ~ '^[ء-يأإآؤئىةـ\s]+$'
     and coalesce(array_length(regexp_split_to_array(trim(coalesce(p_name, '')), '\s+'), 1), 0) >= 2
$$;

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
  v_clean_name text := regexp_replace(trim(coalesce(p_name, '')), '\s+', ' ', 'g');
  v_fac text := official_faculty(p_faculty, p_nid);
  v_year text := official_year(p_year, official_faculty(p_faculty, p_nid));
begin
  if auth.uid() is null then raise exception 'يجب تسجيل الدخول أولاً'; end if;
  if p_nid !~ '^\d{14}$' then raise exception 'الرقم القومي لازم 14 رقم'; end if;
  if not is_arabic_full_name(v_clean_name) then
    raise exception 'يجب كتابة الاسم بالكامل باللغة العربية فقط (ثنائي على الأقل وبدون حروف إنجليزية أو أرقام)';
  end if;
  if v_fac is null then raise exception 'اختر الكلية من القائمة الرسمية (21 كلية)'; end if;
  if v_year is null then raise exception 'اختر الفرقة الدراسية (إعدادي للهندسة وفنون جميلة فقط، أو من الأولى للرابعة)'; end if;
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
  values(auth.uid(), p_nid, v_email, v_clean_name, v_year, v_fac, trim(p_whatsapp), p_committee, 'pending', null, null)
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
  select p.id, 'request', '🔔 طلب انضمام جديد — ' || v_clean_name,
    'سجّل ' || v_clean_name || ' (لجنة ' || coalesce(p_committee, '—') || ' • كلية ' || v_fac || ') لأول مرة وينتظر إضافته وقبوله من تبويب الإدارة.',
    'admin', 'admin', '👥 مراجعة وقبول الطلب'
  from profiles p where p.status = 'approved' and p.role = 'high_board';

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

create function toggle_day_certificate(p_day uuid, p_enabled boolean) returns void
language plpgsql security definer set search_path=public as $$
declare v_ev_name text; v_day date;
begin
  if coalesce(my_role(), '') <> 'high_board' then raise exception 'غير مسموح — للـ High Board فقط'; end if;
  select e.name, ed.day into v_ev_name, v_day from event_days ed join events e on e.id = ed.event_id where ed.id = p_day;
  update event_days set certificate_enabled = coalesce(p_enabled, false) where id = p_day;
  perform log_audit(case when coalesce(p_enabled, false) then 'تفعيل شهادة يوم' else 'إيقاف شهادة يوم' end, v_ev_name, 'التاريخ: ' || coalesce(v_day::text, ''));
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
  v_late_excused boolean := false;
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
      v_late_excused := true;
    elsif cairo > v_late_ts then
      st := 'late';
      v_late_excused := false;
    else
      st := 'present';
    end if;
  else
    st := case when l is not null and cairo::time > l then 'late' else 'present' end;
    v_late_excused := false;
  end if;

  insert into attendance(day_id, member_id, status, device_id, late_reason, late_excused)
  values(q.day_id, auth.uid(), st, v_dev, v_late_reason, v_late_excused);
  return st;
exception when unique_violation then
  raise exception 'تم تسجيل حضورك مسبقًا';
end $$;

create function submit_late_request(p_day uuid, p_reason text) returns void
language plpgsql security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_comm text := my_committee();
  v_name text;
  v_scope text;
  v_ev_id uuid;
  v_ev_name text;
begin
  if v_role is null then raise exception 'حسابك غير مفعل'; end if;
  if length(trim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب التأخير بوضوح'; end if;
  select e.target_scope, e.id, e.name into v_scope, v_ev_id, v_ev_name from event_days ed join events e on e.id = ed.event_id where ed.id = p_day;
  if not found then raise exception 'اليوم غير موجود'; end if;
  if not member_in_event(v_role, v_comm, v_scope) then raise exception 'هذه الفاعلية غير مخصصة لك'; end if;
  if exists (select 1 from attendance where day_id = p_day and member_id = auth.uid()) then
    raise exception 'تم تسجيل حضورك لهذا اليوم بالفعل';
  end if;
  insert into late_requests(day_id, member_id, reason, status, reviewed_by, reviewed_at)
  values(p_day, auth.uid(), trim(p_reason), 'pending', null, null)
  on conflict (day_id, member_id) do update
  set reason = excluded.reason, status = 'pending', reviewed_by = null, reviewed_at = null;

  select name into v_name from profiles where id = auth.uid();
  insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id, day_id)
  select p.id, 'request', '⏰ طلب دخول متأخر — ' || coalesce(v_name, 'عضو'),
    'يطلب ' || coalesce(v_name, 'عضو') || ' (لجنة ' || coalesce(v_comm, 'الفريق') || ') الموافقة على التسجيل بعد مرور ساعة في «' || v_ev_name || '». السبب: ' || trim(p_reason),
    'report', 'report', '⏰ مراجعة طلب التأخير الآن', v_ev_id, p_day
  from profiles p where p.status = 'approved' and (p.role = 'high_board' or (p.role = 'head' and p.committee = v_comm));
end $$;

create function review_late_request(p_day uuid, p_member uuid, p_approve boolean) returns void
language plpgsql security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_target_comm text;
  v_target_name text;
  v_reason text;
  v_ev_id uuid;
  v_ev_name text;
  m record;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  select committee, name into v_target_comm, v_target_name from profiles where id = p_member;
  if v_role = 'head' and v_target_comm is distinct from my_committee() then
    raise exception 'غير مسموح بمراجعة طلبات لجنة أخرى';
  end if;
  select reason into v_reason from late_requests where day_id = p_day and member_id = p_member and status = 'pending';
  if not found then raise exception 'الطلب غير موجود أو تمت مراجعته'; end if;
  select e.id, e.name into v_ev_id, v_ev_name from event_days ed join events e on e.id = ed.event_id where ed.id = p_day;
  if p_approve then
    update late_requests set status = 'approved', reviewed_by = auth.uid(), reviewed_at = now()
    where day_id = p_day and member_id = p_member;
    insert into attendance(day_id, member_id, status, late_excused, late_reason)
    values(p_day, p_member, 'late', true, v_reason)
    on conflict (day_id, member_id) do update set status = 'late', late_excused = true, late_reason = excluded.late_reason;
    delete from excused where day_id = p_day and member_id = p_member;
    perform log_audit('موافقة تسجيل متأخر بعذر', v_target_name, v_reason);
    select * into m from format_personal_message('late_approved', p_member, v_target_name, v_target_comm, v_ev_name, null, null, 0, v_reason);
    insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id, day_id)
    values(p_member, 'late_approved', m.out_title, m.out_body, 'history', 'home', '📊 مراجعة نقاطي وسجلي', v_ev_id, p_day);
  else
    update late_requests set status = 'rejected', reviewed_by = auth.uid(), reviewed_at = now()
    where day_id = p_day and member_id = p_member;
    perform log_audit('رفض تسجيل متأخر', v_target_name, v_reason);
    select * into m from format_personal_message('late_rejected', p_member, v_target_name, v_target_comm, v_ev_name, null, null, 0, v_reason);
    insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id, day_id)
    values(p_member, 'late_rejected', m.out_title, m.out_body, 'history', 'home', '📜 عرض سجل الحضور', v_ev_id, p_day);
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
  v_name text;
  v_scope text;
  v_day date;
  v_start_time time;
  v_ev_id uuid;
  v_ev_name text;
  cairo timestamp := now() at time zone 'Africa/Cairo';
begin
  if v_role is null then raise exception 'حسابك غير مفعل'; end if;
  if length(trim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب الاعتذار بوضوح'; end if;
  select ed.day, e.start_time, e.target_scope, e.id, e.name
  into v_day, v_start_time, v_scope, v_ev_id, v_ev_name
  from event_days ed join events e on e.id = ed.event_id where ed.id = p_day;
  if not found then raise exception 'اليوم غير موجود'; end if;
  if not member_in_event(v_role, v_comm, v_scope) then raise exception 'هذه الفاعلية غير مخصصة لك'; end if;
  if v_day < cairo::date then
    raise exception 'انتهى ميعاد الفاعلية — عذر الغياب يُقدم قبل بداية الفاعلية فقط';
  end if;
  if v_day = cairo::date and v_start_time is not null and cairo::time >= v_start_time then
    raise exception 'بدأت الفاعلية بالفعل — عذر الغياب يُقدم قبل بداية الفاعلية فقط';
  end if;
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

  select name into v_name from profiles where id = auth.uid();
  insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id, day_id)
  select p.id, 'request', '📩 طلب اعتذار مسبق — ' || coalesce(v_name, 'عضو'),
    'قدّم ' || coalesce(v_name, 'عضو') || ' (لجنة ' || coalesce(v_comm, 'الفريق') || ') اعتذاراً عن «' || v_ev_name || '» (' || v_day::text || '). السبب: ' || trim(p_reason),
    'report', 'report', '📋 مراجعة طلب العذر الآن', v_ev_id, p_day
  from profiles p where p.status = 'approved' and (p.role = 'high_board' or (p.role = 'head' and p.committee = v_comm));
end $$;

create function review_excuse_request(p_day uuid, p_member uuid, p_approve boolean) returns void
language plpgsql security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_target_comm text;
  v_target_name text;
  v_reason text;
  v_ev_id uuid;
  v_ev_name text;
  m record;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  select committee, name into v_target_comm, v_target_name from profiles where id = p_member;
  if v_role = 'head' and v_target_comm is distinct from my_committee() then
    raise exception 'غير مسموح بمراجعة أعذار لجنة أخرى';
  end if;
  select reason into v_reason from excuse_requests where day_id = p_day and member_id = p_member and status = 'pending';
  if not found then raise exception 'طلب العذر غير موجود أو تمت مراجعته'; end if;
  select e.id, e.name into v_ev_id, v_ev_name from event_days ed join events e on e.id = ed.event_id where ed.id = p_day;
  if p_approve then
    insert into excused(day_id, member_id, reason, by) values(p_day, p_member, v_reason, auth.uid())
    on conflict (day_id, member_id) do update set reason = excluded.reason, by = excluded.by;
    update excuse_requests set status = 'approved', reviewed_by = auth.uid(), reviewed_at = now()
    where day_id = p_day and member_id = p_member;
    perform log_audit('قبول طلب عذر', v_target_name, v_reason);
    select * into m from format_personal_message('excuse_approved', p_member, v_target_name, v_target_comm, v_ev_name, null, null, 0, v_reason);
    insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id, day_id)
    values(p_member, 'excuse_approved', m.out_title, m.out_body, 'history', 'home', '📜 عرض سجل الحضور', v_ev_id, p_day);
  else
    update excuse_requests set status = 'rejected', reviewed_by = auth.uid(), reviewed_at = now()
    where day_id = p_day and member_id = p_member;
    perform log_audit('رفض طلب عذر', v_target_name, v_reason);
    select * into m from format_personal_message('excuse_rejected', p_member, v_target_name, v_target_comm, v_ev_name, null, null, 0, v_reason);
    insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id, day_id)
    values(p_member, 'excuse_rejected', m.out_title, m.out_body, 'history', 'home', '📜 عرض سجل الحضور', v_ev_id, p_day);
  end if;
end $$;

create function set_late_excuse(p_day uuid, p_member uuid, p_excused boolean, p_reason text default null) returns void
language plpgsql security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_my_comm text := my_committee();
  v_target_comm text;
  v_target_role text;
  v_target_name text;
  v_scope text;
  v_ev_id uuid;
  v_ev_name text;
  v_clean_reason text := nullif(trim(coalesce(p_reason, '')), '');
  m record;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  if p_excused and length(coalesce(v_clean_reason, '')) < 2 then raise exception 'اكتب سبب عذر التأخير بوضوح'; end if;
  select committee, role, name into v_target_comm, v_target_role, v_target_name from profiles where id = p_member;
  if not found then raise exception 'العضو غير مسجل بالتطبيق بعد'; end if;
  if v_role = 'head' and v_target_comm is distinct from v_my_comm then raise exception 'غير مسموح بتعديل حضور لجنة أخرى'; end if;
  select e.id, e.name, e.target_scope into v_ev_id, v_ev_name, v_scope from event_days ed join events e on e.id = ed.event_id where ed.id = p_day;
  if not found then raise exception 'اليوم غير موجود'; end if;
  if not member_in_event(v_target_role, v_target_comm, v_scope) then raise exception 'هذه الفاعلية غير مخصصة لهذا العضو'; end if;

  insert into attendance(day_id, member_id, status, late_excused, late_reason)
  values(p_day, p_member, 'late', p_excused, case when p_excused then v_clean_reason else coalesce(v_clean_reason, 'تأخير بدون عذر (خصم)') end)
  on conflict (day_id, member_id) do update set status = 'late', late_excused = excluded.late_excused, late_reason = excluded.late_reason;

  delete from excused where day_id = p_day and member_id = p_member;
  update excuse_requests set status = 'approved', reviewed_by = auth.uid(), reviewed_at = now()
  where day_id = p_day and member_id = p_member and status = 'pending';

  if p_excused then
    perform log_audit('تسجيل تأخير بعذر', v_target_name, v_ev_name || ' • ' || v_clean_reason);
    select * into m from format_personal_message('late_approved', p_member, v_target_name, v_target_comm, v_ev_name, null, null, 0, v_clean_reason);
    insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id, day_id)
    values(p_member, 'late_approved', m.out_title, m.out_body, 'history', 'home', '📊 مراجعة نقاطي وسجلي', v_ev_id, p_day);
  else
    perform log_audit('تسجيل تأخير بدون عذر (خصم)', v_target_name, v_ev_name);
    select * into m from format_personal_message('late_penalty', p_member, v_target_name, v_target_comm, v_ev_name, null, null, 0, null);
    insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id, day_id)
    values(p_member, 'late_penalty', m.out_title, m.out_body, 'history', 'home', '📊 مراجعة نقاطي وسجلي', v_ev_id, p_day);
  end if;
end $$;

create function calc_points(
  p_present bigint,
  p_late_excused bigint,
  p_late_unexcused bigint,
  p_absent bigint,
  p_hours numeric
) returns int
language sql immutable set search_path=public as $$
  select greatest(
    0,
    (
      coalesce(p_present, 0) * 10
      + coalesce(p_late_excused, 0) * 7
      - coalesce(p_late_unexcused, 0) * 3
      - coalesce(p_absent, 0) * 5
      + round(coalesce(p_hours, 0) * 3)
    )::int
  )
$$;

create function format_personal_message(
  p_kind text,
  p_uid uuid,
  p_name text,
  p_committee text,
  p_event_name text default null,
  p_place text default null,
  p_deadline text default null,
  p_absent_count bigint default 0,
  p_reason text default null
) returns table(out_title text, out_body text)
language plpgsql immutable set search_path=public as $$
declare
  v_name text := coalesce(nullif(trim(p_name), ''), 'بطل');
  v_first text := split_part(coalesce(nullif(trim(p_name), ''), 'بطل'), ' ', 1);
  v_comm text := coalesce(nullif(trim(p_committee), ''), 'الفريق');
  v_ev text := coalesce(nullif(trim(p_event_name), ''), 'الفاعلية');
  v_idx int := get_byte(decode(md5(coalesce(p_uid::text, '') || ':' || coalesce(p_name, '') || ':' || coalesce(p_event_name, '') || ':' || coalesce(p_kind, '')), 'hex'), 0) % 4;
begin
  if p_kind = 'thanks' then
    out_title := '🌟 شكراً لحضورك «' || v_ev || '»';
    if v_idx = 0 then
      out_body := 'شكراً من القلب يا ' || v_name || ' 🌟 وجودك وبصمتك في «' || v_ev || '» مع لجنة ' || v_comm || ' كان ليهم أثر جميل وكبير النهارده!';
    elsif v_idx = 1 then
      out_body := 'عاش يا ' || v_first || ' 👏 التزامك وحضورك في «' || v_ev || '» بيرفع دايماً روح لجنة ' || v_comm || ' وبيحمس الفريق كله!';
    elsif v_idx = 2 then
      out_body := 'مجهود يُحتذى به يا ' || v_name || ' 💙 مشاركتك الفعالة في «' || v_ev || '» كأحد أبطال ' || v_comm || ' فرقت جداً معانا!';
    else
      out_body := 'نورتنا يا ' || v_first || ' ✨ شكراً على طاقتك والتزامك في «' || v_ev || '» — لجنة ' || v_comm || ' بتكبر وتنجح بيكم دايماً!';
    end if;
    return next; return;
  end if;
  if p_kind = 'missed' then
    out_title := '💙 مفتقدينك في «' || v_ev || '»';
    if v_idx = 0 then
      out_body := 'مفتقدينك جداً يا ' || v_name || ' 💙 غيابك عن «' || v_ev || '» كان ملحوظ — وجودك في لجنة ' || v_comm || ' مهم وبنستنى مشاركتك المرة الجاية!';
    elsif v_idx = 1 then
      out_body := 'يا ' || v_first || '، مكانك كان فاضي في «' || v_ev || '»! لجنة ' || v_comm || ' محتاجة دايماً طاقتك وحضورك، إن شاء الله نشوفك في اللي جاي 🌟';
    elsif v_idx = 2 then
      out_body := 'أهلاً يا ' || v_name || ' 👋 افتقدنا تواجدك معانا في «' || v_ev || '». كل فريق ' || v_comm || ' مستنيك تشاركنا الفاعلية الجاية بحماس!';
    else
      out_body := 'طمنّنا عليك يا ' || v_first || ' 💛 محضرتش «' || v_ev || '» المرة دي، ووجودك وسط أبطال ' || v_comm || ' بيفرق معانا كتير!';
    end if;
    return next; return;
  end if;
  if p_kind = 'warning' then
    out_title := '⚠️ تنبيه غياب (' || coalesce(p_absent_count, 0)::text || ' مرات بدون عذر)';
    if v_idx = 0 then
      out_body := 'تنبيه هام يا ' || v_name || ' ⚠️ وصل سجل حضورك في لجنة ' || v_comm || ' إلى ' || coalesce(p_absent_count, 0)::text || ' غيابات بدون عذر! برجاء الاهتمام والالتزام حتى لا تحصل على Warning Message من الـ Board وحتى لا تتعرض للفلترة من التيم.';
    elsif v_idx = 1 then
      out_body := 'لفت نظر هام يا ' || v_first || ' 📢 تم رصد ' || coalesce(p_absent_count, 0)::text || ' مرات غياب بدون عذر في لجنة ' || v_comm || '. نأمل منك الالتزام أو تقديم عذر قبل البداية لتجنب إنذار الـ Board أو الفلترة.';
    elsif v_idx = 2 then
      out_body := 'أهلاً يا ' || v_name || ' ⚠️ لديك الآن ' || coalesce(p_absent_count, 0)::text || ' غيابات بدون عذر في لجنة ' || v_comm || '. وجودك يهمنا جداً، لكن الاستمرار في الغياب يعرضك لـ Warning Message من الإدارة والفلترة.';
    else
      out_body := 'تحذير أخوي يا ' || v_first || ' ⚠️ رصيد غياباتك بدون عذر وصل لـ ' || coalesce(p_absent_count, 0)::text || ' في لجنة ' || v_comm || '. التزم معانا في الفاعليات الجاية علشان متوصلش لمرحلة الإنذار والفلترة!';
    end if;
    return next; return;
  end if;
  if p_kind = 'excuse_approved' then
    out_title := '✅ تم قبول اعتذارك عن «' || v_ev || '»';
    out_body := 'أهلاً يا ' || v_name || ' ✅ تم قبول اعتذارك عن «' || v_ev || '» في لجنة ' || v_comm ||
      case when coalesce(trim(p_reason), '') <> '' then ' (السبب: ' || trim(p_reason) || ')' else '' end ||
      ' واحتساب اليوم غياب بعذر بدون أي خصم من نقاطك أو التزامك. بالتوفيق دائماً 🌷';
    return next; return;
  end if;
  if p_kind = 'excuse_rejected' then
    out_title := '❌ لم يُقبل اعتذارك عن «' || v_ev || '»';
    out_body := 'أهلاً يا ' || v_name || ' ❌ تم رفض طلب الاعتذار المقدم عن «' || v_ev || '» في لجنة ' || v_comm || '. يُرجى التواصل مع Head لجنة ' || v_comm || ' أو الحضور لتفادي احتسابه غياباً بدون عذر.';
    return next; return;
  end if;
  if p_kind = 'late_approved' then
    out_title := '⏱️✅ تم قبول عذر التأخير — «' || v_ev || '»';
    out_body := 'أهلاً يا ' || v_name || ' ⏱️ تم اعتماد عذر التأخير الخاص بك في «' || v_ev || '» (لجنة ' || v_comm || ')' ||
      case when coalesce(trim(p_reason), '') <> '' then ' — السبب: ' || trim(p_reason) else '' end ||
      '، ولن يتم خصم نقاط عقابية من تقييمك.';
    return next; return;
  end if;
  if p_kind = 'late_penalty' then
    out_title := '⏱️⚠️ تسجيل تأخير بدون عذر — «' || v_ev || '»';
    out_body := 'تنبيه يا ' || v_name || ' ⚠️ تم تسجيل تأخيرك عن ميعاد «' || v_ev || '» ووقت السماح في لجنة ' || v_comm || ' بدون عذر مقبول، وتم خصم 3 نقاط وتقليل نسبة التقييم لهذا اليوم. برجاء الالتزام بالمواعيد مستقبلاً.';
    return next; return;
  end if;
  if p_kind = 'late_rejected' then
    out_title := '❌ تم رفض طلب التأخير — «' || v_ev || '»';
    out_body := 'أهلاً يا ' || v_name || ' ❌ لم تتم الموافقة على عذر التأخير عن «' || v_ev || '» في لجنة ' || v_comm || '. تواصل مع Head لجنة ' || v_comm || ' للمتابعة.';
    return next; return;
  end if;
  if p_kind = 'reminder' then
    out_title := '⏰ تذكير بفاعلية: ' || v_ev;
    out_body := 'يا ' || v_first || '، عندك فاعلية «' || v_ev || '»' ||
      case when coalesce(trim(p_place), '') <> '' then ' في ' || trim(p_place) else '' end ||
      case when coalesce(trim(p_deadline), '') <> '' then ' — روح اعمل اسكان قبل الساعة ' || trim(p_deadline) || ' علشان متتأخرش!' else ' — مستنيين حضورك في الميعاد!' end;
    return next; return;
  end if;
  out_title := '🔔 إشعار من فريق المتطوعين';
  out_body := 'أهلاً يا ' || v_name || '، لديك تحديث جديد في لجنة ' || v_comm || '.';
  return next;
end $$;

create function my_notifications() returns table(
  id uuid, kind text, title text, body text, action_type text, action_tab text, action_label text,
  event_id uuid, day_id uuid, broadcast_id uuid, expires_at timestamptz, is_read boolean, read_at timestamptz, created_at timestamptz
)
language sql stable security definer set search_path=public as $$
  select n.id, n.kind, n.title, n.body, n.action_type, n.action_tab, n.action_label,
         n.event_id, n.day_id, n.broadcast_id, n.expires_at, n.is_read, n.read_at, n.created_at
  from notifications n
  where n.user_id = (select auth.uid())
    and (n.expires_at is null or n.expires_at > now())
  order by n.created_at desc limit 60
$$;

create function mark_notification_read(p_id uuid) returns void
language sql security definer set search_path=public as $$
  update notifications set is_read = true, read_at = coalesce(read_at, now()) where id = p_id and user_id = (select auth.uid())
$$;

create function mark_all_notifications_read() returns void
language sql security definer set search_path=public as $$
  update notifications set is_read = true, read_at = coalesce(read_at, now()) where user_id = (select auth.uid()) and is_read = false
$$;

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
  late_excused boolean,
  late_request_status text
)
language sql stable security definer set search_path=public as $$
  select
    d.id, e.id, e.name, e.place, d.day, e.start_time, e.end_time, e.grace_minutes,
    e.late_time, e.target_scope, e.track_checkout, d.certificate_enabled,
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
      case when a.status = 'late' and coalesce(a.late_excused, false) then 1 else 0 end,
      case when a.status = 'late' and not coalesce(a.late_excused, false) then 1 else 0 end,
      case when a.status is null and x.member_id is null
           and (d.day < (now() at time zone 'Africa/Cairo')::date
                or (d.day = (now() at time zone 'Africa/Cairo')::date and e.end_time is not null and (now() at time zone 'Africa/Cairo')::time > e.end_time))
           then 1 else 0 end,
      case when a.checked_out_at is not null and a.scanned_at is not null
           then round(extract(epoch from (a.checked_out_at - a.scanned_at)) / 3600.0, 2)
           else 0 end
    ),
    case when x.member_id is not null then 'approved' else xr.status end,
    coalesce(x.reason, xr.reason),
    a.late_reason,
    coalesce(a.late_excused, false),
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
  if v_role = 'head' and v_scope not in ('ALL', 'BOARD', coalesce(v_comm, '')) then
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
      coalesce(a.late_excused, false) as late_excused,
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
  late_excused boolean,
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
    coalesce(a.late_excused, false),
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

create function pending_day_requests() returns table(
  req_kind text, day_id uuid, day date, event_id uuid, event_name text,
  member_id uuid, name text, committee text, faculty text, year text, whatsapp text, reason text, created_at timestamptz
)
language sql stable security definer set search_path=public as $$
  select * from (
    select 'excuse'::text as req_kind, ed.id as day_id, ed.day, e.id as event_id, e.name as event_name,
      p.id as member_id, p.name, p.committee, p.faculty, p.year, p.whatsapp, xr.reason, xr.created_at
    from excuse_requests xr join profiles p on p.id = xr.member_id join event_days ed on ed.id = xr.day_id join events e on e.id = ed.event_id
    where xr.status = 'pending' and my_role() in ('head', 'high_board') and (my_role() = 'high_board' or p.committee = my_committee())
    union all
    select 'late'::text as req_kind, ed.id as day_id, ed.day, e.id as event_id, e.name as event_name,
      p.id as member_id, p.name, p.committee, p.faculty, p.year, p.whatsapp, lr.reason, lr.created_at
    from late_requests lr join profiles p on p.id = lr.member_id join event_days ed on ed.id = lr.day_id join events e on e.id = ed.event_id
    where lr.status = 'pending' and my_role() in ('head', 'high_board') and (my_role() = 'high_board' or p.committee = my_committee())
  ) q order by q.day asc, q.created_at desc
$$;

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
      (select count(*) from registration_requests where status = 'pending' and (v_role = 'high_board' or committee = v_comm)) as pending_requests,
      (select count(*) from excuse_requests xr join profiles p on p.id = xr.member_id
       where xr.status = 'pending' and (v_role = 'high_board' or p.committee = v_comm)) as pending_excuses,
      (select count(*) from late_requests lr join profiles p on p.id = lr.member_id
       where lr.status = 'pending' and (v_role = 'high_board' or p.committee = v_comm)) as pending_late,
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
    where v_role = 'high_board' or e.target_scope in ('ALL', 'BOARD', v_comm)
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

create function delete_event(p_id uuid) returns void
language plpgsql security definer set search_path=public as $$
declare
  v_name text;
begin
  if coalesce(my_role(), '') <> 'high_board' then raise exception 'غير مسموح'; end if;
  select name into v_name from events where id = p_id;
  if not found then raise exception 'الفاعلية غير موجودة'; end if;
  delete from notifications where event_id = p_id or day_id in (select id from event_days where event_id = p_id);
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
  v_fac text := official_faculty(p_faculty, p_nid);
  v_year text := official_year(p_year, official_faculty(p_faculty, p_nid));
begin
  if coalesce(my_role(), '') <> 'high_board' then raise exception 'غير مسموح'; end if;
  if p_nid !~ '^\d{14}$' then raise exception 'الرقم القومي لازم 14 رقم'; end if;
  if length(trim(coalesce(p_name, ''))) < 2 then raise exception 'اكتب الاسم بالكامل'; end if;
  if trim(coalesce(p_faculty, '')) <> '' and v_fac is null then raise exception 'اختر كلية من الـ 21 كلية الرسمية لجامعة الإسكندرية'; end if;
  if trim(coalesce(p_year, '')) <> '' and v_year is null then raise exception 'الفرقة الدراسية غير صالحة لهذه الكلية'; end if;
  if v_comm is not null and v_comm not in ('OC', 'HR', 'Media', 'High Board') then raise exception 'اللجنة غير صحيحة'; end if;

  insert into roster(national_id, name, year, faculty, whatsapp, committee, created_at, updated_at)
  values(p_nid, trim(p_name), v_year, v_fac, nullif(trim(coalesce(p_whatsapp, '')), ''), v_comm, now(), now())
  on conflict (national_id) do update
  set name = excluded.name, year = excluded.year, faculty = excluded.faculty, whatsapp = excluded.whatsapp, committee = excluded.committee, updated_at = now();

  update profiles
  set name = trim(p_name), year = v_year, faculty = v_fac, whatsapp = nullif(trim(coalesce(p_whatsapp, '')), ''), committee = v_comm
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

create function import_roster_batch(p_rows jsonb) returns int
language plpgsql security definer set search_path=public as $$
declare v_cnt int := 0;
begin
  if coalesce(my_role(), '') <> 'high_board' then raise exception 'غير مسموح'; end if;
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' then raise exception 'بيانات الاستيراد غير صالحة'; end if;
  with src as (
    select trim(coalesce(x->>'national_id', '')) as national_id, trim(coalesce(x->>'name', '')) as name,
      nullif(trim(coalesce(x->>'year', '')), '') as year, nullif(trim(coalesce(x->>'faculty', '')), '') as faculty,
      nullif(trim(coalesce(x->>'whatsapp', '')), '') as whatsapp, nullif(trim(coalesce(x->>'committee', '')), '') as committee
    from jsonb_array_elements(p_rows) x
    where trim(coalesce(x->>'national_id', '')) ~ '^\d{14}$' and length(trim(coalesce(x->>'name', ''))) >= 2
      and (nullif(trim(coalesce(x->>'committee', '')), '') is null or trim(x->>'committee') in ('OC', 'HR', 'Media', 'High Board'))
  ),
  up as (
    insert into roster(national_id, name, year, faculty, whatsapp, committee, created_at, updated_at)
    select national_id, name, year, faculty, whatsapp, committee, now(), now() from src
    on conflict (national_id) do update
    set name = excluded.name, year = coalesce(excluded.year, roster.year), faculty = coalesce(excluded.faculty, roster.faculty), whatsapp = coalesce(excluded.whatsapp, roster.whatsapp), committee = coalesce(excluded.committee, roster.committee), updated_at = now()
    returning national_id
  )
  select count(*) into v_cnt from up;
  update profiles p
  set name = r.name, year = coalesce(r.year, p.year), faculty = coalesce(r.faculty, p.faculty), whatsapp = coalesce(r.whatsapp, p.whatsapp), committee = coalesce(r.committee, p.committee)
  from roster r
  where p.national_id = r.national_id and exists (select 1 from jsonb_array_elements(p_rows) x where trim(coalesce(x->>'national_id', '')) = r.national_id);
  perform log_audit('استيراد شيت Roster (Excel)', 'قاعدة البيانات', 'عدد الأعضاء المستوردين/المحدّثين: ' || v_cnt::text);
  return v_cnt;
end $$;

create function set_event_rsvp(p_day uuid, p_status text, p_reason text default null) returns text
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
  if v_hours_left <= 0 then raise exception 'بدأت الفاعلية بالفعل — انتهى وقت تسجيل الموقف المسبق'; end if;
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

create function event_rsvp_list(p_day uuid) returns jsonb
language plpgsql stable security definer set search_path=public as $$
declare
  v_role text := my_role(); v_comm text := case when my_role() = 'head' then my_committee() else null end;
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
    select r.national_id, p.id as profile_id, coalesce(p.name, r.name) as name, coalesce(p.year, r.year) as year,
      coalesce(p.faculty, r.faculty) as faculty, coalesce(p.whatsapp, r.whatsapp) as whatsapp,
      coalesce(p.committee, r.committee, case when p.role = 'high_board' then 'High Board' else 'بدون لجنة' end) as committee,
      coalesce(p.role, 'member') as role, case when p.id is null then 'unregistered' else p.status end as account_status,
      coalesce(rv.status, 'none') as rsvp_status, rv.reason as rsvp_reason,
      coalesce(rv.submitted_before_24h, true) as submitted_before_24h, rv.updated_at as rsvp_at,
      case when x.member_id is not null then 'approved' else xr.status end as excuse_status
    from roster r left join profiles p on p.national_id = r.national_id
    left join event_rsvps rv on rv.day_id = p_day and rv.member_id = p.id
    left join excused x on x.day_id = p_day and x.member_id = p.id
    left join excuse_requests xr on xr.day_id = p_day and xr.member_id = p.id
    where (v_role = 'high_board' or coalesce(p.committee, r.committee) = v_comm)
      and member_in_event(coalesce(p.role, 'member'), coalesce(p.committee, r.committee), v_day_row.target_scope)
    order by case coalesce(rv.status, 'none') when 'going' then 1 when 'late' then 2 when 'absent' then 3 else 4 end,
      coalesce(p.committee, r.committee), coalesce(p.name, r.name)
  )
  select jsonb_build_object(
    'total', count(*), 'responded', count(*) filter (where rsvp_status <> 'none'),
    'going', count(*) filter (where rsvp_status = 'going'), 'late', count(*) filter (where rsvp_status = 'late'),
    'absent', count(*) filter (where rsvp_status = 'absent'), 'no_response', count(*) filter (where rsvp_status = 'none')
  ), coalesce(jsonb_agg(to_jsonb(scoped)), '[]'::jsonb) into v_summary, v_members from scoped;
  return jsonb_build_object('day', to_jsonb(v_day_row), 'summary', v_summary, 'members', v_members);
end $$;

create function send_broadcast(p_target text, p_title text, p_body text, p_expires_at timestamptz default null) returns jsonb
language plpgsql security definer set search_path=public as $$
declare
  v_role text := my_role(); v_comm text := my_committee(); v_sender_name text;
  v_target text := coalesce(nullif(trim(p_target), ''), 'ALL');
  v_title text := trim(coalesce(p_title, '')); v_body text := trim(coalesce(p_body, ''));
  v_cnt int := 0; v_bid uuid;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  if length(v_title) < 2 then raise exception 'اكتب عنوان الرسالة الجماعية'; end if;
  if length(v_body) < 3 then raise exception 'اكتب نص الرسالة الجماعية'; end if;
  if p_expires_at is not null and p_expires_at <= now() then raise exception 'وقت انتهاء الرسالة لازم يكون في المستقبل'; end if;
  if v_role = 'head' then
    if v_comm is null then raise exception 'حسابك غير مرتبط بلجنة'; end if;
    v_target := v_comm;
  elsif v_target not in ('ALL', 'OC', 'HR', 'Media', 'High Board', 'BOARD') then
    raise exception 'تحديد الفئة المستهدفة غير صحيح';
  end if;
  select name into v_sender_name from profiles where id = auth.uid();
  insert into broadcast_logs(sender_id, sender_name, sender_role, target_scope, title, body, recipient_count, expires_at, updated_at)
  values(auth.uid(), coalesce(v_sender_name, 'الإدارة'), v_role, v_target, v_title, v_body, 0, p_expires_at, now()) returning id into v_bid;
  with rec as (
    select p.id, p.name, p.committee from profiles p where p.status = 'approved' and member_in_event(p.role, p.committee, v_target)
  ),
  ins as (
    insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id, broadcast_id, expires_at)
    select r.id, 'broadcast', '📢 ' || v_title,
      'أهلاً يا ' || coalesce(r.name, 'بطل') || ' 👋 (لجنة ' || coalesce(r.committee, 'الفريق') || ')' || E'\n\n' ||
      v_body || E'\n\n— ' || coalesce(v_sender_name, 'الإدارة') || ' (' || case when v_role = 'high_board' then 'High Board' else 'Head ' || coalesce(v_comm, '') end || ')',
      'broadcast', 'home', '💬 عرض الرسالة والتفاعل', null, v_bid, p_expires_at
    from rec r returning id
  )
  select count(*) into v_cnt from ins;
  update broadcast_logs set recipient_count = v_cnt where id = v_bid;
  perform log_audit('إرسال رسالة جماعية', 'الفئة: ' || v_target, v_title || ' • المستلمون: ' || v_cnt::text);
  return jsonb_build_object('id', v_bid, 'count', v_cnt, 'target', v_target);
end $$;

create function update_broadcast(p_id uuid, p_title text, p_body text, p_expires_at timestamptz default null) returns jsonb
language plpgsql security definer set search_path=public as $$
declare
  v_role text := my_role(); v_bl broadcast_logs;
  v_title text := trim(coalesce(p_title, '')); v_body text := trim(coalesce(p_body, '')); v_updated_notifs int := 0;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  select * into v_bl from broadcast_logs where id = p_id;
  if not found then raise exception 'الرسالة الجماعية غير موجودة'; end if;
  if v_role = 'head' and v_bl.sender_id is distinct from auth.uid() then raise exception 'يمكنك تعديل رسائلك فقط'; end if;
  if length(v_title) < 2 then raise exception 'اكتب عنوان الرسالة الجماعية'; end if;
  if length(v_body) < 3 then raise exception 'اكتب نص الرسالة الجماعية'; end if;
  update broadcast_logs set title = v_title, body = v_body, expires_at = p_expires_at, updated_at = now() where id = p_id;
  update notifications n
  set title = '📢 ' || v_title,
      body = 'أهلاً يا ' || coalesce(p.name, 'بطل') || ' 👋 (لجنة ' || coalesce(p.committee, 'الفريق') || ')' || E'\n\n' ||
             v_body || E'\n\n— ' || coalesce(v_bl.sender_name, 'الإدارة') ||
             ' (' || case when v_bl.sender_role = 'high_board' then 'High Board' else 'Head ' || coalesce(v_bl.target_scope, '') end || ') (معدّلة)',
      expires_at = p_expires_at
  from profiles p where n.broadcast_id = p_id and p.id = n.user_id;
  get diagnostics v_updated_notifs = row_count;
  perform log_audit('تعديل رسالة جماعية', 'الفئة: ' || v_bl.target_scope, v_title || ' • حُدثت عند: ' || v_updated_notifs::text);
  return jsonb_build_object('id', p_id, 'updated', v_updated_notifs);
end $$;

create function delete_broadcast(p_id uuid) returns void
language plpgsql security definer set search_path=public as $$
declare v_role text := my_role(); v_bl broadcast_logs;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  select * into v_bl from broadcast_logs where id = p_id;
  if not found then raise exception 'الرسالة الجماعية غير موجودة'; end if;
  if v_role = 'head' and v_bl.sender_id is distinct from auth.uid() then raise exception 'يمكنك حذف رسائلك فقط'; end if;
  delete from broadcast_logs where id = p_id;
  perform log_audit('حذف رسالة جماعية', 'الفئة: ' || v_bl.target_scope, v_bl.title);
end $$;

create function react_broadcast(p_broadcast_id uuid, p_reaction text default null) returns jsonb
language plpgsql security definer set search_path=public as $$
declare
  v_role text := my_role(); v_comm text := my_committee(); v_bl broadcast_logs;
  v_existing text; v_final text := null; v_counts jsonb;
begin
  if v_role is null then raise exception 'حسابك غير مفعل'; end if;
  select * into v_bl from broadcast_logs where id = p_broadcast_id;
  if not found then raise exception 'الرسالة غير موجودة'; end if;
  if v_bl.expires_at is not null and v_bl.expires_at <= now() then raise exception 'انتهت مدة ظهور هذه الرسالة'; end if;
  if not member_in_event(v_role, v_comm, v_bl.target_scope) and v_bl.sender_id is distinct from auth.uid() then raise exception 'غير مخصصة لك'; end if;
  if p_reaction is not null and p_reaction not in ('like', 'love', 'clap', 'fire', 'check') then raise exception 'نوع التفاعل غير صحيح'; end if;
  select reaction into v_existing from broadcast_reactions where broadcast_id = p_broadcast_id and user_id = auth.uid();
  if p_reaction is null or p_reaction = v_existing then
    delete from broadcast_reactions where broadcast_id = p_broadcast_id and user_id = auth.uid();
  else
    insert into broadcast_reactions(broadcast_id, user_id, reaction, updated_at) values(p_broadcast_id, auth.uid(), p_reaction, now())
    on conflict (broadcast_id, user_id) do update set reaction = excluded.reaction, updated_at = now();
    v_final := p_reaction;
  end if;
  update notifications set is_read = true, read_at = coalesce(read_at, now()) where broadcast_id = p_broadcast_id and user_id = auth.uid() and is_read = false;
  select jsonb_build_object(
    'like', count(*) filter (where reaction = 'like'), 'love', count(*) filter (where reaction = 'love'),
    'clap', count(*) filter (where reaction = 'clap'), 'fire', count(*) filter (where reaction = 'fire'),
    'check', count(*) filter (where reaction = 'check'), 'total', count(*)
  ) into v_counts from broadcast_reactions where broadcast_id = p_broadcast_id;
  return jsonb_build_object('my_reaction', v_final, 'reactions', v_counts);
end $$;

create function my_broadcasts() returns jsonb
language sql stable security definer set search_path=public as $$
  select coalesce(jsonb_agg(row_to_json(t)), '[]'::jsonb)
  from (
    select bl.id, bl.sender_name, bl.sender_role, bl.target_scope, bl.title, bl.body, bl.created_at, bl.updated_at, bl.expires_at,
      (select br.reaction from broadcast_reactions br where br.broadcast_id = bl.id and br.user_id = (select auth.uid())) as my_reaction,
      (select jsonb_build_object('like', count(*) filter (where r.reaction='like'), 'love', count(*) filter (where r.reaction='love'), 'clap', count(*) filter (where r.reaction='clap'), 'fire', count(*) filter (where r.reaction='fire'), 'check', count(*) filter (where r.reaction='check'), 'total', count(*)) from broadcast_reactions r where r.broadcast_id = bl.id) as reactions,
      (select n.id from notifications n where n.broadcast_id = bl.id and n.user_id = (select auth.uid()) limit 1) as notification_id,
      coalesce((select n.is_read from notifications n where n.broadcast_id = bl.id and n.user_id = (select auth.uid()) limit 1), true) as is_read
    from broadcast_logs bl
    where my_role() is not null and (bl.expires_at is null or bl.expires_at > now())
      and (member_in_event(my_role(), my_committee(), bl.target_scope) or bl.sender_id = (select auth.uid()))
    order by bl.created_at desc limit 20
  ) t
$$;

create function staff_broadcasts() returns jsonb
language plpgsql stable security definer set search_path=public as $$
declare v_role text := my_role(); v_comm text := my_committee();
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  return coalesce((
    select jsonb_agg(row_to_json(t)) from (
      select bl.id, bl.sender_id, bl.sender_name, bl.sender_role, bl.target_scope, bl.title, bl.body, bl.recipient_count,
        bl.created_at, bl.updated_at, bl.expires_at, (bl.expires_at is not null and bl.expires_at <= now()) as is_expired,
        (bl.sender_id = (select auth.uid()) or v_role = 'high_board') as can_edit,
        (select count(*) from notifications n where n.broadcast_id = bl.id and n.is_read = true) as read_count,
        (select jsonb_build_object('like', count(*) filter (where r.reaction='like'), 'love', count(*) filter (where r.reaction='love'), 'clap', count(*) filter (where r.reaction='clap'), 'fire', count(*) filter (where r.reaction='fire'), 'check', count(*) filter (where r.reaction='check'), 'total', count(*)) from broadcast_reactions r where r.broadcast_id = bl.id) as reactions
      from broadcast_logs bl
      where v_role = 'high_board' or bl.sender_id = (select auth.uid()) or bl.target_scope = v_comm
      order by bl.created_at desc limit 40
    ) t
  ), '[]'::jsonb);
end $$;

create function broadcast_stats(p_broadcast_id uuid) returns jsonb
language plpgsql stable security definer set search_path=public as $$
declare v_role text := my_role(); v_comm text := my_committee(); v_bl broadcast_logs; v_summary jsonb; v_members jsonb;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  select * into v_bl from broadcast_logs where id = p_broadcast_id;
  if not found then raise exception 'الرسالة الجماعية غير موجودة'; end if;
  if v_role = 'head' and v_bl.sender_id is distinct from auth.uid() and v_bl.target_scope <> coalesce(v_comm, '') then raise exception 'غير مسموح بعرض إحصائية لجنة أخرى'; end if;
  with target_members as (
    select p.id as member_id, p.name, p.national_id,
      coalesce(p.committee, case when p.role = 'high_board' then 'High Board' else 'بدون لجنة' end) as committee,
      p.faculty, p.year, p.whatsapp, br.reaction, br.updated_at as reacted_at, coalesce(n.is_read, false) as is_read, n.read_at
    from profiles p
    left join broadcast_reactions br on br.broadcast_id = p_broadcast_id and br.user_id = p.id
    left join notifications n on n.broadcast_id = p_broadcast_id and n.user_id = p.id
    where p.status = 'approved' and member_in_event(p.role, p.committee, v_bl.target_scope) and (v_role = 'high_board' or p.committee = v_comm)
    order by case when br.reaction is not null then 0 else 1 end, br.updated_at desc nulls last, coalesce(n.is_read, false) desc, p.name asc
  )
  select jsonb_build_object(
    'total', count(*), 'read', count(*) filter (where is_read), 'unread', count(*) filter (where not is_read),
    'reacted', count(*) filter (where reaction is not null), 'none', count(*) filter (where reaction is null),
    'like', count(*) filter (where reaction='like'), 'love', count(*) filter (where reaction='love'),
    'clap', count(*) filter (where reaction='clap'), 'fire', count(*) filter (where reaction='fire'), 'check', count(*) filter (where reaction='check')
  ), coalesce(jsonb_agg(to_jsonb(tm)), '[]'::jsonb) into v_summary, v_members from target_members tm;
  return jsonb_build_object('broadcast', to_jsonb(v_bl), 'summary', v_summary, 'members', v_members);
end $$;

create function process_auto_event_messages() returns jsonb
language plpgsql security definer set search_path=public as $$
declare
  cairo timestamp := now() at time zone 'Africa/Cairo'; v_ev record; v_cnt int;
  v_total_thanks int := 0; v_total_missed int := 0; v_total_rsvp24 int := 0; v_queued jsonb := '[]'::jsonb;
begin
  if not pg_try_advisory_xact_lock(7070707) then return jsonb_build_object('skipped', true); end if;
  for v_ev in
    select e.* from events e
    where e.end_date >= (cairo::date - 7) and ((e.end_date + coalesce(e.end_time, time '23:59:00'))::timestamp + interval '1 hour') <= cairo
  loop
    insert into event_dispatches(event_id, kind, sent_by, mode, recipient_count) values(v_ev.id, 'thanks', null, 'auto', 0) on conflict (event_id, kind) do nothing;
    if found then
      with rec as (
        select distinct p.id as uid, p.name, p.committee from attendance a join event_days ed on ed.id = a.day_id and ed.event_id = v_ev.id
        join profiles p on p.id = a.member_id and p.status = 'approved'
      ),
      ins as (
        insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id)
        select r.uid, 'thanks', m.out_title, m.out_body, 'history', 'home', '📜 عرض سجل الحضور والشهادات', v_ev.id
        from rec r cross join lateral format_personal_message('thanks', r.uid, r.name, r.committee, v_ev.name, null, null, 0, null) m returning id
      ) select count(*) into v_cnt from ins;
      update event_dispatches set recipient_count = v_cnt where event_id = v_ev.id and kind = 'thanks';
      v_total_thanks := v_total_thanks + v_cnt; v_queued := v_queued || jsonb_build_array(jsonb_build_object('kind', 'event_thanks_push', 'eventId', v_ev.id));
      if v_cnt > 0 then insert into audit_logs(actor_name, actor_role, action, target_name, details) values('النظام التلقائي', 'system', 'إرسال شكر تلقائي بعد الفاعلية بساعة', v_ev.name, 'المستلمون: ' || v_cnt::text); end if;
    end if;

    insert into event_dispatches(event_id, kind, sent_by, mode, recipient_count) values(v_ev.id, 'missed', null, 'auto', 0) on conflict (event_id, kind) do nothing;
    if found then
      with rec as (
        select p.id as uid, p.name, p.committee from profiles p where p.status = 'approved' and member_in_event(p.role, p.committee, v_ev.target_scope)
          and not exists (select 1 from attendance a join event_days ed on ed.id = a.day_id where ed.event_id = v_ev.id and a.member_id = p.id)
          and not exists (select 1 from excused x join event_days ed on ed.id = x.day_id where ed.event_id = v_ev.id and x.member_id = p.id)
      ),
      ins as (
        insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id)
        select r.uid, 'missed', m.out_title, m.out_body, 'history', 'home', '📅 عرض الفاعليات القادمة', v_ev.id
        from rec r cross join lateral format_personal_message('missed', r.uid, r.name, r.committee, v_ev.name, null, null, 0, null) m returning id
      ) select count(*) into v_cnt from ins;
      update event_dispatches set recipient_count = v_cnt where event_id = v_ev.id and kind = 'missed';
      v_total_missed := v_total_missed + v_cnt; v_queued := v_queued || jsonb_build_array(jsonb_build_object('kind', 'event_missed_push', 'eventId', v_ev.id));
      if v_cnt > 0 then insert into audit_logs(actor_name, actor_role, action, target_name, details) values('النظام التلقائي', 'system', 'إرسال افتقاد تلقائي بعد الفاعلية بساعة', v_ev.name, 'المستلمون: ' || v_cnt::text); end if;
    end if;
  end loop;

  for v_ev in
    select e.*, (select ed.id from event_days ed where ed.event_id = e.id order by ed.day asc limit 1) as first_day_id
    from events e
    where (e.start_date + coalesce(e.start_time, time '09:00:00'))::timestamp > (cairo + make_interval(hours => coalesce(e.rsvp_cutoff_hours, 24)))
      and (e.start_date + coalesce(e.start_time, time '09:00:00'))::timestamp <= (cairo + make_interval(hours => coalesce(e.rsvp_cutoff_hours, 24) + 24))
  loop
    if v_ev.first_day_id is null then continue; end if;
    insert into event_dispatches(event_id, kind, sent_by, mode, recipient_count) values(v_ev.id, 'rsvp_24h', null, 'auto', 0) on conflict (event_id, kind) do nothing;
    if found then
      with rec as (
        select p.id as uid, p.name, p.committee from profiles p where p.status = 'approved' and is_evaluated_member(p.role, p.committee) and member_in_event(p.role, p.committee, v_ev.target_scope)
          and not exists (select 1 from event_rsvps rv where rv.day_id = v_ev.first_day_id and rv.member_id = p.id)
      ),
      ins as (
        insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id, day_id)
        select r.uid, 'reminder', '⏳ سجّل موقف حضورك في «' || v_ev.name || '»',
          'أهلاً يا ' || coalesce(r.name, 'بطل') || ' (لجنة ' || coalesce(r.committee, 'الفريق') || ') ⚠️ لم تسجل موقفك من فاعلية «' || v_ev.name || '» (' || v_ev.start_date::text || ') بعد! لازم تختار (هحضر / هحضر متأخر بعذر / مش هحضر بسبب) ' || case when coalesce(v_ev.rsvp_cutoff_hours, 24) = 0 then 'قبل بداية الفاعلية' else 'قبل بداية الفاعلية بـ ' || coalesce(v_ev.rsvp_cutoff_hours, 24)::text || ' ساعة' end || ' حتى لا يُغلق التسجيل.',
          'calendar', 'home', '🗓️ افتح الكالندر وسجّل موقفك', v_ev.id, v_ev.first_day_id
        from rec r returning id
      ) select count(*) into v_cnt from ins;
      update event_dispatches set recipient_count = v_cnt where event_id = v_ev.id and kind = 'rsvp_24h';
      v_total_rsvp24 := v_total_rsvp24 + v_cnt; v_queued := v_queued || jsonb_build_array(jsonb_build_object('kind', 'rsvp_24h_push', 'eventId', v_ev.id));
    end if;
  end loop;
  return jsonb_build_object('thanks', v_total_thanks, 'missed', v_total_missed, 'rsvp24', v_total_rsvp24, 'queued', v_queued);
end $$;

create function get_push_targets(
  p_kind text, p_event_id uuid default null, p_target_user_id uuid default null
) returns table(endpoint text, p256dh text, auth text, title text, body text, url text)
language plpgsql security definer set search_path=public as $$
declare
  v_role text := my_role(); v_comm text := my_committee(); v_ev events;
  v_today date := (now() at time zone 'Africa/Cairo')::date; v_dl text; v_cnt int := 0; v_first_day uuid;
begin
  if auth.uid() is null then raise exception 'غير مسموح'; end if;

  if p_kind in ('new_registration', 'new_excuse', 'new_late', 'new_complaint') then
    return query
    select distinct on (ps.endpoint) ps.endpoint, ps.p256dh, ps.auth, n.title, n.body, '/?notif=' || n.id::text
    from profiles p join push_subscriptions ps on ps.user_id = p.id
    join lateral (
      select n1.id, n1.title, n1.body from notifications n1
      where n1.user_id = p.id and n1.kind = 'request' and n1.created_at >= now() - interval '2 minutes'
        and ((p_kind = 'new_complaint' and (n1.action_tab = 'complaints' or n1.title like '%شكوى%' or n1.title like '%اقتراح%'))
          or (p_kind = 'new_registration' and n1.action_tab = 'admin')
          or (p_kind in ('new_excuse', 'new_late') and n1.action_tab = 'report'))
      order by n1.created_at desc limit 1
    ) n on true
    where p.status = 'approved' and (p.role = 'high_board' or (p_kind in ('new_excuse', 'new_late', 'new_complaint') and p.role = 'head' and p.committee = v_comm));
    return;
  end if;

  if p_kind in ('event_created_push', 'event_thanks_push', 'event_missed_push', 'rsvp_24h_push') and p_event_id is not null then
    return query
    select distinct on (ps.endpoint) ps.endpoint, ps.p256dh, ps.auth, n.title, n.body, '/?notif=' || n.id::text
    from notifications n join push_subscriptions ps on ps.user_id = n.user_id
    where n.event_id = p_event_id and n.created_at >= now() - interval '10 minutes'
      and ((p_kind = 'event_thanks_push' and n.kind = 'thanks') or (p_kind = 'event_missed_push' and n.kind = 'missed') or (p_kind in ('event_created_push', 'rsvp_24h_push') and n.kind = 'reminder'));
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
    select p.id, 'info', '🎉 مبروك يا ' || split_part(coalesce(p.name, 'بطل'), ' ', 1) || '! تم تفعيل حسابك',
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
      select p.id, p.name, p.committee, (
        select count(*) from event_days ed join events e on e.id = ed.event_id
        left join attendance a on a.day_id = ed.id and a.member_id = p.id left join excused x on x.day_id = ed.id and x.member_id = p.id
        where ed.day < v_today and member_in_event(p.role, p.committee, e.target_scope) and a.member_id is null and x.member_id is null
      ) as abs_cnt from profiles p where p.id = p_target_user_id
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
      insert into event_dispatches(event_id, kind, sent_by, mode, recipient_count) values(p_event_id, 'reminder', auth.uid(), 'manual', 0)
      on conflict (event_id, kind) do update set sent_by = auth.uid(), mode = 'manual', sent_at = now();
      return query
      with rec as (select p.id as uid, p.name, p.committee from profiles p where p.status = 'approved' and member_in_event(p.role, p.committee, v_ev.target_scope) and (v_role = 'high_board' or p.committee = v_comm)),
      ins as (
        insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id)
        select r.uid, 'reminder', m.out_title, m.out_body, 'scan', 'home', '📷 افتح مسح QR الآن', p_event_id
        from rec r cross join lateral format_personal_message('reminder', r.uid, r.name, r.committee, v_ev.name, v_ev.place, v_dl, 0, null) m returning id, user_id, title, body
      ) select ps.endpoint, ps.p256dh, ps.auth, i.title, i.body, '/?notif=' || i.id::text from ins i join push_subscriptions ps on ps.user_id = i.user_id;
      select count(*) into v_cnt from notifications where event_id = p_event_id and kind = 'reminder' and created_at = now();
      update event_dispatches set recipient_count = v_cnt where event_id = p_event_id and kind = 'reminder';
      perform log_audit('إرسال تذكير فاعلية', v_ev.name, 'المستلمون: ' || v_cnt::text);
      return;
    end if;

    if p_kind = 'event_rsvp_remind' then
      select ed.id into v_first_day from event_days ed where ed.event_id = p_event_id order by ed.day asc limit 1;
      if v_first_day is null then return; end if;
      insert into event_dispatches(event_id, kind, sent_by, mode, recipient_count) values(p_event_id, 'rsvp_24h', auth.uid(), 'manual', 0)
      on conflict (event_id, kind) do update set sent_by = auth.uid(), mode = 'manual', sent_at = now();
      return query
      with rec as (
        select p.id as uid, p.name, p.committee from profiles p
        where p.status = 'approved' and is_evaluated_member(p.role, p.committee) and member_in_event(p.role, p.committee, v_ev.target_scope) and (v_role = 'high_board' or p.committee = v_comm)
          and not exists (select 1 from event_rsvps rv where rv.day_id = v_first_day and rv.member_id = p.id)
      ),
      ins as (
        insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id, day_id)
        select r.uid, 'reminder', '⏳ سجّل موقف حضورك في «' || v_ev.name || '»',
          'أهلاً يا ' || coalesce(r.name, 'بطل') || ' (لجنة ' || coalesce(r.committee, 'الفريق') || ') ⚠️ لم تسجل موقفك من فاعلية «' || v_ev.name || '» (' || v_ev.start_date::text || ') بعد! لازم تختار (هحضر / هحضر متأخر بعذر / مش هحضر بسبب) ' || case when coalesce(v_ev.rsvp_cutoff_hours, 24) = 0 then 'قبل بداية الفاعلية' else 'قبل بداية الفاعلية بـ ' || coalesce(v_ev.rsvp_cutoff_hours, 24)::text || ' ساعة' end || ' حتى لا يُغلق التسجيل.',
          'calendar', 'home', '🗓️ افتح الكالندر وسجّل موقفك', p_event_id, v_first_day
        from rec r returning id, user_id, title, body
      ) select ps.endpoint, ps.p256dh, ps.auth, i.title, i.body, '/?notif=' || i.id::text from ins i join push_subscriptions ps on ps.user_id = i.user_id;
      select count(*) into v_cnt from notifications where event_id = p_event_id and day_id = v_first_day and kind = 'reminder' and created_at = now();
      update event_dispatches set recipient_count = v_cnt where event_id = p_event_id and kind = 'rsvp_24h';
      perform log_audit('تنبيه من لم يسجل موقفه', v_ev.name, 'المستلمون: ' || v_cnt::text);
      return;
    end if;

    if p_kind = 'event_thanks' then
      insert into event_dispatches(event_id, kind, sent_by, mode, recipient_count) values(p_event_id, 'thanks', auth.uid(), 'manual', 0)
      on conflict (event_id, kind) do update set sent_by = auth.uid(), mode = 'manual', sent_at = now();
      return query
      with rec as (
        select distinct p.id as uid, p.name, p.committee from attendance a join event_days ed on ed.id = a.day_id and ed.event_id = p_event_id
        join profiles p on p.id = a.member_id and p.status = 'approved' where v_role = 'high_board' or p.committee = v_comm
      ),
      ins as (
        insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id)
        select r.uid, 'thanks', m.out_title, m.out_body, 'history', 'home', '📜 عرض سجل الحضور والشهادات', p_event_id
        from rec r cross join lateral format_personal_message('thanks', r.uid, r.name, r.committee, v_ev.name, null, null, 0, null) m returning id, user_id, title, body
      ) select ps.endpoint, ps.p256dh, ps.auth, i.title, i.body, '/?notif=' || i.id::text from ins i join push_subscriptions ps on ps.user_id = i.user_id;
      select count(*) into v_cnt from notifications where event_id = p_event_id and kind = 'thanks' and created_at = now();
      update event_dispatches set recipient_count = v_cnt where event_id = p_event_id and kind = 'thanks';
      perform log_audit('إرسال رسالة شكر للحاضرين', v_ev.name, 'المستلمون: ' || v_cnt::text);
      return;
    end if;

    if p_kind = 'event_missed' then
      insert into event_dispatches(event_id, kind, sent_by, mode, recipient_count) values(p_event_id, 'missed', auth.uid(), 'manual', 0)
      on conflict (event_id, kind) do update set sent_by = auth.uid(), mode = 'manual', sent_at = now();
      return query
      with rec as (
        select p.id as uid, p.name, p.committee from profiles p
        where p.status = 'approved' and member_in_event(p.role, p.committee, v_ev.target_scope) and (v_role = 'high_board' or p.committee = v_comm)
          and not exists (select 1 from attendance a join event_days ed on ed.id = a.day_id where ed.event_id = p_event_id and a.member_id = p.id)
          and not exists (select 1 from excused x join event_days ed on ed.id = x.day_id where ed.event_id = p_event_id and x.member_id = p.id)
      ),
      ins as (
        insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id)
        select r.uid, 'missed', m.out_title, m.out_body, 'history', 'home', '📅 عرض الفاعليات القادمة', p_event_id
        from rec r cross join lateral format_personal_message('missed', r.uid, r.name, r.committee, v_ev.name, null, null, 0, null) m returning id, user_id, title, body
      ) select ps.endpoint, ps.p256dh, ps.auth, i.title, i.body, '/?notif=' || i.id::text from ins i join push_subscriptions ps on ps.user_id = i.user_id;
      select count(*) into v_cnt from notifications where event_id = p_event_id and kind = 'missed' and created_at = now();
      update event_dispatches set recipient_count = v_cnt where event_id = p_event_id and kind = 'missed';
      perform log_audit('إرسال رسالة تشجيع للغائبين', v_ev.name, 'المستلمون: ' || v_cnt::text);
      return;
    end if;
  end if;

  if p_kind = 'warn_3_absences' then
    return query
    with absent_counts as (
      select p.id as uid, p.name, p.committee, count(*) as abs_cnt from profiles p
      join event_days ed on ed.day < v_today join events e on e.id = ed.event_id
      left join attendance a on a.day_id = ed.id and a.member_id = p.id left join excused x on x.day_id = ed.id and x.member_id = p.id
      where p.status = 'approved' and member_in_event(p.role, p.committee, e.target_scope)
        and (v_role = 'high_board' or p.committee = v_comm) and a.member_id is null and x.member_id is null
      group by p.id, p.name, p.committee having count(*) >= 3
    ),
    ins as (
      insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label)
      select ac.uid, 'warning', m.out_title, m.out_body, 'history', 'home', '📊 مراجعة سجلي وحضوري'
      from absent_counts ac cross join lateral format_personal_message('warning', ac.uid, ac.name, ac.committee, null, null, null, ac.abs_cnt, null) m returning id, user_id, title, body
    ) select ps.endpoint, ps.p256dh, ps.auth, i.title, i.body, '/?notif=' || i.id::text from ins i join push_subscriptions ps on ps.user_id = i.user_id;
    perform log_audit('إرسال تحذير جماعي (3+ غيابات)', 'المتغيبون', null);
    return;
  end if;
end $$;

create function dispatch_event_message(p_kind text, p_event_id uuid) returns int
language plpgsql security definer set search_path=public as $$
declare v_cnt int := 0;
begin
  perform get_push_targets(p_kind, p_event_id, null);
  select recipient_count into v_cnt from event_dispatches
  where event_id = p_event_id and kind = case p_kind
    when 'event_reminder' then 'reminder' when 'event_thanks' then 'thanks'
    when 'event_missed' then 'missed' when 'event_rsvp_remind' then 'rsvp_24h' else p_kind end;
  return coalesce(v_cnt, 0);
end $$;

create function delete_notification(p_id uuid) returns void
language sql security definer set search_path=public as $$
  delete from notifications where id = p_id and user_id = (select auth.uid())
$$;

create function delete_all_notifications(p_only_read boolean default false) returns int
language plpgsql security definer set search_path=public as $$
declare v_cnt int := 0;
begin
  if auth.uid() is null then raise exception 'غير مسموح'; end if;
  delete from notifications where user_id = auth.uid() and (not p_only_read or is_read = true);
  get diagnostics v_cnt = row_count;
  return v_cnt;
end $$;

create function reset_password_with_nid(p_email text, p_nid text, p_new_password text) returns boolean
language plpgsql security definer set search_path=public, extensions as $$
declare v_email text := lower(trim(coalesce(p_email, ''))); v_nid text := trim(coalesce(p_nid, '')); v_uid uuid; v_match_name text;
begin
  if v_email = '' or v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'أدخل البريد الإلكتروني بشكل صحيح'; end if;
  if v_nid !~ '^\d{14}$' then raise exception 'الرقم القومي لازم 14 رقم'; end if;
  if length(coalesce(p_new_password, '')) < 6 then raise exception 'كلمة المرور الجديدة لازم 6 أحرف على الأقل'; end if;
  select u.id into v_uid from auth.users u where lower(u.email) = v_email limit 1;
  if v_uid is null then raise exception 'البريد الإلكتروني غير مسجل في النظام'; end if;
  select p.name into v_match_name from profiles p where p.id = v_uid and p.national_id = v_nid;
  if v_match_name is null then select rr.name into v_match_name from registration_requests rr where rr.id = v_uid and rr.national_id = v_nid; end if;
  if v_match_name is null then raise exception 'الرقم القومي غير مطابق لهذا البريد الإلكتروني'; end if;
  update auth.users set encrypted_password = extensions.crypt(p_new_password, extensions.gen_salt('bf', 10)), updated_at = now() where id = v_uid;
  insert into audit_logs(actor_id, actor_name, actor_role, action, target_name, details)
  values(v_uid, v_match_name, 'member', 'إعادة تعيين كلمة المرور', v_match_name, 'تم التحقق بالرقم القومي');
  return true;
end $$;

create function cleanup_push_endpoints(p_endpoints text[]) returns void
language plpgsql security definer set search_path=public as $$
begin
  if auth.uid() is null or p_endpoints is null or array_length(p_endpoints, 1) is null then return; end if;
  delete from push_subscriptions where endpoint = any(p_endpoints);
end $$;

create function roster_directory() returns jsonb
language plpgsql stable security definer set search_path=public as $$
begin
  if coalesce(my_role(), '') <> 'high_board' then raise exception 'غير مسموح'; end if;
  return coalesce((
    select jsonb_agg(row_to_json(t)) from (
      with merged as (
        select coalesce(r.national_id, p.national_id) as national_id,
          coalesce(nullif(trim(p.name), ''), r.name) as name,
          coalesce(nullif(trim(p.year), ''), r.year) as year,
          coalesce(nullif(trim(p.faculty), ''), r.faculty) as faculty,
          coalesce(nullif(trim(p.whatsapp), ''), nullif(trim(r.whatsapp), '')) as whatsapp,
          coalesce(p.committee, r.committee) as committee, coalesce(p.role, 'member') as role,
          case when p.id is null then 'unregistered' else p.status end as account_status,
          greatest(coalesce(r.updated_at, r.created_at, now()), coalesce(p.updated_at, p.created_at, now())) as updated_at
        from roster r full outer join profiles p on p.national_id = r.national_id
      )
      select * from merged order by name asc nulls last
    ) t
  ), '[]'::jsonb);
end $$;

create function sync_accounts_to_roster() returns jsonb
language plpgsql security definer set search_path=public as $$
declare v_ins int := 0; v_upd_roster int := 0; v_upd_prof int := 0; v_total int := 0;
begin
  if auth.uid() is not null and coalesce(my_role(), '') <> 'high_board' then raise exception 'غير مسموح'; end if;
  with ins as (
    insert into roster(national_id, name, year, faculty, whatsapp, committee, created_at, updated_at)
    select p.national_id, coalesce(nullif(trim(p.name), ''), 'عضو'), nullif(trim(coalesce(p.year, '')), ''), nullif(trim(coalesce(p.faculty, '')), ''), nullif(trim(coalesce(p.whatsapp, '')), ''), p.committee, coalesce(p.created_at, now()), coalesce(p.updated_at, p.created_at, now())
    from profiles p where not exists (select 1 from roster r where r.national_id = p.national_id)
    on conflict (national_id) do nothing returning national_id
  ) select count(*) into v_ins from ins;
  with src as (
    select p.national_id, coalesce(nullif(trim(p.name), ''), nullif(trim(rr.name), '')) as s_name, coalesce(nullif(trim(p.year), ''), nullif(trim(rr.year), '')) as s_year,
      coalesce(nullif(trim(p.faculty), ''), nullif(trim(rr.faculty), '')) as s_faculty, coalesce(nullif(trim(p.whatsapp), ''), nullif(trim(rr.whatsapp), '')) as s_wa,
      coalesce(p.committee, rr.committee) as s_comm, coalesce(p.updated_at, p.created_at, now()) as s_ts
    from profiles p left join registration_requests rr on rr.id = p.id
  ),
  upd_r as (
    update roster r set name = coalesce(s.s_name, r.name), year = coalesce(s.s_year, r.year), faculty = coalesce(s.s_faculty, r.faculty), whatsapp = coalesce(s.s_wa, r.whatsapp), committee = coalesce(s.s_comm, r.committee), updated_at = greatest(coalesce(r.updated_at, now()), s.s_ts)
    from src s where r.national_id = s.national_id
      and (r.name is distinct from coalesce(s.s_name, r.name) or r.year is distinct from coalesce(s.s_year, r.year) or r.faculty is distinct from coalesce(s.s_faculty, r.faculty) or r.whatsapp is distinct from coalesce(s.s_wa, r.whatsapp) or r.committee is distinct from coalesce(s.s_comm, r.committee))
    returning r.national_id
  ) select count(*) into v_upd_roster from upd_r;
  with upd_p as (
    update profiles p set name = coalesce(nullif(trim(p.name), ''), r.name), year = coalesce(nullif(trim(p.year), ''), r.year), faculty = coalesce(nullif(trim(p.faculty), ''), r.faculty), whatsapp = coalesce(nullif(trim(p.whatsapp), ''), nullif(trim(r.whatsapp), '')), committee = coalesce(p.committee, r.committee)
    from roster r where p.national_id = r.national_id
      and (nullif(trim(coalesce(p.name, '')), '') is null and nullif(trim(coalesce(r.name, '')), '') is not null or nullif(trim(coalesce(p.year, '')), '') is null and nullif(trim(coalesce(r.year, '')), '') is not null or nullif(trim(coalesce(p.faculty, '')), '') is null and nullif(trim(coalesce(r.faculty, '')), '') is not null or nullif(trim(coalesce(p.whatsapp, '')), '') is null and nullif(trim(coalesce(r.whatsapp, '')), '') is not null or p.committee is null and r.committee is not null)
    returning p.id
  ) select count(*) into v_upd_prof from upd_p;
  select count(*) into v_total from roster;
  if auth.uid() is not null then perform log_audit('مزامنة وسحب الحسابات لقاعدة البيانات', 'Roster', 'إضافة: ' || v_ins || ' • تحديث Roster: ' || v_upd_roster || ' • استكمال حسابات: ' || v_upd_prof); end if;
  return jsonb_build_object('inserted', v_ins, 'updated_roster', v_upd_roster, 'updated_profiles', v_upd_prof, 'total', v_total);
end $$;

create function team_demographics() returns jsonb
language plpgsql stable security definer set search_path=public as $$
declare v_role text := my_role(); v_comm text := case when my_role() = 'head' then my_committee() else null end; v_today date := (now() at time zone 'Africa/Cairo')::date;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  return coalesce((
    select jsonb_agg(row_to_json(t)) from (
      with base as (
        select coalesce(r.national_id, p.national_id) as national_id, coalesce(nullif(trim(p.name), ''), r.name) as name,
          coalesce(p.committee, r.committee, 'بدون لجنة') as committee, coalesce(p.role, 'member') as role,
          coalesce(nullif(trim(p.faculty), ''), nullif(trim(r.faculty), ''), '') as faculty,
          coalesce(nullif(trim(p.year), ''), nullif(trim(r.year), ''), '') as year,
          coalesce(nullif(trim(p.whatsapp), ''), nullif(trim(r.whatsapp), ''), '') as whatsapp,
          case when p.id is null then 'unregistered' else p.status end as account_status,
          case when coalesce(r.national_id, p.national_id) ~ '^[23]\d{13}$' and substring(coalesce(r.national_id, p.national_id), 4, 2)::int between 1 and 12 and substring(coalesce(r.national_id, p.national_id), 6, 2)::int between 1 and 31
            then make_date(case when left(coalesce(r.national_id, p.national_id), 1) = '2' then 1900 else 2000 end + substring(coalesce(r.national_id, p.national_id), 2, 2)::int,
              substring(coalesce(r.national_id, p.national_id), 4, 2)::int,
              least(substring(coalesce(r.national_id, p.national_id), 6, 2)::int, extract(day from (date_trunc('month', make_date(case when left(coalesce(r.national_id, p.national_id), 1) = '2' then 1900 else 2000 end + substring(coalesce(r.national_id, p.national_id), 2, 2)::int, substring(coalesce(r.national_id, p.national_id), 4, 2)::int, 1)) + interval '1 month - 1 day'))::int))
            else null end as birth_date
        from roster r full outer join profiles p on p.national_id = r.national_id
        where v_role = 'high_board' or coalesce(p.committee, r.committee) = v_comm
      )
      select national_id, name, committee, role, faculty, year, whatsapp, account_status, birth_date::text as birth_date,
        case when birth_date is not null then extract(year from age(v_today, birth_date))::int else null end as age
      from base order by name asc nulls last
    ) t
  ), '[]'::jsonb);
end $$;

create function team_birthdays() returns jsonb
language plpgsql stable security definer set search_path=public as $$
declare v_role text := my_role(); v_comm text := case when my_role() = 'head' then my_committee() else null end; v_today date := (now() at time zone 'Africa/Cairo')::date; v_cur_year int := extract(year from v_today)::int;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  return coalesce((
    select jsonb_agg(row_to_json(t)) from (
      with parsed as (
        select r.national_id, coalesce(nullif(trim(p.name), ''), r.name) as name, coalesce(p.committee, r.committee, 'بدون لجنة') as committee,
          coalesce(p.role, 'member') as role, coalesce(nullif(trim(p.faculty), ''), r.faculty) as faculty,
          coalesce(nullif(trim(p.year), ''), r.year) as year, coalesce(nullif(trim(p.whatsapp), ''), nullif(trim(r.whatsapp), '')) as whatsapp,
          (case when left(r.national_id, 1) = '2' then 1900 else 2000 end + substring(r.national_id, 2, 2)::int) as birth_year,
          substring(r.national_id, 4, 2)::int as birth_month, substring(r.national_id, 6, 2)::int as birth_day
        from roster r left join profiles p on p.national_id = r.national_id
        where r.national_id ~ '^[23]\d{13}$' and substring(r.national_id, 4, 2)::int between 1 and 12 and substring(r.national_id, 6, 2)::int between 1 and 31
          and (v_role = 'high_board' or coalesce(p.committee, r.committee) = v_comm)
      ),
      calc as (
        select *, make_date(v_cur_year, birth_month, least(birth_day, extract(day from (date_trunc('month', make_date(v_cur_year, birth_month, 1)) + interval '1 month - 1 day'))::int)) as this_yr_bday from parsed
      ),
      upcoming as (
        select *, case when this_yr_bday >= v_today then this_yr_bday else make_date(v_cur_year + 1, birth_month, least(birth_day, extract(day from (date_trunc('month', make_date(v_cur_year + 1, birth_month, 1)) + interval '1 month - 1 day'))::int)) end as next_bday from calc
      )
      select national_id, name, committee, role, faculty, year, whatsapp, birth_year, birth_month, birth_day,
        next_bday::text as next_birthday, (next_bday - v_today)::int as days_until, (extract(year from next_bday)::int - birth_year) as age_turning
      from upcoming order by (next_bday - v_today) asc, birth_month asc, birth_day asc, name asc
    ) t
  ), '[]'::jsonb);
end $$;

create function submit_complaint(p_kind text, p_title text, p_body text, p_hb_only boolean default false) returns uuid
language plpgsql security definer set search_path=public as $$
declare v_role text := my_role(); v_comm text := coalesce(my_committee(), 'عام'); v_kind text := case when p_kind = 'suggestion' then 'suggestion' else 'complaint' end; v_title text := trim(coalesce(p_title, '')); v_body text := trim(coalesce(p_body, '')); v_hb_only boolean := coalesce(p_hb_only, false); v_id uuid; v_lbl text;
begin
  if v_role is null then raise exception 'حسابك غير مفعل'; end if;
  if length(v_title) < 3 then raise exception 'اكتب عنواناً واضحاً (3 أحرف على الأقل)'; end if;
  if length(v_body) < 5 then raise exception 'اكتب التفاصيل بوضوح (5 أحرف على الأقل)'; end if;
  insert into complaints(committee, hb_only, kind, title, body, status) values(v_comm, v_hb_only, v_kind, v_title, v_body, 'new') returning id into v_id;
  v_lbl := case when v_kind = 'suggestion' then '💡 اقتراح جديد' else '📩 شكوى جديدة' end;
  insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label)
  select p.id, 'request', v_lbl || ' (مجهول الهوية) — لجنة ' || v_comm,
    'ورد ' || case when v_kind = 'suggestion' then 'اقتراح' else 'شكوى مجهولة الهوية' end || ' من لجنة ' || v_comm || ': «' || v_title || '»' || E'\n\nافتح تبويب الاقتراحات والشكاوي للمراجعة والرد.',
    'complaints', 'complaints', '📩 فتح الاقتراحات والشكاوي'
  from profiles p where p.status = 'approved' and (p.role = 'high_board' or (not v_hb_only and p.role = 'head' and p.committee = v_comm));
  return v_id;
end $$;

create function list_complaints() returns jsonb
language plpgsql stable security definer set search_path=public as $$
declare v_role text := my_role(); v_comm text := my_committee();
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  return coalesce((
    select jsonb_agg(row_to_json(t)) from (
      select id, committee, hb_only, kind, title, body, status, admin_note, reviewed_by_name, reviewed_at, created_at
      from complaints where v_role = 'high_board' or (v_role = 'head' and committee = v_comm and hb_only = false)
      order by case status when 'new' then 0 when 'reviewed' then 1 else 2 end, created_at desc
    ) t
  ), '[]'::jsonb);
end $$;

create function check_my_complaints(p_ids uuid[]) returns jsonb
language sql stable security definer set search_path=public as $$
  select coalesce((select jsonb_agg(row_to_json(t)) from (select id, committee, hb_only, kind, title, body, status, admin_note, reviewed_at, created_at from complaints where my_role() is not null and id = any(coalesce(p_ids, array[]::uuid[])) order by created_at desc) t), '[]'::jsonb)
$$;

create function update_complaint_status(p_id uuid, p_status text, p_admin_note text default null) returns void
language plpgsql security definer set search_path=public as $$
declare v_role text := my_role(); v_comm text := my_committee(); v_cmp complaints; v_actor text;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  if p_status not in ('new', 'reviewed', 'resolved') then raise exception 'حالة غير صحيحة'; end if;
  select * into v_cmp from complaints where id = p_id;
  if not found then raise exception 'السجل غير موجود'; end if;
  if v_role = 'head' and (v_cmp.committee is distinct from v_comm or v_cmp.hb_only) then raise exception 'غير مسموح بتعديل شكوى لجنة أخرى'; end if;
  select name into v_actor from profiles where id = auth.uid();
  update complaints set status = p_status, admin_note = coalesce(nullif(trim(coalesce(p_admin_note, '')), ''), admin_note), reviewed_by_name = coalesce(v_actor, 'الإدارة'), reviewed_at = now() where id = p_id;
  perform log_audit(case p_status when 'reviewed' then 'مراجعة شكوى/اقتراح' when 'resolved' then 'حل شكوى/اقتراح' else 'إعادة فتح شكوى' end, 'لجنة ' || v_cmp.committee, v_cmp.title);
end $$;

create function delete_complaint(p_id uuid) returns void
language plpgsql security definer set search_path=public as $$
declare v_role text := my_role(); v_comm text := my_committee(); v_cmp complaints;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  select * into v_cmp from complaints where id = p_id;
  if not found then raise exception 'السجل غير موجود'; end if;
  if v_role = 'head' and (v_cmp.committee is distinct from v_comm or v_cmp.hb_only) then raise exception 'غير مسموح بمسح شكوى لجنة أخرى'; end if;
  delete from complaints where id = p_id;
  perform log_audit('مسح شكوى/اقتراح', 'لجنة ' || v_cmp.committee, v_cmp.title);
end $$;

-- سحب صلاحية الاستدعاء المباشر من الزوار (anon) ومنحها للمسجلين فقط
create index if not exists idx_broadcast_logs_sender_id on broadcast_logs(sender_id);
create index if not exists idx_event_dispatches_sent_by on event_dispatches(sent_by);
create index if not exists idx_notifications_event_id on notifications(event_id);
create index if not exists idx_notifications_day_id on notifications(day_id);

revoke execute on function guard_profile() from public, anon, authenticated;
revoke execute on function my_role() from public, anon;
revoke execute on function my_committee() from public, anon;
revoke execute on function is_bootstrap_hb() from public, anon;
revoke execute on function register_profile(text) from public, anon;
revoke execute on function submit_registration_request(text, text, text, text, text, text) from public, anon;
revoke execute on function review_registration_request(uuid, boolean) from public, anon;
revoke execute on function update_national_id(uuid, text) from public, anon;
revoke execute on function create_event(text, text, date, date, time, time, int, text, boolean, boolean, int) from public, anon;
revoke execute on function official_faculty(text, text) from public, anon;
revoke execute on function official_year(text, text) from public, anon;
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
revoke execute on function calc_points(bigint, bigint, bigint, bigint, numeric) from public, anon;
revoke execute on function format_personal_message(text, uuid, text, text, text, text, text, bigint, text) from public, anon;
revoke execute on function my_notifications() from public, anon;
revoke execute on function mark_notification_read(uuid) from public, anon;
revoke execute on function mark_all_notifications_read() from public, anon;
revoke execute on function set_late_excuse(uuid, uuid, boolean, text) from public, anon;
revoke execute on function pending_day_requests() from public, anon;
revoke execute on function my_upcoming() from public, anon;
revoke execute on function scan_member_card(uuid, text, text) from public, anon;
revoke execute on function event_report(uuid) from public, anon;
revoke execute on function log_audit(text, text, text) from public, anon, authenticated;
revoke execute on function update_event(uuid, text, text, date, date, time, time, int, text, boolean, boolean, int) from public, anon;
revoke execute on function delete_event(uuid) from public, anon;
revoke execute on function bulk_manual_attendance(uuid, uuid[], text) from public, anon;
revoke execute on function delete_attendance(uuid, uuid) from public, anon;
revoke execute on function upsert_roster_member(text, text, text, text, text, text) from public, anon;
revoke execute on function delete_roster_member(text, boolean) from public, anon;
revoke execute on function is_evaluated_member(text, text) from public, anon;
revoke execute on function touch_updated_at() from public, anon, authenticated;
revoke execute on function sync_profile_to_roster() from public, anon, authenticated;
revoke execute on function delete_notification(uuid) from public, anon;
revoke execute on function delete_all_notifications(boolean) from public, anon;
revoke execute on function cleanup_push_endpoints(text[]) from public, anon;
revoke execute on function roster_directory() from public, anon;
revoke execute on function sync_accounts_to_roster() from public, anon;
revoke execute on function team_demographics() from public, anon;
revoke execute on function is_arabic_full_name(text) from public;
revoke execute on function team_birthdays() from public, anon;
revoke execute on function submit_complaint(text, text, text, boolean) from public, anon;
revoke execute on function list_complaints() from public, anon;
revoke execute on function check_my_complaints(uuid[]) from public, anon;
revoke execute on function update_complaint_status(uuid, text, text) from public, anon;
revoke execute on function delete_complaint(uuid) from public, anon;
revoke execute on function reset_password_with_nid(text, text, text) from public;
grant execute on function reset_password_with_nid(text, text, text) to anon, authenticated;
revoke execute on function admin_update_profile(uuid, text, text, text) from public, anon;
revoke execute on function admin_delete_profile(uuid) from public, anon;
revoke execute on function save_push_subscription(text, text, text, text) from public, anon;
revoke execute on function remove_push_subscription(text) from public, anon;
revoke execute on function get_push_targets(text, uuid, uuid) from public, anon;
revoke execute on function team_dashboard(date, date) from public, anon;
revoke execute on function import_roster_batch(jsonb) from public, anon;
revoke execute on function set_event_rsvp(uuid, text, text) from public, anon;
revoke execute on function event_rsvp_list(uuid) from public, anon;
revoke execute on function send_broadcast(text, text, text, timestamptz) from public, anon;
revoke execute on function update_broadcast(uuid, text, text, timestamptz) from public, anon;
revoke execute on function delete_broadcast(uuid) from public, anon;
revoke execute on function react_broadcast(uuid, text) from public, anon;
revoke execute on function my_broadcasts() from public, anon;
revoke execute on function staff_broadcasts() from public, anon;
revoke execute on function broadcast_stats(uuid) from public, anon;
revoke execute on function process_auto_event_messages() from public, anon;
revoke execute on function dispatch_event_message(text, uuid) from public, anon;

grant execute on function my_role() to authenticated;
grant execute on function my_committee() to authenticated;
grant execute on function is_bootstrap_hb() to authenticated;
grant execute on function import_roster_batch(jsonb) to authenticated;
grant execute on function set_event_rsvp(uuid, text, text) to authenticated;
grant execute on function event_rsvp_list(uuid) to authenticated;
grant execute on function send_broadcast(text, text, text, timestamptz) to authenticated;
grant execute on function update_broadcast(uuid, text, text, timestamptz) to authenticated;
grant execute on function delete_broadcast(uuid) to authenticated;
grant execute on function react_broadcast(uuid, text) to authenticated;
grant execute on function my_broadcasts() to authenticated;
grant execute on function staff_broadcasts() to authenticated;
grant execute on function broadcast_stats(uuid) to authenticated;
grant execute on function process_auto_event_messages() to authenticated;
grant execute on function dispatch_event_message(text, uuid) to authenticated;
grant execute on function update_event(uuid, text, text, date, date, time, time, int, text, boolean, boolean, int) to authenticated;
grant execute on function delete_event(uuid) to authenticated;
grant execute on function bulk_manual_attendance(uuid, uuid[], text) to authenticated;
grant execute on function delete_attendance(uuid, uuid) to authenticated;
grant execute on function upsert_roster_member(text, text, text, text, text, text) to authenticated;
grant execute on function delete_roster_member(text, boolean) to authenticated;
grant execute on function is_evaluated_member(text, text) to authenticated;
grant execute on function delete_notification(uuid) to authenticated;
grant execute on function delete_all_notifications(boolean) to authenticated;
grant execute on function cleanup_push_endpoints(text[]) to authenticated;
grant execute on function roster_directory() to authenticated;
grant execute on function sync_accounts_to_roster() to authenticated;
grant execute on function team_demographics() to authenticated;
grant execute on function is_arabic_full_name(text) to anon, authenticated;
grant execute on function team_birthdays() to authenticated;
grant execute on function submit_complaint(text, text, text, boolean) to authenticated;
grant execute on function list_complaints() to authenticated;
grant execute on function check_my_complaints(uuid[]) to authenticated;
grant execute on function update_complaint_status(uuid, text, text) to authenticated;
grant execute on function delete_complaint(uuid) to authenticated;
grant execute on function admin_update_profile(uuid, text, text, text) to authenticated;
grant execute on function admin_delete_profile(uuid) to authenticated;
grant execute on function save_push_subscription(text, text, text, text) to authenticated;
grant execute on function remove_push_subscription(text) to authenticated;
grant execute on function get_push_targets(text, uuid, uuid) to authenticated;
grant execute on function calc_points(bigint, bigint, bigint, bigint, numeric) to authenticated;
grant execute on function format_personal_message(text, uuid, text, text, text, text, text, bigint, text) to authenticated;
grant execute on function my_notifications() to authenticated;
grant execute on function mark_notification_read(uuid) to authenticated;
grant execute on function mark_all_notifications_read() to authenticated;
grant execute on function set_late_excuse(uuid, uuid, boolean, text) to authenticated;
grant execute on function pending_day_requests() to authenticated;
grant execute on function my_upcoming() to authenticated;
grant execute on function scan_member_card(uuid, text, text) to authenticated;
grant execute on function event_report(uuid) to authenticated;
grant execute on function register_profile(text) to authenticated;
grant execute on function submit_registration_request(text, text, text, text, text, text) to authenticated;
grant execute on function review_registration_request(uuid, boolean) to authenticated;
grant execute on function update_national_id(uuid, text) to authenticated;
grant execute on function create_event(text, text, date, date, time, time, int, text, boolean, boolean, int) to authenticated;
grant execute on function official_faculty(text, text) to authenticated;
grant execute on function official_year(text, text) to authenticated;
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

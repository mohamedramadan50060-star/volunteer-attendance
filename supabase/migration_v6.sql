-- شغّل هذا الملف في Supabase > SQL Editor (أو عبر أداة الميجريشن) للترقية إلى v6
alter table attendance add column if not exists late_excused boolean not null default false;

create table if not exists notifications(
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references profiles(id) on delete cascade,
  kind text not null default 'info',
  title text not null,
  body text not null,
  action_type text,
  action_tab text,
  action_label text,
  event_id uuid references events(id) on delete set null,
  day_id uuid references event_days(id) on delete set null,
  is_read boolean not null default false,
  read_at timestamptz,
  created_at timestamptz default now()
);

create index if not exists idx_notifications_user_created on notifications(user_id, created_at desc);
create index if not exists idx_notifications_user_unread on notifications(user_id, is_read) where is_read = false;

alter table notifications enable row level security;

drop policy if exists n_sel on notifications;
drop policy if exists n_upd on notifications;
create policy n_sel on notifications for select to authenticated
  using (user_id = (select auth.uid()));
create policy n_upd on notifications for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

-- تثبيت search_path لدوال قديمة ظهرت في Security Advisors
create or replace function member_in_event(p_role text, p_comm text, p_scope text) returns boolean
language sql immutable set search_path=public as $$
  select case coalesce(p_scope, 'ALL')
    when 'ALL' then true
    when 'BOARD' then (coalesce(p_role, 'member') in ('head', 'high_board') or p_comm = 'High Board')
    else p_comm = p_scope
  end
$$;

drop function if exists calc_points(bigint, bigint, bigint, numeric);
create or replace function calc_points(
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

-- دالة توليد رسائل حقيقية متنوعة ومخصصة باسم الشخص ولجنته والموقف
create or replace function format_personal_message(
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
    return next;
    return;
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
    return next;
    return;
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
    return next;
    return;
  end if;

  if p_kind = 'excuse_approved' then
    out_title := '✅ تم قبول اعتذارك عن «' || v_ev || '»';
    out_body := 'أهلاً يا ' || v_name || ' ✅ تم قبول اعتذارك عن «' || v_ev || '» في لجنة ' || v_comm ||
      case when coalesce(trim(p_reason), '') <> '' then ' (السبب: ' || trim(p_reason) || ')' else '' end ||
      ' واحتساب اليوم غياب بعذر بدون أي خصم من نقاطك أو التزامك. بالتوفيق دائماً 🌷';
    return next;
    return;
  end if;

  if p_kind = 'excuse_rejected' then
    out_title := '❌ لم يُقبل اعتذارك عن «' || v_ev || '»';
    out_body := 'أهلاً يا ' || v_name || ' ❌ تم رفض طلب الاعتذار المقدم عن «' || v_ev || '» في لجنة ' || v_comm || '. يُرجى التواصل مع Head لجنة ' || v_comm || ' أو الحضور لتفادي احتسابه غياباً بدون عذر.';
    return next;
    return;
  end if;

  if p_kind = 'late_approved' then
    out_title := '⏱️✅ تم قبول عذر التأخير — «' || v_ev || '»';
    out_body := 'أهلاً يا ' || v_name || ' ⏱️ تم اعتماد عذر التأخير الخاص بك في «' || v_ev || '» (لجنة ' || v_comm || ')' ||
      case when coalesce(trim(p_reason), '') <> '' then ' — السبب: ' || trim(p_reason) else '' end ||
      '، ولن يتم خصم نقاط عقابية من تقييمك.';
    return next;
    return;
  end if;

  if p_kind = 'late_penalty' then
    out_title := '⏱️⚠️ تسجيل تأخير بدون عذر — «' || v_ev || '»';
    out_body := 'تنبيه يا ' || v_name || ' ⚠️ تم تسجيل تأخيرك عن ميعاد «' || v_ev || '» ووقت السماح في لجنة ' || v_comm || ' بدون عذر مقبول، وتم خصم 3 نقاط وتقليل نسبة التقييم لهذا اليوم. برجاء الالتزام بالمواعيد مستقبلاً.';
    return next;
    return;
  end if;

  if p_kind = 'late_rejected' then
    out_title := '❌ تم رفض طلب التأخير — «' || v_ev || '»';
    out_body := 'أهلاً يا ' || v_name || ' ❌ لم تتم الموافقة على عذر التأخير عن «' || v_ev || '» في لجنة ' || v_comm || '. تواصل مع Head لجنة ' || v_comm || ' للمتابعة.';
    return next;
    return;
  end if;

  if p_kind = 'reminder' then
    out_title := '⏰ تذكير بفاعلية: ' || v_ev;
    out_body := 'يا ' || v_first || '، عندك فاعلية «' || v_ev || '»' ||
      case when coalesce(trim(p_place), '') <> '' then ' في ' || trim(p_place) else '' end ||
      case when coalesce(trim(p_deadline), '') <> '' then ' — روح اعمل اسكان قبل الساعة ' || trim(p_deadline) || ' علشان متتأخرش!' else ' — مستنيين حضورك في الميعاد!' end;
    return next;
    return;
  end if;

  out_title := '🔔 إشعار من فريق المتطوعين';
  out_body := 'أهلاً يا ' || v_name || '، لديك تحديث جديد في لجنة ' || v_comm || '.';
  return next;
end $$;

-- قراءة وتحديد قراءة الإشعارات داخل التطبيق
create or replace function my_notifications() returns table(
  id uuid,
  kind text,
  title text,
  body text,
  action_type text,
  action_tab text,
  action_label text,
  event_id uuid,
  day_id uuid,
  is_read boolean,
  read_at timestamptz,
  created_at timestamptz
)
language sql stable security definer set search_path=public as $$
  select n.id, n.kind, n.title, n.body, n.action_type, n.action_tab, n.action_label,
         n.event_id, n.day_id, n.is_read, n.read_at, n.created_at
  from notifications n
  where n.user_id = (select auth.uid())
  order by n.created_at desc
  limit 60
$$;

create or replace function mark_notification_read(p_id uuid) returns void
language sql security definer set search_path=public as $$
  update notifications
  set is_read = true, read_at = coalesce(read_at, now())
  where id = p_id and user_id = (select auth.uid())
$$;

create or replace function mark_all_notifications_read() returns void
language sql security definer set search_path=public as $$
  update notifications
  set is_read = true, read_at = coalesce(read_at, now())
  where user_id = (select auth.uid()) and is_read = false
$$;

-- تحديث فحص الحضور عند QR مع حساب الحضور المتأخر (بدون عذر حتى يعتمده الهيد أو يقدم عذر متأخر)
-- ملاحظة: scan الحالي يسجل late_excused = true فقط لو كان عنده late_requests معتمد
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
  v_late_reason text := null;
  v_late_excused boolean := false;
  v_role text := my_role();
  v_comm text := my_committee();
  v_dev text := nullif(trim(coalesce(p_device_id, '')), '');
  v_start_ts timestamp;
  cairo timestamp := now() at time zone 'Africa/Cairo';
begin
  if v_role is null then raise exception 'حسابك غير مفعل'; end if;
  select * into q from qr_tokens where token = p_token and expires_at > now();
  if not found then raise exception 'الكود منتهي، صوّر الكود الجديد'; end if;

  select ed.day, e.start_time, e.late_time, e.grace_minutes, e.target_scope
  into d, v_start_time, l, v_grace, v_scope
  from event_days ed join events e on e.id = ed.event_id where ed.id = q.day_id;

  if d <> cairo::date then raise exception 'هذا الكود ليس لليوم الحالي'; end if;

  if not member_in_event(v_role, v_comm, v_scope) then
    raise exception 'هذه الفاعلية غير مخصصة لفئتك أو لجنتك';
  end if;

  if q.kind = 'out' then
    update attendance set checked_out_at = now()
    where day_id = q.day_id and member_id = auth.uid() and checked_out_at is null;
    if not found then
      if exists (select 1 from attendance where day_id = q.day_id and member_id = auth.uid()) then
        raise exception 'تم تسجيل انصرافك مسبقًا اليوم';
      else
        raise exception 'لازم تسجل الحضور أولاً قبل الانصراف';
      end if;
    end if;
    return 'checked_out';
  end if;

  if v_dev is not null and exists (
    select 1 from attendance
    where day_id = q.day_id and device_id = v_dev and member_id <> auth.uid()
  ) then
    raise exception 'هذا الجهاز مسجل به حساب عضو آخر في نفس اليوم';
  end if;

  if v_start_time is not null then
    v_start_ts := (d + v_start_time)::timestamp;
    if cairo > (v_start_ts + interval '1 hour') then
      if exists (
        select 1 from late_requests
        where day_id = q.day_id and member_id = auth.uid() and status = 'approved'
      ) then
        st := 'late';
        v_late_excused := true;
        select reason into v_late_reason from late_requests where day_id = q.day_id and member_id = auth.uid();
      else
        raise exception 'LATE_LOCKED:%', q.day_id::text;
      end if;
    elsif cairo > (v_start_ts + make_interval(mins => coalesce(v_grace, 0))) then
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

-- تقديم طلب اعتذار الغياب (قبل بداية الفاعلية فقط!) + إشعار فوري للـ Head وHigh Board
create or replace function submit_excuse_request(p_day uuid, p_reason text) returns void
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

  -- قيد: تقديم عذر الغياب قبل بداية الفاعلية فقط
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
  select p.id,
    'request',
    '📩 طلب اعتذار مسبق — ' || coalesce(v_name, 'عضو'),
    'قدّم ' || coalesce(v_name, 'عضو') || ' (لجنة ' || coalesce(v_comm, 'الفريق') || ') اعتذاراً عن «' || v_ev_name || '» (' || v_day::text || '). السبب: ' || trim(p_reason),
    'report',
    'report',
    '📋 مراجعة طلب العذر الآن',
    v_ev_id,
    p_day
  from profiles p
  where p.status = 'approved'
    and (p.role = 'high_board' or (p.role = 'head' and p.committee = v_comm));
end $$;

-- مراجعة طلب عذر الغياب + إرسال رسالة قبول أو رفض مخصصة للعضو في الإشعارات
create or replace function review_excuse_request(p_day uuid, p_member uuid, p_approve boolean) returns void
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

  select e.id, e.name into v_ev_id, v_ev_name
  from event_days ed join events e on e.id = ed.event_id where ed.id = p_day;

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

-- عذر التأخير يسجله الهيد لأعضاء لجنته أو يحسبه تأخير بدون عذر (خصم من الأرقام)
create or replace function set_late_excuse(
  p_day uuid,
  p_member uuid,
  p_excused boolean,
  p_reason text default null
) returns void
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
  if p_excused and length(coalesce(v_clean_reason, '')) < 2 then
    raise exception 'اكتب سبب عذر التأخير بوضوح';
  end if;

  select committee, role, name into v_target_comm, v_target_role, v_target_name
  from profiles where id = p_member;
  if not found then raise exception 'العضو غير مسجل بالتطبيق بعد'; end if;
  if v_role = 'head' and v_target_comm is distinct from v_my_comm then
    raise exception 'غير مسموح بتعديل حضور لجنة أخرى';
  end if;

  select e.id, e.name, e.target_scope into v_ev_id, v_ev_name, v_scope
  from event_days ed join events e on e.id = ed.event_id where ed.id = p_day;
  if not found then raise exception 'اليوم غير موجود'; end if;
  if not member_in_event(v_target_role, v_target_comm, v_scope) then
    raise exception 'هذه الفاعلية غير مخصصة لهذا العضو';
  end if;

  insert into attendance(day_id, member_id, status, late_excused, late_reason)
  values(
    p_day,
    p_member,
    'late',
    p_excused,
    case when p_excused then v_clean_reason else coalesce(v_clean_reason, 'تأخير بدون عذر (خصم)') end
  )
  on conflict (day_id, member_id) do update
  set status = 'late',
      late_excused = excluded.late_excused,
      late_reason = excluded.late_reason;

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

-- طلب الدخول المتأخر بعد ساعة ومراجعته + إشعارات داخلية
create or replace function submit_late_request(p_day uuid, p_reason text) returns void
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
  select e.target_scope, e.id, e.name into v_scope, v_ev_id, v_ev_name
  from event_days ed join events e on e.id = ed.event_id where ed.id = p_day;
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
  select p.id,
    'request',
    '⏰ طلب دخول متأخر — ' || coalesce(v_name, 'عضو'),
    'يطلب ' || coalesce(v_name, 'عضو') || ' (لجنة ' || coalesce(v_comm, 'الفريق') || ') الموافقة على التسجيل بعد مرور ساعة في «' || v_ev_name || '». السبب: ' || trim(p_reason),
    'report',
    'report',
    '⏰ مراجعة طلب التأخير الآن',
    v_ev_id,
    p_day
  from profiles p
  where p.status = 'approved'
    and (p.role = 'high_board' or (p.role = 'head' and p.committee = v_comm));
end $$;

create or replace function review_late_request(p_day uuid, p_member uuid, p_approve boolean) returns void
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

  select e.id, e.name into v_ev_id, v_ev_name
  from event_days ed join events e on e.id = ed.event_id where ed.id = p_day;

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

-- تسجيل طلب انضمام جديد + فاعلية جديدة + قبول طلب انضمام في الإشعارات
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
  select p.id,
    'request',
    '🔔 طلب انضمام جديد — ' || trim(p_name),
    'سجّل ' || trim(p_name) || ' (لجنة ' || coalesce(p_committee, '—') || ' • كلية ' || coalesce(trim(p_faculty), '—') || ') لأول مرة وينتظر إضافته وقبوله من تبويب الإدارة.',
    'admin',
    'admin',
    '👥 مراجعة وقبول الطلب'
  from profiles p where p.status = 'approved' and p.role = 'high_board';

  return 'requested';
exception when unique_violation then
  raise exception 'يوجد طلب مسجل بهذا الرقم القومي بالفعل';
end $$;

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
  values(p_name, p_place, p_start, p_end, p_start_time, p_end_time, v_grace, v_late, v_target, coalesce(p_checkout, false), v_cert, auth.uid())
  returning id into e;

  insert into event_days(event_id, day, certificate_enabled)
  select e, g::date, v_cert from generate_series(p_start::timestamp, p_end::timestamp, '1 day') g;

  insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id)
  select p.id, 'reminder', m.out_title, m.out_body, 'scan', 'home', '📷 افتح صفحة الحضور والـ QR', e
  from profiles p
  cross join lateral format_personal_message('reminder', p.id, p.name, p.committee, p_name, p_place, v_dl, 0, null) m
  where p.status = 'approved' and member_in_event(p.role, p.committee, v_target);

  return e;
end $$;

-- تحديث my_upcoming لإرجاع حالة الاعتذار المسبق عن الفاعلية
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
  excuse_reason text
)
language sql stable security definer set search_path=public as $$
  select
    d.id, e.id, e.name, e.place, d.day, e.start_time, e.end_time, e.grace_minutes,
    e.late_time, e.target_scope, e.track_checkout, d.certificate_enabled,
    case when x.member_id is not null then 'approved' else xr.status end,
    coalesce(x.reason, xr.reason)
  from event_days d
  join events e on e.id = d.event_id
  left join excused x on x.day_id = d.id and x.member_id = (select auth.uid())
  left join excuse_requests xr on xr.day_id = d.id and xr.member_id = (select auth.uid())
  where d.day > (now() at time zone 'Africa/Cairo')::date
    and my_role() is not null
    and member_in_event(my_role(), my_committee(), e.target_scope)
  order by d.day asc, e.start_time asc nulls last, e.name asc
$$;

-- تحديث my_history لإرجاع late_excused وحساب الخصم في النقاط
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
  late_excused boolean,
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

-- تحديث day_report لإرجاع late_excused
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

-- دالة لجلب كل طلبات الاعتذار وطلبات الدخول المتأخر المعلقة عبر كل الأيام (لتظهر للهيد حتى للأيام القادمة)
create or replace function pending_day_requests() returns table(
  req_kind text,
  day_id uuid,
  day date,
  event_id uuid,
  event_name text,
  member_id uuid,
  name text,
  committee text,
  faculty text,
  year text,
  whatsapp text,
  reason text,
  created_at timestamptz
)
language sql stable security definer set search_path=public as $$
  select * from (
    select
      'excuse'::text as req_kind,
      ed.id as day_id,
      ed.day,
      e.id as event_id,
      e.name as event_name,
      p.id as member_id,
      p.name,
      p.committee,
      p.faculty,
      p.year,
      p.whatsapp,
      xr.reason,
      xr.created_at
    from excuse_requests xr
    join profiles p on p.id = xr.member_id
    join event_days ed on ed.id = xr.day_id
    join events e on e.id = ed.event_id
    where xr.status = 'pending'
      and my_role() in ('head', 'high_board')
      and (my_role() = 'high_board' or p.committee = my_committee())

    union all

    select
      'late'::text as req_kind,
      ed.id as day_id,
      ed.day,
      e.id as event_id,
      e.name as event_name,
      p.id as member_id,
      p.name,
      p.committee,
      p.faculty,
      p.year,
      p.whatsapp,
      lr.reason,
      lr.created_at
    from late_requests lr
    join profiles p on p.id = lr.member_id
    join event_days ed on ed.id = lr.day_id
    join events e on e.id = ed.event_id
    where lr.status = 'pending'
      and my_role() in ('head', 'high_board')
      and (my_role() = 'high_board' or p.committee = my_committee())
  ) q
  order by q.day asc, q.created_at desc
$$;

-- تحديث event_report و team_dashboard لحساب late_excused vs late_unexcused والخصم في الأرقام والنسبة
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

  select to_jsonb(e), e.target_scope into v_ev, v_scope from events e where e.id = p_event;
  if v_ev is null then raise exception 'الفاعلية غير موجودة'; end if;
  if v_role = 'head' and v_scope not in ('ALL', coalesce(v_comm, '')) then
    raise exception 'غير مسموح بعرض كشف فاعلية لجنة أخرى';
  end if;

  select coalesce(jsonb_agg(jsonb_build_object('id', ed.id, 'day', ed.day, 'certificate_enabled', ed.certificate_enabled) order by ed.day), '[]'::jsonb)
  into v_days from event_days ed where ed.event_id = p_event;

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

-- تحديث get_push_targets لحفظ إشعارات حقيقية لكل الأعضاء عند الإرسال الجماعي + توصيل Push بروابط تفاعلية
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

  if coalesce(v_role, '') not in ('head', 'high_board') then
    raise exception 'غير مسموح';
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
    v_dl := case when v_ev.late_time is not null then left(v_ev.late_time::text, 5) else null end;

    if p_kind = 'event_reminder' then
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
      return;
    end if;

    if p_kind = 'event_thanks' then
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
      return;
    end if;

    if p_kind = 'event_missed' then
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
    return;
  end if;
end $$;

revoke execute on function calc_points(bigint, bigint, bigint, bigint, numeric) from public, anon;
revoke execute on function format_personal_message(text, uuid, text, text, text, text, text, bigint, text) from public, anon;
revoke execute on function my_notifications() from public, anon;
revoke execute on function mark_notification_read(uuid) from public, anon;
revoke execute on function mark_all_notifications_read() from public, anon;
revoke execute on function set_late_excuse(uuid, uuid, boolean, text) from public, anon;
revoke execute on function pending_day_requests() from public, anon;
revoke execute on function my_upcoming() from public, anon;
revoke execute on function my_history() from public, anon;
revoke execute on function day_report(uuid) from public, anon;

grant execute on function calc_points(bigint, bigint, bigint, bigint, numeric) to authenticated;
grant execute on function format_personal_message(text, uuid, text, text, text, text, text, bigint, text) to authenticated;
grant execute on function my_notifications() to authenticated;
grant execute on function mark_notification_read(uuid) to authenticated;
grant execute on function mark_all_notifications_read() to authenticated;
grant execute on function set_late_excuse(uuid, uuid, boolean, text) to authenticated;
grant execute on function pending_day_requests() to authenticated;
grant execute on function my_upcoming() to authenticated;
grant execute on function my_history() to authenticated;
grant execute on function day_report(uuid) to authenticated;

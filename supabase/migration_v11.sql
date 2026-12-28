-- ترقية قاعدة البيانات إلى v11:
-- 1) توحيد وربط جميع الأعضاء والحسابات بالـ 21 كلية الرسمية لجامعة الإسكندرية (مع فصل زراعة الشاطبي عن سابا باشا، وعلوم الرياضة بنين عن بنات)
-- 2) توحيد الفرق الدراسية (إعدادي للهندسة وفنون جميلة فقط + الفرقة الأولى إلى الرابعة لجميع الكليات)
-- 3) إلزام طلبات التسجيل الجديدة بالاختيار من الـ 21 كلية الرسمية والفرقة المناسبة بجانب الاسم العربي
-- 4) إصلاح عرض فاعليات BOARD للـ Heads في التقرير والمواقف

create or replace function official_faculty(p_raw text, p_nid text default null) returns text
language plpgsql immutable set search_path=public as $$
declare
  nf text := lower(regexp_replace(
    translate(coalesce(p_raw, ''), 'أإآٱىة٠١٢٣٤٥٦٧٨٩', 'اااايه0123456789'),
    '\s+', ' ', 'g'
  ));
  is_male boolean := case
    when coalesce(p_nid, '') ~ '^\d{14}$' then (substring(p_nid, 13, 1)::int % 2 = 1)
    else null
  end;
begin
  nf := trim(nf);
  if nf in ('', 'لا يوجد', 'لا يوجود', 'غير محدد', 'غير محددة', 'none', 'null') then
    return null;
  end if;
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

create or replace function official_year(p_raw text, p_fac text default null) returns text
language plpgsql immutable set search_path=public as $$
declare
  ny text := lower(regexp_replace(
    translate(coalesce(p_raw, ''), 'أإآٱىة٠١٢٣٤٥٦٧٨٩', 'اااايه0123456789'),
    '\s+', ' ', 'g'
  ));
begin
  ny := trim(ny);
  if ny in ('', 'لا يوجد', 'لا يوجود', 'غير محدد', 'غير محددة', 'اعلام', 'none', 'null') then
    return null;
  end if;
  if ny ~ '(اعدادي|اعداديه|prep)' then
    if coalesce(p_fac, '') in ('الهندسة', 'فنون جميلة') then
      return 'إعدادي';
    end if;
    return null;
  end if;
  if ny ~ '(خامس|fifth|5|بكالوريوس|بكالريوس|رابع|رابغ|fourth|4)' then return 'الفرقة الرابعة'; end if;
  if ny ~ '^(الفرقه\s*)?(ثاني|تاني|التاني|الثاني)' then return 'الفرقة الثانية'; end if;
  if ny ~ '(ثالث|تالت|third|3)' then return 'الفرقة الثالثة'; end if;
  if ny ~ '(ثاني|تاني|ثاتي|second|2)' then return 'الفرقة الثانية'; end if;
  if ny ~ '(اول|first|1)' then return 'الفرقة الأولى'; end if;
  return null;
end $$;

-- تنظيف وتوحيد البيانات الحالية في الجداول الثلاثة (تعطيل التريجر مؤقتاً أثناء الترحيل الداخلي)
alter table profiles disable trigger t_guard;
alter table profiles disable trigger t_profiles_sync_roster;

update roster r
set
  faculty = official_faculty(r.faculty, r.national_id),
  year = official_year(r.year, official_faculty(r.faculty, r.national_id));

update profiles p
set
  faculty = official_faculty(coalesce(nullif(trim(p.faculty), ''), r.faculty), p.national_id),
  year = official_year(
    coalesce(nullif(trim(p.year), ''), r.year),
    official_faculty(coalesce(nullif(trim(p.faculty), ''), r.faculty), p.national_id)
  )
from roster r
where r.national_id = p.national_id;

update registration_requests rr
set
  faculty = official_faculty(rr.faculty, rr.national_id),
  year = official_year(rr.year, official_faculty(rr.faculty, rr.national_id));

alter table profiles enable trigger t_guard;
alter table profiles enable trigger t_profiles_sync_roster;

-- فرض قيود الـ 21 كلية الرسمية والفرق الدراسية على الجداول
alter table roster drop constraint if exists chk_roster_faculty;
alter table roster add constraint chk_roster_faculty check (
  faculty is null or faculty = any (array[
    'الاداب','السياحة و الفنادق','الاعمال','التربية','الحقوق','العلوم',
    'زراعة الشاطبي','زراعة سابا باشا','طب بيطري','طب الاسنان','طب بشري',
    'تمريض','اقتصاد و علوم سياسية','حاسبات و علوم البيانات','تربية نوعية',
    'تربية للطفولة المبكرة','فنون جميلة','علوم الرياضة بنين','علوم الرياضة بنات',
    'الهندسة','الصيدلة'
  ])
);
alter table roster drop constraint if exists chk_roster_year;
alter table roster add constraint chk_roster_year check (
  (year is null or year in ('إعدادي','الفرقة الأولى','الفرقة الثانية','الفرقة الثالثة','الفرقة الرابعة'))
  and (year is distinct from 'إعدادي' or faculty in ('الهندسة','فنون جميلة'))
);

alter table profiles drop constraint if exists chk_profiles_faculty;
alter table profiles add constraint chk_profiles_faculty check (
  faculty is null or faculty = any (array[
    'الاداب','السياحة و الفنادق','الاعمال','التربية','الحقوق','العلوم',
    'زراعة الشاطبي','زراعة سابا باشا','طب بيطري','طب الاسنان','طب بشري',
    'تمريض','اقتصاد و علوم سياسية','حاسبات و علوم البيانات','تربية نوعية',
    'تربية للطفولة المبكرة','فنون جميلة','علوم الرياضة بنين','علوم الرياضة بنات',
    'الهندسة','الصيدلة'
  ])
);
alter table profiles drop constraint if exists chk_profiles_year;
alter table profiles add constraint chk_profiles_year check (
  (year is null or year in ('إعدادي','الفرقة الأولى','الفرقة الثانية','الفرقة الثالثة','الفرقة الرابعة'))
  and (year is distinct from 'إعدادي' or faculty in ('الهندسة','فنون جميلة'))
);

alter table registration_requests drop constraint if exists chk_reg_faculty;
alter table registration_requests add constraint chk_reg_faculty check (
  faculty is null or faculty = any (array[
    'الاداب','السياحة و الفنادق','الاعمال','التربية','الحقوق','العلوم',
    'زراعة الشاطبي','زراعة سابا باشا','طب بيطري','طب الاسنان','طب بشري',
    'تمريض','اقتصاد و علوم سياسية','حاسبات و علوم البيانات','تربية نوعية',
    'تربية للطفولة المبكرة','فنون جميلة','علوم الرياضة بنين','علوم الرياضة بنات',
    'الهندسة','الصيدلة'
  ])
);
alter table registration_requests drop constraint if exists chk_reg_year;
alter table registration_requests add constraint chk_reg_year check (
  (year is null or year in ('إعدادي','الفرقة الأولى','الفرقة الثانية','الفرقة الثالثة','الفرقة الرابعة'))
  and (year is distinct from 'إعدادي' or faculty in ('الهندسة','فنون جميلة'))
);

-- تحديث دالة طلب التسجيل لإلزام الكلية من الـ 21 كلية والفرقة الصحيحة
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
  v_clean_name text := regexp_replace(trim(coalesce(p_name, '')), '\s+', ' ', 'g');
  v_fac text := official_faculty(p_faculty, p_nid);
  v_year text := official_year(p_year, official_faculty(p_faculty, p_nid));
begin
  if auth.uid() is null then raise exception 'يجب تسجيل الدخول أولاً'; end if;
  if p_nid !~ '^\d{14}$' then raise exception 'الرقم القومي لازم 14 رقم'; end if;
  if not is_arabic_full_name(v_clean_name) then
    raise exception 'يجب كتابة الاسم بالكامل باللغة العربية فقط (ثنائي على الأقل وبدون حروف إنجليزية أو أرقام)';
  end if;
  if v_fac is null then
    raise exception 'اختر الكلية من القائمة الرسمية (21 كلية)';
  end if;
  if v_year is null then
    raise exception 'اختر الفرقة الدراسية (إعدادي للهندسة وفنون جميلة فقط، أو من الأولى للرابعة)';
  end if;
  if p_committee is not null and p_committee not in ('OC', 'HR', 'Media', 'High Board') then
    raise exception 'اختر اللجنة';
  end if;
  if exists (select 1 from profiles where national_id = p_nid or id = auth.uid()) then
    raise exception 'هذا الرقم القومي أو الحساب مسجل بالفعل';
  end if;
  if exists (select 1 from roster where national_id = p_nid) then
    return register_profile(p_nid);
  end if;

  delete from registration_requests rr
  where rr.national_id = p_nid
    and rr.id <> auth.uid()
    and not exists (select 1 from profiles p where p.id = rr.id);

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

-- تحديث upsert_roster_member و import_roster_batch لتوحيد الكلية والفرقة تلقائياً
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
  v_fac text := official_faculty(p_faculty, p_nid);
  v_year text := official_year(p_year, official_faculty(p_faculty, p_nid));
begin
  if coalesce(my_role(), '') <> 'high_board' then raise exception 'غير مسموح'; end if;
  if p_nid !~ '^\d{14}$' then raise exception 'الرقم القومي لازم 14 رقم'; end if;
  if length(trim(coalesce(p_name, ''))) < 2 then raise exception 'اكتب الاسم بالكامل'; end if;
  if trim(coalesce(p_faculty, '')) <> '' and v_fac is null then
    raise exception 'اختر كلية من الـ 21 كلية الرسمية لجامعة الإسكندرية';
  end if;
  if trim(coalesce(p_year, '')) <> '' and v_year is null then
    raise exception 'الفرقة الدراسية غير صالحة لهذه الكلية (إعدادي للهندسة وفنون جميلة فقط)';
  end if;
  if v_comm is not null and v_comm not in ('OC', 'HR', 'Media', 'High Board') then
    raise exception 'اللجنة غير صحيحة';
  end if;

  insert into roster(national_id, name, year, faculty, whatsapp, committee, created_at, updated_at)
  values(p_nid, trim(p_name), v_year, v_fac, nullif(trim(coalesce(p_whatsapp, '')), ''), v_comm, now(), now())
  on conflict (national_id) do update
  set name = excluded.name,
      year = excluded.year,
      faculty = excluded.faculty,
      whatsapp = excluded.whatsapp,
      committee = excluded.committee,
      updated_at = now();

  update profiles
  set name = trim(p_name),
      year = v_year,
      faculty = v_fac,
      whatsapp = nullif(trim(coalesce(p_whatsapp, '')), ''),
      committee = v_comm
  where national_id = p_nid;

  perform log_audit('إضافة/تعديل عضو Roster', trim(p_name), 'قومي: ' || p_nid || ' • لجنة: ' || coalesce(v_comm, 'بدون'));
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
      official_faculty(x->>'faculty', trim(coalesce(x->>'national_id', ''))) as faculty,
      official_year(x->>'year', official_faculty(x->>'faculty', trim(coalesce(x->>'national_id', '')))) as year,
      nullif(trim(coalesce(x->>'whatsapp', '')), '') as whatsapp,
      nullif(trim(coalesce(x->>'committee', '')), '') as committee
    from jsonb_array_elements(p_rows) x
    where trim(coalesce(x->>'national_id', '')) ~ '^\d{14}$'
      and length(trim(coalesce(x->>'name', ''))) >= 2
      and (nullif(trim(coalesce(x->>'committee', '')), '') is null
           or trim(x->>'committee') in ('OC', 'HR', 'Media', 'High Board'))
  ),
  up as (
    insert into roster(national_id, name, year, faculty, whatsapp, committee, created_at, updated_at)
    select national_id, name, year, faculty, whatsapp, committee, now(), now() from src
    on conflict (national_id) do update
    set name = excluded.name,
        year = coalesce(excluded.year, roster.year),
        faculty = coalesce(excluded.faculty, roster.faculty),
        whatsapp = coalesce(excluded.whatsapp, roster.whatsapp),
        committee = coalesce(excluded.committee, roster.committee),
        updated_at = now()
    returning national_id
  )
  select count(*) into v_cnt from up;

  update profiles p
  set
    name = r.name,
    year = coalesce(r.year, p.year),
    faculty = coalesce(r.faculty, p.faculty),
    whatsapp = coalesce(r.whatsapp, p.whatsapp),
    committee = coalesce(r.committee, p.committee)
  from roster r
  where p.national_id = r.national_id
    and exists (
      select 1 from jsonb_array_elements(p_rows) x
      where trim(coalesce(x->>'national_id', '')) = r.national_id
    );

  perform log_audit('استيراد شيت Roster (Excel)', 'قاعدة البيانات', 'عدد الأعضاء المستوردين/المحدّثين: ' || v_cnt::text);
  return v_cnt;
end $$;

-- السماح للـ Heads برؤية كشوف ومواقف فاعليات BOARD الموجهة للـ Heads و High Board أيضاً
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
  if v_role = 'head' and v_scope not in ('ALL', 'BOARD', coalesce(v_comm, '')) then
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

revoke execute on function official_faculty(text, text) from public;
grant execute on function official_faculty(text, text) to authenticated;

revoke execute on function official_year(text, text) from public;
grant execute on function official_year(text, text) to authenticated;

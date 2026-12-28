-- ترقية قاعدة البيانات إلى v10:
-- 1) إصلاح roster_directory() (إضافة created_at لجدول roster وحذف أي خطأ يمنع ظهور قاعدة البيانات)
-- 2) دالة sync_accounts_to_roster() لسحب ومزامنة جميع بيانات الحسابات إلى قاعدة البيانات Roster
-- 3) اشتراط الاسم باللغة العربية فقط للمتقدمين الجدد للتسجيل
-- 4) دالة team_demographics() لصفحة الإحصائيات (الكليات / الفرق / الأعمار) للـ High Board و Heads فقط
-- 5) استكمال سياسة RLS على qr_tokens ومزامنة الاستيراد مع profiles

-- 1. إضافة created_at إلى roster وإصلاح roster_directory
alter table roster add column if not exists created_at timestamptz default now();
update roster set created_at = coalesce(updated_at, now()) where created_at is null;

create or replace function roster_directory() returns jsonb
language plpgsql stable security definer set search_path=public as $$
begin
  if coalesce(my_role(), '') <> 'high_board' then raise exception 'غير مسموح'; end if;
  return coalesce((
    select jsonb_agg(row_to_json(t)) from (
      with merged as (
        select
          coalesce(r.national_id, p.national_id) as national_id,
          coalesce(nullif(trim(p.name), ''), r.name) as name,
          coalesce(nullif(trim(p.year), ''), r.year) as year,
          coalesce(nullif(trim(p.faculty), ''), r.faculty) as faculty,
          coalesce(nullif(trim(p.whatsapp), ''), nullif(trim(r.whatsapp), '')) as whatsapp,
          coalesce(p.committee, r.committee) as committee,
          coalesce(p.role, 'member') as role,
          case when p.id is null then 'unregistered' else p.status end as account_status,
          greatest(
            coalesce(r.updated_at, r.created_at, now()),
            coalesce(p.updated_at, p.created_at, now())
          ) as updated_at
        from roster r
        full outer join profiles p on p.national_id = r.national_id
      )
      select * from merged
      order by name asc nulls last
    ) t
  ), '[]'::jsonb);
end $$;

-- 2. دالة مزامنة وسحب البيانات من الحسابات (profiles + registration_requests) إلى قاعدة البيانات (roster)
create or replace function sync_accounts_to_roster() returns jsonb
language plpgsql security definer set search_path=public as $$
declare
  v_ins int := 0;
  v_upd_roster int := 0;
  v_upd_prof int := 0;
  v_total int := 0;
begin
  if auth.uid() is not null and coalesce(my_role(), '') <> 'high_board' then
    raise exception 'غير مسموح';
  end if;

  -- أولاً: إدخال أي حساب موجود في profiles وغير موجود في roster
  with ins as (
    insert into roster(national_id, name, year, faculty, whatsapp, committee, created_at, updated_at)
    select
      p.national_id,
      coalesce(nullif(trim(p.name), ''), 'عضو'),
      nullif(trim(coalesce(p.year, '')), ''),
      nullif(trim(coalesce(p.faculty, '')), ''),
      nullif(trim(coalesce(p.whatsapp, '')), ''),
      p.committee,
      coalesce(p.created_at, now()),
      coalesce(p.updated_at, p.created_at, now())
    from profiles p
    where not exists (select 1 from roster r where r.national_id = p.national_id)
    on conflict (national_id) do nothing
    returning national_id
  ) select count(*) into v_ins from ins;

  -- ثانياً: تحديث roster بأحدث بيانات غير فارغة من profiles (أو من طلبات التسجيل المعتمدة)
  with src as (
    select
      p.national_id,
      coalesce(nullif(trim(p.name), ''), nullif(trim(rr.name), '')) as s_name,
      coalesce(nullif(trim(p.year), ''), nullif(trim(rr.year), '')) as s_year,
      coalesce(nullif(trim(p.faculty), ''), nullif(trim(rr.faculty), '')) as s_faculty,
      coalesce(nullif(trim(p.whatsapp), ''), nullif(trim(rr.whatsapp), '')) as s_wa,
      coalesce(p.committee, rr.committee) as s_comm,
      coalesce(p.updated_at, p.created_at, now()) as s_ts
    from profiles p
    left join registration_requests rr on rr.id = p.id
  ),
  upd_r as (
    update roster r
    set
      name = coalesce(s.s_name, r.name),
      year = coalesce(s.s_year, r.year),
      faculty = coalesce(s.s_faculty, r.faculty),
      whatsapp = coalesce(s.s_wa, r.whatsapp),
      committee = coalesce(s.s_comm, r.committee),
      updated_at = greatest(coalesce(r.updated_at, now()), s.s_ts)
    from src s
    where r.national_id = s.national_id
      and (
        r.name is distinct from coalesce(s.s_name, r.name)
        or r.year is distinct from coalesce(s.s_year, r.year)
        or r.faculty is distinct from coalesce(s.s_faculty, r.faculty)
        or r.whatsapp is distinct from coalesce(s.s_wa, r.whatsapp)
        or r.committee is distinct from coalesce(s.s_comm, r.committee)
      )
    returning r.national_id
  ) select count(*) into v_upd_roster from upd_r;

  -- ثالثاً: استكمال أي حقل ناقص في profiles من roster
  with upd_p as (
    update profiles p
    set
      name = coalesce(nullif(trim(p.name), ''), r.name),
      year = coalesce(nullif(trim(p.year), ''), r.year),
      faculty = coalesce(nullif(trim(p.faculty), ''), r.faculty),
      whatsapp = coalesce(nullif(trim(p.whatsapp), ''), nullif(trim(r.whatsapp), '')),
      committee = coalesce(p.committee, r.committee)
    from roster r
    where p.national_id = r.national_id
      and (
        nullif(trim(coalesce(p.name, '')), '') is null and nullif(trim(coalesce(r.name, '')), '') is not null
        or nullif(trim(coalesce(p.year, '')), '') is null and nullif(trim(coalesce(r.year, '')), '') is not null
        or nullif(trim(coalesce(p.faculty, '')), '') is null and nullif(trim(coalesce(r.faculty, '')), '') is not null
        or nullif(trim(coalesce(p.whatsapp, '')), '') is null and nullif(trim(coalesce(r.whatsapp, '')), '') is not null
        or p.committee is null and r.committee is not null
      )
    returning p.id
  ) select count(*) into v_upd_prof from upd_p;

  select count(*) into v_total from roster;

  if auth.uid() is not null then
    perform log_audit(
      'مزامنة وسحب الحسابات لقاعدة البيانات',
      'Roster',
      'إضافة: ' || v_ins || ' • تحديث Roster: ' || v_upd_roster || ' • استكمال حسابات: ' || v_upd_prof
    );
  end if;

  return jsonb_build_object(
    'inserted', v_ins,
    'updated_roster', v_upd_roster,
    'updated_profiles', v_upd_prof,
    'total', v_total
  );
end $$;

-- تشغيل المزامنة الفورية الآن
select sync_accounts_to_roster();

-- تحديث import_roster_batch لمزامنة profiles الموجودة أيضاً عند استيراد شيت محدّث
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

-- 3. التحقق من كتابة الاسم باللغة العربية فقط للمتقدمين الجدد للتسجيل
create or replace function is_arabic_full_name(p_name text) returns boolean
language sql immutable set search_path=public as $$
  select trim(coalesce(p_name, '')) ~ '^[ء-يأإآؤئىةـ\s]+$'
     and coalesce(array_length(regexp_split_to_array(trim(coalesce(p_name, '')), '\s+'), 1), 0) >= 2
$$;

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
begin
  if auth.uid() is null then raise exception 'يجب تسجيل الدخول أولاً'; end if;
  if p_nid !~ '^\d{14}$' then raise exception 'الرقم القومي لازم 14 رقم'; end if;
  if not is_arabic_full_name(v_clean_name) then
    raise exception 'يجب كتابة الاسم بالكامل باللغة العربية فقط (ثنائي على الأقل وبدون حروف إنجليزية أو أرقام)';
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
  values(auth.uid(), p_nid, v_email, v_clean_name, trim(p_year), trim(p_faculty), trim(p_whatsapp), p_committee, 'pending', null, null)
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
    'سجّل ' || v_clean_name || ' (لجنة ' || coalesce(p_committee, '—') || ' • كلية ' || coalesce(trim(p_faculty), '—') || ') لأول مرة وينتظر إضافته وقبوله من تبويب الإدارة.',
    'admin', 'admin', '👥 مراجعة وقبول الطلب'
  from profiles p where p.status = 'approved' and p.role = 'high_board';

  return 'requested';
exception when unique_violation then
  raise exception 'يوجد طلب مسجل بهذا الرقم القومي بالفعل';
end $$;

-- 4. دالة بيانات الإحصائيات الديموغرافية (الكليات / الفرق الدراسية / الأعمار) للـ High Board و Heads
create or replace function team_demographics() returns jsonb
language plpgsql stable security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_comm text := case when my_role() = 'head' then my_committee() else null end;
  v_today date := (now() at time zone 'Africa/Cairo')::date;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;

  return coalesce((
    select jsonb_agg(row_to_json(t)) from (
      with base as (
        select
          coalesce(r.national_id, p.national_id) as national_id,
          coalesce(nullif(trim(p.name), ''), r.name) as name,
          coalesce(p.committee, r.committee, 'بدون لجنة') as committee,
          coalesce(p.role, 'member') as role,
          coalesce(nullif(trim(p.faculty), ''), nullif(trim(r.faculty), ''), '') as faculty,
          coalesce(nullif(trim(p.year), ''), nullif(trim(r.year), ''), '') as year,
          coalesce(nullif(trim(p.whatsapp), ''), nullif(trim(r.whatsapp), ''), '') as whatsapp,
          case when p.id is null then 'unregistered' else p.status end as account_status,
          case
            when coalesce(r.national_id, p.national_id) ~ '^[23]\d{13}$'
             and substring(coalesce(r.national_id, p.national_id), 4, 2)::int between 1 and 12
             and substring(coalesce(r.national_id, p.national_id), 6, 2)::int between 1 and 31
            then (
              make_date(
                case when left(coalesce(r.national_id, p.national_id), 1) = '2' then 1900 else 2000 end
                  + substring(coalesce(r.national_id, p.national_id), 2, 2)::int,
                substring(coalesce(r.national_id, p.national_id), 4, 2)::int,
                least(
                  substring(coalesce(r.national_id, p.national_id), 6, 2)::int,
                  extract(day from (
                    date_trunc('month', make_date(
                      case when left(coalesce(r.national_id, p.national_id), 1) = '2' then 1900 else 2000 end
                        + substring(coalesce(r.national_id, p.national_id), 2, 2)::int,
                      substring(coalesce(r.national_id, p.national_id), 4, 2)::int,
                      1
                    )) + interval '1 month - 1 day'
                  ))::int
                )
              )
            )
            else null
          end as birth_date
        from roster r
        full outer join profiles p on p.national_id = r.national_id
        where v_role = 'high_board' or coalesce(p.committee, r.committee) = v_comm
      )
      select
        national_id,
        name,
        committee,
        role,
        faculty,
        year,
        whatsapp,
        account_status,
        birth_date::text as birth_date,
        case when birth_date is not null then extract(year from age(v_today, birth_date))::int else null end as age
      from base
      order by name asc nulls last
    ) t
  ), '[]'::jsonb);
end $$;

-- 5. سياسة RLS واضحة لـ qr_tokens (الوصول يتم فقط من دوال SECURITY DEFINER)
drop policy if exists qrt_deny on qr_tokens;
create policy qrt_deny on qr_tokens for all to authenticated
  using (false) with check (false);

-- صلاحيات الدوال الجديدة والمحدّثة
revoke execute on function sync_accounts_to_roster() from public, anon;
grant execute on function sync_accounts_to_roster() to authenticated;

revoke execute on function team_demographics() from public, anon;
grant execute on function team_demographics() to authenticated;

revoke execute on function is_arabic_full_name(text) from public;
grant execute on function is_arabic_full_name(text) to anon, authenticated;

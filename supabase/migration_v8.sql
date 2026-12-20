-- ترقية قاعدة البيانات إلى v8:
-- 1) حذف إشعارات الفاعلية تلقائياً عند حذف الفاعلية (Cascade + تنظيف اليتيم)
-- 2) تطوير الرسائل الجماعية: مدة ظهور/اختفاء (expires_at) + تعديل + حذف + ريأكتات + إحصائية المتفاعلين
-- 3) إصلاح عداد الإشعارات وإخفاء المنتهي صلاحيته تلقائياً

-- تنظيف إشعارات الفاعليات التي حُذفت سابقاً وكانت مرتبطة بـ on delete set null
delete from notifications
where event_id is null
  and kind in ('reminder', 'thanks', 'missed');

-- تحويل مفاتيح ربط الفاعليات وأيامها في الإشعارات إلى ON DELETE CASCADE
do $$
declare
  v_con text;
begin
  for v_con in
    select conname from pg_constraint
    where conrelid = 'public.notifications'::regclass
      and contype = 'f'
      and pg_get_constraintdef(oid) ~* 'references (public\.)?(events|event_days)'
  loop
    execute format('alter table public.notifications drop constraint if exists %I', v_con);
  end loop;
end $$;

alter table notifications
  add constraint notifications_event_id_fkey
    foreign key (event_id) references events(id) on delete cascade,
  add constraint notifications_day_id_fkey
    foreign key (day_id) references event_days(id) on delete cascade;

-- حقول وقت الانتهاء والتعديل للرسائل الجماعية والإشعارات
alter table broadcast_logs add column if not exists expires_at timestamptz;
alter table broadcast_logs add column if not exists updated_at timestamptz default now();

alter table notifications add column if not exists broadcast_id uuid references broadcast_logs(id) on delete cascade;
alter table notifications add column if not exists expires_at timestamptz;
create index if not exists idx_notifications_broadcast_id on notifications(broadcast_id);

-- ربط الإشعارات الجماعية القديمة إن وجدت بأقرب broadcast_log مطابق
update notifications n
set broadcast_id = (
  select bl.id from broadcast_logs bl
  where n.title = '📢 ' || bl.title
    and abs(extract(epoch from (n.created_at - bl.created_at))) < 120
  order by bl.created_at desc limit 1
)
where n.kind = 'broadcast' and n.broadcast_id is null;

-- جدول التفاعلات (الريأكتات) على الرسائل الجماعية
create table if not exists broadcast_reactions(
  broadcast_id uuid not null references broadcast_logs(id) on delete cascade,
  user_id uuid not null references profiles(id) on delete cascade,
  reaction text not null check (reaction in ('like', 'love', 'clap', 'fire', 'check')),
  created_at timestamptz default now(),
  updated_at timestamptz default now(),
  primary key(broadcast_id, user_id)
);

create index if not exists idx_broadcast_reactions_user_id on broadcast_reactions(user_id);

alter table broadcast_reactions enable row level security;

drop policy if exists br_sel on broadcast_reactions;
create policy br_sel on broadcast_reactions for select to authenticated
  using (my_role() is not null);

-- حذف إشعارات الفاعلية صراحة عند حذف الفاعلية
create or replace function delete_event(p_id uuid) returns void
language plpgsql security definer set search_path=public as $$
declare
  v_name text;
begin
  if coalesce(my_role(), '') <> 'high_board' then raise exception 'غير مسموح'; end if;
  select name into v_name from events where id = p_id;
  if not found then raise exception 'الفاعلية غير موجودة'; end if;

  delete from notifications
  where event_id = p_id
     or day_id in (select id from event_days where event_id = p_id);

  delete from events where id = p_id;
  perform log_audit('حذف فاعلية', v_name, null);
end $$;

-- تحديث send_broadcast لدعم وقت الانتهاء والربط المباشر بـ broadcast_id
drop function if exists send_broadcast(text, text, text);
create or replace function send_broadcast(
  p_target text,
  p_title text,
  p_body text,
  p_expires_at timestamptz default null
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
  if p_expires_at is not null and p_expires_at <= now() then
    raise exception 'وقت انتهاء الرسالة لازم يكون في المستقبل';
  end if;

  if v_role = 'head' then
    if v_comm is null then raise exception 'حسابك غير مرتبط بلجنة'; end if;
    v_target := v_comm;
  elsif v_target not in ('ALL', 'OC', 'HR', 'Media', 'High Board', 'BOARD') then
    raise exception 'تحديد الفئة المستهدفة غير صحيح';
  end if;

  select name into v_sender_name from profiles where id = auth.uid();

  insert into broadcast_logs(sender_id, sender_name, sender_role, target_scope, title, body, recipient_count, expires_at, updated_at)
  values(auth.uid(), coalesce(v_sender_name, 'الإدارة'), v_role, v_target, v_title, v_body, 0, p_expires_at, now())
  returning id into v_bid;

  with rec as (
    select p.id, p.name, p.committee
    from profiles p
    where p.status = 'approved'
      and member_in_event(p.role, p.committee, v_target)
  ),
  ins as (
    insert into notifications(user_id, kind, title, body, action_type, action_tab, action_label, event_id, broadcast_id, expires_at)
    select
      r.id,
      'broadcast',
      '📢 ' || v_title,
      'أهلاً يا ' || coalesce(r.name, 'بطل') || ' 👋 (لجنة ' || coalesce(r.committee, 'الفريق') || ')' || E'\n\n' ||
      v_body || E'\n\n— ' || coalesce(v_sender_name, 'الإدارة') ||
      ' (' || case when v_role = 'high_board' then 'High Board' else 'Head ' || coalesce(v_comm, '') end || ')',
      'broadcast',
      'home',
      '💬 عرض الرسالة والتفاعل',
      null,
      v_bid,
      p_expires_at
    from rec r
    returning id
  )
  select count(*) into v_cnt from ins;

  update broadcast_logs set recipient_count = v_cnt where id = v_bid;
  perform log_audit(
    'إرسال رسالة جماعية',
    'الفئة: ' || v_target,
    v_title || ' • المستلمون: ' || v_cnt::text ||
    case when p_expires_at is not null then ' • تنتهي: ' || to_char(p_expires_at at time zone 'Africa/Cairo', 'YYYY-MM-DD HH24:MI') else '' end
  );

  return jsonb_build_object('id', v_bid, 'count', v_cnt, 'target', v_target);
end $$;

-- تعديل الرسالة الجماعية وتحديثها عند كل المستلمين + تحديث مدة الظهور
create or replace function update_broadcast(
  p_id uuid,
  p_title text,
  p_body text,
  p_expires_at timestamptz default null
) returns jsonb
language plpgsql security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_bl broadcast_logs;
  v_title text := trim(coalesce(p_title, ''));
  v_body text := trim(coalesce(p_body, ''));
  v_updated_notifs int := 0;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  select * into v_bl from broadcast_logs where id = p_id;
  if not found then raise exception 'الرسالة الجماعية غير موجودة'; end if;

  if v_role = 'head' and v_bl.sender_id is distinct from auth.uid() then
    raise exception 'يمكنك تعديل رسائلك فقط';
  end if;

  if length(v_title) < 2 then raise exception 'اكتب عنوان الرسالة الجماعية'; end if;
  if length(v_body) < 3 then raise exception 'اكتب نص الرسالة الجماعية'; end if;

  update broadcast_logs
  set title = v_title,
      body = v_body,
      expires_at = p_expires_at,
      updated_at = now()
  where id = p_id;

  update notifications n
  set title = '📢 ' || v_title,
      body = 'أهلاً يا ' || coalesce(p.name, 'بطل') || ' 👋 (لجنة ' || coalesce(p.committee, 'الفريق') || ')' || E'\n\n' ||
             v_body || E'\n\n— ' || coalesce(v_bl.sender_name, 'الإدارة') ||
             ' (' || case when v_bl.sender_role = 'high_board' then 'High Board' else 'Head ' || coalesce(v_bl.target_scope, '') end || ') (معدّلة)',
      expires_at = p_expires_at
  from profiles p
  where n.broadcast_id = p_id
    and p.id = n.user_id;

  get diagnostics v_updated_notifs = row_count;
  perform log_audit('تعديل رسالة جماعية', 'الفئة: ' || v_bl.target_scope, v_title || ' • حُدثت عند: ' || v_updated_notifs::text);
  return jsonb_build_object('id', p_id, 'updated', v_updated_notifs);
end $$;

-- حذف رسالة جماعية (يمسح الإشعارات والريأكتات المرتبطة تلقائياً)
create or replace function delete_broadcast(p_id uuid) returns void
language plpgsql security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_bl broadcast_logs;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  select * into v_bl from broadcast_logs where id = p_id;
  if not found then raise exception 'الرسالة الجماعية غير موجودة'; end if;
  if v_role = 'head' and v_bl.sender_id is distinct from auth.uid() then
    raise exception 'يمكنك حذف رسائلك فقط';
  end if;
  delete from broadcast_logs where id = p_id;
  perform log_audit('حذف رسالة جماعية', 'الفئة: ' || v_bl.target_scope, v_bl.title);
end $$;

-- تفاعل العضو بريأكت على رسالة جماعية (إضافة / تبديل / إلغاء عند الضغط مرة أخرى)
create or replace function react_broadcast(
  p_broadcast_id uuid,
  p_reaction text default null
) returns jsonb
language plpgsql security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_comm text := my_committee();
  v_bl broadcast_logs;
  v_existing text;
  v_final text := null;
  v_counts jsonb;
begin
  if v_role is null then raise exception 'حسابك غير مفعل'; end if;
  select * into v_bl from broadcast_logs where id = p_broadcast_id;
  if not found then raise exception 'الرسالة غير موجودة'; end if;
  if v_bl.expires_at is not null and v_bl.expires_at <= now() then
    raise exception 'انتهت مدة ظهور هذه الرسالة';
  end if;
  if not member_in_event(v_role, v_comm, v_bl.target_scope) and v_bl.sender_id is distinct from auth.uid() then
    raise exception 'غير مخصصة لك';
  end if;

  if p_reaction is not null and p_reaction not in ('like', 'love', 'clap', 'fire', 'check') then
    raise exception 'نوع التفاعل غير صحيح';
  end if;

  select reaction into v_existing
  from broadcast_reactions
  where broadcast_id = p_broadcast_id and user_id = auth.uid();

  if p_reaction is null or p_reaction = v_existing then
    delete from broadcast_reactions where broadcast_id = p_broadcast_id and user_id = auth.uid();
    v_final := null;
  else
    insert into broadcast_reactions(broadcast_id, user_id, reaction, updated_at)
    values(p_broadcast_id, auth.uid(), p_reaction, now())
    on conflict (broadcast_id, user_id) do update
    set reaction = excluded.reaction, updated_at = now();
    v_final := p_reaction;
  end if;

  update notifications
  set is_read = true, read_at = coalesce(read_at, now())
  where broadcast_id = p_broadcast_id and user_id = auth.uid() and is_read = false;

  select jsonb_build_object(
    'like', count(*) filter (where reaction = 'like'),
    'love', count(*) filter (where reaction = 'love'),
    'clap', count(*) filter (where reaction = 'clap'),
    'fire', count(*) filter (where reaction = 'fire'),
    'check', count(*) filter (where reaction = 'check'),
    'total', count(*)
  ) into v_counts
  from broadcast_reactions where broadcast_id = p_broadcast_id;

  return jsonb_build_object('my_reaction', v_final, 'reactions', v_counts);
end $$;

-- الرسائل الجماعية النشطة حالياً للعضو (مع الريأكتات ووقت الاختفاء)
create or replace function my_broadcasts() returns jsonb
language sql stable security definer set search_path=public as $$
  select coalesce(jsonb_agg(row_to_json(t)), '[]'::jsonb)
  from (
    select
      bl.id,
      bl.sender_name,
      bl.sender_role,
      bl.target_scope,
      bl.title,
      bl.body,
      bl.created_at,
      bl.updated_at,
      bl.expires_at,
      (select br.reaction from broadcast_reactions br where br.broadcast_id = bl.id and br.user_id = (select auth.uid())) as my_reaction,
      (
        select jsonb_build_object(
          'like', count(*) filter (where r.reaction = 'like'),
          'love', count(*) filter (where r.reaction = 'love'),
          'clap', count(*) filter (where r.reaction = 'clap'),
          'fire', count(*) filter (where r.reaction = 'fire'),
          'check', count(*) filter (where r.reaction = 'check'),
          'total', count(*)
        )
        from broadcast_reactions r where r.broadcast_id = bl.id
      ) as reactions,
      (select n.id from notifications n where n.broadcast_id = bl.id and n.user_id = (select auth.uid()) limit 1) as notification_id,
      coalesce((select n.is_read from notifications n where n.broadcast_id = bl.id and n.user_id = (select auth.uid()) limit 1), true) as is_read
    from broadcast_logs bl
    where my_role() is not null
      and (bl.expires_at is null or bl.expires_at > now())
      and (
        member_in_event(my_role(), my_committee(), bl.target_scope)
        or bl.sender_id = (select auth.uid())
      )
    order by bl.created_at desc
    limit 20
  ) t
$$;

-- قائمة الرسائل الجماعية لإدارتها وتعديلها وعرض إحصائياتها (لـ High Board و Heads)
create or replace function staff_broadcasts() returns jsonb
language plpgsql stable security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_comm text := my_committee();
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;

  return coalesce((
    select jsonb_agg(row_to_json(t))
    from (
      select
        bl.id,
        bl.sender_id,
        bl.sender_name,
        bl.sender_role,
        bl.target_scope,
        bl.title,
        bl.body,
        bl.recipient_count,
        bl.created_at,
        bl.updated_at,
        bl.expires_at,
        (bl.expires_at is not null and bl.expires_at <= now()) as is_expired,
        (bl.sender_id = (select auth.uid()) or v_role = 'high_board') as can_edit,
        (
          select count(*) from notifications n
          where n.broadcast_id = bl.id and n.is_read = true
        ) as read_count,
        (
          select jsonb_build_object(
            'like', count(*) filter (where r.reaction = 'like'),
            'love', count(*) filter (where r.reaction = 'love'),
            'clap', count(*) filter (where r.reaction = 'clap'),
            'fire', count(*) filter (where r.reaction = 'fire'),
            'check', count(*) filter (where r.reaction = 'check'),
            'total', count(*)
          )
          from broadcast_reactions r where r.broadcast_id = bl.id
        ) as reactions
      from broadcast_logs bl
      where v_role = 'high_board'
         or bl.sender_id = (select auth.uid())
         or bl.target_scope = v_comm
      order by bl.created_at desc
      limit 40
    ) t
  ), '[]'::jsonb);
end $$;

-- إحصائية تفصيلية بمن تفاعل وبأنهو ريأكت ومن قرأ الرسالة الجماعية
create or replace function broadcast_stats(p_broadcast_id uuid) returns jsonb
language plpgsql stable security definer set search_path=public as $$
declare
  v_role text := my_role();
  v_comm text := my_committee();
  v_bl broadcast_logs;
  v_summary jsonb;
  v_members jsonb;
begin
  if coalesce(v_role, '') not in ('head', 'high_board') then raise exception 'غير مسموح'; end if;
  select * into v_bl from broadcast_logs where id = p_broadcast_id;
  if not found then raise exception 'الرسالة الجماعية غير موجودة'; end if;

  if v_role = 'head' and v_bl.sender_id is distinct from auth.uid() and v_bl.target_scope <> coalesce(v_comm, '') then
    raise exception 'غير مسموح بعرض إحصائية لجنة أخرى';
  end if;

  with target_members as (
    select
      p.id as member_id,
      p.name,
      p.national_id,
      coalesce(p.committee, case when p.role = 'high_board' then 'High Board' else 'بدون لجنة' end) as committee,
      p.faculty,
      p.year,
      p.whatsapp,
      br.reaction,
      br.updated_at as reacted_at,
      coalesce(n.is_read, false) as is_read,
      n.read_at
    from profiles p
    left join broadcast_reactions br on br.broadcast_id = p_broadcast_id and br.user_id = p.id
    left join notifications n on n.broadcast_id = p_broadcast_id and n.user_id = p.id
    where p.status = 'approved'
      and member_in_event(p.role, p.committee, v_bl.target_scope)
      and (v_role = 'high_board' or p.committee = v_comm)
    order by
      case when br.reaction is not null then 0 else 1 end,
      br.updated_at desc nulls last,
      coalesce(n.is_read, false) desc,
      p.name asc
  )
  select
    jsonb_build_object(
      'total', count(*),
      'read', count(*) filter (where is_read),
      'unread', count(*) filter (where not is_read),
      'reacted', count(*) filter (where reaction is not null),
      'none', count(*) filter (where reaction is null),
      'like', count(*) filter (where reaction = 'like'),
      'love', count(*) filter (where reaction = 'love'),
      'clap', count(*) filter (where reaction = 'clap'),
      'fire', count(*) filter (where reaction = 'fire'),
      'check', count(*) filter (where reaction = 'check')
    ),
    coalesce(jsonb_agg(to_jsonb(tm)), '[]'::jsonb)
  into v_summary, v_members
  from target_members tm;

  return jsonb_build_object(
    'broadcast', to_jsonb(v_bl),
    'summary', v_summary,
    'members', v_members
  );
end $$;

-- تحديث my_notifications لإخفاء المنتهي صلاحيته تلقائياً وإرجاع broadcast_id و expires_at
drop function if exists my_notifications();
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
  broadcast_id uuid,
  expires_at timestamptz,
  is_read boolean,
  read_at timestamptz,
  created_at timestamptz
)
language sql stable security definer set search_path=public as $$
  select n.id, n.kind, n.title, n.body, n.action_type, n.action_tab, n.action_label,
         n.event_id, n.day_id, n.broadcast_id, n.expires_at, n.is_read, n.read_at, n.created_at
  from notifications n
  where n.user_id = (select auth.uid())
    and (n.expires_at is null or n.expires_at > now())
  order by n.created_at desc
  limit 60
$$;

-- تحديث get_push_targets لرسائل الـ broadcast ليستخدم broadcast_id بدقة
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
      select bl.id
      from broadcast_logs bl
      where bl.sender_id = auth.uid()
      order by bl.created_at desc limit 1
    )
    select distinct on (ps.endpoint) ps.endpoint, ps.p256dh, ps.auth, n.title, n.body, '/?notif=' || n.id::text
    from notifications n
    join push_subscriptions ps on ps.user_id = n.user_id
    cross join latest_b lb
    where n.broadcast_id = lb.id;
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

revoke execute on function delete_event(uuid) from public, anon;
revoke execute on function send_broadcast(text, text, text, timestamptz) from public, anon;
revoke execute on function update_broadcast(uuid, text, text, timestamptz) from public, anon;
revoke execute on function delete_broadcast(uuid) from public, anon;
revoke execute on function react_broadcast(uuid, text) from public, anon;
revoke execute on function my_broadcasts() from public, anon;
revoke execute on function staff_broadcasts() from public, anon;
revoke execute on function broadcast_stats(uuid) from public, anon;
revoke execute on function my_notifications() from public, anon;
revoke execute on function get_push_targets(text, uuid, uuid) from public, anon;

grant execute on function delete_event(uuid) to authenticated;
grant execute on function send_broadcast(text, text, text, timestamptz) to authenticated;
grant execute on function update_broadcast(uuid, text, text, timestamptz) to authenticated;
grant execute on function delete_broadcast(uuid) to authenticated;
grant execute on function react_broadcast(uuid, text) to authenticated;
grant execute on function my_broadcasts() to authenticated;
grant execute on function staff_broadcasts() to authenticated;
grant execute on function broadcast_stats(uuid) to authenticated;
grant execute on function my_notifications() to authenticated;
grant execute on function get_push_targets(text, uuid, uuid) to authenticated;

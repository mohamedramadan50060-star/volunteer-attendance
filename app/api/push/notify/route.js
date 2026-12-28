import { NextResponse } from 'next/server';
import { setVapidDetails, sendNotification } from 'web-push';
import { createClient } from '@supabase/supabase-js';

export const runtime = 'nodejs';

export async function POST(req) {
  try {
    const authHeader = req.headers.get('authorization') || '';
    if (!authHeader.startsWith('Bearer ')) {
      return NextResponse.json({ error: 'Unauthorized' }, { status: 401 });
    }

    const { kind, eventId = null, targetUserId = null } = await req.json();
    const sb = createClient(
      process.env.NEXT_PUBLIC_SUPABASE_URL,
      process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY,
      { global: { headers: { Authorization: authHeader } } }
    );

    const { data: targets, error } = await sb.rpc('get_push_targets', {
      p_kind: kind,
      p_event_id: eventId,
      p_target_user_id: targetUserId
    });

    if (error) {
      return NextResponse.json({ error: error.message }, { status: 400 });
    }

    const list = targets || [];
    const pub = process.env.NEXT_PUBLIC_VAPID_PUBLIC_KEY;
    const priv = process.env.VAPID_PRIVATE_KEY;
    const sub = process.env.VAPID_SUBJECT || 'mailto:mohamed.ramadan50060@gmail.com';
    if (!pub || !priv) {
      return NextResponse.json({ sent: 0, total: list.length, skipped: 'missing_vapid' });
    }

    if (list.length === 0) {
      return NextResponse.json({ sent: 0, total: 0 });
    }

    setVapidDetails(sub, pub, priv);

    let sent = 0;
    const expired = [];

    await Promise.allSettled(
      list.map(async t => {
        try {
          await sendNotification(
            { endpoint: t.endpoint, keys: { p256dh: t.p256dh, auth: t.auth } },
            JSON.stringify({ title: t.title, body: t.body, url: t.url || '/', tag: t.url || kind }),
            { TTL: 86400, urgency: 'high' }
          );
          sent++;
        } catch (err) {
          if (err && (err.statusCode === 404 || err.statusCode === 410 || err.statusCode === 403)) {
            expired.push(t.endpoint);
          }
        }
      })
    );

    if (expired.length > 0) {
      try { await sb.rpc('cleanup_push_endpoints', { p_endpoints: expired }); } catch {}
    }

    return NextResponse.json({ sent, total: list.length });
  } catch (e) {
    return NextResponse.json({ error: e?.message || 'Push error' }, { status: 500 });
  }
}

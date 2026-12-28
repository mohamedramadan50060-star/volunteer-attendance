import { NextResponse } from 'next/server';
import { setVapidDetails, sendNotification } from 'web-push';
import { createClient } from '@supabase/supabase-js';

export const runtime = 'nodejs';

async function runCron(req) {
  try {
    const secret = process.env.CRON_SECRET;
    if (secret) {
      const auth = req.headers.get('authorization') || '';
      const qSecret = new URL(req.url).searchParams.get('secret') || '';
      if (auth !== `Bearer ${secret}` && qSecret !== secret) {
        return NextResponse.json({ error: 'Unauthorized' }, { status: 401 });
      }
    }

    const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
    const key = process.env.SUPABASE_SERVICE_ROLE_KEY || process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
    if (!url || !key) {
      return NextResponse.json({ error: 'Missing Supabase env' }, { status: 500 });
    }

    const sb = createClient(url, key);
    const { data: res, error } = await sb.rpc('process_auto_event_messages');
    if (error) {
      return NextResponse.json({ ok: false, note: error.message });
    }

    const pub = process.env.NEXT_PUBLIC_VAPID_PUBLIC_KEY;
    const priv = process.env.VAPID_PRIVATE_KEY;
    const sub = process.env.VAPID_SUBJECT || 'mailto:mohamed.ramadan50060@gmail.com';
    let pushSent = 0;

    if (pub && priv && res && Array.isArray(res.queued) && res.queued.length > 0 && process.env.SUPABASE_SERVICE_ROLE_KEY) {
      setVapidDetails(sub, pub, priv);
      for (const q of res.queued) {
        const { data: rows } = await sb
          .from('notifications')
          .select('id,title,body,user_id')
          .eq('event_id', q.eventId)
          .gte('created_at', new Date(Date.now() - 10 * 60000).toISOString());

        const userIds = Array.from(new Set((rows || []).map(r => r.user_id)));
        if (userIds.length === 0) continue;
        const { data: subs } = await sb.from('push_subscriptions').select('*').in('user_id', userIds);
        const byUser = new Map();
        for (const r of rows || []) byUser.set(r.user_id, r);
        await Promise.allSettled(
          (subs || []).map(async s => {
            const msg = byUser.get(s.user_id);
            if (!msg) return;
            await sendNotification(
              { endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } },
              JSON.stringify({ title: msg.title, body: msg.body, url: `/?notif=${msg.id}`, tag: `notif-${msg.id}` }),
              { TTL: 86400, urgency: 'high' }
            );
            pushSent++;
          })
        );
      }
    }

    return NextResponse.json({ ok: true, result: res, pushSent });
  } catch (e) {
    return NextResponse.json({ error: e?.message || 'Cron error' }, { status: 500 });
  }
}

export async function GET(req) { return runCron(req); }
export async function POST(req) { return runCron(req); }

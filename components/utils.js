import { exportXlsx } from './excel';

export const COMMS = ['OC', 'HR', 'Media', 'High Board'];
export const TEAM_COMMS = ['OC', 'HR', 'Media'];
export const GRACE_OPTIONS = [
  [0, 'بدون سماح (0 دقيقة)'],
  [15, 'ربع ساعة (15 دقيقة)'],
  [30, 'نصف ساعة (30 دقيقة)']
];
export const EVENT_TARGETS = [
  ['ALL', 'كل الفريق'],
  ['OC', 'لجنة OC فقط'],
  ['HR', 'لجنة HR فقط'],
  ['Media', 'لجنة Media فقط'],
  ['BOARD', 'Heads و High Board فقط']
];
export const TARGET_LABELS = Object.fromEntries(EVENT_TARGETS);
export const ST = { present: 'حضر', late: 'متأخر', excused: 'غياب بعذر', absent: 'غائب', open: 'اليوم', upcoming: 'قادم' };
export const ACC_ST = { approved: 'مفعل', pending: 'معلق', rejected: 'مرفوض', unregistered: 'غير مسجل بالتطبيق' };

export const getTier = pts => {
  const p = Number(pts || 0);
  if (p >= 150) return { label: 'أسطوري', icon: '💎', cls: 'tier-legend' };
  if (p >= 80) return { label: 'ذهبي', icon: '🥇', cls: 'tier-gold' };
  if (p >= 40) return { label: 'فضي', icon: '🥈', cls: 'tier-silver' };
  if (p >= 15) return { label: 'برونزي', icon: '🥉', cls: 'tier-bronze' };
  return { label: 'عضو نشط', icon: '🌱', cls: 'tier-new' };
};

export const fmt = t =>
  t ? new Date(t).toLocaleString('ar-EG', { dateStyle: 'medium', timeStyle: 'short', timeZone: 'Africa/Cairo' }) : '';

export const fmtTime = t =>
  t ? new Date(t).toLocaleTimeString('ar-EG', { timeStyle: 'short', timeZone: 'Africa/Cairo' }) : '';

export const fmtClock = t => (t ? String(t).slice(0, 5) : '');

export const today = () => new Date().toLocaleDateString('en-CA', { timeZone: 'Africa/Cairo' });

export const cairoTimeNow = () =>
  new Date().toLocaleTimeString('en-GB', { hour12: false, hour: '2-digit', minute: '2-digit', second: '2-digit', timeZone: 'Africa/Cairo' });

export const addMinutesToTime = (t, mins) => {
  if (!t) return '';
  const [hh, mm] = String(t).split(':').map(Number);
  const total = ((hh * 60 + mm + Number(mins || 0)) % 1440 + 1440) % 1440;
  return String(Math.floor(total / 60)).padStart(2, '0') + ':' + String(total % 60).padStart(2, '0');
};

export const isEventEnded = (dayStr, endTime) => {
  const td = today();
  if (!dayStr) return false;
  if (dayStr < td) return true;
  if (dayStr > td) return false;
  if (!endTime) return false;
  return cairoTimeNow() > String(endTime);
};

export const monthStart = () => today().slice(0, 8) + '01';

export const daysAgo = n => {
  const d = new Date();
  d.setDate(d.getDate() - n);
  return d.toLocaleDateString('en-CA', { timeZone: 'Africa/Cairo' });
};

export const dig = s => (s || '').replace(/[٠-٩]/g, d => '٠١٢٣٤٥٦٧٨٩'.indexOf(d)).replace(/\D/g, '');

export const waLink = (phone, text = '') => {
  const d = dig(phone);
  if (!d) return null;
  let num = d;
  if (d.startsWith('01') && d.length === 11) num = '2' + d;
  else if (d.startsWith('1') && d.length === 10) num = '20' + d;
  else if (d.startsWith('00')) num = d.slice(2);
  return 'https://wa.me/' + num + (text ? '?text=' + encodeURIComponent(text) : '');
};

export const waWarningText = m =>
  `أهلاً ${m.name} 👋\nنتمنى تكون بخير.\nنود لفت انتباهك من فريق المتطوعين (لجنة ${m.committee || '—'}) أن لديك ${m.absent} غياب بدون عذر حتى الآن ونسبة حضورك ${m.rate}%.\nبرجاء الالتزام بالحضور حتى لا تحصل على Warning Message من الـ Board وحتى لا تتعرض للفلترة من التيم. بالتوفيق دائماً 🌷`;

export const eventInviteText = e =>
  `📢 *دعوة فاعلية — فريق المتطوعين*\n` +
  `📌 *الفاعلية:* ${e.name}\n` +
  `📍 *المكان:* ${e.place || 'سيتم التحديد'}\n` +
  `📅 *التاريخ:* ${e.start_date === e.end_date ? e.start_date : `${e.start_date} إلى ${e.end_date}`}\n` +
  (e.start_time ? `🕒 *الميعاد:* من ${fmtClock(e.start_time)}${e.end_time ? ' إلى ' + fmtClock(e.end_time) : ''} (سماح ${e.grace_minutes || 0} د)\n` : '') +
  `👥 *الفئة:* ${TARGET_LABELS[e.target_scope] || 'الكل'}\n` +
  `📲 سجّل حضورك عبر مسح الـ QR أو بكارنيهك الرقمي في التطبيق.`;

export const buildMemberNotifications = (me, history = [], upcoming = []) => {
  if (!me) return [];
  const name = (me.name || 'متطوعنا').trim();
  const firstName = name.split(/\s+/)[0];
  const comm = me.committee || (me.role === 'high_board' ? 'High Board' : 'الفريق');
  const td = today();
  const list = [];

  const totalAbsent = history.filter(x => x.status === 'absent').length;
  if (totalAbsent >= 3) {
    list.push({
      id: `warn3_${totalAbsent}`,
      kind: 'danger',
      title: `تنبيه هام يا ${firstName} — غياب ${totalAbsent} مرات`,
      body: `تنبيه هام يا ${name} ⚠️ وصلت إلى ${totalAbsent} مرات غياب بدون عذر! برجاء الاهتمام والالتزام بالحضور في الفاعليات القادمة حتى لا تحصل على Warning Message من الـ Board وحتى لا تتعرض للفلترة من التيم.`,
      time: td
    });
  }

  for (const x of history) {
    if (x.day === td && x.status === 'open') {
      const deadline = x.start_time
        ? addMinutesToTime(x.start_time, x.grace_minutes || 0)
        : (x.late_time ? fmtClock(x.late_time) : '');
      list.push({
        id: `rem_${x.day_id}`,
        kind: 'info',
        title: `تذكير بالحضور — ${x.event_name}`,
        body: `يا ${name}، عندك فاعلية «${x.event_name}» النهارده${x.place ? ' في ' + x.place : ''}! روح اعمل اسكان للـ QR${deadline ? ' قبل الساعة ' + deadline : ''} علشان متتأخرش ⏰`,
        time: x.day
      });
    } else if ((x.status === 'present' || x.status === 'late') && isEventEnded(x.day, x.end_time)) {
      let body;
      if (comm === 'OC') {
        body = `شكراً يا ${name} 🌟 مجهودك وتنظيمك النهارده في «${x.event_name}» كبطل من أبطال لجنة OC فرق جداً مع التيم كله!`;
      } else if (comm === 'HR') {
        body = `شكراً يا ${name} 💜 متابعتك وحضورك النهارده في «${x.event_name}» كركيزة أساسية في لجنة HR بيحافظ دايماً على روح وانضباط التيم!`;
      } else if (comm === 'Media') {
        body = `شكراً يا ${name} 📸 عدستك وإبداعك النهارده في «${x.event_name}» يا بطل لجنة Media هما اللي بيخلدوا أحلى لحظاتنا!`;
      } else if (me.role === 'high_board' || me.role === 'head' || comm === 'High Board') {
        body = `شكراً يا ${name} 👑 قيادتك ومتابعتك النهارده في «${x.event_name}» مصدر إلهام وقوة للفريق كله!`;
      } else {
        body = `شكراً يا ${name} 🌟 حضورك ومشاركتك النهارده في «${x.event_name}» أسعدتنا جداً وفرقت مع الفريق!`;
      }
      list.push({
        id: `thanks_${x.day_id}`,
        kind: 'success',
        title: `شكراً لحضورك «${x.event_name}»`,
        body,
        time: x.day
      });
    } else if (x.status === 'absent' && isEventEnded(x.day, x.end_time)) {
      list.push({
        id: `miss_${x.day_id}`,
        kind: 'warn',
        title: `مفتقدينك في «${x.event_name}»`,
        body: `مفتقدينك جداً يا ${name} 💙 لاحظنا إنك محضرتش «${x.event_name}» (${x.day}).. وجودك في لجنة ${comm} بيفرق معانا جداً، مستنيينك تشاركنا في الجاي بحماس!`,
        time: x.day
      });
    }
  }

  for (const u of upcoming.slice(0, 3)) {
    list.push({
      id: `up_${u.day_id}`,
      kind: 'info',
      title: `فاعلية قادمة: ${u.event_name}`,
      body: `يا ${firstName}، جهّز نفسك لفاعلية «${u.event_name}» يوم ${u.day}${u.start_time ? ' الساعة ' + fmtClock(u.start_time) : ''}${u.place ? ' في ' + u.place : ''} 📅`,
      time: u.day
    });
  }

  return list;
};

export const exportEventReportExcel = async (data, say) => {
  if (!data || !data.event) return;
  const ev = data.event;
  const days = data.days || [];
  const members = data.members || [];
  const dayCols = days.map(d => d.day);
  const cols = [
    'الاسم', 'الرقم القومي', 'اللجنة', 'الكلية', 'الفرقة', 'الواتساب', 'حالة الحساب',
    ...dayCols,
    'الحضور', 'التأخير', 'بعذر', 'الغياب', 'الساعات', 'النقاط', 'النسبة %'
  ];
  const aoa = [
    ['كشف حضور فاعلية شامل', ev.name],
    ['المكان', ev.place || '—'],
    ['الفترة', `${ev.start_date} إلى ${ev.end_date}`],
    ['المواعيد', ev.start_time ? `من ${fmtClock(ev.start_time)} إلى ${fmtClock(ev.end_time || '')} (سماح ${ev.grace_minutes || 0} د)` : 'مرن'],
    ['الفئة المستهدفة', TARGET_LABELS[ev.target_scope] || ev.target_scope],
    [],
    cols,
    ...members.map(m => [
      m.name,
      m.national_id,
      m.committee,
      m.faculty || '',
      m.year || '',
      m.whatsapp || '',
      ACC_ST[m.account_status] || m.account_status,
      ...days.map(d => {
        const cell = (m.days_map || {})[d.id];
        if (!cell) return '—';
        let txt = ST[cell.status] || cell.status;
        if (cell.scanned_at) txt += ` (دخول ${fmtTime(cell.scanned_at)})`;
        if (cell.checked_out_at) txt += ` (انصراف ${fmtTime(cell.checked_out_at)})`;
        if (cell.reason) txt += ` [${cell.reason}]`;
        return txt;
      }),
      m.present,
      m.late,
      m.excused,
      m.absent,
      Number(m.hours || 0),
      Number(m.points || 0),
      `${m.rate || 0}%`
    ])
  ];
  await exportXlsx(`كشف-${ev.name}-${ev.start_date}.xlsx`, 'كشف الفاعلية', aoa);
  say && say(`تم تصدير كشف "${ev.name}" بنجاح ✅`);
};

export const getDeviceId = () => {
  if (typeof window === 'undefined') return '';
  try {
    let id = localStorage.getItem('va_device_id');
    if (!id) {
      id = (crypto && crypto.randomUUID)
        ? crypto.randomUUID()
        : 'dev_' + Math.random().toString(36).slice(2) + Date.now().toString(36);
      localStorage.setItem('va_device_id', id);
    }
    return id;
  } catch {
    return '';
  }
};

export async function triggerPush(sb, kind, eventId = null, targetUserId = null) {
  try {
    const { data } = await sb.auth.getSession();
    const token = data?.session?.access_token;
    if (!token) return null;
    const res = await fetch('/api/push/notify', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + token },
      body: JSON.stringify({ kind, eventId, targetUserId })
    });
    return await res.json();
  } catch {
    return null;
  }
}

export function urlBase64ToUint8Array(base64String) {
  const padding = '='.repeat((4 - (base64String.length % 4)) % 4);
  const base64 = (base64String + padding).replace(/-/g, '+').replace(/_/g, '/');
  const rawData = window.atob(base64);
  const outputArray = new Uint8Array(rawData.length);
  for (let i = 0; i < rawData.length; ++i) outputArray[i] = rawData.charCodeAt(i);
  return outputArray;
}

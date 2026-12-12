import * as XLSX from 'xlsx';

export const COMMS = ['OC', 'HR', 'Media', 'High Board'];
export const TEAM_COMMS = ['OC', 'HR', 'Media'];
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

export const today = () => new Date().toLocaleDateString('en-CA', { timeZone: 'Africa/Cairo' });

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
  `أهلاً ${m.name} 👋\nنتمنى تكون بخير.\nنود لفت انتباهك من فريق المتطوعين (لجنة ${m.committee || '—'}) أن لديك ${m.absent} غياب بدون عذر حتى الآن ونسبة حضورك ${m.rate}%.\nبرجاء الالتزام بالحضور أو تقديم عذر مسبق من التطبيق عند الظروف الطارئة. بالتوفيق دائماً 🌷`;

export const eventInviteText = e =>
  `📢 *دعوة فاعلية — فريق المتطوعين*\n` +
  `📌 *الفاعلية:* ${e.name}\n` +
  `📍 *المكان:* ${e.place || 'سيتم التحديد'}\n` +
  `📅 *التاريخ:* ${e.start_date === e.end_date ? e.start_date : `${e.start_date} إلى ${e.end_date}`}\n` +
  (e.late_time ? `⏰ *بداية احتساب التأخير:* ${String(e.late_time).slice(0, 5)}\n` : '') +
  `👥 *الفئة:* ${TARGET_LABELS[e.target_scope] || 'الكل'}\n` +
  `📲 سجّل حضورك عبر مسح الـ QR أو بكارنيهك الرقمي في التطبيق.`;

export const exportEventReportExcel = (data, say) => {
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
        if (cell.scanned_at) txt += ` (${fmtTime(cell.scanned_at)})`;
        if (cell.reason) txt += ` [${cell.reason}]`;
        return txt;
      }),
      m.present,
      m.late,
      m.excused,
      m.absent,
      m.hours || 0,
      m.points || 0,
      `${m.rate || 0}%`
    ])
  ];
  const wb = XLSX.utils.book_new();
  wb.Workbook = { Views: [{ RTL: true }] };
  XLSX.utils.book_append_sheet(wb, XLSX.utils.aoa_to_sheet(aoa), 'كشف الفاعلية');
  XLSX.writeFile(wb, `كشف-${ev.name}-${ev.start_date}.xlsx`);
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

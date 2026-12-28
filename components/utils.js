import { exportXlsx } from './excel';

export const COMMS = ['OC', 'HR', 'Media', 'High Board'];
export const TEAM_COMMS = ['OC', 'HR', 'Media'];
export const GRACE_OPTIONS = [
  [0, 'بدون سماح (0 دقيقة)'],
  [15, 'ربع ساعة (15 دقيقة)'],
  [30, 'نصف ساعة (30 دقيقة)']
];
export const RSVP_CUTOFF_PRESETS = [
  ['0', 'مفتوح حتى بداية الفاعلية (0 س)'],
  ['6', 'يُغلق قبل البداية بـ 6 ساعات'],
  ['12', 'يُغلق قبل البداية بـ 12 ساعة'],
  ['24', 'يُغلق قبل البداية بـ 24 ساعة'],
  ['48', 'يُغلق قبل البداية بـ 48 ساعة'],
  ['custom', 'تحديد عدد ساعات مخصص…']
];
export const formatCutoffLabel = h => {
  const n = Number(h ?? 24);
  if (!n || n <= 0) return 'حتى بداية الفاعلية';
  return `قبل البداية بـ ${n} ساعة`;
};
export const EVENT_TARGETS = [
  ['ALL', 'كل الفريق'],
  ['OC', 'لجنة OC فقط'],
  ['HR', 'لجنة HR فقط'],
  ['Media', 'لجنة Media فقط'],
  ['BOARD', 'Heads و High Board فقط']
];
export const TARGET_LABELS = Object.fromEntries(EVENT_TARGETS);
export const ST = {
  present: 'حضر',
  late: 'متأخر',
  late_excused: 'متأخر بعذر',
  late_penalty: 'متأخر بدون عذر (خصم)',
  excused: 'غياب بعذر',
  absent: 'غائب',
  open: 'اليوم',
  upcoming: 'قادم'
};
export const ACC_ST = { approved: 'مفعل', pending: 'معلق', rejected: 'مرفوض', unregistered: 'غير مسجل بالتطبيق' };
export const isEvaluated = me => !!(me && me.role !== 'high_board' && me.committee !== 'High Board');

export const AR_MONTH_NAMES = [
  'يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو',
  'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'
];
export const REACTIONS = [
  { key: 'like', emoji: '👍', label: 'أعجبني' },
  { key: 'love', emoji: '❤️', label: 'أحببته' },
  { key: 'clap', emoji: '👏', label: 'عاش' },
  { key: 'fire', emoji: '🔥', label: 'حماس' },
  { key: 'check', emoji: '✅', label: 'تم العلم' }
];
export const REACT_MAP = Object.fromEntries(REACTIONS.map(r => [r.key, r]));

export const isNotExpired = iso => !iso || new Date(iso).getTime() > Date.now();

export const formatRemaining = iso => {
  if (!iso) return 'دائمة';
  const diff = new Date(iso).getTime() - Date.now();
  if (diff <= 0) return 'منتهية';
  const mins = Math.ceil(diff / 60000);
  if (mins < 60) return `باقي ${mins} د`;
  const hrs = Math.floor(mins / 60);
  const remM = mins % 60;
  if (hrs < 24) return remM > 0 ? `باقي ${hrs} س ${remM} د` : `باقي ${hrs} ساعة`;
  const days = Math.floor(hrs / 24);
  const remH = hrs % 24;
  return remH > 0 ? `باقي ${days} يوم ${remH} س` : `باقي ${days} يوم`;
};

export const pickVariant = (seedStr, options) => {
  let h = 0;
  const s = String(seedStr || '');
  for (let i = 0; i < s.length; i++) h = (h * 31 + s.charCodeAt(i)) | 0;
  return options[Math.abs(h) % options.length];
};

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

export const buildMemberNotifications = (me, history = [], upcoming = [], existingDb = []) => {
  if (!me) return [];
  const name = (me.name || 'متطوعنا').trim();
  const firstName = name.split(/\s+/)[0];
  const comm = me.committee || (me.role === 'high_board' ? 'High Board' : 'الفريق');
  const td = today();
  const list = [];
  const toCairoDate = iso => (iso ? new Date(iso).toLocaleDateString('en-CA', { timeZone: 'Africa/Cairo' }) : '');
  const hasDbToday = (kind, evId) =>
    (existingDb || []).some(n => n.kind === kind && (evId ? n.event_id === evId : toCairoDate(n.created_at) === td));
  const hasDbEventNotif = evId => (existingDb || []).some(n => n.event_id === evId);
  const hasDbWarning = cnt =>
    (existingDb || []).some(n => n.kind === 'warning' && ((n.title || '').includes(String(cnt)) || toCairoDate(n.created_at) === td));

  const totalAbsent = history.filter(x => x.status === 'absent').length;
  if (isEvaluated(me) && totalAbsent >= 3 && !hasDbWarning(totalAbsent)) {
    list.push({
      id: `warn3_${totalAbsent}`,
      kind: 'warning',
      title: `⚠️ تنبيه هام يا ${firstName} — غياب ${totalAbsent} مرات`,
      body: pickVariant(me.id + totalAbsent, [
        `تنبيه هام يا ${name} ⚠️ وصلت في لجنة ${comm} إلى ${totalAbsent} مرات غياب بدون عذر! برجاء الاهتمام والالتزام حتى لا تحصل على Warning Message من الـ Board وحتى لا تتعرض للفلترة من التيم.`,
        `لفت نظر أخوي يا ${firstName} 📢 تم تسجيل ${totalAbsent} غيابات بدون عذر في سجل لجنة ${comm}. نتمنى التزامك بالحضور أو تقديم عذر مسبق قبل البداية لتجنب إنذار الـ Board والفلترة.`
      ]),
      action_type: 'history',
      action_tab: 'home',
      action_label: '📊 مراجعة سجلي وحضوري',
      time: td
    });
  }

  for (const x of history) {
    if (x.day === td && x.status === 'open' && !hasDbToday('reminder', x.event_id)) {
      const deadline = x.start_time
        ? addMinutesToTime(x.start_time, x.grace_minutes || 0)
        : (x.late_time ? fmtClock(x.late_time) : '');
      list.push({
        id: `rem_${x.day_id}`,
        kind: 'reminder',
        title: `⏰ تذكير بالحضور — ${x.event_name}`,
        body: `يا ${name}، عندك فاعلية «${x.event_name}» النهارده${x.place ? ' في ' + x.place : ''}! روح اعمل اسكان للـ QR${deadline ? ' قبل الساعة ' + deadline : ''} علشان متتأخرش ⏰`,
        action_type: 'scan',
        action_tab: 'home',
        action_label: '📷 افتح مسح الـ QR الآن',
        event_id: x.event_id,
        day_id: x.day_id,
        time: x.day
      });
    } else if ((x.status === 'present' || x.status === 'late') && isEventEnded(x.day, x.end_time) && !hasDbToday('thanks', x.event_id)) {
      const body = pickVariant(me.id + x.day_id + 'thanks', [
        `شكراً من القلب يا ${name} 🌟 حضورك وبصمتك في «${x.event_name}» مع لجنة ${comm} كان ليهم أثر جميل وكبير!`,
        `عاش يا ${firstName} 👏 التزامك وحضورك في «${x.event_name}» بيرفع دايماً روح لجنة ${comm} وبيشجع التيم كله!`,
        `مجهود يُحتذى به يا ${name} 💙 مشاركتك الفعالة في «${x.event_name}» كأحد أبطال ${comm} فرقت جداً معانا!`,
        `نورتنا يا ${firstName} ✨ شكراً على طاقتك والتزامك في «${x.event_name}» — لجنة ${comm} بتكبر بيكم دايماً!`
      ]);
      list.push({
        id: `thanks_${x.day_id}`,
        kind: 'thanks',
        title: `🌟 شكراً لحضورك «${x.event_name}»`,
        body,
        action_type: x.certificate_enabled ? 'history' : 'history',
        action_tab: 'home',
        action_label: x.certificate_enabled ? '🎓 عرض السجل والشهادة' : '📜 عرض سجل الحضور',
        event_id: x.event_id,
        day_id: x.day_id,
        time: x.day
      });
    } else if (isEvaluated(me) && x.status === 'absent' && isEventEnded(x.day, x.end_time) && !hasDbToday('missed', x.event_id)) {
      const body = pickVariant(me.id + x.day_id + 'missed', [
        `مفتقدينك جداً يا ${name} 💙 غيابك عن «${x.event_name}» كان ملحوظ — وجودك في لجنة ${comm} مهم وبنستنى مشاركتك المرة الجاية!`,
        `يا ${firstName}، مكانك كان فاضي في «${x.event_name}»! لجنة ${comm} محتاجة دايماً طاقتك وحضورك، إن شاء الله نشوفك قريب 🌟`,
        `طمنّنا عليك يا ${name} 💛 محضرتش «${x.event_name}» (${x.day})، ووجودك وسط فريق ${comm} بيفرق معانا كتير!`
      ]);
      list.push({
        id: `miss_${x.day_id}`,
        kind: 'missed',
        title: `💙 مفتقدينك في «${x.event_name}»`,
        body,
        action_type: 'history',
        action_tab: 'home',
        action_label: '📅 عرض الفاعليات القادمة',
        event_id: x.event_id,
        day_id: x.day_id,
        time: x.day
      });
    }
  }

  for (const u of upcoming.slice(0, 3)) {
    if (u.rsvp_status || hasDbEventNotif(u.event_id)) continue;
    list.push({
      id: `up_${u.day_id}`,
      kind: 'info',
      title: `📅 فاعلية قادمة: ${u.event_name}`,
      body: `يا ${firstName}، جهّز نفسك لفاعلية «${u.event_name}» يوم ${u.day}${u.start_time ? ' الساعة ' + fmtClock(u.start_time) : ''}${u.place ? ' في ' + u.place : ''}. لو عندك ظرف يمنع حضورك، قدّم عذر الغياب قبل البداية.`,
      action_type: 'history',
      action_tab: 'home',
      action_label: '📝 عرض الفاعلية / تقديم عذر',
      event_id: u.event_id,
      day_id: u.day_id,
      time: u.day
    });
  }

  return list;
};

export const buildBirthdayNotification = (me, bdaySoon = []) => {
  if (!me || me.role === 'member' || !Array.isArray(bdaySoon) || bdaySoon.length === 0) return null;
  const td = today();
  const sig = bdaySoon.map(b => b.national_id).sort().join('|');
  let h = 0;
  for (let i = 0; i < sig.length; i++) h = (h * 31 + sig.charCodeAt(i)) | 0;
  const id = `bday_${td}_${Math.abs(h)}`;
  const lines = bdaySoon.map(b => {
    const when = b.days_until === 0 ? 'اليوم 🎉' : 'بكرة 🎁';
    const ageTxt = b.age_turning ? ` • يُتم ${b.age_turning} سنة` : '';
    return `• ${b.name} (${b.committee || 'الفريق'}) — ${when}${ageTxt}`;
  });
  return {
    id,
    kind: 'birthday',
    title: `🎂 أعياد ميلاد قريبة (${bdaySoon.length})`,
    body: `تذكير بأعياد ميلاد أعضاء الفريق اليوم وغداً:\n\n${lines.join('\n')}\n\nاضغط بالأسفل لفتح صفحة أعياد الميلاد وإرسال تهنئة واتساب مباشرة 💙`,
    action_type: 'birthdays',
    action_tab: 'birthdays',
    action_label: '🎂 فتح أعياد الميلاد والتهنئة',
    time: td
  };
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
    'الحضور', 'تأخير بعذر', 'تأخير بدون عذر (خصم)', 'بعذر غياب', 'الغياب', 'الساعات', 'النقاط', 'النسبة %'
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
        let txt = cell.status === 'late'
          ? (cell.late_excused ? ST.late_excused : ST.late_penalty)
          : (ST[cell.status] || cell.status);
        if (cell.scanned_at) txt += ` (دخول ${fmtTime(cell.scanned_at)})`;
        if (cell.checked_out_at) txt += ` (انصراف ${fmtTime(cell.checked_out_at)})`;
        if (cell.reason) txt += ` [${cell.reason}]`;
        return txt;
      }),
      m.present,
      Number(m.late_excused || 0),
      Number(m.late_unexcused ?? m.late ?? 0),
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

const RSVP_AR = { going: 'هيحضر في الميعاد', late: 'هيحضر متأخر', absent: 'مش هيحضر', none: 'لم يسجل موقفه' };

export const exportRsvpExcel = async (data, say) => {
  if (!data || !data.day) return;
  const d = data.day;
  const s = data.summary || {};
  const members = data.members || [];
  const cutoffTxt = formatCutoffLabel(d.rsvp_cutoff_hours);
  const cols = ['الاسم', 'الرقم القومي', 'اللجنة', 'الكلية', 'الفرقة', 'الواتساب', 'حالة الحساب', 'موقف الحضور', 'السبب / العذر', `قبل الموعد (${cutoffTxt})؟`, 'وقت التسجيل'];
  const aoa = [
    ['كشف مواقف حضور الفاعلية القادمة (RSVP)', d.event_name],
    ['التاريخ والمكان', `${d.day}${d.place ? ' • ' + d.place : ''}`],
    ['موعد غلق التسجيل', cutoffTxt],
    ['ملخص المواقف', `الإجمالي ${s.total || 0} | هيحضر ${s.going || 0} | متأخر ${s.late || 0} | غياب ${s.absent || 0} | لم يسجل ${s.no_response || 0}`],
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
      RSVP_AR[m.rsvp_status] || m.rsvp_status,
      m.rsvp_reason || '',
      m.rsvp_status === 'none' ? '—' : (m.submitted_before_24h ? 'في الموعد ✅' : 'متأخر'),
      m.rsvp_at ? fmt(m.rsvp_at) : ''
    ])
  ];
  await exportXlsx(`مواقف-${d.event_name}-${d.day}.xlsx`, 'مواقف الحضور', aoa);
  say && say(`تم تصدير كشف مواقف "${d.event_name}" بنجاح ✅`);
};

export const exportRosterExcel = async (rows = [], say) => {
  const cols = ['الاسم', 'الرقم القومي', 'اللجنة', 'الكلية', 'الفرقة', 'رقم الواتساب', 'حالة الحساب', 'آخر تحديث'];
  const aoa = [
    ['قاعدة بيانات فريق المتطوعين (Roster)', `الإجمالي: ${rows.length}`],
    ['تاريخ التصدير', fmt(new Date().toISOString())],
    [],
    cols,
    ...rows.map(r => [
      r.name || '',
      r.national_id || '',
      r.committee || 'بدون لجنة',
      r.faculty || '',
      r.year || '',
      r.whatsapp || '',
      r.account_status ? (ACC_ST[r.account_status] || r.account_status) : '—',
      r.updated_at ? fmt(r.updated_at) : ''
    ])
  ];
  await exportXlsx(`قاعدة-بيانات-المتطوعين-${today()}.xlsx`, 'قاعدة البيانات', aoa);
  say && say('تم تصدير قاعدة البيانات بأحدث التحديثات على هيئة Excel ✅');
};

export const exportBirthdaysExcel = async (rows = [], say) => {
  const cols = ['الاسم', 'اللجنة', 'تاريخ الميلاد', 'السن القادم', 'المتبقي', 'الكلية', 'الفرقة', 'الواتساب'];
  const aoa = [
    ['كشف أعياد ميلاد الأعضاء', `الإجمالي: ${rows.length}`],
    ['تاريخ التصدير', today()],
    [],
    cols,
    ...rows.map(r => [
      r.name,
      r.committee,
      `${r.birth_day} ${AR_MONTH_NAMES[(r.birth_month || 1) - 1] || ''} (${r.birth_year})`,
      r.age_turning,
      r.days_until === 0 ? 'اليوم 🎂' : r.days_until === 1 ? 'غداً 🎁' : `بعد ${r.days_until} يوم`,
      r.faculty || '',
      r.year || '',
      r.whatsapp || ''
    ])
  ];
  await exportXlsx(`أعياد-ميلاد-الفريق-${today()}.xlsx`, 'أعياد الميلاد', aoa);
  say && say('تم تصدير جدول أعياد الميلاد ✅');
};

const CMP_KIND_AR = { complaint: 'شكوى', suggestion: 'اقتراح' };
const CMP_ST_AR = { new: 'جديدة', reviewed: 'تمت المراجعة', resolved: 'تم الحل' };

export const exportComplaintsExcel = async (rows = [], say) => {
  const cols = ['التاريخ', 'النوع', 'اللجنة', 'سرّي للـ HB فقط؟', 'العنوان', 'التفاصيل', 'الحالة', 'ملاحظة الإدارة', 'تمت المراجعة بواسطة', 'تاريخ المراجعة'];
  const aoa = [
    ['كشف الاقتراحات والشكاوي (مجهولة الهوية)', `الإجمالي: ${rows.length}`],
    ['تاريخ التصدير', fmt(new Date().toISOString())],
    [],
    cols,
    ...rows.map(c => [
      fmt(c.created_at),
      CMP_KIND_AR[c.kind] || c.kind,
      c.committee || '',
      c.hb_only ? 'نعم' : 'لا',
      c.title || '',
      c.body || '',
      CMP_ST_AR[c.status] || c.status,
      c.admin_note || '',
      c.reviewed_by_name || '',
      c.reviewed_at ? fmt(c.reviewed_at) : ''
    ])
  ];
  await exportXlsx(`الاقتراحات-والشكاوي-${today()}.xlsx`, 'الشكاوي والاقتراحات', aoa);
  say && say('تم تصدير كشف الاقتراحات والشكاوي ✅');
};

export const exportAuditExcel = async (logs = [], say) => {
  const cols = ['التاريخ والوقت', 'المسؤول المنفذ', 'الدور', 'لجنة المسؤول', 'الإجراء', 'الهدف / المستفيد', 'لجنة الهدف', 'التفاصيل الدقيقة'];
  const aoa = [
    ['السجل الرقابي للإدارة (Audit Log)', `عدد السجلات: ${logs.length}`],
    ['تاريخ التصدير', today()],
    [],
    cols,
    ...logs.map(l => [
      fmt(l.created_at),
      l.actor_name || 'النظام',
      l.actor_role || '—',
      l.actor_committee || '—',
      l.action,
      l.target_name || '—',
      l.target_committee || '—',
      l.details || ''
    ])
  ];
  await exportXlsx(`السجل-الرقابي-${today()}.xlsx`, 'السجل الرقابي', aoa);
  say && say('تم تصدير السجل الرقابي بنجاح ✅');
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

export const urlBase64ToUint8Array = base64String => {
  const padding = '='.repeat((4 - (base64String.length % 4)) % 4);
  const base64 = (base64String + padding).replace(/-/g, '+').replace(/_/g, '/');
  const rawData = window.atob(base64);
  const outputArray = new Uint8Array(rawData.length);
  for (let i = 0; i < rawData.length; ++i) outputArray[i] = rawData.charCodeAt(i);
  return outputArray;
};

export const isArabicFullName = name => {
  const clean = String(name || '').replace(/\s+/g, ' ').trim();
  if (!clean) return false;
  if (/[A-Za-z0-9\u0660-\u0669\u06F0-\u06F9]/.test(clean)) return false;
  if (!/^[\u0621-\u064A\u0671-\u06D3\u0640\s]+$/.test(clean)) return false;
  return clean.split(' ').filter(Boolean).length >= 2;
};

export const OFFICIAL_FACULTIES = [
  'الاداب',
  'السياحة و الفنادق',
  'الاعمال',
  'التربية',
  'الحقوق',
  'العلوم',
  'زراعة الشاطبي',
  'زراعة سابا باشا',
  'طب بيطري',
  'طب الاسنان',
  'طب بشري',
  'تمريض',
  'اقتصاد و علوم سياسية',
  'حاسبات و علوم البيانات',
  'تربية نوعية',
  'تربية للطفولة المبكرة',
  'فنون جميلة',
  'علوم الرياضة بنين',
  'علوم الرياضة بنات',
  'الهندسة',
  'الصيدلة'
];

export const PREP_FACULTIES = ['الهندسة', 'فنون جميلة'];
export const PREP_YEAR = 'إعدادي';
export const BASE_YEARS = ['الفرقة الأولى', 'الفرقة الثانية', 'الفرقة الثالثة', 'الفرقة الرابعة'];
export const YEAR_ORDER = [PREP_YEAR, ...BASE_YEARS, 'غير محددة'];

export const getYearOptions = faculty =>
  PREP_FACULTIES.includes(faculty) ? [PREP_YEAR, ...BASE_YEARS] : BASE_YEARS;

const normArText = s =>
  String(s || '')
    .toLowerCase()
    .replace(/[\u064B-\u065F\u0670\u0640]/g, '')
    .replace(/[أإآٱ]/g, 'ا')
    .replace(/ى/g, 'ي')
    .replace(/ة/g, 'ه')
    .replace(/[٠-٩]/g, d => '0123456789'['٠١٢٣٤٥٦٧٨٩'.indexOf(d)])
    .replace(/[^\p{L}\p{N}\s]/gu, ' ')
    .replace(/\s+/g, ' ')
    .trim();

export const normalizeFaculty = (raw, nid = '') => {
  const rawClean = String(raw || '').trim();
  if (OFFICIAL_FACULTIES.includes(rawClean)) return rawClean;
  const n = normArText(raw);
  if (!n || n === 'لا يوجد' || n === 'لا يوجود' || n === 'غير محدد' || n === 'غير محدده' || n === 'none' || n === 'null') {
    return 'غير محددة';
  }
  if (/تجاره\s*حاليا/.test(n)) return 'الاعمال';
  if (n.includes('حاسبات') || n.includes('علوم بيانات') || n.includes('علوم البيانات') || n.includes('computer science') || /\bcs\b/.test(n)) {
    return 'حاسبات و علوم البيانات';
  }
  if (n.includes('اقتصاد') || n.includes('سياسي') || n.includes('سياسه') || n.includes('political') || n.includes('polic') || n.includes('economic')) {
    return 'اقتصاد و علوم سياسية';
  }
  if (n.includes('علوم رياض') || n.includes('علوم الرياض') || n.includes('علوك الرياض') || n.includes('تربيه رياض') || n.includes('رياضه بنات')) {
    if (n.includes('بنات')) return 'علوم الرياضة بنات';
    if (n.includes('بنين')) return 'علوم الرياضة بنين';
    const d = dig(nid);
    if (d.length === 14) {
      return Number(d[12]) % 2 === 1 ? 'علوم الرياضة بنين' : 'علوم الرياضة بنات';
    }
    return 'علوم الرياضة بنين';
  }
  if (n.includes('طفوله') || n.includes('مبكره') || n.includes('مبكرا')) {
    return 'تربية للطفولة المبكرة';
  }
  if (n.includes('نوعيه')) {
    return 'تربية نوعية';
  }
  if (n.includes('تربيه') || n.includes('education')) {
    return 'التربية';
  }
  if (n.includes('اسنان') || n.includes('dent')) {
    return 'طب الاسنان';
  }
  if (n.includes('بيطر') || n.includes('vet')) {
    return 'طب بيطري';
  }
  if (n === 'طب' || n.includes('طب بشري') || n.includes('الطب البشري') || n.includes('كليه الطب') || n.includes('medicin')) {
    return 'طب بشري';
  }
  if (n.includes('صيدل') || n.includes('pharm')) {
    return 'الصيدلة';
  }
  if (n.includes('تمريض') || n.includes('nurs')) {
    return 'تمريض';
  }
  if (n.includes('سياحه') || n.includes('فنادق') || n.includes('tourism') || n.includes('hotel')) {
    return 'السياحة و الفنادق';
  }
  if (n.includes('اعمال') || n.includes('تجار') || n.includes('نظم ومعلومات') || n.includes('business') || n.includes('commerc')) {
    return 'الاعمال';
  }
  if (n.includes('سابا باشا') || n.includes('سبا باشا')) {
    return 'زراعة سابا باشا';
  }
  if (n.includes('زراع') || n.includes('agricult')) {
    return 'زراعة الشاطبي';
  }
  if (n.includes('هندس') || n.includes('engineer')) {
    return 'الهندسة';
  }
  if (n.includes('حقوق') || n.includes('law')) {
    return 'الحقوق';
  }
  if (n.includes('فنون') || n.includes('fine art')) {
    return 'فنون جميلة';
  }
  if (n.includes('اداب') || n.includes('جيوماتكس') || n.includes('لغات شرقيه') || n.includes('اعلام') || n.includes('arts')) {
    return 'الاداب';
  }
  if (n.includes('علوم') || n.includes('science')) {
    return 'العلوم';
  }
  return 'غير محددة';
};

export const normalizeYear = (raw, faculty = '', nid = '') => {
  const fac = normalizeFaculty(faculty, nid);
  const n = normArText(raw);
  if (!n || n === 'لا يوجد' || n === 'لا يوجود' || n === 'غير محدد' || n === 'غير محدده' || n === 'اعلام' || n === 'none' || n === 'null') {
    return 'غير محددة';
  }
  if (n.includes('اعدادي') || n.includes('اعداديه') || n.includes('prep')) {
    return PREP_FACULTIES.includes(fac) ? PREP_YEAR : 'غير محددة';
  }
  if (n.includes('خامس') || n === '5' || n.includes('fifth') || n.includes('بكالوريوس') || n.includes('بكالريوس') || n.includes('رابع') || n.includes('رابغ') || n === '4' || n.includes('الفرقه 4') || n.includes('fourth')) {
    return 'الفرقة الرابعة';
  }
  if (/^(الفرقه\s*)?(ثاني|تاني|التاني|الثاني)/.test(n)) {
    return 'الفرقة الثانية';
  }
  if (n.includes('ثالث') || n.includes('تالت') || n === '3' || n.includes('الفرقه 3') || n.includes('third')) {
    return 'الفرقة الثالثة';
  }
  if (n.includes('ثاني') || n.includes('تاني') || n.includes('ثاتي') || n === '2' || n.includes('الفرقه 2') || n.includes('second')) {
    return 'الفرقة الثانية';
  }
  if (n.includes('اول') || n === '1' || n.includes('الفرقه 1') || n.includes('first')) {
    return 'الفرقة الأولى';
  }
  return 'غير محددة';
};

export const exportStatsBreakdownExcel = async (title, colName, summaryRows, members, groupFn, say) => {
  const aoa = [
    [title, `الإجمالي: ${members.length} عضو`],
    ['تاريخ التصدير', fmt(new Date().toISOString())],
    [],
    [colName, 'العدد', 'النسبة %'],
    ...summaryRows.map(r => [r.label, r.count, `${r.pct}%`]),
    [],
    ['الاسم', 'اللجنة', colName, 'البيان الأصلي (إن وجد)', 'الكلية (الموحّدة)', 'الفرقة (الموحّدة)', 'السن', 'الواتساب', 'الرقم القومي'],
    ...members.map(m => [
      m.name || '',
      m.committee || '',
      groupFn(m),
      colName === 'الكلية' ? (m.faculty || '') : colName === 'الفرقة الدراسية' ? (m.year || '') : (m.birth_date || ''),
      m.normFaculty,
      m.normYear,
      m.age !== null && m.age !== undefined ? m.age : '—',
      m.whatsapp || '',
      m.national_id || ''
    ])
  ];
  await exportXlsx(`${title}-${today()}.xlsx`, title, aoa);
  say && say(`تم تصدير كشف "${title}" على هيئة Excel ✅`);
};

export const exportStatsSubsetExcel = async (label, members, say) => {
  const aoa = [
    [`كشف أعضاء: ${label}`, `العدد: ${members.length}`],
    ['تاريخ التصدير', fmt(new Date().toISOString())],
    [],
    ['الاسم', 'اللجنة', 'الكلية الموحّدة', 'الكلية المسجلة', 'الفرقة الموحّدة', 'الفرقة المسجلة', 'السن', 'تاريخ الميلاد', 'الواتساب', 'الرقم القومي'],
    ...members.map(m => [
      m.name || '',
      m.committee || '',
      m.normFaculty,
      m.faculty || '',
      m.normYear,
      m.year || '',
      m.age !== null && m.age !== undefined ? m.age : '—',
      m.birth_date || '',
      m.whatsapp || '',
      m.national_id || ''
    ])
  ];
  await exportXlsx(`كشف-${label}-${today()}.xlsx`, label, aoa);
  say && say(`تم تصدير كشف "${label}" بنجاح ✅`);
};

export const exportFullDemographicsExcel = async (members, facRows, yearRows, ageRows, say) => {
  const aoa = [
    ['التقرير الإحصائي الشامل لفريق المتطوعين', `إجمالي الأعضاء: ${members.length}`],
    ['تاريخ التصدير', fmt(new Date().toISOString())],
    [],
    ['القسم / التصنيف', 'البند', 'العدد', 'النسبة %'],
    ...facRows.map(r => ['الكليات', r.label, r.count, `${r.pct}%`]),
    ...yearRows.map(r => ['الفرق الدراسية', r.label, r.count, `${r.pct}%`]),
    ...ageRows.map(r => ['الأعمار', r.label, r.count, `${r.pct}%`]),
    [],
    ['الاسم', 'اللجنة', 'الكلية الموحّدة', 'الكلية المسجلة', 'الفرقة الموحّدة', 'الفرقة المسجلة', 'السن', 'تاريخ الميلاد', 'الواتساب', 'الرقم القومي'],
    ...members.map(m => [
      m.name || '',
      m.committee || '',
      m.normFaculty,
      m.faculty || '',
      m.normYear,
      m.year || '',
      m.age !== null && m.age !== undefined ? m.age : '—',
      m.birth_date || '',
      m.whatsapp || '',
      m.national_id || ''
    ])
  ];
  await exportXlsx(`التقرير-الإحصائي-الشامل-${today()}.xlsx`, 'الإحصائيات الشاملة', aoa);
  say && say('تم تصدير التقرير الإحصائي الشامل على هيئة Excel ✅');
};

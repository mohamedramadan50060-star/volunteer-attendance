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
export const ST = { present: 'حضر', late: 'متأخر', excused: 'غياب بعذر', absent: 'غائب', open: 'اليوم' };
export const ACC_ST = { approved: 'مفعل', pending: 'معلق', rejected: 'مرفوض', unregistered: 'غير مسجل بالتطبيق' };

export const fmt = t =>
  t ? new Date(t).toLocaleString('ar-EG', { dateStyle: 'medium', timeStyle: 'short', timeZone: 'Africa/Cairo' }) : '';

export const fmtTime = t =>
  t ? new Date(t).toLocaleTimeString('ar-EG', { timeStyle: 'short', timeZone: 'Africa/Cairo' }) : '';

export const today = () => new Date().toLocaleDateString('en-CA', { timeZone: 'Africa/Cairo' });

export const monthStart = () => {
  const t = today();
  return t.slice(0, 8) + '01';
};

export const daysAgo = n => {
  const d = new Date();
  d.setDate(d.getDate() - n);
  return d.toLocaleDateString('en-CA', { timeZone: 'Africa/Cairo' });
};

export const dig = s => (s || '').replace(/[٠-٩]/g, d => '٠١٢٣٤٥٦٧٨٩'.indexOf(d)).replace(/\D/g, '');

export const waLink = phone => {
  const d = dig(phone);
  if (!d) return null;
  if (d.startsWith('01') && d.length === 11) return 'https://wa.me/2' + d;
  if (d.startsWith('1') && d.length === 10) return 'https://wa.me/20' + d;
  if (d.startsWith('00')) return 'https://wa.me/' + d.slice(2);
  return 'https://wa.me/' + d;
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

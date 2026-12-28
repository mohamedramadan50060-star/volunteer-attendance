import { useEffect, useState, useCallback } from 'react';
import { sb } from '../lib/supabase';
import { COMMS, exportComplaintsExcel, fmt, triggerPush } from './utils';
import { Icon } from './Icons';
import { Tag } from './ui';

const ST_LABEL = { new: 'جديدة', reviewed: 'تمت المراجعة', resolved: 'تم الحل' };
const ST_CLS = { new: 'late', reviewed: 'comm', resolved: 'present' };

export function Complaints({ say, me, ask, liveTick }) {
  const hb = me.role === 'high_board';
  const staff = me.role === 'head' || hb;
  const [kind, setKind] = useState('complaint');
  const [title, setTitle] = useState('');
  const [body, setBody] = useState('');
  const [hbOnly, setHbOnly] = useState(false);
  const [busy, setBusy] = useState(false);

  const [myItems, setMyItems] = useState([]);
  const [staffItems, setStaffItems] = useState([]);
  const [fltStatus, setFltStatus] = useState('all');
  const [fltKind, setFltKind] = useState('all');
  const [fltComm, setFltComm] = useState('all');
  const [q, setQ] = useState('');

  const loadMine = useCallback(async () => {
    try {
      const ids = JSON.parse(localStorage.getItem('va_my_complaints') || '[]');
      if (!Array.isArray(ids) || ids.length === 0) return setMyItems([]);
      const { data } = await sb.rpc('check_my_complaints', { p_ids: ids });
      if (Array.isArray(data)) setMyItems(data);
    } catch {}
  }, []);

  const loadStaff = useCallback(async () => {
    if (!staff) return;
    const { data, error } = await sb.rpc('list_complaints');
    if (error) return say(error.message);
    if (Array.isArray(data)) setStaffItems(data);
  }, [staff, say]);

  const loadAll = useCallback(() => {
    loadMine();
    if (staff) loadStaff();
  }, [loadMine, loadStaff, staff]);

  useEffect(() => { loadAll(); }, [loadAll, liveTick]);

  const submit = async e => {
    e.preventDefault();
    if (busy) return;
    if (title.trim().length < 3) return say('اكتب عنواناً واضحاً (3 أحرف على الأقل)');
    if (body.trim().length < 5) return say('اكتب تفاصيل الاقتراح أو الشكوى (5 أحرف على الأقل)');

    setBusy(true);
    try {
      const { data: newId, error } = await sb.rpc('submit_complaint', {
        p_kind: kind,
        p_title: title.trim(),
        p_body: body.trim(),
        p_hb_only: hbOnly
      });
      if (error) return say(error.message);
      if (newId) {
        try {
          const prev = JSON.parse(localStorage.getItem('va_my_complaints') || '[]');
          const next = [newId, ...(Array.isArray(prev) ? prev : [])].slice(0, 30);
          localStorage.setItem('va_my_complaints', JSON.stringify(next));
        } catch {}
      }
      triggerPush(sb, 'new_complaint');
      setTitle('');
      setBody('');
      setHbOnly(false);
      say('تم إرسال رسالتك بسرية تامة بدون إظهار هويتك ✅');
      loadAll();
    } finally {
      setBusy(false);
    }
  };

  const setStatus = (c, nextStatus) => {
    const label = nextStatus === 'reviewed' ? 'تمت المراجعة' : 'تم الحل';
    ask({
      type: 'prompt',
      title: `${label} — ${c.title}`,
      body: 'يمكنك كتابة ملاحظة أو توضيح للإجراء المتخذ (تظهر بسرية لصاحب الطلب في متابعته):',
      defaultValue: c.admin_note || '',
      placeholder: 'ملاحظة الإدارة (اختياري)…',
      optional: true,
      confirmText: `تأكيد (${label})`,
      onConfirm: async note => {
        const { error } = await sb.rpc('update_complaint_status', {
          p_id: c.id,
          p_status: nextStatus,
          p_admin_note: note
        });
        if (error) return say(error.message);
        say(`تم تحديث الحالة إلى "${label}" ✅`);
        loadAll();
      }
    });
  };

  const removeComplaint = c => {
    ask({
      type: 'confirm',
      danger: true,
      title: `مسح "${c.title}"؟`,
      body: 'سيتم حذف هذه الشكوى/الاقتراح نهائياً من السجل.',
      confirmText: 'مسح نهائي',
      onConfirm: async () => {
        const { error } = await sb.rpc('delete_complaint', { p_id: c.id });
        if (error) return say(error.message);
        say('تم المسح بنجاح');
        loadAll();
      }
    });
  };

  const visibleStaff = staffItems.filter(c => {
    if (fltStatus !== 'all' && c.status !== fltStatus) return false;
    if (fltKind !== 'all' && c.kind !== fltKind) return false;
    if (hb && fltComm !== 'all' && c.committee !== fltComm) return false;
    if (q && !(c.title || '').includes(q) && !(c.body || '').includes(q) && !(c.committee || '').includes(q)) return false;
    return true;
  });

  const newCnt = staffItems.filter(c => c.status === 'new').length;
  const revCnt = staffItems.filter(c => c.status === 'reviewed').length;
  const resCnt = staffItems.filter(c => c.status === 'resolved').length;

  return (
    <div className="anim-up">
      <div className="card hero-dash">
        <div className="row" style={{ padding: 0, borderBottom: 0 }}>
          <div>
            <h3 style={{ margin: 0 }} className="gap">
              <Icon name="chat" /> صندوق الاقتراحات والشكاوي
            </h3>
            <small>
              🔒 سرّي ومجهول الهوية 100% — لا يتم تسجيل اسمك أو حسابك في قاعدة البيانات
            </small>
          </div>
          {staff && (
            <button
              type="button"
              className="btn sm green"
              onClick={() => exportComplaintsExcel(visibleStaff, say)}
            >
              <Icon name="excel" size={14} /> Excel
            </button>
          )}
        </div>
      </div>

      {!hb && (
        <form className="card" onSubmit={submit}>
          <b className="gap" style={{ color: 'var(--navy)' }}>✍️ إرسال اقتراح أو شكوى جديدة</b>
          <div className="gap" style={{ margin: '10px 0' }}>
            <button
              type="button"
              className={'btn sm ' + (kind === 'complaint' ? 'red' : 'ghost')}
              onClick={() => setKind('complaint')}
            >
              📩 شكوى
            </button>
            <button
              type="button"
              className={'btn sm ' + (kind === 'suggestion' ? '' : 'ghost')}
              onClick={() => setKind('suggestion')}
            >
              💡 اقتراح تطوير
            </button>
          </div>

          <label>العنوان</label>
          <input
            value={title}
            onChange={e => setTitle(e.target.value)}
            placeholder={kind === 'complaint' ? 'مثال: مشكلة في توزيع المهام باللجنة' : 'مثال: فكرة لتحسين الفاعلية القادمة'}
          />

          <label>التفاصيل (تصل بدون اسمك أو بياناتك)</label>
          <textarea
            rows={4}
            value={body}
            onChange={e => setBody(e.target.value)}
            placeholder="اكتب اقتراحك أو شكوتك بحرية ووضوح…"
          />

          {me.role === 'member' && (
            <label className="check-row">
              <input type="checkbox" checked={hbOnly} onChange={e => setHbOnly(e.target.checked)} />
              <span>🔒 إرسال سرّي للـ High Board فقط (لا يظهر لهيد اللجنة)</span>
            </label>
          )}

          <small className="muted" style={{ display: 'block', marginBottom: 10 }}>
            {hbOnly
              ? 'ستصل للـ High Board فقط تحت مسمى: لجنة ' + (me.committee || 'عام') + ' (مجهول الهوية).'
              : `ستصل تلقائياً إلى هيد لجنة ${me.committee || 'الفريق'} وإلى الـ High Board بدون إظهار هويتك.`}
          </small>

          <button type="submit" disabled={busy} className="btn big">
            {busy ? 'جاري الإرسال…' : 'إرسال بسرية تامة 🔒'}
          </button>
        </form>
      )}

      {!hb && myItems.length > 0 && (
        <div className="card">
          <b>📌 متابعة رسائلي المرسلة من هذا الجهاز ({myItems.length})</b>
          {myItems.map(c => (
            <div className="cal-event-item" key={c.id}>
              <div className="row" style={{ paddingTop: 0, borderBottom: 0 }}>
                <div>
                  <div className="gap">
                    <span className="tag">{c.kind === 'suggestion' ? '💡 اقتراح' : '📩 شكوى'}</span>
                    <b>{c.title}</b>
                  </div>
                  <small>{fmt(c.created_at)}</small>
                </div>
                <Tag s={ST_CLS[c.status] || 'late'} text={ST_LABEL[c.status] || c.status} />
              </div>
              <p style={{ margin: '6px 0 0', fontSize: '.88rem', color: '#243b57', whiteSpace: 'pre-line' }}>{c.body}</p>
              {c.admin_note && (
                <div className="card" style={{ margin: '8px 0 0', background: '#edf4ff', padding: 9 }}>
                  <small style={{ color: 'var(--navy)', fontWeight: 700 }}>💬 رد الإدارة: {c.admin_note}</small>
                </div>
              )}
            </div>
          ))}
        </div>
      )}

      {staff && (
        <>
          <div className="stats">
            <div><b>{staffItems.length}</b>إجمالي الوارد</div>
            <div><b>{newCnt}</b>جديدة</div>
            <div><b>{revCnt}</b>تمت المراجعة</div>
            <div><b>{resCnt}</b>تم الحل</div>
          </div>

          <div className="card">
            <div className="row" style={{ paddingTop: 0 }}>
              <b>📥 الشكاوي والاقتراحات الواردة ({visibleStaff.length})</b>
              <span className="tag comm">{hb ? 'كل اللجان' : `لجنة ${me.committee || '—'} فقط`}</span>
            </div>

            <div className="gap" style={{ marginTop: 8 }}>
              <input
                placeholder="ابحث في العنوان أو التفاصيل…"
                value={q}
                onChange={e => setQ(e.target.value)}
                style={{ flex: 2, minWidth: 160, margin: 0 }}
              />
              <select value={fltStatus} onChange={e => setFltStatus(e.target.value)} style={{ flex: 1, minWidth: 110, margin: 0 }}>
                <option value="all">كل الحالات</option>
                <option value="new">جديدة ({newCnt})</option>
                <option value="reviewed">تمت المراجعة ({revCnt})</option>
                <option value="resolved">تم الحل ({resCnt})</option>
              </select>
              <select value={fltKind} onChange={e => setFltKind(e.target.value)} style={{ flex: 1, minWidth: 110, margin: 0 }}>
                <option value="all">شكاوي واقتراحات</option>
                <option value="complaint">شكاوي فقط</option>
                <option value="suggestion">اقتراحات فقط</option>
              </select>
              {hb && (
                <select value={fltComm} onChange={e => setFltComm(e.target.value)} style={{ flex: 1, minWidth: 110, margin: 0 }}>
                  <option value="all">كل اللجان</option>
                  {COMMS.map(cm => <option key={cm} value={cm}>{cm}</option>)}
                </select>
              )}
            </div>

            {visibleStaff.length === 0 && (
              <p className="muted" style={{ textAlign: 'center', marginTop: 14 }}>لا توجد شكاوي أو اقتراحات مطابقة.</p>
            )}

            {visibleStaff.map(c => (
              <div className="broadcast-card" key={c.id} style={{ marginTop: 10 }}>
                <div className="row" style={{ paddingTop: 0, borderBottom: 0 }}>
                  <div>
                    <div className="gap">
                      <span className="tag comm">لجنة {c.committee}</span>
                      <span className="tag">{c.kind === 'suggestion' ? '💡 اقتراح' : '📩 شكوى'}</span>
                      {c.hb_only && <span className="tag absent">🔒 High Board فقط</span>}
                    </div>
                    <b style={{ display: 'block', marginTop: 5, fontSize: '.98rem' }}>{c.title}</b>
                    <small>مرسل مجهول الهوية • {fmt(c.created_at)}</small>
                  </div>
                  <Tag s={ST_CLS[c.status] || 'late'} text={ST_LABEL[c.status] || c.status} />
                </div>

                <p style={{ margin: '8px 0', whiteSpace: 'pre-line', lineHeight: 1.65, color: '#142b47', fontSize: '.9rem' }}>
                  {c.body}
                </p>

                {c.admin_note && (
                  <small style={{ display: 'block', marginBottom: 8, color: 'var(--blue)', fontWeight: 700 }}>
                    💬 ملاحظة الإدارة ({c.reviewed_by_name || 'الإدارة'}): {c.admin_note}
                  </small>
                )}

                <div className="gap">
                  {c.status !== 'reviewed' && (
                    <button type="button" className="btn sm ghost" onClick={() => setStatus(c, 'reviewed')}>
                      👀 تم مراجعة الشكوى
                    </button>
                  )}
                  {c.status !== 'resolved' && (
                    <button type="button" className="btn sm green" onClick={() => setStatus(c, 'resolved')}>
                      ✅ تم حل الشكوى
                    </button>
                  )}
                  <button type="button" className="btn sm red" onClick={() => removeComplaint(c)}>
                    🗑️ مسح الشكوى
                  </button>
                </div>
              </div>
            ))}
          </div>
        </>
      )}
    </div>
  );
}

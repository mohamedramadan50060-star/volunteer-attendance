import { useEffect, useState, useCallback, useRef } from 'react';
import { QRCodeSVG } from 'qrcode.react';
import { sb } from '../lib/supabase';
import { EVENT_TARGETS, GRACE_OPTIONS, RSVP_CUTOFF_PRESETS, TARGET_LABELS, eventInviteText, exportEventReportExcel, fmt, fmtClock, formatCutoffLabel, today, triggerPush } from './utils';
import { Icon } from './Icons';
import { Portal } from './ui';
import { EventAttendeesModal } from './EventAttendeesModal';
import { RsvpListModal } from './RsvpListModal';

function QR({ day, kind, title, onClose, say }) {
  const [t, setT] = useState('');
  const [n, setN] = useState(20);
  const refs = useRef({ onClose, say });
  refs.current = { onClose, say };

  useEffect(() => {
    let alive = true;
    const g = async () => {
      const { data, error } = await sb.rpc('new_qr', { p_day: day, p_kind: kind });
      if (!alive) return;
      if (error) { refs.current.say(error.message); refs.current.onClose(); return; }
      setT(data || '');
      setN(20);
    };
    g();
    const a = setInterval(g, 20000);
    const b = setInterval(() => setN(x => (x > 0 ? x - 1 : 0)), 1000);
    return () => { alive = false; clearInterval(a); clearInterval(b); };
  }, [day, kind]);

  return (
    <Portal>
      <div className="modal">
        <span className={'tag ' + (kind === 'out' ? 'excused' : 'present')}>
          {kind === 'out' ? 'كود تسجيل الانصراف' : 'كود تسجيل الحضور'}
        </span>
        <h3 style={{ margin: '4px 0' }}>{title}</h3>
        <div className="qr-card qr-safe">
          {t && (
            <QRCodeSVG
              value={t}
              size={250}
              bgColor="#ffffff"
              fgColor="#000000"
              includeMargin
              level="M"
            />
          )}
        </div>
        <p>يتجدد الكود تلقائياً خلال <b>{n}</b> ثانية</p>
        <button className="btn ghost" onClick={onClose}>إغلاق</button>
      </div>
    </Portal>
  );
}

const emptyForm = (hb, comm) => ({
  name: '',
  place: '',
  start: today(),
  end: today(),
  startTime: '',
  endTime: '',
  grace: 15,
  target: hb ? 'ALL' : (comm || 'ALL'),
  rsvpCutoff: '24',
  rsvpCutoffCustom: '',
  checkout: false,
  cert: false
});

export function Events({ say, me, ask, liveTick }) {
  const hb = me.role === 'high_board';
  const [f, setF] = useState(() => emptyForm(hb, me.committee));
  const [editingId, setEditingId] = useState(null);
  const [ev, setEv] = useState([]);
  const [qr, setQr] = useState(null);
  const [viewEv, setViewEv] = useState(null);
  const [rsvpEv, setRsvpEv] = useState(null);
  const [pushing, setPushing] = useState('');
  const [busy, setBusy] = useState(false);

  const set = k => e => setF({ ...f, [k]: e.target.value });

  const load = useCallback(() => {
    sb.from('events')
      .select('*,event_days(id,day,certificate_enabled),event_dispatches(kind,mode,recipient_count,sent_at)')
      .order('start_date', { ascending: false })
      .then(({ data }) => {
        const list = data || [];
        setEv(hb ? list : list.filter(x => x.target_scope === 'ALL' || x.target_scope === 'BOARD' || x.target_scope === me.committee));
      });
  }, [hb, me.committee]);

  useEffect(() => { load(); }, [load, liveTick]);

  const resolveCutoffHours = () => {
    const raw = f.rsvpCutoff === 'custom' ? f.rsvpCutoffCustom : f.rsvpCutoff;
    const n = Number(raw);
    if (raw === '' || Number.isNaN(n) || !Number.isInteger(n) || n < 0 || n > 168) return null;
    return n;
  };

  const submit = async e => {
    e.preventDefault();
    if (busy) return;
    if (!f.name.trim()) return say('اكتب اسم الفاعلية');
    if (f.end < f.start) return say('تاريخ النهاية لازم يكون بعد أو يساوي البداية');
    const cutoffHrs = resolveCutoffHours();
    if (cutoffHrs === null) return say('أدخل عدد ساعات صحيح لغلق التسجيل (من 0 إلى 168 ساعة)');
    setBusy(true);

    try {
      if (editingId) {
        const { error } = await sb.rpc('update_event', {
          p_id: editingId,
          p_name: f.name.trim(),
          p_place: f.place.trim(),
          p_start: f.start,
          p_end: f.end,
          p_start_time: f.startTime || null,
          p_end_time: f.endTime || null,
          p_grace: Number(f.grace),
          p_target: hb ? f.target : (me.committee || 'ALL'),
          p_checkout: f.checkout,
          p_cert: hb ? f.cert : false,
          p_rsvp_cutoff: cutoffHrs
        });
        if (error) return say(error.message);
        say('تم تعديل الفاعلية بنجاح ✅');
        setEditingId(null);
        setF(emptyForm(hb, me.committee));
        load();
        return;
      }

      const { data: newId, error } = await sb.rpc('create_event', {
        p_name: f.name.trim(),
        p_place: f.place.trim(),
        p_start: f.start,
        p_end: f.end,
        p_start_time: f.startTime || null,
        p_end_time: f.endTime || null,
        p_grace: Number(f.grace),
        p_target: hb ? f.target : (me.committee || 'ALL'),
        p_checkout: f.checkout,
        p_cert: hb ? f.cert : false,
        p_rsvp_cutoff: cutoffHrs
      });
      if (error) return say(error.message);
      say('تم إنشاء الفاعلية وإرسال التذكير للأعضاء ✅');
      if (newId) triggerPush(sb, 'event_created_push', newId);
      setF(emptyForm(hb, me.committee));
      load();
    } finally {
      setBusy(false);
    }
  };

  const startEdit = e => {
    const ch = Number(e.rsvp_cutoff_hours ?? 24);
    const presetHit = ['0', '6', '12', '24', '48'].includes(String(ch));
    setEditingId(e.id);
    setF({
      name: e.name || '',
      place: e.place || '',
      start: e.start_date,
      end: e.end_date,
      startTime: e.start_time ? String(e.start_time).slice(0, 5) : '',
      endTime: e.end_time ? String(e.end_time).slice(0, 5) : '',
      grace: e.grace_minutes ?? 15,
      target: e.target_scope || 'ALL',
      rsvpCutoff: presetHit ? String(ch) : 'custom',
      rsvpCutoffCustom: presetHit ? '' : String(ch),
      checkout: !!e.track_checkout,
      cert: !!e.certificate_enabled
    });
    window.scrollTo({ top: 0, behavior: 'smooth' });
  };

  const toggleDayCert = async d => {
    const next = !d.certificate_enabled;
    const { error } = await sb.rpc('toggle_day_certificate', { p_day: d.id, p_enabled: next });
    if (error) return say(error.message);
    say(next ? `تم تفعيل الشهادة ليوم ${d.day} 🎓` : `تم إيقاف الشهادة ليوم ${d.day}`);
    load();
  };

  const sendEventPush = async (evObj, kind, label) => {
    const key = evObj.id + '_' + kind;
    setPushing(key);
    const res = await triggerPush(sb, kind, evObj.id);
    setPushing('');
    if (!res || res.error) return say(res?.error || 'تعذر إرسال الإشعارات');
    load();
    say(`تم إرسال ${label} داخل التطبيق لجميع المستهدفين (+ ${res.sent || 0} إشعار Push) 🔔`);
  };

  const copyInvite = async e => {
    const txt = eventInviteText(e);
    try {
      await navigator.clipboard.writeText(txt);
      say('تم نسخ رسالة الدعوة للواتساب ✅');
    } catch {
      window.open('https://wa.me/?text=' + encodeURIComponent(txt), '_blank', 'noopener,noreferrer');
    }
  };

  const downloadEventSheet = async e => {
    const { data, error } = await sb.rpc('event_report', { p_event: e.id });
    if (error) return say(error.message);
    await exportEventReportExcel(data, say);
  };

  const del = e => {
    ask({
      type: 'confirm',
      danger: true,
      title: `حذف فاعلية "${e.name}"؟`,
      body: 'سيتم حذف الفاعلية وكل أيامها وسجلات الحضور الخاصة بها نهائياً.',
      confirmText: 'حذف نهائي',
      onConfirm: async () => {
        const { error } = await sb.rpc('delete_event', { p_id: e.id });
        if (error) return say(error.message);
        say('تم حذف الفاعلية');
        if (editingId === e.id) {
          setEditingId(null);
          setF(emptyForm(hb, me.committee));
        }
        load();
      }
    });
  };

  return (
    <div className="anim-up">
      {qr && <QR {...qr} say={say} onClose={() => setQr(null)} />}
      {viewEv && <EventAttendeesModal eventId={viewEv} me={me} say={say} onClose={() => setViewEv(null)} />}
      {rsvpEv && <RsvpListModal eventObj={rsvpEv} me={me} say={say} onClose={() => setRsvpEv(null)} />}

      <form className={'card ' + (editingId ? 'warn' : '')} onSubmit={submit}>
        <div className="row" style={{ paddingTop: 0 }}>
          <h3 style={{ margin: 0 }} className="gap">
            <Icon name="events" /> {editingId ? '✏️ تعديل الفاعلية' : 'إنشاء فاعلية جديدة'}
          </h3>
          {editingId && (
            <button
              type="button"
              className="btn sm ghost"
              onClick={() => { setEditingId(null); setF(emptyForm(hb, me.committee)); }}
            >
              إلغاء التعديل
            </button>
          )}
        </div>
        <label style={{ marginTop: 8 }}>اسم الفاعلية</label>
        <input value={f.name} onChange={set('name')} placeholder="مثال: اجتماع لجنة HR الأسبوعي" />
        <label>المكان</label>
        <input value={f.place} onChange={set('place')} placeholder="مثال: قاعة الاتحاد / أونلاين" />
        <div className="grid-2">
          <div>
            <label>تاريخ البداية</label>
            <input type="date" value={f.start} onChange={set('start')} />
          </div>
          <div>
            <label>تاريخ النهاية</label>
            <input type="date" value={f.end} onChange={set('end')} />
          </div>
        </div>
        <div className="grid-2">
          <div>
            <label>وقت بداية الفاعلية</label>
            <input type="time" value={f.startTime} onChange={set('startTime')} />
          </div>
          <div>
            <label>وقت نهاية الفاعلية</label>
            <input type="time" value={f.endTime} onChange={set('endTime')} />
          </div>
        </div>
        <div className="grid-2">
          <div>
            <label>فترة السماح قبل احتساب التأخير</label>
            <select value={f.grace} onChange={set('grace')}>
              {GRACE_OPTIONS.map(([val, lbl]) => <option key={val} value={val}>{lbl}</option>)}
            </select>
          </div>
          <div>
            <label>الفاعلية مخصصة لـ</label>
            {hb ? (
              <select value={f.target} onChange={set('target')}>
                {EVENT_TARGETS.map(([val, label]) => <option key={val} value={val}>{label}</option>)}
              </select>
            ) : (
              <input value={`لجنة ${me.committee || '—'} فقط`} disabled />
            )}
          </div>
        </div>
        <div className={f.rsvpCutoff === 'custom' ? 'grid-2' : ''}>
          <div>
            <label>موعد غلق تسجيل الحضور المسبق (RSVP)</label>
            <select value={f.rsvpCutoff} onChange={set('rsvpCutoff')}>
              {RSVP_CUTOFF_PRESETS.map(([val, lbl]) => <option key={val} value={val}>{lbl}</option>)}
            </select>
          </div>
          {f.rsvpCutoff === 'custom' && (
            <div>
              <label>عدد الساعات قبل البداية (0 = حتى البداية)</label>
              <input
                type="number"
                min={0}
                max={168}
                placeholder="مثال: 18"
                value={f.rsvpCutoffCustom}
                onChange={set('rsvpCutoffCustom')}
              />
            </div>
          )}
        </div>
        {f.startTime && (
          <small className="muted" style={{ display: 'block', marginBottom: 8 }}>
            ⏱️ بعد انتهاء السماح ({f.grace} د) يُحسب تأخير، وبعد مرور ساعة كاملة على البداية يُغلق التسجيل إلا بموافقة البورد.
          </small>
        )}
        <label className="check-row">
          <input type="checkbox" checked={f.checkout} onChange={e => setF({ ...f, checkout: e.target.checked })} />
          <span>تفعيل QR للانصراف لحساب ساعات التطوع الفعلية</span>
        </label>
        {hb && (
          <label className="check-row">
            <input type="checkbox" checked={f.cert} onChange={e => setF({ ...f, cert: e.target.checked })} />
            <span>🎓 تفعيل إصدار شهادة شكر وتقدير للحاضرين</span>
          </label>
        )}
        <button type="submit" disabled={busy} className="btn big">
          {busy ? 'جاري التنفيذ…' : (editingId ? 'حفظ التعديلات ✅' : 'إنشاء الفاعلية')}
        </button>
      </form>

      {ev.map(e => {
        const canEdit = hb || e.target_scope === me.committee;
        return (
          <div className="card" key={e.id}>
            <div className="row" style={{ paddingTop: 0 }}>
              <div>
                <b>{e.name}</b>
                <small>
                  {e.place || 'بدون مكان'} • {e.start_date} ← {e.end_date}
                  {e.start_time ? ` • ${fmtClock(e.start_time)}${e.end_time ? ' ← ' + fmtClock(e.end_time) : ''} (سماح ${e.grace_minutes ?? 0} د)` : (e.late_time ? ' • تأخير بعد ' + fmtClock(e.late_time) : '')}
                </small>
              </div>
              <div className="gap">
                <span className="tag comm">{TARGET_LABELS[e.target_scope] || e.target_scope || 'الكل'}</span>
                <span className="tag">{formatCutoffLabel(e.rsvp_cutoff_hours)}</span>
                {e.track_checkout && <span className="tag excused">بساعات تطوع</span>}
              </div>
            </div>

            <div className="gap" style={{ marginTop: 8 }}>
              <button type="button" className="btn sm" onClick={() => setViewEv(e.id)}>
                👥 كشف الحضور
              </button>
              <button type="button" className="btn sm purple" onClick={() => setRsvpEv(e)}>
                🗓️ مواقف الحضور (RSVP)
              </button>
              <button type="button" className="btn sm green" onClick={() => downloadEventSheet(e)}>
                <Icon name="excel" size={14} /> Excel
              </button>
              {canEdit && (
                <button type="button" className="btn sm ghost" onClick={() => startEdit(e)}>
                  ✏️ تعديل
                </button>
              )}
              <button type="button" className="btn sm ghost" onClick={() => copyInvite(e)}>
                <Icon name="wa" size={14} /> دعوة واتساب
              </button>
              {hb && <button type="button" className="btn sm red" onClick={() => del(e)}>حذف</button>}
            </div>

            <div className="gap" style={{ marginTop: 6 }}>
              <button
                type="button"
                disabled={!!pushing}
                className="btn sm ghost"
                onClick={() => sendEventPush(e, 'event_reminder', 'التذكير')}
              >
                🔔 إشعار تذكير
              </button>
              <button
                type="button"
                disabled={!!pushing}
                className="btn sm ghost"
                onClick={() => sendEventPush(e, 'event_rsvp_remind', 'تنبيه من لم يسجل')}
              >
                ⏳ تنبيه من لم يسجل
              </button>
              <button
                type="button"
                disabled={!!pushing}
                className="btn sm ghost"
                onClick={() => sendEventPush(e, 'event_thanks', 'رسالة الشكر')}
              >
                🌟 شكر الحاضرين
              </button>
              <button
                type="button"
                disabled={!!pushing}
                className="btn sm ghost"
                onClick={() => sendEventPush(e, 'event_missed', 'تشجيع الغياب')}
              >
                💙 رسالة للغائبين
              </button>
            </div>

            {(e.event_dispatches || []).length > 0 && (
              <div className="gap" style={{ marginTop: 6 }}>
                {(e.event_dispatches || []).map(dp => {
                  const lbl = dp.kind === 'thanks' ? '🌟 شكر'
                    : dp.kind === 'missed' ? '💙 افتقاد'
                    : dp.kind === 'rsvp_24h' ? '⏳ تنبيه 24س'
                    : '🔔 تذكير';
                  return (
                    <span
                      key={dp.kind}
                      className="tag excused"
                      title={dp.sent_at ? fmt(dp.sent_at) : ''}
                    >
                      {lbl}: أُرسل ({dp.mode === 'auto' ? 'تلقائي' : 'يدوي'} • {dp.recipient_count || 0})
                    </span>
                  );
                })}
              </div>
            )}

            <div className="gap" style={{ marginTop: 8 }}>
              {[...e.event_days].sort((a, b) => a.day.localeCompare(b.day)).map(d => (
                <div key={d.id} className="gap" style={{ width: '100%', paddingTop: 6, borderTop: '1px dashed var(--tint)' }}>
                  {(hb || e.target_scope !== 'BOARD') ? (
                    <>
                      <button
                        className={'btn sm' + (d.day === today() ? '' : ' ghost')}
                        onClick={() => setQr({ day: d.id, kind: 'in', title: `${e.name} — ${d.day}` })}
                      >
                        QR دخول {d.day}
                      </button>
                      {e.track_checkout && (
                        <button
                          className="btn sm purple"
                          onClick={() => setQr({ day: d.id, kind: 'out', title: `${e.name} — ${d.day}` })}
                        >
                          QR انصراف
                        </button>
                      )}
                    </>
                  ) : (
                    <span className="tag comm">يوم {d.day} — إدارة الـ QR عبر High Board</span>
                  )}
                  {hb && (
                    <button
                      type="button"
                      className={'btn sm ' + (d.certificate_enabled ? 'gold-btn' : 'ghost')}
                      onClick={() => toggleDayCert(d)}
                    >
                      {d.certificate_enabled ? '🎓 الشهادة: مفعّلة' : '🎓 بدون شهادة'}
                    </button>
                  )}
                </div>
              ))}
            </div>
          </div>
        );
      })}
    </div>
  );
}

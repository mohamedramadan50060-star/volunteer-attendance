import { useEffect, useState, useCallback } from 'react';
import { QRCodeSVG } from 'qrcode.react';
import { sb } from '../lib/supabase';
import { EVENT_TARGETS, GRACE_OPTIONS, TARGET_LABELS, eventInviteText, exportEventReportExcel, fmtClock, today } from './utils';
import { Icon } from './Icons';
import { Portal } from './ui';
import { EventAttendeesModal } from './EventAttendeesModal';

function QR({ day, kind, title, onClose, say }) {
  const [t, setT] = useState('');
  const [n, setN] = useState(20);

  useEffect(() => {
    const g = async () => {
      const { data, error } = await sb.rpc('new_qr', { p_day: day, p_kind: kind });
      if (error) { say(error.message); onClose(); return; }
      setT(data || '');
      setN(20);
    };
    g();
    const a = setInterval(g, 20000);
    const b = setInterval(() => setN(x => (x > 0 ? x - 1 : 0)), 1000);
    return () => { clearInterval(a); clearInterval(b); };
  }, [day, kind, onClose, say]);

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

export function Events({ say, me, ask }) {
  const hb = me.role === 'high_board';
  const [f, setF] = useState({
    name: '',
    place: '',
    start: today(),
    end: today(),
    startTime: '',
    endTime: '',
    grace: 15,
    target: hb ? 'ALL' : (me.committee || 'ALL'),
    checkout: false,
    cert: false
  });
  const [ev, setEv] = useState([]);
  const [qr, setQr] = useState(null);
  const [viewEv, setViewEv] = useState(null);

  const set = k => e => setF({ ...f, [k]: e.target.value });

  const load = useCallback(() => {
    sb.from('events').select('*,event_days(id,day,certificate_enabled)').order('start_date', { ascending: false })
      .then(({ data }) => setEv(data || []));
  }, []);

  useEffect(() => { load(); }, [load]);

  const create = async e => {
    e.preventDefault();
    if (!f.name.trim()) return say('اكتب اسم الفاعلية');
    const { error } = await sb.rpc('create_event', {
      p_name: f.name.trim(),
      p_place: f.place.trim(),
      p_start: f.start,
      p_end: f.end,
      p_start_time: f.startTime || null,
      p_end_time: f.endTime || null,
      p_grace: Number(f.grace),
      p_target: hb ? f.target : (me.committee || 'ALL'),
      p_checkout: f.checkout,
      p_cert: hb ? f.cert : false
    });
    if (error) return say(error.message);
    say('تم إنشاء الفاعلية ✅');
    setF(prev => ({ ...prev, name: '', place: '' }));
    load();
  };

  const toggleDayCert = async d => {
    const next = !d.certificate_enabled;
    const { error } = await sb.rpc('toggle_day_certificate', { p_day: d.id, p_enabled: next });
    if (error) return say(error.message);
    say(next ? `تم تفعيل الشهادة ليوم ${d.day} 🎓` : `تم إيقاف الشهادة ليوم ${d.day}`);
    load();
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
    exportEventReportExcel(data, say);
  };

  const del = e => {
    ask({
      type: 'confirm',
      danger: true,
      title: `حذف فاعلية "${e.name}"؟`,
      body: 'سيتم حذف الفاعلية وكل أيامها وسجلات الحضور الخاصة بها نهائياً.',
      confirmText: 'حذف نهائي',
      onConfirm: async () => {
        const { error } = await sb.from('events').delete().eq('id', e.id);
        if (error) return say(error.message);
        say('تم حذف الفاعلية');
        load();
      }
    });
  };

  return (
    <div className="anim-up">
      {qr && <QR {...qr} say={say} onClose={() => setQr(null)} />}
      {viewEv && <EventAttendeesModal eventId={viewEv} me={me} say={say} onClose={() => setViewEv(null)} />}

      <form className="card" onSubmit={create}>
        <h3 style={{ marginTop: 0 }} className="gap"><Icon name="events" /> إنشاء فاعلية جديدة</h3>
        <label>اسم الفاعلية</label>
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
        <button type="submit" className="btn big">إنشاء الفاعلية</button>
      </form>

      {ev.map(e => (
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
              {e.track_checkout && <span className="tag excused">بساعات تطوع</span>}
            </div>
          </div>

          <div className="gap" style={{ marginTop: 8 }}>
            <button type="button" className="btn sm" onClick={() => setViewEv(e.id)}>
              👥 كشف الحضور
            </button>
            <button type="button" className="btn sm green" onClick={() => downloadEventSheet(e)}>
              <Icon name="excel" size={14} /> Excel
            </button>
            <button type="button" className="btn sm ghost" onClick={() => copyInvite(e)}>
              <Icon name="wa" size={14} /> دعوة واتساب
            </button>
            {hb && <button type="button" className="btn sm red" onClick={() => del(e)}>حذف</button>}
          </div>

          <div className="gap" style={{ marginTop: 8 }}>
            {[...e.event_days].sort((a, b) => a.day.localeCompare(b.day)).map(d => (
              <div key={d.id} className="gap" style={{ width: '100%', paddingTop: 6, borderTop: '1px dashed var(--tint)' }}>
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
      ))}
    </div>
  );
}

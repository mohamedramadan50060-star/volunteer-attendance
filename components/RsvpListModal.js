import { useEffect, useState, useCallback, useRef } from 'react';
import { sb } from '../lib/supabase';
import { COMMS, TARGET_LABELS, exportRsvpExcel, fmt, fmtClock, formatCutoffLabel, triggerPush } from './utils';
import { MemberLine, Portal, Tag } from './ui';
import { Icon } from './Icons';

const RSVP_LABELS = {
  going: { text: '✅ هيحضر', cls: 'present' },
  late: { text: '⏱️ متأخر بعذر', cls: 'late' },
  absent: { text: '❌ مش هيحضر', cls: 'absent' },
  none: { text: '⚠️ لم يسجل بعد', cls: 'comm' }
};

export function RsvpListModal({ eventObj, me, say, onClose }) {
  const days = [...(eventObj?.event_days || [])].sort((a, b) => a.day.localeCompare(b.day));
  const [dayId, setDayId] = useState(days[0]?.id || '');
  const [data, setData] = useState(null);
  const [flt, setFlt] = useState('all');
  const [comm, setComm] = useState('');
  const [q, setQ] = useState('');
  const hb = me?.role === 'high_board';
  const refs = useRef({ say, onClose });
  refs.current = { say, onClose };

  const load = useCallback(() => {
    if (!dayId) return;
    setData(null);
    sb.rpc('event_rsvp_list', { p_day: dayId }).then(({ data: res, error }) => {
      if (error) { refs.current.say(error.message); refs.current.onClose(); }
      else setData(res);
    });
  }, [dayId]);

  useEffect(() => { load(); }, [load]);

  if (!eventObj) return null;

  const evDay = data?.day;
  const sum = data?.summary || {};
  const members = (data?.members || []).filter(m => {
    if (hb && comm && m.committee !== comm) return false;
    if (q && !(m.name || '').includes(q) && !m.national_id.includes(q)) return false;
    if (flt === 'responded') return m.rsvp_status !== 'none';
    if (flt !== 'all') return m.rsvp_status === flt;
    return true;
  });

  const remindPending = async () => {
    const res = await triggerPush(sb, 'event_rsvp_remind', eventObj.id);
    if (!res || res.error) return say(res?.error || 'تعذر إرسال التنبيهات');
    say(`تم إرسال تنبيه تسجيل الموقف (${formatCutoffLabel(evDay?.rsvp_cutoff_hours)}) لكل من لم يسجل (+ ${res.sent || 0} إشعار Push) 🔔`);
  };

  return (
    <Portal>
      <div className="dialog-backdrop" onClick={onClose}>
        <div className="dialog-box event-sheet-modal" onClick={e => e.stopPropagation()}>
          <div className="row" style={{ paddingTop: 0 }}>
            <div>
              <b>🗓️ مواقف الحضور (RSVP) — {eventObj.name}</b>
              {evDay && (
                <small>
                  📅 {evDay.day} {evDay.place ? '• ' + evDay.place : ''}
                  {evDay.start_time ? ' • 🕒 ' + fmtClock(evDay.start_time) : ''}
                </small>
              )}
            </div>
            <button type="button" className="icon-btn" onClick={onClose} aria-label="إغلاق">
              <Icon name="close" size={18} />
            </button>
          </div>

          {days.length > 1 && (
            <select value={dayId} onChange={e => setDayId(e.target.value)} style={{ marginTop: 8 }}>
              {days.map(d => <option key={d.id} value={d.id}>يوم {d.day}</option>)}
            </select>
          )}

          {!data && <p className="center muted">جاري تحميل قائمة المواقف…</p>}

          {data && (
            <>
              <div className="stats" style={{ margin: '8px 0' }}>
                <div><b>{sum.going || 0}</b>هيحضر ✅</div>
                <div><b>{sum.late || 0}</b>متأخر ⏱️</div>
                <div><b>{sum.absent || 0}</b>مش هيحضر ❌</div>
                <div><b>{sum.no_response || 0}</b>لم يسجل ⚠️</div>
              </div>

              <div className="gap" style={{ marginBottom: 8 }}>
                <span className="tag comm">{TARGET_LABELS[evDay?.target_scope] || evDay?.target_scope}</span>
                <button
                  type="button"
                  className="btn sm green"
                  onClick={() => exportRsvpExcel(data, say)}
                >
                  <Icon name="excel" size={14} /> تصدير Excel
                </button>
                <button
                  type="button"
                  className="btn sm"
                  onClick={remindPending}
                >
                  🔔 تنبيه من لم يسجل ({formatCutoffLabel(evDay?.rsvp_cutoff_hours)})
                </button>
              </div>

              <div className="gap" style={{ marginBottom: 8 }}>
                <button type="button" className={'btn sm ' + (flt === 'all' ? '' : 'ghost')} onClick={() => setFlt('all')}>
                  الكل ({sum.total || 0})
                </button>
                <button type="button" className={'btn sm ' + (flt === 'responded' ? '' : 'ghost')} onClick={() => setFlt('responded')}>
                  سجلوا ({sum.responded || 0})
                </button>
                <button type="button" className={'btn sm ' + (flt === 'going' ? '' : 'ghost')} onClick={() => setFlt('going')}>
                  هيحضر ({sum.going || 0})
                </button>
                <button type="button" className={'btn sm ' + (flt === 'late' ? '' : 'ghost')} onClick={() => setFlt('late')}>
                  متأخر ({sum.late || 0})
                </button>
                <button type="button" className={'btn sm ' + (flt === 'absent' ? '' : 'ghost')} onClick={() => setFlt('absent')}>
                  غياب ({sum.absent || 0})
                </button>
                <button type="button" className={'btn sm ' + (flt === 'none' ? '' : 'ghost')} onClick={() => setFlt('none')}>
                  لم يسجل ({sum.no_response || 0})
                </button>
              </div>

              <div className="gap" style={{ marginBottom: 8 }}>
                <input
                  placeholder="ابحث بالاسم أو الرقم القومي…"
                  value={q}
                  onChange={e => setQ(e.target.value)}
                  style={{ flex: 2, minWidth: 140, margin: 0 }}
                />
                {hb && (
                  <select value={comm} onChange={e => setComm(e.target.value)} style={{ flex: 1, minWidth: 110, margin: 0 }}>
                    <option value="">كل اللجان</option>
                    {COMMS.map(c => <option key={c}>{c}</option>)}
                  </select>
                )}
              </div>

              <div className="sheet-list">
                {members.length === 0 && <p className="muted" style={{ textAlign: 'center' }}>لا يوجد أعضاء في هذا التصنيف.</p>}
                {members.map(m => {
                  const meta = RSVP_LABELS[m.rsvp_status] || RSVP_LABELS.none;
                  return (
                    <div className="row" key={m.national_id}>
                      <div style={{ flex: 1, minWidth: 0 }}>
                        <MemberLine
                          m={m}
                          extra={
                            (m.rsvp_reason ? 'السبب: ' + m.rsvp_reason : '') +
                            (m.rsvp_at ? (m.rsvp_reason ? ' • ' : '') + fmt(m.rsvp_at) : '')
                          }
                        />
                      </div>
                      <div className="gap">
                        <Tag s={meta.cls} text={meta.text} />
                        {m.rsvp_status !== 'none' && (
                          <Tag
                            s={m.submitted_before_24h ? 'excused' : 'absent'}
                            text={m.submitted_before_24h ? 'في الموعد ✅' : 'متأخر عن الموعد'}
                          />
                        )}
                      </div>
                    </div>
                  );
                })}
              </div>
            </>
          )}
        </div>
      </div>
    </Portal>
  );
}

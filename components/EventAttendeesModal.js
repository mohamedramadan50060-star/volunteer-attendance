import { useEffect, useRef, useState } from 'react';
import { sb } from '../lib/supabase';
import { COMMS, ST, TARGET_LABELS, exportEventReportExcel, fmtClock, fmtTime } from './utils';
import { MemberLine, Portal, Tag } from './ui';
import { Icon } from './Icons';

export function EventAttendeesModal({ eventId, me, say, onClose }) {
  const [data, setData] = useState(null);
  const [flt, setFlt] = useState('attended');
  const [comm, setComm] = useState('');
  const [q, setQ] = useState('');
  const hb = me?.role === 'high_board';
  const refs = useRef({ say, onClose });
  refs.current = { say, onClose };

  useEffect(() => {
    if (!eventId) return;
    let alive = true;
    setData(null);
    sb.rpc('event_report', { p_event: eventId }).then(({ data: res, error }) => {
      if (!alive) return;
      if (error) { refs.current.say(error.message); refs.current.onClose(); }
      else setData(res);
    });
    return () => { alive = false; };
  }, [eventId]);

  if (!eventId) return null;

  const ev = data?.event;
  const days = data?.days || [];
  const members = (data?.members || []).filter(m => {
    if (hb && comm && m.committee !== comm) return false;
    if (q && !(m.name || '').includes(q) && !m.national_id.includes(q)) return false;
    if (flt === 'attended') return (m.present + m.late) > 0;
    if (flt === 'absent') return (m.absent + m.excused) > 0 && (m.present + m.late) === 0;
    return true;
  });

  return (
    <Portal>
      <div className="dialog-backdrop" onClick={onClose}>
        <div className="dialog-box event-sheet-modal" onClick={e => e.stopPropagation()}>
        <div className="row" style={{ paddingTop: 0 }}>
          <div>
            <b>{ev ? `👥 كشف حضور: ${ev.name}` : 'جاري التحميل…'}</b>
            {ev && (
              <small>
                {ev.place || 'بدون مكان'} • {ev.start_date} ← {ev.end_date}
                {ev.start_time ? ` • ${fmtClock(ev.start_time)}${ev.end_time ? ' - ' + fmtClock(ev.end_time) : ''}` : ''}
              </small>
            )}
          </div>
          <button type="button" className="icon-btn" onClick={onClose} aria-label="إغلاق">
            <Icon name="close" size={18} />
          </button>
        </div>

        {data && (
          <>
            <div className="gap" style={{ margin: '8px 0' }}>
              <span className="tag comm">{TARGET_LABELS[ev.target_scope] || ev.target_scope}</span>
              <button
                type="button"
                className="btn sm green"
                onClick={() => exportEventReportExcel(data, say)}
              >
                <Icon name="excel" size={14} /> تصدير الكشف كامل Excel
              </button>
            </div>

            <div className="gap" style={{ marginBottom: 8 }}>
              <button type="button" className={'btn sm ' + (flt === 'attended' ? '' : 'ghost')} onClick={() => setFlt('attended')}>
                الحاضرون ({(data.members || []).filter(m => m.present + m.late > 0).length})
              </button>
              <button type="button" className={'btn sm ' + (flt === 'absent' ? '' : 'ghost')} onClick={() => setFlt('absent')}>
                الغائبون / بعذر
              </button>
              <button type="button" className={'btn sm ' + (flt === 'all' ? '' : 'ghost')} onClick={() => setFlt('all')}>
                الكل ({(data.members || []).length})
              </button>
            </div>

            <div className="gap" style={{ marginBottom: 8 }}>
              <input
                placeholder="ابحث بالاسم أو الرقم القومي…"
                value={q}
                onChange={e => setQ(e.target.value)}
                style={{ flex: 2, minWidth: 150, margin: 0 }}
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
              {members.map(m => (
                <div className="row" key={m.national_id}>
                  <div style={{ flex: 1, minWidth: 0 }}>
                    <MemberLine m={m} />
                    <div className="gap" style={{ marginTop: 5 }}>
                      {days.map(d => {
                        const cell = (m.days_map || {})[d.id];
                        if (!cell) return null;
                        return (
                          <span key={d.id} className={'tag ' + (cell.status === 'late' && cell.late_excused ? 'excused' : cell.status)}>
                            {d.day}: {cell.status === 'late' ? (cell.late_excused ? 'متأخر بعذر' : 'متأخر بخصم') : (ST[cell.status] || cell.status)}
                            {cell.scanned_at ? ` • دخول ${fmtTime(cell.scanned_at)}` : ''}
                            {cell.checked_out_at ? ` • انصراف ${fmtTime(cell.checked_out_at)}` : ''}
                            {Number(cell.hours) > 0 ? ` (${cell.hours} س)` : ''}
                          </span>
                        );
                      })}
                    </div>
                  </div>
                  <div className="gap">
                    {Number(m.hours) > 0 && <Tag s="excused" text={`${m.hours} س`} />}
                    <Tag s="gold" text={`${m.rate}%`} />
                  </div>
                </div>
              ))}
            </div>
          </>
        )}
      </div>
    </div>
    </Portal>
  );
}

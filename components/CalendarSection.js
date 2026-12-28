import { useMemo, useState } from 'react';
import { sb } from '../lib/supabase';
import { TARGET_LABELS, fmtClock, formatCutoffLabel, today, triggerPush } from './utils';
import { Tag } from './ui';
import { Icon } from './Icons';

const AR_MONTHS = [
  'يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو',
  'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'
];
const AR_DAYS = ['سبت', 'أحد', 'اثنين', 'ثلاثاء', 'أربعاء', 'خميس', 'جمعة'];

const RSVP_META = {
  going: { label: 'هحضر في الميعاد ✅', cls: 'present' },
  late: { label: 'هحضر متأخر بعذر ⏱️', cls: 'late' },
  absent: { label: 'مش هحضر ❌', cls: 'absent' }
};

export function CalendarSection({ up = [], say, ask, reload, isOffline }) {
  const td = today();
  const [cursor, setCursor] = useState(() => {
    const [y, m] = td.split('-').map(Number);
    return { year: y, month: m - 1 };
  });
  const [selectedDay, setSelectedDay] = useState('');
  const [busyId, setBusyId] = useState('');

  const byDate = useMemo(() => {
    const map = {};
    for (const item of up) {
      if (!map[item.day]) map[item.day] = [];
      map[item.day].push(item);
    }
    return map;
  }, [up]);

  const calendarCells = useMemo(() => {
    const { year, month } = cursor;
    const first = new Date(year, month, 1);
    const totalDays = new Date(year, month + 1, 0).getDate();
    // Saturday = 0 in our Arabic grid (getDay(): 0=Sun..6=Sat => (getDay()+1)%7)
    const offset = (first.getDay() + 1) % 7;
    const cells = [];
    for (let i = 0; i < offset; i++) cells.push(null);
    for (let d = 1; d <= totalDays; d++) {
      const iso = `${year}-${String(month + 1).padStart(2, '0')}-${String(d).padStart(2, '0')}`;
      cells.push({ dayNum: d, iso, items: byDate[iso] || [] });
    }
    return cells;
  }, [cursor, byDate]);

  const shiftMonth = delta => {
    setCursor(prev => {
      const d = new Date(prev.year, prev.month + delta, 1);
      return { year: d.getFullYear(), month: d.getMonth() };
    });
  };

  const visibleEvents = useMemo(
    () => (selectedDay ? up.filter(x => x.day === selectedDay) : up),
    [up, selectedDay]
  );

  const chooseStance = (item, status) => {
    if (isOffline) return say('تحتاج للاتصال بالإنترنت لتسجيل موقف الحضور');
    const hrs = Number(item.hours_until_start ?? 999);
    const cutoffHrs = Number(item.rsvp_cutoff_hours ?? 24);
    const canRsvp = item.rsvp_open !== undefined ? !!item.rsvp_open : (hrs > 0 && (cutoffHrs === 0 || hrs >= cutoffHrs));
    if (!canRsvp) {
      return say(`انتهى ميعاد التسجيل في الفاعلية (يُغلق ${formatCutoffLabel(cutoffHrs)})`);
    }

    if (status === 'going') {
      (async () => {
        setBusyId(item.day_id);
        const { error } = await sb.rpc('set_event_rsvp', { p_day: item.day_id, p_status: 'going', p_reason: null });
        setBusyId('');
        if (error) return say(error.message);
        say(`تم تسجيل حضورك في «${item.event_name}» ✅`);
        reload && reload();
      })();
      return;
    }

    ask({
      type: 'prompt',
      title: status === 'late' ? `سبب الحضور متأخراً — ${item.event_name}` : `سبب عدم الحضور — ${item.event_name}`,
      body: `التاريخ: ${item.day} (متاح التسجيل ${formatCutoffLabel(cutoffHrs)})`,
      defaultValue: item.rsvp_reason || '',
      placeholder: status === 'late' ? 'اكتب سبب التأخير المتوقع ووقت الوصول…' : 'اكتب سبب الغياب بوضوح…',
      confirmText: status === 'late' ? 'تأكيد الحضور متأخراً ⏱️' : 'تأكيد الاعتذار ❌',
      onConfirm: async reason => {
        setBusyId(item.day_id);
        const { error } = await sb.rpc('set_event_rsvp', {
          p_day: item.day_id,
          p_status: status,
          p_reason: reason
        });
        setBusyId('');
        if (error) return say(error.message);
        triggerPush(sb, status === 'absent' ? 'new_excuse' : 'new_late');
        say(status === 'absent' ? 'تم تسجيل عدم الحضور وإرسال العذر للـ Head للمراجعة ✅' : 'تم تسجيل الحضور متأخراً مع العذر ✅');
        reload && reload();
      }
    });
  };

  return (
    <div id="upcoming-calendar" className="card">
      <div className="row" style={{ paddingTop: 0 }}>
        <b className="gap"><Icon name="events" size={17} /> تقويم الفاعليات القادمة ({up.length})</b>
        {selectedDay && (
          <button type="button" className="btn sm ghost" onClick={() => setSelectedDay('')}>
            عرض الكل
          </button>
        )}
      </div>

      <div className="cal-head">
        <button type="button" className="icon-btn" onClick={() => shiftMonth(-1)} aria-label="الشهر السابق">‹</button>
        <b>{AR_MONTHS[cursor.month]} {cursor.year}</b>
        <button type="button" className="icon-btn" onClick={() => shiftMonth(1)} aria-label="الشهر التالي">›</button>
      </div>

      <div className="cal-grid">
        {AR_DAYS.map(d => <div className="cal-dow" key={d}>{d}</div>)}
        {calendarCells.map((cell, i) => {
          if (!cell) return <div key={'e_' + i} className="cal-cell empty" />;
          const hasEv = cell.items.length > 0;
          const isSel = selectedDay === cell.iso;
          const isTd = cell.iso === td;
          return (
            <button
              type="button"
              key={cell.iso}
              onClick={() => setSelectedDay(isSel ? '' : cell.iso)}
              className={`cal-cell ${hasEv ? 'has-ev' : ''} ${isSel ? 'sel' : ''} ${isTd ? 'today' : ''}`}
              title={hasEv ? cell.items.map(ev => ev.event_name).join(' • ') : cell.iso}
            >
              {hasEv ? (
                <>
                  <span className="cal-ev-logo-wrap">
                    <img src="/logo.png" alt="فاعلية" className="cal-ev-logo" />
                    {cell.items.length > 1 && <i className="cal-ev-count">{cell.items.length}</i>}
                  </span>
                  <span className="cal-day-num">{cell.dayNum}</span>
                </>
              ) : (
                <span className="cal-day-num">{cell.dayNum}</span>
              )}
            </button>
          );
        })}
      </div>

      <div style={{ marginTop: 10 }}>
        {visibleEvents.length === 0 && (
          <p className="muted" style={{ textAlign: 'center', margin: '8px 0 0' }}>
            {selectedDay ? `لا توجد فاعليات مخصصة لك يوم ${selectedDay}.` : 'لا توجد فاعليات قادمة مخصصة لك حالياً.'}
          </p>
        )}

        {visibleEvents.map(x => {
          const hrs = Number(x.hours_until_start ?? 999);
          const cutoffHrs = Number(x.rsvp_cutoff_hours ?? 24);
          const canRsvp = x.rsvp_open !== undefined ? !!x.rsvp_open : (hrs > 0 && (cutoffHrs === 0 || hrs >= cutoffHrs));
          const rsvpInfo = x.rsvp_status ? RSVP_META[x.rsvp_status] : null;
          const busy = busyId === x.day_id;

          return (
            <div className="cal-event-item" key={x.day_id}>
              <div className="row" style={{ paddingTop: 0, borderBottom: 0 }}>
                <div>
                  <div className="gap">
                    <b>{x.event_name}</b>
                    {x.target_scope !== 'ALL' && (
                      <span className="tag comm">{TARGET_LABELS[x.target_scope] || x.target_scope}</span>
                    )}
                  </div>
                  <small>
                    📅 {x.day}
                    {x.place ? ' • 📍 ' + x.place : ''}
                    {x.start_time ? ` • 🕒 ${fmtClock(x.start_time)}${x.end_time ? ' - ' + fmtClock(x.end_time) : ''} (سماح ${x.grace_minutes || 0} د)` : ''}
                  </small>
                  <small style={{ display: 'block', color: canRsvp ? 'var(--blue)' : '#9e1c15', fontWeight: 700, marginTop: 2 }}>
                    {hrs > 0
                      ? (canRsvp
                          ? (cutoffHrs === 0
                              ? `⏳ متبقي ${hrs} ساعة — التسجيل مفتوح حتى بداية الفاعلية`
                              : hrs < cutoffHrs
                                ? `⏳ متبقي ${hrs} ساعة — التسجيل متاح مؤقتاً لقرب موعد الإضافة`
                                : `⏳ متبقي ${hrs} ساعة — يُغلق التسجيل ${formatCutoffLabel(cutoffHrs)}`)
                          : `🔒 أُغلق تسجيل الحضور في الفاعلية (يُغلق ${formatCutoffLabel(cutoffHrs)})`)
                      : 'بدأت الفاعلية'}
                  </small>
                </div>
                <div>
                  {rsvpInfo ? <Tag s={rsvpInfo.cls} text={rsvpInfo.label} /> : <Tag s="late" text="لم تسجل موقفك" />}
                </div>
              </div>

              {x.rsvp_reason && (
                <small style={{ display: 'block', marginTop: 4, color: '#243b57' }}>
                  📝 السبب المسجل: <b>{x.rsvp_reason}</b>
                  {x.excuse_status === 'approved' && ' • (العذر معتمد ✅)'}
                  {x.excuse_status === 'pending' && ' • (بانتظار مراجعة الهيد ⏳)'}
                  {x.excuse_status === 'rejected' && ' • (العذر مرفوض ❌)'}
                </small>
              )}

              {hrs > 0 && (
                <div className="gap" style={{ marginTop: 8 }}>
                  <button
                    type="button"
                    disabled={busy || isOffline || !canRsvp}
                    className={'btn sm ' + (x.rsvp_status === 'going' ? 'green' : 'ghost')}
                    onClick={() => chooseStance(x, 'going')}
                  >
                    ✅ هحضر
                  </button>
                  <button
                    type="button"
                    disabled={busy || isOffline || !canRsvp}
                    className={'btn sm ' + (x.rsvp_status === 'late' ? '' : 'ghost')}
                    onClick={() => chooseStance(x, 'late')}
                  >
                    ⏱️ هحضر متأخر
                  </button>
                  <button
                    type="button"
                    disabled={busy || isOffline || !canRsvp}
                    className={'btn sm ' + (x.rsvp_status === 'absent' ? 'red' : 'ghost')}
                    onClick={() => chooseStance(x, 'absent')}
                  >
                    ❌ مش هحضر
                  </button>
                </div>
              )}
            </div>
          );
        })}
      </div>
    </div>
  );
}

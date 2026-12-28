import { useEffect, useState, useCallback, useRef } from 'react';
import { sb } from '../lib/supabase';
import { COMMS, ST, TARGET_LABELS, exportEventReportExcel, fmt, today, triggerPush } from './utils';
import { exportXlsx } from './excel';
import { MemberLine, Portal, Tag } from './ui';
import { Icon } from './Icons';
import { EventAttendeesModal } from './EventAttendeesModal';

function CardScanner({ day, kind, say, onScanned, onClose }) {
  const [last, setLast] = useState('');
  const refs = useRef({ say, onScanned, onClose });
  refs.current = { say, onScanned, onClose };

  useEffect(() => {
    let sc = null, lock = false, stopped = false;
    (async () => {
      const { Html5Qrcode } = await import('html5-qrcode');
      if (stopped) return;
      sc = new Html5Qrcode('card-reader');
      try {
        await sc.start({ facingMode: 'environment' }, { fps: 10, qrbox: 220 }, async t => {
          if (lock || stopped) return;
          lock = true;
          const { data, error } = await sb.rpc('scan_member_card', { p_day: day, p_card_code: t, p_kind: kind });
          if (stopped) return;
          if (error) {
            refs.current.say(error.message);
          } else {
            const msg = data?.action === 'checked_out'
              ? `تم انصراف ${data.name} ✅`
              : data?.action === 'late'
                ? `حضر (متأخر): ${data.name} ⏱️`
                : `تم تسجيل حضور: ${data?.name} ✅`;
            setLast(msg);
            refs.current.say(msg);
            refs.current.onScanned();
          }
          setTimeout(() => { lock = false; }, 1600);
        }, () => {});
        if (stopped) { try { if (sc.isScanning) await sc.stop(); } catch {} }
      } catch {
        if (!stopped) {
          refs.current.say('تعذر فتح الكاميرا، تأكد من صلاحيات الكاميرا');
          refs.current.onClose();
        }
      }
    })();
    return () => {
      stopped = true;
      try { if (sc && sc.isScanning) sc.stop().catch(() => {}); } catch {}
    };
  }, [day, kind]);

  return (
    <Portal>
      <div className="modal">
        <span className={'tag ' + (kind === 'out' ? 'excused' : 'present')}>
          {kind === 'out' ? 'مسح كارنيه للانصراف' : 'مسح كارنيه المتطوع للحضور'}
        </span>
        <h3 style={{ margin: '4px 0' }}>وجّه الكاميرا لكود كارنيه المتطوع</h3>
        <div className="qr-frame"><div id="card-reader" /></div>
        {last && <span className="tag present">{last}</span>}
        <button className="btn ghost" onClick={onClose}>إنهاء وإغلاق</button>
      </div>
    </Portal>
  );
}

export function Report({ say, me, ask, focusDayId, liveTick }) {
  const [days, setDays] = useState([]);
  const [day, setDay] = useState('');
  const [rows, setRows] = useState([]);
  const [c, setC] = useState('');
  const [scanCard, setScanCard] = useState(null);
  const [viewEv, setViewEv] = useState(null);
  const [bulkMode, setBulkMode] = useState(false);
  const [selected, setSelected] = useState([]);
  const [pendingAll, setPendingAll] = useState([]);
  const hb = me.role === 'high_board';

  useEffect(() => {
    const td = today();
    sb.from('event_days').select('id,day,event_id,events(name,place,target_scope,track_checkout)')
      .order('day', { ascending: false })
      .then(({ data }) => {
        const list = (data || []).filter(
          x => hb || (x.events && (x.events.target_scope === 'ALL' || x.events.target_scope === 'BOARD' || x.events.target_scope === me.committee))
        );
        setDays(list);
        const focused = focusDayId && list.find(x => x.id === focusDayId);
        setDay(prev => {
          if (focused) return focused.id;
          if (prev && list.some(x => x.id === prev)) return prev;
          const preferred = list.find(x => x.day <= td) || list[0];
          return preferred ? preferred.id : '';
        });
      });
  }, [hb, me.committee, focusDayId, liveTick]);

  const load = useCallback(() => {
    sb.rpc('pending_day_requests').then(({ data }) => setPendingAll(data || []));
    if (day) {
      sb.rpc('day_report', { p_day: day }).then(({ data, error }) => {
        if (error) say(error.message);
        else { setRows(data || []); setSelected([]); }
      });
    }
  }, [day, say]);

  useEffect(() => { load(); }, [load, liveTick]);

  const d = days.find(x => x.id === day);
  const view = hb && c ? rows.filter(r => r.committee === c) : rows;
  const n = k => view.filter(r => r.status === k).length;
  const pendingExcuses = view.filter(r => r.excuse_request_status === 'pending');
  const pendingLate = view.filter(r => r.late_request_status === 'pending');

  const toggleSelect = id => {
    setSelected(prev => (prev.includes(id) ? prev.filter(x => x !== id) : [...prev, id]));
  };

  const selectAllAbsent = () => {
    const ids = view.filter(r => r.status === 'absent' && r.member_id).map(r => r.member_id);
    setSelected(ids);
  };

  const runBulk = async status => {
    if (selected.length === 0) return say('اختر عضو واحد على الأقل');
    const { data: count, error } = await sb.rpc('bulk_manual_attendance', {
      p_day: day,
      p_members: selected,
      p_status: status
    });
    if (error) return say(error.message);
    say(`تم تسجيل ${count || 0} عضو بنجاح ✅`);
    setBulkMode(false);
    setSelected([]);
    load();
  };

  const exp = async (kind, com) => {
    let r = com ? rows.filter(x => x.committee === com) : rows;
    const ab = kind === 'absent';
    r = ab
      ? r.filter(x => x.status === 'absent' || x.status === 'excused')
      : r.filter(x => x.status === 'present' || x.status === 'late');
    const cols = ['الاسم', 'الفرقة', 'الكلية', 'الرقم القومي', 'الواتساب', 'اللجنة', 'الحالة', 'وقت الحضور', 'وقت الانصراف', 'الساعات', ...(ab ? ['العذر'] : ['ملاحظة التأخير'])];
    const aoa = [
      ['الفاعلية', d.events.name],
      ['التاريخ', d.day],
      ['المكان', d.events.place || ''],
      [],
      cols,
      ...r.map(x => [
        x.name,
        x.year || '',
        x.faculty || '',
        x.national_id,
        x.whatsapp || '',
        x.committee || '',
        x.status === 'late' ? (x.late_excused ? ST.late_excused : ST.late_penalty) : ST[x.status],
        fmt(x.scanned_at),
        fmt(x.checked_out_at),
        Number(x.hours || 0),
        ...(ab ? [x.reason || ''] : [x.late_reason || ''])
      ])
    ];
    await exportXlsx(`${d.events.name}-${d.day}-${com || 'ALL'}-${ab ? 'absent' : 'present'}.xlsx`, 'الحضور', aoa);
  };

  const expFullEvent = async () => {
    if (!d?.event_id) return;
    const { data, error } = await sb.rpc('event_report', { p_event: d.event_id });
    if (error) return say(error.message);
    await exportEventReportExcel(data, say);
  };

  const manual = async (r, status) => {
    const { error } = await sb.rpc('manual_attendance', { p_day: day, p_member: r.member_id, p_status: status });
    if (error) return say(error.message);
    say(status === 'checkout' ? 'تم تسجيل الانصراف يدوياً ✅' : 'تم تسجيل الحضور يدوياً ✅');
    load();
  };

  const handleLateStatus = (r, excusedFlag, targetDay = day, evId = d?.event_id) => {
    if (excusedFlag) {
      ask({
        type: 'prompt',
        title: `تسجيل تأخير بعذر — ${r.name}`,
        defaultValue: r.late_reason || '',
        placeholder: 'اكتب سبب التأخير المقبول…',
        confirmText: 'اعتماد عذر التأخير',
        onConfirm: async reason => {
          const { error } = await sb.rpc('set_late_excuse', {
            p_day: targetDay,
            p_member: r.member_id,
            p_excused: true,
            p_reason: reason
          });
          if (error) return say(error.message);
          triggerPush(sb, 'late_approved', evId, r.member_id);
          say(`تم اعتماد عذر تأخير ${r.name} وإرسال إشعار له ✅`);
          load();
        }
      });
      return;
    }

    ask({
      type: 'confirm',
      danger: true,
      title: `تسجيل تأخير بدون عذر لـ ${r.name}؟`,
      body: 'سيتم خصم 3 نقاط وتقليل نسبة تقييم اليوم، وإرسال تنبيه بالخصم للعضو.',
      confirmText: 'تسجيل بالخصم',
      onConfirm: async () => {
        const { error } = await sb.rpc('set_late_excuse', {
          p_day: targetDay,
          p_member: r.member_id,
          p_excused: false,
          p_reason: null
        });
        if (error) return say(error.message);
        triggerPush(sb, 'late_penalty', evId, r.member_id);
        say(`تم تسجيل تأخير بدون عذر وخصم النقاط لـ ${r.name}`);
        load();
      }
    });
  };

  const excuse = r => {
    ask({
      type: 'prompt',
      title: `تسجيل غياب بعذر — ${r.name}`,
      placeholder: 'اكتب سبب الغياب بعذر…',
      confirmText: 'حفظ العذر',
      onConfirm: async reason => {
        const { error } = await sb.rpc('set_excused', { p_day: day, p_member: r.member_id, p_reason: reason });
        if (error) return say(error.message);
        say('تم تسجيل العذر ✅');
        load();
      }
    });
  };

  const reviewExcuse = async (r, approve, targetDay = day, evId = d?.event_id) => {
    const { error } = await sb.rpc('review_excuse_request', { p_day: targetDay, p_member: r.member_id, p_approve: approve });
    if (error) return say(error.message);
    triggerPush(sb, approve ? 'excuse_approved' : 'excuse_rejected', evId, r.member_id);
    say(approve ? 'تم اعتماد العذر وإرسال رسالة القبول للعضو ✅' : 'تم رفض العذر وإبلاغ العضو ❌');
    load();
  };

  const reviewLate = async (r, approve, targetDay = day, evId = d?.event_id) => {
    const { error } = await sb.rpc('review_late_request', { p_day: targetDay, p_member: r.member_id, p_approve: approve });
    if (error) return say(error.message);
    triggerPush(sb, approve ? 'late_approved' : 'late_rejected', evId, r.member_id);
    say(approve ? `تمت الموافقة وتسجيل حضور ${r.name} متأخر بعذر ✅` : 'تم رفض طلب الدخول المتأخر وإبلاغ العضو');
    load();
  };

  const del = r => {
    ask({
      type: 'confirm',
      danger: true,
      title: `مسح تسجيل حضور ${r.name}؟`,
      body: 'سيعود العضو إلى حالة الغياب في هذا اليوم (وسيتم تسجيل الإجراء في السجل الرقابي).',
      confirmText: 'مسح التسجيل',
      onConfirm: async () => {
        const { error } = await sb.rpc('delete_attendance', { p_day: day, p_member: r.member_id });
        if (error) return say(error.message);
        say('تم مسح التسجيل');
        load();
      }
    });
  };

  if (!d) return <p className="center muted">لا توجد أيام فاعليات حتى الآن.</p>;

  return (
    <div className="anim-up">
      {scanCard && (
        <CardScanner day={day} kind={scanCard} say={say} onScanned={load} onClose={() => setScanCard(null)} />
      )}
      {viewEv && <EventAttendeesModal eventId={viewEv} me={me} say={say} onClose={() => setViewEv(null)} />}

      <div className="card">
        <label>اليوم</label>
        <select value={day} onChange={e => setDay(e.target.value)}>
          {days.map(x => (
            <option key={x.id} value={x.id}>
              {x.events.name} — {x.day}{x.day > today() ? ' (قادم)' : ''} ({TARGET_LABELS[x.events.target_scope] || 'الكل'})
            </option>
          ))}
        </select>
        {hb ? (
          <>
            <label>اللجنة</label>
            <select value={c} onChange={e => setC(e.target.value)}>
              <option value="">كل الفريق</option>
              {COMMS.map(x => <option key={x}>{x}</option>)}
            </select>
          </>
        ) : (
          <Tag s="gold" text={`تقرير لجنة ${me.committee || '—'} فقط`} />
        )}
        <div className="gap" style={{ marginTop: 10 }}>
          <button type="button" className="btn sm ghost" onClick={() => setViewEv(d.event_id)}>
            👥 كشف الفاعلية كامل
          </button>
          <button
            type="button"
            className={'btn sm ' + (bulkMode ? 'red' : 'ghost')}
            onClick={() => { setBulkMode(!bulkMode); setSelected([]); }}
          >
            {bulkMode ? '✖️ إغلاق الجماعي' : '☑️ تسجيل جماعي سريع'}
          </button>
          {d.day === today() && (hb || d.events.target_scope !== 'BOARD') && (
            <>
              <button type="button" className="btn sm" onClick={() => setScanCard('in')}>
                <Icon name="qr" size={15} /> مسح كارنيه (حضور)
              </button>
              {d.events.track_checkout && (
                <button type="button" className="btn sm purple" onClick={() => setScanCard('out')}>
                  <Icon name="qr" size={15} /> مسح كارنيه (انصراف)
                </button>
              )}
            </>
          )}
        </div>
      </div>

      {bulkMode && (
        <div className="card warn">
          <div className="row" style={{ paddingTop: 0 }}>
            <b>☑️ وضع التسجيل الجماعي ({selected.length} محدد)</b>
            <div className="gap">
              <button type="button" className="btn sm ghost" onClick={selectAllAbsent}>تحديد كل الغائبين</button>
              <button type="button" className="btn sm ghost" onClick={() => setSelected([])}>إلغاء التحديد</button>
            </div>
          </div>
          <div className="gap" style={{ marginTop: 8 }}>
            <button type="button" className="btn sm green" onClick={() => runBulk('present')}>
              تسجيل المحددين حاضر ✅
            </button>
            <button type="button" className="btn sm ghost" onClick={() => runBulk('late')}>
              تسجيل المحددين متأخر ⏱️
            </button>
            {d.events.track_checkout && (
              <button type="button" className="btn sm purple" onClick={() => runBulk('checkout')}>
                انصراف جماعي
              </button>
            )}
          </div>
        </div>
      )}

      <div className="stats">
        <div><b>{n('present')}</b>حضر</div>
        <div><b>{n('late')}</b>متأخر</div>
        <div><b>{n('excused')}</b>بعذر</div>
        <div><b>{n('absent')}</b>غائب</div>
      </div>

      {pendingAll.length > 0 && (
        <div className="card warn">
          <b className="gap"><Icon name="bell" /> طلبات أعذار وتأخير معلقة ({pendingAll.length})</b>
          {pendingAll.map(pr => (
            <div className="row" key={`${pr.req_kind}_${pr.day_id}_${pr.member_id}`}>
              <MemberLine
                m={pr}
                extra={`${pr.req_kind === 'excuse' ? '📩 اعتذار مسبق' : '⏰ تأخير بعد ساعة'} • ${pr.event_name} (${pr.day}) • السبب: ${pr.reason}`}
              />
              <div className="gap">
                <button
                  type="button"
                  className="btn sm green"
                  onClick={() => pr.req_kind === 'excuse'
                    ? reviewExcuse(pr, true, pr.day_id, pr.event_id)
                    : reviewLate(pr, true, pr.day_id, pr.event_id)}
                >
                  قبول ✅
                </button>
                <button
                  type="button"
                  className="btn sm red"
                  onClick={() => pr.req_kind === 'excuse'
                    ? reviewExcuse(pr, false, pr.day_id, pr.event_id)
                    : reviewLate(pr, false, pr.day_id, pr.event_id)}
                >
                  رفض ❌
                </button>
              </div>
            </div>
          ))}
        </div>
      )}

      {pendingLate.length > 0 && pendingAll.length === 0 && (
        <div className="card warn">
          <b className="gap"><Icon name="bell" /> طلبات فتح التسجيل بعد مرور ساعة ({pendingLate.length})</b>
          {pendingLate.map(r => (
            <div className="row" key={'lr_' + r.national_id}>
              <MemberLine m={r} extra={`عذر التأخير: ${r.late_request_reason}`} />
              <div className="gap">
                <button className="btn sm green" onClick={() => reviewLate(r, true)}>موافقة وتسجيل ✅</button>
                <button className="btn sm red" onClick={() => reviewLate(r, false)}>رفض</button>
              </div>
            </div>
          ))}
        </div>
      )}

      {pendingExcuses.length > 0 && pendingAll.length === 0 && (
        <div className="card warn">
          <b className="gap"><Icon name="bell" /> طلبات اعتذار معلقة لهذا اليوم ({pendingExcuses.length})</b>
          {pendingExcuses.map(r => (
            <div className="row" key={'ex_' + r.national_id}>
              <MemberLine m={r} extra={`السبب: ${r.excuse_request_reason}`} />
              <div className="gap">
                <button className="btn sm green" onClick={() => reviewExcuse(r, true)}>قبول ✅</button>
                <button className="btn sm red" onClick={() => reviewExcuse(r, false)}>رفض</button>
              </div>
            </div>
          ))}
        </div>
      )}

      <div className="card">
        <b className="gap"><Icon name="excel" /> تصدير كشوف Excel</b>
        <div className="gap" style={{ marginTop: 8 }}>
          <button className="btn sm green" onClick={expFullEvent}>كشف الفاعلية كامل</button>
          {hb ? (
            <>
              <button className="btn sm" onClick={() => exp('present')}>حضور اليوم</button>
              {COMMS.map(x => <button key={x} className="btn sm" onClick={() => exp('present', x)}>حضور {x}</button>)}
              <button className="btn sm red" onClick={() => exp('absent')}>غياب اليوم</button>
            </>
          ) : (
            <>
              <button className="btn sm" onClick={() => exp('present', me.committee)}>حضور {me.committee}</button>
              <button className="btn sm red" onClick={() => exp('absent', me.committee)}>غياب {me.committee}</button>
            </>
          )}
        </div>
      </div>

      <div className="card">
        <b>قائمة الأعضاء ({view.length})</b>
        {view.map(r => (
          <div className="row" key={r.national_id}>
            {bulkMode && r.member_id && (
              <input
                type="checkbox"
                checked={selected.includes(r.member_id)}
                onChange={() => toggleSelect(r.member_id)}
                style={{ width: 20, height: 20, margin: 0, flexShrink: 0, accentColor: 'var(--blue)' }}
              />
            )}
            <MemberLine
              m={r}
              extra={
                (r.scanned_at ? 'دخول: ' + fmt(r.scanned_at) : '') +
                (r.checked_out_at ? ' • انصراف: ' + fmt(r.checked_out_at) : '') +
                (Number(r.hours) > 0 ? ` • (${r.hours} س)` : '') +
                (r.reason ? ' • عذر: ' + r.reason : '') +
                (r.late_reason ? ' • عذر تأخير: ' + r.late_reason : '')
              }
            />
            <div className="gap">
              <Tag
                s={r.status === 'late' ? (r.late_excused ? 'excused' : 'late') : r.status}
                text={r.status === 'late' ? (r.late_excused ? 'متأخر بعذر' : 'متأخر بدون عذر (خصم)') : undefined}
              />
              {!bulkMode && r.status === 'absent' && r.member_id && (
                <>
                  <button className="btn sm green" onClick={() => manual(r, 'present')}>حاضر يدوي</button>
                  <button className="btn sm ghost" onClick={() => handleLateStatus(r, true)}>متأخر بعذر</button>
                  <button className="btn sm red" onClick={() => handleLateStatus(r, false)}>متأخر (خصم)</button>
                  <button className="btn sm ghost" onClick={() => excuse(r)}>بعذر غياب</button>
                </>
              )}
              {!bulkMode && r.status === 'late' && r.member_id && (
                r.late_excused
                  ? <button className="btn sm red" onClick={() => handleLateStatus(r, false)}>إزالة العذر (خصم)</button>
                  : <button className="btn sm ghost" onClick={() => handleLateStatus(r, true)}>تسجيل عذر تأخير</button>
              )}
              {!bulkMode && (r.status === 'present' || r.status === 'late') && d.events.track_checkout && !r.checked_out_at && r.member_id && (
                <button className="btn sm purple" onClick={() => manual(r, 'checkout')}>انصراف يدوي</button>
              )}
              {!bulkMode && hb && (r.status === 'present' || r.status === 'late') && (
                <button className="btn sm red" onClick={() => del(r)}>مسح</button>
              )}
            </div>
          </div>
        ))}
      </div>
    </div>
  );
}

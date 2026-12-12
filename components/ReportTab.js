import { useEffect, useState, useCallback } from 'react';
import * as XLSX from 'xlsx';
import { sb } from '../lib/supabase';
import { COMMS, ST, TARGET_LABELS, exportEventReportExcel, fmt, today } from './utils';
import { MemberLine, Portal, Tag } from './ui';
import { Icon } from './Icons';
import { EventAttendeesModal } from './EventAttendeesModal';

function CardScanner({ day, kind, say, onScanned, onClose }) {
  const [last, setLast] = useState('');

  useEffect(() => {
    let sc, lock = false, stopped = false;
    (async () => {
      const { Html5Qrcode } = await import('html5-qrcode');
      sc = new Html5Qrcode('card-reader');
      try {
        await sc.start({ facingMode: 'environment' }, { fps: 10, qrbox: 220 }, async t => {
          if (lock || stopped) return;
          lock = true;
          const { data, error } = await sb.rpc('scan_member_card', { p_day: day, p_card_code: t, p_kind: kind });
          if (error) {
            say(error.message);
          } else {
            const msg = data?.action === 'checked_out'
              ? `تم انصراف ${data.name} ✅`
              : data?.action === 'late'
                ? `حضر (متأخر): ${data.name} ⏱️`
                : `تم تسجيل حضور: ${data?.name} ✅`;
            setLast(msg);
            say(msg);
            onScanned();
          }
          setTimeout(() => { lock = false; }, 1600);
        }, () => {});
      } catch {
        say('تعذر فتح الكاميرا، تأكد من صلاحيات الكاميرا');
        onClose();
      }
    })();
    return () => { stopped = true; try { sc && sc.isScanning && sc.stop(); } catch {} };
  }, [day, kind, say, onScanned, onClose]);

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

export function Report({ say, me, ask }) {
  const [days, setDays] = useState([]);
  const [day, setDay] = useState('');
  const [rows, setRows] = useState([]);
  const [c, setC] = useState('');
  const [scanCard, setScanCard] = useState(null);
  const [viewEv, setViewEv] = useState(null);
  const hb = me.role === 'high_board';

  useEffect(() => {
    sb.from('event_days').select('id,day,event_id,events(name,place,target_scope,track_checkout)')
      .lte('day', today()).order('day', { ascending: false })
      .then(({ data }) => {
        setDays(data || []);
        if (data && data[0]) setDay(data[0].id);
      });
  }, []);

  const load = useCallback(() => {
    if (day) {
      sb.rpc('day_report', { p_day: day }).then(({ data, error }) => {
        if (error) say(error.message);
        else setRows(data || []);
      });
    }
  }, [day, say]);

  useEffect(() => { load(); }, [load]);

  const d = days.find(x => x.id === day);
  const view = hb && c ? rows.filter(r => r.committee === c) : rows;
  const n = k => view.filter(r => r.status === k).length;
  const pendingExcuses = view.filter(r => r.excuse_request_status === 'pending');
  const pendingLate = view.filter(r => r.late_request_status === 'pending');

  const exp = (kind, com) => {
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
        x.year,
        x.faculty,
        x.national_id,
        x.whatsapp,
        x.committee || '',
        ST[x.status],
        fmt(x.scanned_at),
        fmt(x.checked_out_at),
        x.hours || 0,
        ...(ab ? [x.reason || ''] : [x.late_reason || ''])
      ])
    ];
    const wb = XLSX.utils.book_new();
    wb.Workbook = { Views: [{ RTL: true }] };
    XLSX.utils.book_append_sheet(wb, XLSX.utils.aoa_to_sheet(aoa), 'Sheet1');
    XLSX.writeFile(wb, `${d.events.name}-${d.day}-${com || 'ALL'}-${ab ? 'absent' : 'present'}.xlsx`);
  };

  const expFullEvent = async () => {
    if (!d?.event_id) return;
    const { data, error } = await sb.rpc('event_report', { p_event: d.event_id });
    if (error) return say(error.message);
    exportEventReportExcel(data, say);
  };

  const manual = async (r, status) => {
    const { error } = await sb.rpc('manual_attendance', { p_day: day, p_member: r.member_id, p_status: status });
    if (error) return say(error.message);
    say(status === 'checkout' ? 'تم تسجيل الانصراف يدوياً ✅' : 'تم تسجيل الحضور يدوياً ✅');
    load();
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

  const reviewExcuse = async (r, approve) => {
    const { error } = await sb.rpc('review_excuse_request', { p_day: day, p_member: r.member_id, p_approve: approve });
    if (error) return say(error.message);
    say(approve ? 'تم اعتماد العذر ✅' : 'تم رفض طلب العذر');
    load();
  };

  const reviewLate = async (r, approve) => {
    const { error } = await sb.rpc('review_late_request', { p_day: day, p_member: r.member_id, p_approve: approve });
    if (error) return say(error.message);
    say(approve ? `تمت الموافقة وتسجيل حضور ${r.name} متأخر بعذر ✅` : 'تم رفض طلب الدخول المتأخر');
    load();
  };

  const del = r => {
    ask({
      type: 'confirm',
      danger: true,
      title: `مسح تسجيل حضور ${r.name}؟`,
      body: 'سيعود العضو إلى حالة الغياب في هذا اليوم.',
      confirmText: 'مسح التسجيل',
      onConfirm: async () => {
        const { error } = await sb.from('attendance').delete().eq('day_id', day).eq('member_id', r.member_id);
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
              {x.events.name} — {x.day} ({TARGET_LABELS[x.events.target_scope] || 'الكل'})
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
          {d.day === today() && (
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

      <div className="stats">
        <div><b>{n('present')}</b>حضر</div>
        <div><b>{n('late')}</b>متأخر</div>
        <div><b>{n('excused')}</b>بعذر</div>
        <div><b>{n('absent')}</b>غائب</div>
      </div>

      {pendingLate.length > 0 && (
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

      {pendingExcuses.length > 0 && (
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
              <Tag s={r.status} />
              {r.status === 'absent' && r.member_id && (
                <>
                  <button className="btn sm green" onClick={() => manual(r, 'present')}>حاضر يدوي</button>
                  <button className="btn sm ghost" onClick={() => manual(r, 'late')}>متأخر</button>
                  <button className="btn sm ghost" onClick={() => excuse(r)}>بعذر</button>
                </>
              )}
              {(r.status === 'present' || r.status === 'late') && d.events.track_checkout && !r.checked_out_at && r.member_id && (
                <button className="btn sm purple" onClick={() => manual(r, 'checkout')}>انصراف يدوي</button>
              )}
              {hb && (r.status === 'present' || r.status === 'late') && (
                <button className="btn sm red" onClick={() => del(r)}>مسح</button>
              )}
            </div>
          </div>
        ))}
      </div>
    </div>
  );
}

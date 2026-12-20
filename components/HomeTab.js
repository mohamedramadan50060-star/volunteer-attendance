import { useEffect, useState, useCallback } from 'react';
import { sb } from '../lib/supabase';
import { TARGET_LABELS, addMinutesToTime, cairoTimeNow, fmtClock, fmtTime, getDeviceId, getTier, today, triggerPush } from './utils';
import { Tag, Portal } from './ui';
import { Icon } from './Icons';
import { CertificateModal } from './CertificateModal';

export function Home({ say, me, alerts, onGoAdmin, ask, onOpenCard, onData, isOffline, cachedHist, cachedUp, dataLoadedAt, autoScanTick }) {
  const [h, setH] = useState(cachedHist || []);
  const [up, setUp] = useState(cachedUp || []);
  const [scan, setScan] = useState(false);
  const [cert, setCert] = useState(null);

  useEffect(() => {
    if (autoScanTick > 0 && !isOffline) setScan(true);
  }, [autoScanTick, isOffline]);

  useEffect(() => {
    if (Array.isArray(cachedHist)) setH(cachedHist);
  }, [cachedHist]);

  useEffect(() => {
    if (Array.isArray(cachedUp)) setUp(cachedUp);
  }, [cachedUp]);

  const load = useCallback(async (force = false) => {
    if (typeof navigator !== 'undefined' && !navigator.onLine) return;
    if (!force && dataLoadedAt && Date.now() - dataLoadedAt < 4000) return;
    const [{ data: hist }, { data: upcoming }] = await Promise.all([
      sb.rpc('my_history'),
      sb.rpc('my_upcoming')
    ]);
    const list = hist || [];
    const upList = upcoming || [];
    setH(list);
    setUp(upList);
    if (onData) onData(list, upList);
  }, [onData, dataLoadedAt]);

  useEffect(() => { load(false); }, [load]);

  const att = h.filter(x => x.status === 'present' || x.status === 'late').length;
  const totalAbsent = h.filter(x => x.status === 'absent').length;
  const totalHrs = h.reduce((acc, x) => acc + Number(x.hours || 0), 0).toFixed(1);
  const totalPts = h.reduce((acc, x) => acc + Number(x.points || 0), 0);
  const tier = getTier(totalPts);

  const td = today();
  const openToday = h.filter(x => x.day === td && x.status === 'open');
  const firstName = (me.name || '').trim().split(/\s+/)[0];

  const requestExcuse = item => {
    ask({
      type: 'prompt',
      title: `تقديم اعتذار — ${item.event_name}`,
      body: `تاريخ اليوم: ${item.day}`,
      placeholder: 'اكتب سبب الاعتذار بوضوح…',
      confirmText: 'إرسال العذر',
      onConfirm: async reason => {
        const { error } = await sb.rpc('submit_excuse_request', { p_day: item.day_id, p_reason: reason });
        if (error) return say(error.message);
        triggerPush(sb, 'new_excuse');
        say('تم إرسال طلب العذر للمراجعة ✅');
        load(true);
      }
    });
  };

  const requestLateEntry = dayId => {
    ask({
      type: 'prompt',
      title: 'مرّت ساعة على بداية الفاعلية ⏰',
      body: 'التسجيل مقفول بعد مرور ساعة — اكتب سبب التأخير لإرسال طلب موافقة لأي حد من الـ Board:',
      placeholder: 'اكتب سبب التأخير…',
      confirmText: 'إرسال طلب فتح التسجيل',
      onConfirm: async reason => {
        const { error } = await sb.rpc('submit_late_request', { p_day: dayId, p_reason: reason });
        if (error) return say(error.message);
        triggerPush(sb, 'new_late');
        say('تم إرسال طلب الموافقة للـ Board ✅');
        load(true);
      }
    });
  };

  return (
    <div className="anim-up">
      {cert && <CertificateModal cert={cert} me={me} say={say} onClose={() => setCert(null)} />}

      {me.role === 'high_board' && alerts > 0 && (
        <div className="card warn row">
          <div className="gap">
            <Icon name="bell" />
            <div>
              <b>يوجد {alerts} طلب معلق</b>
              <small>طلبات انضمام أو أعذار أو تسجيل متأخر تنتظر المراجعة</small>
            </div>
          </div>
          <button className="btn sm" onClick={onGoAdmin}>مراجعة</button>
        </div>
      )}

      {totalAbsent >= 3 && (
        <div className="card danger-soft">
          <b className="gap" style={{ color: '#9e1c15' }}>
            <Icon name="alert" /> تنبيه هام يا {firstName}
          </b>
          <small style={{ color: '#7a1914', display: 'block', marginTop: 4 }}>
            لديك {totalAbsent} غيابات بدون عذر! برجاء الاهتمام حتى لا تحصل على Warning Message من الـ Board وحتى لا تتعرض للفلترة من التيم.
          </small>
        </div>
      )}

      {openToday.map(x => {
        const dl = x.start_time ? addMinutesToTime(x.start_time, x.grace_minutes || 0) : (x.late_time ? fmtClock(x.late_time) : '');
        return (
          <div className="card warn" key={'rem_' + x.day_id}>
            <b>🔔 يا {firstName}، فاعلية «{x.event_name}» اليوم!</b>
            <small style={{ display: 'block', marginTop: 4 }}>
              {x.place ? `المكان: ${x.place} • ` : ''}
              روح اعمل اسكان للـ QR{dl ? ` قبل الساعة ${dl}` : ''} علشان متتأخرش!
            </small>
          </div>
        );
      })}

      <div className="gap" style={{ marginBottom: 10 }}>
        <button className="btn big hero-scan" style={{ flex: 2, minWidth: 190 }} disabled={isOffline} onClick={() => setScan(true)}>
          <Icon name="qr" size={21} /> {isOffline ? 'مسح QR يحتاج إنترنت' : 'مسح QR حضور / انصراف'}
        </button>
        <button className="btn ghost big-id-btn" onClick={onOpenCard}>
          <Icon name="card" size={20} /> كارنيهي {isOffline ? '(Offline)' : ''}
        </button>
      </div>

      {scan && (
        <Scanner
          say={say}
          onLockedLate={dayId => { setScan(false); requestLateEntry(dayId); }}
          onClose={() => { setScan(false); load(true); }}
        />
      )}

      <div className="stats">
        <div><b>{totalPts}</b>نقاط ({tier.icon} {tier.label})</div>
        <div><b>{att}</b>مرات الحضور</div>
        <div><b>{totalHrs}</b>ساعات التطوع</div>
      </div>

      {up.length > 0 && (
        <div className="card">
          <div className="row" style={{ paddingTop: 0 }}>
            <b className="gap"><Icon name="events" size={16} /> الفاعليات القادمة ({up.length})</b>
          </div>
          {up.map(x => (
            <div className="row" key={x.day_id}>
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
                {x.excuse_reason && <small style={{ display: 'block' }}>سبب الاعتذار: {x.excuse_reason}</small>}
              </div>
              <div className="gap">
                {x.excuse_status === 'approved' && <Tag s="excused" text="تم قبول العذر ✅" />}
                {x.excuse_status === 'pending' && <Tag s="late" text="عذر قيد المراجعة" />}
                {x.excuse_status === 'rejected' && <Tag s="absent" text="العذر مرفوض" />}
                {(!x.excuse_status || x.excuse_status === 'rejected') && (
                  <button className="btn sm ghost" onClick={() => requestExcuse({ ...x, event_name: x.event_name })}>
                    📝 تقديم عذر قبل البداية
                  </button>
                )}
                {!x.excuse_status && <Tag s="comm" text="قادم" />}
              </div>
            </div>
          ))}
        </div>
      )}

      <div className="card">
        <div className="row" style={{ paddingTop: 0 }}>
          <b>سجل الفاعليات والشهادات</b>
          <small>{h.length} يوم</small>
        </div>
        {h.length === 0 && <p className="muted">لا توجد فاعليات مخصصة لك حتى الآن.</p>}
        {h.map((x, i) => (
          <div className="row" key={x.day_id + '_' + i}>
            <div>
              <div className="gap">
                <b>{x.event_name}</b>
                {x.target_scope && x.target_scope !== 'ALL' && (
                  <span className="tag comm">{TARGET_LABELS[x.target_scope] || x.target_scope}</span>
                )}
              </div>
              <small>
                {x.day}
                {x.place ? ' • ' + x.place : ''}
                {x.scanned_at ? ' • دخول: ' + fmtTime(x.scanned_at) : ''}
                {x.checked_out_at ? ' • انصراف: ' + fmtTime(x.checked_out_at) : ''}
                {Number(x.hours) > 0 ? ` • (${x.hours} س)` : ''}
              </small>
              {x.excuse_reason && <small>العذر: {x.excuse_reason}</small>}
              {x.late_reason && <small>سبب التأخير المعتمد: {x.late_reason}</small>}
            </div>
            <div className="gap">
              <Tag
                s={x.status === 'late' ? (x.late_excused ? 'excused' : 'late') : x.status}
                text={x.status === 'late' ? (x.late_excused ? 'متأخر بعذر' : 'متأخر بدون عذر (خصم 3ن)') : undefined}
              />
              {x.certificate_enabled && (x.status === 'present' || x.status === 'late') && (
                <button className="btn sm gold-btn" onClick={() => setCert(x)}>
                  <Icon name="cert" size={14} /> شهادة
                </button>
              )}
              {x.late_request_status === 'pending' && <Tag s="late" text="طلب دخول متأخر معلق" />}
              {x.excuse_status === 'pending' && <Tag s="late" text="عذر قيد المراجعة" />}
              {x.excuse_status === 'rejected' && <Tag s="absent" text="العذر مرفوض" />}
              {x.status === 'open' && (!x.start_time || cairoTimeNow() < String(x.start_time)) && x.excuse_status !== 'pending' && (
                <button className="btn sm ghost" onClick={() => requestExcuse(x)}>تقديم عذر</button>
              )}
            </div>
          </div>
        ))}
      </div>
    </div>
  );
}

function Scanner({ say, onClose, onLockedLate }) {
  useEffect(() => {
    let sc, done = false;
    (async () => {
      const { Html5Qrcode } = await import('html5-qrcode');
      sc = new Html5Qrcode('reader');
      try {
        await sc.start({ facingMode: 'environment' }, { fps: 12, qrbox: 220 }, async t => {
          if (done) return;
          done = true;
          try { await sc.stop(); } catch {}
          const { data, error } = await sb.rpc('scan', { p_token: t, p_device_id: getDeviceId() });
          if (error) {
            if (error.message && error.message.startsWith('LATE_LOCKED:')) {
              onLockedLate(error.message.split('LATE_LOCKED:')[1].trim());
              return;
            }
            say(error.message);
          } else if (data === 'checked_out') say('تم تسجيل انصرافك وحساب ساعاتك ✅');
          else if (data === 'late') say('تم تسجيل الحضور (متأخر) ⏱️');
          else say('تم تسجيل حضورك بنجاح ✅');
          onClose();
        }, () => {});
      } catch {
        say('تعذر فتح الكاميرا، تأكد من السماح بالوصول إليها');
        onClose();
      }
    })();
    return () => { done = true; try { sc && sc.isScanning && sc.stop(); } catch {} };
  }, [say, onClose, onLockedLate]);

  return (
    <Portal>
      <div className="modal">
        <h3>وجّه الكاميرا نحو كود QR</h3>
        <div className="qr-frame"><div id="reader" /></div>
        <button className="btn ghost" onClick={onClose}>إلغاء</button>
      </div>
    </Portal>
  );
}

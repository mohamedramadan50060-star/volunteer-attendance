import { useEffect, useState, useCallback, useRef } from 'react';
import { sb } from '../lib/supabase';
import { REACTIONS, TARGET_LABELS, addMinutesToTime, cairoTimeNow, fmt, fmtClock, fmtTime, formatRemaining, getDeviceId, getTier, isEvaluated, isNotExpired, today, triggerPush } from './utils';
import { Tag, Portal } from './ui';
import { Icon } from './Icons';
import { CertificateModal } from './CertificateModal';
import { CalendarSection } from './CalendarSection';

export function Home({ say, me, alerts, onGoAdmin, onGoTab, ask, onOpenCard, onData, isOffline, cachedHist, cachedUp, cachedBroadcasts, dataLoadedAt, autoScanTick, onReactBroadcast, liveTick = 0, bdaySoon = [], showBdayBanner = false, onOpenBday, onDismissBday }) {
  const [h, setH] = useState(cachedHist || []);
  const [up, setUp] = useState(cachedUp || []);
  const [bc, setBc] = useState(cachedBroadcasts || []);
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

  useEffect(() => {
    if (Array.isArray(cachedBroadcasts)) setBc(cachedBroadcasts);
  }, [cachedBroadcasts]);

  const load = useCallback(async (force = false) => {
    if (typeof navigator !== 'undefined' && !navigator.onLine) return;
    if (!force && dataLoadedAt && Date.now() - dataLoadedAt < 4000) return;
    const [{ data: hist }, { data: upcoming }, { data: broadcasts }] = await Promise.all([
      sb.rpc('my_history'),
      sb.rpc('my_upcoming'),
      sb.rpc('my_broadcasts')
    ]);
    const list = hist || [];
    const upList = upcoming || [];
    const bcList = Array.isArray(broadcasts) ? broadcasts : [];
    setH(list);
    setUp(upList);
    setBc(bcList);
    if (onData) onData(list, upList, bcList);
  }, [onData, dataLoadedAt]);

  useEffect(() => { load(liveTick > 0); }, [load, liveTick]);

  const activeBc = bc.filter(b => isNotExpired(b.expires_at));
  const evaluated = isEvaluated(me);
  const att = h.filter(x => x.status === 'present' || x.status === 'late').length;
  const totalAbsent = evaluated ? h.filter(x => x.status === 'absent').length : 0;
  const totalHrs = h.reduce((acc, x) => acc + Number(x.hours || 0), 0).toFixed(1);
  const totalPts = evaluated ? h.reduce((acc, x) => acc + Number(x.points || 0), 0) : 0;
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

      {showBdayBanner && bdaySoon.length > 0 && me.role !== 'member' && (
        <div className="card warn row">
          <div className="gap">
            <Icon name="cake" />
            <div>
              <b>🎂 أعياد ميلاد قريبة ({bdaySoon.length})</b>
              <small>
                {bdaySoon.slice(0, 3).map(b => `${b.name} (${b.days_until === 0 ? 'اليوم 🎉' : 'بكرة 🎁'})`).join(' • ')}
              </small>
            </div>
          </div>
          <div className="gap">
            <button type="button" className="btn sm" onClick={() => (onOpenBday ? onOpenBday() : (onGoTab && onGoTab('birthdays')))}>عرض</button>
            {onDismissBday && (
              <button type="button" className="btn sm ghost" onClick={onDismissBday} title="إخفاء التذكير">✓</button>
            )}
          </div>
        </div>
      )}

      {evaluated && totalAbsent >= 3 && (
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

      {activeBc.length > 0 && (
        <div id="broadcasts-section" className="card">
          <div className="row" style={{ paddingTop: 0 }}>
            <b className="gap"><Icon name="bell" size={17} /> 📢 رسائل وتنبيهات الإدارة ({activeBc.length})</b>
            <small>تفاعل بالريأكت 👇</small>
          </div>
          {activeBc.map(b => {
            const counts = b.reactions || {};
            return (
              <div className={`broadcast-card ${!b.is_read ? 'unread' : ''}`} key={b.id}>
                <div className="row" style={{ paddingTop: 0, borderBottom: 0 }}>
                  <div>
                    <div className="gap">
                      <b>{b.title}</b>
                      <span className="tag comm">{TARGET_LABELS[b.target_scope] || b.target_scope}</span>
                      {b.expires_at && <Tag s="gold" text={`⏳ ${formatRemaining(b.expires_at)}`} />}
                    </div>
                    <small>
                      من: {b.sender_name || 'الإدارة'} • {fmt(b.created_at)}
                      {b.updated_at && b.updated_at !== b.created_at ? ' • معدّلة' : ''}
                    </small>
                  </div>
                </div>
                <p style={{ margin: '8px 0 4px', whiteSpace: 'pre-line', lineHeight: 1.65, fontSize: '.9rem', color: '#142b47' }}>
                  {b.body}
                </p>
                <div className="react-bar">
                  {REACTIONS.map(r => {
                    const cnt = Number(counts[r.key] || 0);
                    const mine = b.my_reaction === r.key;
                    return (
                      <button
                        key={r.key}
                        type="button"
                        disabled={isOffline}
                        className={'react-btn ' + (mine ? 'on' : '')}
                        title={r.label}
                        onClick={() => onReactBroadcast && onReactBroadcast(b.id, r.key, b.notification_id)}
                      >
                        <span>{r.emoji}</span>
                        <span>{r.label}</span>
                        {cnt > 0 && <b>{cnt}</b>}
                      </button>
                    );
                  })}
                </div>
              </div>
            );
          })}
        </div>
      )}

      <CalendarSection up={up} say={say} ask={ask} reload={() => load(true)} isOffline={isOffline} />

      <div id="history-section" className="card">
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
  const refs = useRef({ say, onClose, onLockedLate });
  refs.current = { say, onClose, onLockedLate };

  useEffect(() => {
    let sc = null, done = false, cancelled = false;
    (async () => {
      const { Html5Qrcode } = await import('html5-qrcode');
      if (cancelled) return;
      sc = new Html5Qrcode('reader');
      try {
        await sc.start({ facingMode: 'environment' }, { fps: 12, qrbox: 220 }, async t => {
          if (done || cancelled) return;
          done = true;
          try { await sc.stop(); } catch {}
          const { data, error } = await sb.rpc('scan', { p_token: t, p_device_id: getDeviceId() });
          if (cancelled) return;
          if (error) {
            if (error.message && error.message.startsWith('LATE_LOCKED:')) {
              refs.current.onLockedLate(error.message.split('LATE_LOCKED:')[1].trim());
              return;
            }
            refs.current.say(error.message);
          } else if (data === 'checked_out') refs.current.say('تم تسجيل انصرافك وحساب ساعاتك ✅');
          else if (data === 'late') refs.current.say('تم تسجيل الحضور (متأخر) ⏱️');
          else refs.current.say('تم تسجيل حضورك بنجاح ✅');
          refs.current.onClose();
        }, () => {});
        if (cancelled) { try { if (sc.isScanning) await sc.stop(); } catch {} }
      } catch {
        if (!cancelled) {
          refs.current.say('تعذر فتح الكاميرا، تأكد من السماح بالوصول إليها');
          refs.current.onClose();
        }
      }
    })();
    return () => {
      cancelled = true;
      done = true;
      try { if (sc && sc.isScanning) sc.stop().catch(() => {}); } catch {}
    };
  }, []);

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

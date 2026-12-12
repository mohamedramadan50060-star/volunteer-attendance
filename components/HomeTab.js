import { useEffect, useState, useCallback } from 'react';
import { sb } from '../lib/supabase';
import { TARGET_LABELS, fmtTime, getDeviceId, getTier } from './utils';
import { Tag } from './ui';
import { Icon } from './Icons';
import { CertificateModal } from './CertificateModal';

export function Home({ say, me, alerts, onGoAdmin, ask, onOpenCard, onStats }) {
  const [h, setH] = useState([]);
  const [up, setUp] = useState([]);
  const [scan, setScan] = useState(false);
  const [cert, setCert] = useState(null);

  const load = useCallback(async () => {
    const [{ data: hist }, { data: upcoming }] = await Promise.all([
      sb.rpc('my_history'),
      sb.rpc('my_upcoming')
    ]);
    const list = hist || [];
    setH(list);
    setUp(upcoming || []);
    if (onStats) {
      const attended = list.filter(x => x.status === 'present' || x.status === 'late').length;
      const hours = list.reduce((a, x) => a + Number(x.hours || 0), 0).toFixed(1);
      const points = list.reduce((a, x) => a + Number(x.points || 0), 0);
      onStats({ attended, hours, points });
    }
  }, [onStats]);

  useEffect(() => { load(); }, [load]);

  const att = h.filter(x => x.status === 'present' || x.status === 'late').length;
  const totalHrs = h.reduce((acc, x) => acc + Number(x.hours || 0), 0).toFixed(1);
  const totalPts = h.reduce((acc, x) => acc + Number(x.points || 0), 0);
  const tier = getTier(totalPts);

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
        say('تم إرسال طلب العذر للمراجعة ✅');
        load();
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
              <small>طلبات انضمام أو أعذار أو حسابات بانتظار المراجعة</small>
            </div>
          </div>
          <button className="btn sm" onClick={onGoAdmin}>مراجعة</button>
        </div>
      )}

      <div className="gap" style={{ marginBottom: 10 }}>
        <button className="btn big hero-scan" style={{ flex: 2, minWidth: 190 }} onClick={() => setScan(true)}>
          <Icon name="qr" size={21} /> مسح QR حضور / انصراف
        </button>
        <button className="btn ghost big-id-btn" onClick={onOpenCard}>
          <Icon name="card" size={20} /> كارنيهي
        </button>
      </div>

      {scan && <Scanner say={say} onClose={() => { setScan(false); load(); }} />}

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
                  {x.late_time ? ' • ⏰ تأخير بعد ' + String(x.late_time).slice(0, 5) : ''}
                </small>
              </div>
              <Tag s="comm" text="قادم" />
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
            </div>
            <div className="gap">
              <Tag s={x.status} />
              {(x.status === 'present' || x.status === 'late') && (
                <button className="btn sm gold-btn" onClick={() => setCert(x)}>
                  <Icon name="cert" size={14} /> شهادة
                </button>
              )}
              {x.excuse_status === 'pending' && <Tag s="late" text="عذر قيد المراجعة" />}
              {x.excuse_status === 'rejected' && <Tag s="absent" text="العذر مرفوض" />}
              {(x.status === 'open' || x.status === 'absent') && x.excuse_status !== 'pending' && (
                <button className="btn sm ghost" onClick={() => requestExcuse(x)}>تقديم عذر</button>
              )}
            </div>
          </div>
        ))}
      </div>
    </div>
  );
}

function Scanner({ say, onClose }) {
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
          if (error) say(error.message);
          else if (data === 'checked_out') say('تم تسجيل انصرافك وحساب ساعاتك ✅');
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
  }, [say, onClose]);

  return (
    <div className="modal">
      <h3>وجّه الكاميرا نحو كود QR</h3>
      <div className="qr-frame"><div id="reader" /></div>
      <button className="btn ghost" onClick={onClose}>إلغاء</button>
    </div>
  );
}

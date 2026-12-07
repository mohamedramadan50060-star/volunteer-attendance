import { useEffect, useState, useCallback } from 'react';
import { sb } from '../lib/supabase';
import { TARGET_LABELS, fmtTime, getDeviceId } from './utils';
import { Tag } from './ui';
import { Icon } from './Icons';

export function Home({ say, me, alerts, onGoAdmin, ask }) {
  const [h, setH] = useState([]);
  const [scan, setScan] = useState(false);

  const load = useCallback(() => {
    sb.rpc('my_history').then(({ data }) => setH(data || []));
  }, []);

  useEffect(() => { load(); }, [load]);

  const att = h.filter(x => x.status === 'present' || x.status === 'late').length;
  const abs = h.filter(x => x.status === 'absent').length;
  const totalHrs = h.reduce((acc, x) => acc + Number(x.hours || 0), 0).toFixed(1);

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
      {me.role === 'high_board' && alerts > 0 && (
        <div className="card warn row">
          <div className="gap">
            <Icon name="bell" />
            <div>
              <b>يوجد {alerts} طلب معلق</b>
              <small>طلبات انضمام جديدة أو حسابات تنتظر المراجعة</small>
            </div>
          </div>
          <button className="btn sm" onClick={onGoAdmin}>مراجعة</button>
        </div>
      )}

      <button className="btn big hero-scan" onClick={() => setScan(true)}>
        <Icon name="qr" size={22} /> تسجيل الحضور أو الانصراف عبر QR
      </button>

      {scan && <Scanner say={say} onClose={() => { setScan(false); load(); }} />}

      <div className="stats">
        <div><b>{att}</b>مرات الحضور</div>
        <div><b>{abs}</b>مرات الغياب</div>
        <div><b>{totalHrs}</b>ساعات التطوع</div>
      </div>

      <div className="card">
        <div className="row" style={{ paddingTop: 0 }}>
          <b>سجل الفاعليات والحضور</b>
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
        await sc.start({ facingMode: 'environment' }, { fps: 12, qrbox: 240 }, async t => {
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

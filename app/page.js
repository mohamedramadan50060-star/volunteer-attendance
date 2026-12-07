'use client';
import { useEffect, useState, useCallback } from 'react';
import { sb } from '../lib/supabase';
import { dig } from '../components/utils';
import { Dialog } from '../components/ui';
import { Icon } from '../components/Icons';
import { Auth, LinkNid } from '../components/AuthScreens';
import { Home } from '../components/HomeTab';
import { Dashboard } from '../components/DashboardTab';
import { Events } from '../components/EventsTab';
import { Report } from '../components/ReportTab';
import { Admin } from '../components/AdminTab';
import { Me } from '../components/MeTab';

export default function App() {
  const [s, setS] = useState(undefined);
  const [me, setMe] = useState(null);
  const [req, setReq] = useState(null);
  const [pendingNid, setPendingNid] = useState('');
  const [alerts, setAlerts] = useState(0);
  const [tab, setTab] = useState('home');
  const [msg, setMsg] = useState('');
  const [modal, setModal] = useState(null);

  const say = useCallback(m => {
    setMsg(m);
    setTimeout(() => setMsg(''), 4000);
  }, []);

  const ask = useCallback(cfg => setModal(cfg), []);

  const loadAlerts = useCallback(async role => {
    if (role !== 'high_board') return setAlerts(0);
    const [{ count: rCount }, { count: pCount }, { count: eCount }] = await Promise.all([
      sb.from('registration_requests').select('*', { count: 'exact', head: true }).eq('status', 'pending'),
      sb.from('profiles').select('*', { count: 'exact', head: true }).eq('status', 'pending'),
      sb.from('excuse_requests').select('*', { count: 'exact', head: true }).eq('status', 'pending')
    ]);
    setAlerts((rCount || 0) + (pCount || 0) + (eCount || 0));
  }, []);

  const load = useCallback(async ss => {
    if (!ss) { setMe(null); setReq(null); setAlerts(0); return; }
    const { data } = await sb.from('profiles').select('*').eq('id', ss.user.id).maybeSingle();
    if (data) {
      setMe(data);
      setReq(null);
      loadAlerts(data.role);
    } else {
      const { data: rr } = await sb.from('registration_requests').select('*').eq('id', ss.user.id).maybeSingle();
      setReq(rr || null);
      setMe(false);
    }
  }, [loadAlerts]);

  useEffect(() => {
    sb.auth.getSession().then(({ data }) => { setS(data.session); load(data.session); });
    const { data: l } = sb.auth.onAuthStateChange((_, x) => { setS(x); load(x); });
    return () => l.subscription.unsubscribe();
  }, [load]);

  const out = (
    <button className="btn ghost" onClick={() => sb.auth.signOut()}>
      <Icon name="logout" size={16} /> تسجيل الخروج
    </button>
  );

  const fixPendingNid = () => {
    ask({
      type: 'prompt',
      title: 'تعديل الرقم القومي',
      defaultValue: me.national_id,
      placeholder: 'أدخل 14 رقم بالضبط',
      confirmText: 'حفظ التعديل',
      onConfirm: async val => {
        const clean = dig(val);
        if (!/^\d{14}$/.test(clean)) return say('الرقم القومي لازم 14 رقم');
        const { error } = await sb.rpc('update_national_id', { p_target_id: me.id, p_new_nid: clean });
        if (error) return say(error.message);
        say('تم تعديل الرقم القومي ✅');
        load(s);
      }
    });
  };

  let body;
  if (s === undefined || (s && me === null)) {
    body = <p className="center muted">جاري التحميل…</p>;
  } else if (!s) {
    body = <Auth say={say} onNeedRequest={nid => setPendingNid(nid)} onDone={() => sb.auth.getSession().then(({ data }) => load(data.session))} />;
  } else if (me === false) {
    if (req && req.status === 'pending') {
      body = (
        <div className="center card anim-up" style={{ padding: 22 }}>
          <img src="/logo.png" alt="" className="logo-hero" />
          <h3>طلب انضمامك قيد المراجعة</h3>
          <p className="muted">
            رقمك القومي غير مضاف في قاعدة البيانات الحالية، وتم إرسال بياناتك (<b>{req.name}</b> — لجنة <b>{req.committee}</b>) للـ High Board لإضافتك وقبول عضويتك.
          </p>
          {out}
        </div>
      );
    } else if (req && req.status === 'rejected') {
      body = (
        <div className="center card anim-up" style={{ padding: 22 }}>
          <img src="/logo.png" alt="" className="logo-hero" />
          <h3>تم رفض طلب الانضمام</h3>
          <p className="muted">تواصل مع الـ High Board للمراجعة.</p>
          {out}
        </div>
      );
    } else {
      body = <LinkNid say={say} out={out} initialNid={pendingNid} onDone={() => load(s)} />;
    }
  } else if (me.status !== 'approved') {
    body = (
      <div className="center card anim-up" style={{ padding: 22 }}>
        <img src="/logo.png" alt="" className="logo-hero" />
        <h3>{me.status === 'rejected' ? 'تم رفض طلبك' : 'حسابك قيد المراجعة'}</h3>
        <p className="muted">
          {me.status === 'rejected' ? 'تواصل مع الـ High Board.' : 'سيتم تفعيل حسابك بعد موافقة الـ High Board.'}
        </p>
        <p style={{ fontSize: '.85rem' }}>الرقم القومي المسجل: <b>{me.national_id}</b></p>
        <div className="gap" style={{ justifyContent: 'center' }}>
          <button className="btn sm ghost" onClick={fixPendingNid}>تعديل الرقم القومي</button>
          {out}
        </div>
      </div>
    );
  } else {
    const staff = me.role !== 'member';
    const hb = me.role === 'high_board';
    const tabs = [
      ['home', 'home', 'الرئيسية'],
      ...(staff ? [['dash', 'dash', 'الداشبورد'], ['events', 'events', 'الفاعليات'], ['report', 'report', 'الحضور']] : []),
      ...(hb ? [['admin', 'admin', 'الإدارة', alerts]] : []),
      ['me', 'me', 'حسابي']
    ];
    body = <>
      <main>
        {tab === 'home' && <Home say={say} me={me} alerts={alerts} onGoAdmin={() => setTab('admin')} ask={ask} />}
        {tab === 'dash' && staff && <Dashboard say={say} me={me} onGoAdmin={() => setTab('admin')} />}
        {tab === 'events' && staff && <Events say={say} me={me} ask={ask} />}
        {tab === 'report' && staff && <Report say={say} me={me} ask={ask} />}
        {tab === 'admin' && hb && <Admin say={say} onChanged={loadAlerts} ask={ask} />}
        {tab === 'me' && <Me me={me} say={say} reload={() => load(s)} out={out} />}
      </main>
      <nav>
        {tabs.map(([k, ic, t, b]) => (
          <button key={k} className={tab === k ? 'on' : ''} onClick={() => setTab(k)}>
            {b > 0 && <span className="badge">{b}</span>}
            <Icon name={ic} size={19} />
            <span>{t}</span>
          </button>
        ))}
      </nav>
    </>;
  }

  return <>
    <header>
      <div className="brand">
        <img src="/logo.png" alt="logo" />
        <div>
          <b>فريق المتطوعين</b>
          <small>اتحاد طلاب جامعة الإسكندرية</small>
        </div>
      </div>
      {me && me.status === 'approved' && (
        <span className={'tag comm ' + (me.role === 'high_board' ? 'hb' : '')}>
          {me.committee || (me.role === 'high_board' ? 'High Board' : me.role)}
        </span>
      )}
    </header>
    {msg && <div className="toast">{msg}</div>}
    <Dialog modal={modal} onClose={() => setModal(null)} />
    {body}
  </>;
}

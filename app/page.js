'use client';
import { useEffect, useState, useCallback, useRef, useMemo } from 'react';
import { sb } from '../lib/supabase';
import { buildMemberNotifications, dig } from '../components/utils';
import { Dialog } from '../components/ui';
import { Icon } from '../components/Icons';
import { Auth, LinkNid } from '../components/AuthScreens';
import { Home } from '../components/HomeTab';
import { Dashboard } from '../components/DashboardTab';
import { Events } from '../components/EventsTab';
import { Report } from '../components/ReportTab';
import { Admin } from '../components/AdminTab';
import { Me } from '../components/MeTab';
import { IdCardModal } from '../components/IdCardModal';
import { SideDrawer } from '../components/SideDrawer';
import { NotificationsModal } from '../components/NotificationsModal';
import { SplashScreen } from '../components/SplashScreen';

export default function App() {
  const [s, setS] = useState(undefined);
  const [me, setMe] = useState(null);
  const [req, setReq] = useState(null);
  const [pendingNid, setPendingNid] = useState('');
  const [alerts, setAlerts] = useState(0);
  const [histData, setHistData] = useState([]);
  const [upData, setUpData] = useState([]);
  const [tick, setTick] = useState(0);
  const [tab, setTab] = useState('home');
  const [msg, setMsg] = useState('');
  const [modal, setModal] = useState(null);
  const [showCard, setShowCard] = useState(false);
  const [drawer, setDrawer] = useState(false);
  const [notifOpen, setNotifOpen] = useState(false);
  const [readIds, setReadIds] = useState([]);
  const [installPrompt, setInstallPrompt] = useState(null);
  const [isInstalled, setIsInstalled] = useState(false);
  const [notifState, setNotifState] = useState('default');
  const [showSplash, setShowSplash] = useState(true);
  const swRegRef = useRef(null);

  const say = useCallback(m => {
    setMsg(m);
    setTimeout(() => setMsg(''), 4000);
  }, []);

  const ask = useCallback(cfg => setModal(cfg), []);

  useEffect(() => {
    if (typeof window === 'undefined') return;
    const standalone = window.matchMedia('(display-mode: standalone)').matches || window.navigator.standalone === true;
    setIsInstalled(standalone);
    if ('Notification' in window) setNotifState(Notification.permission);
    try {
      if (sessionStorage.getItem('va_splashed')) setShowSplash(false);
      else sessionStorage.setItem('va_splashed', '1');
      const saved = JSON.parse(localStorage.getItem('va_read_notifs') || '[]');
      if (Array.isArray(saved)) setReadIds(saved);
    } catch {}

    if ('serviceWorker' in navigator) {
      navigator.serviceWorker.register('/sw.js').then(reg => {
        swRegRef.current = reg;
      }).catch(() => {});
    }

    const onPrompt = e => { e.preventDefault(); setInstallPrompt(e); };
    const onInstalled = () => { setIsInstalled(true); setInstallPrompt(null); say('تم تثبيت التطبيق بنجاح ✅'); };
    window.addEventListener('beforeinstallprompt', onPrompt);
    window.addEventListener('appinstalled', onInstalled);

    const timer = setInterval(() => setTick(t => t + 1), 60000);
    return () => {
      window.removeEventListener('beforeinstallprompt', onPrompt);
      window.removeEventListener('appinstalled', onInstalled);
      clearInterval(timer);
    };
  }, [say]);

  const handleInstall = async () => {
    if (isInstalled) return say('التطبيق مثبّت بالفعل ✅');
    if (installPrompt) {
      installPrompt.prompt();
      const res = await installPrompt.userChoice;
      if (res.outcome === 'accepted') setInstallPrompt(null);
      return;
    }
    const isIos = /iphone|ipad|ipod/i.test(navigator.userAgent || '');
    ask({
      type: 'confirm',
      title: isIos ? 'تثبيت التطبيق على iPhone' : 'تثبيت التطبيق على الموبايل',
      body: isIos
        ? 'اضغط على زر المشاركة (Share ⬆️) أسفل متصفح Safari ثم اختر "إضافة إلى الشاشة الرئيسية" (Add to Home Screen).'
        : 'من قائمة المتصفح (⋮) بالأعلى اختر "تثبيت التطبيق" أو "إضافة إلى الشاشة الرئيسية" (Install App / Add to Home Screen).',
      confirmText: 'فهمت'
    });
  };

  const handleEnableNotifs = async () => {
    if (typeof window === 'undefined' || !('Notification' in window)) {
      const isIos = /iphone|ipad|ipod/i.test(navigator.userAgent || '');
      return ask({
        type: 'confirm',
        title: 'تفعيل الإشعارات',
        body: isIos
          ? 'على iPhone (iOS 16.4+) يجب أولاً تثبيت التطبيق على الشاشة الرئيسية من Safari (Share ⬆️ ← Add to Home Screen)، ثم فتحه وتفعيل الإشعارات.'
          : 'المتصفح الحالي لا يدعم إشعارات الويب، جرّب Chrome أو Safari المحدث.',
        confirmText: 'حسناً'
      });
    }
    if (Notification.permission === 'denied') {
      return say('الإشعارات محظورة — افتح إعدادات الموقع في المتصفح واسمح بالإشعارات');
    }
    const perm = await Notification.requestPermission();
    setNotifState(perm);
    if (perm === 'granted') {
      say('تم تفعيل الإشعارات بنجاح 🔔');
      const title = 'فريق المتطوعين';
      const opts = { body: 'تم تفعيل الإشعارات والتذكير التلقائي للفاعليات 🔔', icon: '/icon-192.png', dir: 'rtl', lang: 'ar' };
      try {
        const reg = swRegRef.current || await navigator.serviceWorker?.ready;
        if (reg && reg.showNotification) await reg.showNotification(title, opts);
        else new Notification(title, opts);
      } catch {}
    } else {
      say('لم يتم منح إذن الإشعارات');
    }
  };

  const loadAlerts = useCallback(async role => {
    if (role !== 'high_board') return setAlerts(0);
    const [{ count: rCount }, { count: pCount }, { count: eCount }, { count: lCount }] = await Promise.all([
      sb.from('registration_requests').select('*', { count: 'exact', head: true }).eq('status', 'pending'),
      sb.from('profiles').select('*', { count: 'exact', head: true }).eq('status', 'pending'),
      sb.from('excuse_requests').select('*', { count: 'exact', head: true }).eq('status', 'pending'),
      sb.from('late_requests').select('*', { count: 'exact', head: true }).eq('status', 'pending')
    ]);
    setAlerts((rCount || 0) + (pCount || 0) + (eCount || 0) + (lCount || 0));
  }, []);

  const load = useCallback(async ss => {
    if (!ss) { setMe(null); setReq(null); setAlerts(0); setHistData([]); setUpData([]); return; }
    const { data } = await sb.from('profiles').select('*').eq('id', ss.user.id).maybeSingle();
    if (data) {
      setMe(data);
      setReq(null);
      loadAlerts(data.role);
      if (data.status === 'approved') {
        const [{ data: h }, { data: u }] = await Promise.all([sb.rpc('my_history'), sb.rpc('my_upcoming')]);
        setHistData(h || []);
        setUpData(u || []);
      }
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

  const approved = !!(me && me.status === 'approved');
  const notifications = useMemo(
    () => (approved ? buildMemberNotifications(me, histData, upData) : []),
    [approved, me, histData, upData, tick]
  );
  const unreadCount = useMemo(
    () => notifications.filter(n => !readIds.includes(n.id)).length,
    [notifications, readIds]
  );

  useEffect(() => {
    if (!approved || typeof window === 'undefined' || !('Notification' in window) || Notification.permission !== 'granted') return;
    let pushed = [];
    try { pushed = JSON.parse(localStorage.getItem('va_notified_keys') || '[]'); } catch {}
    const fresh = notifications.filter(n => !pushed.includes(n.id) && n.kind !== 'info' || (!pushed.includes(n.id) && n.id.startsWith('rem_')));
    if (fresh.length === 0) return;

    (async () => {
      const next = [...pushed];
      for (const n of fresh.slice(0, 3)) {
        next.push(n.id);
        try {
          const reg = swRegRef.current || await navigator.serviceWorker?.ready;
          const opts = { body: n.body, icon: '/icon-192.png', dir: 'rtl', lang: 'ar', tag: n.id };
          if (reg && reg.showNotification) await reg.showNotification(n.title, opts);
          else new Notification(n.title, opts);
        } catch {}
      }
      try { localStorage.setItem('va_notified_keys', JSON.stringify(next.slice(-100))); } catch {}
    })();
  }, [approved, notifications]);

  const markAllRead = () => {
    const ids = Array.from(new Set([...readIds, ...notifications.map(n => n.id)]));
    setReadIds(ids);
    try { localStorage.setItem('va_read_notifs', JSON.stringify(ids.slice(-200))); } catch {}
  };

  const myStats = useMemo(() => {
    const attended = histData.filter(x => x.status === 'present' || x.status === 'late').length;
    const hours = histData.reduce((a, x) => a + Number(x.hours || 0), 0).toFixed(1);
    const points = histData.reduce((a, x) => a + Number(x.points || 0), 0);
    return { attended, hours, points };
  }, [histData]);

  const onHomeData = useCallback((h, u) => {
    setHistData(h);
    setUpData(u);
  }, []);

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

  const staff = approved && me.role !== 'member';
  const hb = approved && me.role === 'high_board';
  const allTabs = approved ? [
    ['home', 'home', 'الرئيسية'],
    ...(staff ? [['dash', 'dash', 'الداشبورد'], ['events', 'events', 'الفاعليات'], ['report', 'report', 'الحضور']] : []),
    ...(hb ? [['admin', 'admin', 'الإدارة', alerts]] : []),
    ['me', 'me', 'حسابي']
  ] : [];

  let body;
  if (s === undefined || (s && me === null)) {
    body = <p className="center muted">جاري التحميل…</p>;
  } else if (!s) {
    body = <Auth say={say} onNeedRequest={nid => setPendingNid(nid)} onDone={() => sb.auth.getSession().then(({ data }) => load(data.session))} />;
  } else if (me === false) {
    if (req && req.status === 'pending') {
      body = (
        <div className="center card anim-up" style={{ padding: 20 }}>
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
        <div className="center card anim-up" style={{ padding: 20 }}>
          <img src="/logo.png" alt="" className="logo-hero" />
          <h3>تم رفض طلب الانضمام</h3>
          <p className="muted">تواصل مع الـ High Board للمراجعة.</p>
          {out}
        </div>
      );
    } else {
      body = <LinkNid say={say} out={out} initialNid={pendingNid} onDone={() => load(s)} />;
    }
  } else if (!approved) {
    body = (
      <div className="center card anim-up" style={{ padding: 20 }}>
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
    body = <>
      <main>
        {tab === 'home' && (
          <Home
            say={say}
            me={me}
            alerts={alerts}
            onGoAdmin={() => setTab('admin')}
            ask={ask}
            onOpenCard={() => setShowCard(true)}
            onData={onHomeData}
          />
        )}
        {tab === 'dash' && staff && <Dashboard say={say} me={me} onGoAdmin={() => setTab('admin')} />}
        {tab === 'events' && staff && <Events say={say} me={me} ask={ask} />}
        {tab === 'report' && staff && <Report say={say} me={me} ask={ask} />}
        {tab === 'admin' && hb && <Admin say={say} onChanged={loadAlerts} ask={ask} />}
        {tab === 'me' && <Me me={me} say={say} reload={() => load(s)} out={out} />}
      </main>
      <nav>
        {allTabs.map(([k, ic, t, b]) => (
          <button key={k} className={tab === k ? 'on' : ''} onClick={() => setTab(k)}>
            {b > 0 && <span className="badge">{b}</span>}
            <Icon name={ic} size={18} />
            <span>{t}</span>
          </button>
        ))}
      </nav>
    </>;
  }

  return <>
    {showSplash && <SplashScreen onDone={() => setShowSplash(false)} />}
    <header>
      <div className="brand">
        <button type="button" className="icon-btn" onClick={() => setDrawer(true)} aria-label="فتح القائمة الجانبية">
          <Icon name="menu" size={20} />
        </button>
        <img src="/logo.png" alt="logo" className="logo-badge" />
        <div>
          <b>فريق المتطوعين</b>
          <small>اتحاد طلاب جامعة الإسكندرية</small>
        </div>
      </div>
      {approved && (
        <div className="gap" style={{ flexWrap: 'nowrap' }}>
          <button
            type="button"
            className="icon-btn bell-btn"
            onClick={() => setNotifOpen(true)}
            aria-label="الإشعارات"
          >
            <Icon name="bell" size={18} />
            {unreadCount > 0 && <span className="bell-dot">{unreadCount}</span>}
          </button>
          <button
            type="button"
            className={'tag comm ' + (me.role === 'high_board' ? 'hb' : '')}
            style={{ border: 0, cursor: 'pointer' }}
            onClick={() => setShowCard(true)}
          >
            🪪 {me.committee || (me.role === 'high_board' ? 'High Board' : me.role)}
          </button>
        </div>
      )}
    </header>
    {msg && <div className="toast">{msg}</div>}
    <Dialog modal={modal} onClose={() => setModal(null)} />
    {showCard && approved && <IdCardModal me={me} stats={myStats} onClose={() => setShowCard(false)} />}
    <NotificationsModal
      open={notifOpen}
      onClose={() => setNotifOpen(false)}
      items={notifications}
      readIds={readIds}
      onMarkAllRead={markAllRead}
    />
    <SideDrawer
      open={drawer}
      onClose={() => setDrawer(false)}
      me={approved ? me : null}
      stats={myStats}
      tabs={allTabs}
      activeTab={tab}
      onSelectTab={setTab}
      onOpenCard={() => setShowCard(true)}
      canInstall={!!installPrompt}
      isInstalled={isInstalled}
      onInstall={handleInstall}
      notifState={notifState}
      onEnableNotifs={handleEnableNotifs}
      onSignOut={() => sb.auth.signOut()}
    />
    {body}
  </>;
}

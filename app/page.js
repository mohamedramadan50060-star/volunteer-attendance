'use client';
import { useEffect, useState, useCallback, useRef, useMemo } from 'react';
import { sb } from '../lib/supabase';
import { buildBirthdayNotification, buildMemberNotifications, dig, getDeviceId, isNotExpired, triggerPush, urlBase64ToUint8Array } from '../components/utils';
import { Dialog } from '../components/ui';
import { Icon } from '../components/Icons';
import { Auth, LinkNid } from '../components/AuthScreens';
import { Home } from '../components/HomeTab';
import { Dashboard } from '../components/DashboardTab';
import { Events } from '../components/EventsTab';
import { Report } from '../components/ReportTab';
import { Admin } from '../components/AdminTab';
import { Birthdays } from '../components/BirthdaysTab';
import { Complaints } from '../components/ComplaintsTab';
import { Stats } from '../components/StatsTab';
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
  const [complaintAlerts, setComplaintAlerts] = useState(0);
  const [bdaySoon, setBdaySoon] = useState([]);
  const [histData, setHistData] = useState([]);
  const [upData, setUpData] = useState([]);
  const [broadcasts, setBroadcasts] = useState([]);
  const [dbNotifs, setDbNotifs] = useState([]);
  const [focusDayId, setFocusDayId] = useState('');
  const [tick, setTick] = useState(0);
  const [liveTick, setLiveTick] = useState(0);
  const [tab, setTab] = useState('home');
  const [msg, setMsg] = useState('');
  const [modal, setModal] = useState(null);
  const [showCard, setShowCard] = useState(false);
  const [drawer, setDrawer] = useState(false);
  const [notifOpen, setNotifOpen] = useState(false);
  const [initialNotifId, setInitialNotifId] = useState(null);
  const [readIds, setReadIds] = useState([]);
  const [dismissedIds, setDismissedIds] = useState([]);
  const [seenBdayId, setSeenBdayId] = useState('');
  const [installPrompt, setInstallPrompt] = useState(null);
  const [isInstalled, setIsInstalled] = useState(false);
  const [notifState, setNotifState] = useState('default');
  const [showSplash, setShowSplash] = useState(true);
  const [isOffline, setIsOffline] = useState(false);
  const [dataLoadedAt, setDataLoadedAt] = useState(0);
  const [autoScanTick, setAutoScanTick] = useState(0);
  const swRegRef = useRef(null);
  const meRef = useRef(null);
  const dbNotifsRef = useRef([]);
  const broadcastsRef = useRef([]);
  const pendingReadIdsRef = useRef(new Set());
  const markAllBeforeRef = useRef(0);
  const lastAuthKeyRef = useRef('__init__');
  const loadingInFlightRef = useRef(null);

  useEffect(() => { meRef.current = me; }, [me]);
  useEffect(() => { dbNotifsRef.current = dbNotifs; }, [dbNotifs]);
  useEffect(() => { broadcastsRef.current = broadcasts; }, [broadcasts]);

  const applyReadOverlay = useCallback(rows => {
    const pSet = pendingReadIdsRef.current;
    const wm = markAllBeforeRef.current;
    return (rows || [])
      .filter(x => isNotExpired(x.expires_at))
      .map(x => {
        const createdMs = x.created_at ? new Date(x.created_at).getTime() : 0;
        const readLocally = pSet.has(x.id) || (wm > 0 && createdMs <= wm);
        return { ...x, fromDb: true, is_read: !!(x.is_read || readLocally) };
      });
  }, []);

  const say = useCallback(m => {
    setMsg(m);
    setTimeout(() => setMsg(''), 4000);
  }, []);

  const ask = useCallback(cfg => setModal(cfg), []);

  const syncPushSubscription = useCallback(async () => {
    try {
      const vapid = process.env.NEXT_PUBLIC_VAPID_PUBLIC_KEY;
      if (!vapid || typeof window === 'undefined' || !('Notification' in window) || Notification.permission !== 'granted') return false;
      if (!('serviceWorker' in navigator) || !('PushManager' in window)) return false;
      const reg = swRegRef.current || await navigator.serviceWorker.ready;
      if (!reg || !reg.pushManager) return false;
      let sub = await reg.pushManager.getSubscription();
      if (!sub) {
        sub = await reg.pushManager.subscribe({
          userVisibleOnly: true,
          applicationServerKey: urlBase64ToUint8Array(vapid)
        });
      }
      const json = sub.toJSON();
      if (json && json.endpoint && json.keys) {
        await sb.rpc('save_push_subscription', {
          p_endpoint: json.endpoint,
          p_p256dh: json.keys.p256dh,
          p_auth: json.keys.auth,
          p_device_id: getDeviceId()
        });
        return true;
      }
    } catch {}
    return false;
  }, []);

  useEffect(() => {
    if (typeof window === 'undefined') return;
    const standalone = window.matchMedia('(display-mode: standalone)').matches || window.navigator.standalone === true;
    setIsInstalled(standalone);
    setIsOffline(!navigator.onLine);
    if ('Notification' in window) setNotifState(Notification.permission);
    try {
      if (sessionStorage.getItem('va_splashed')) setShowSplash(false);
      else sessionStorage.setItem('va_splashed', '1');
      const saved = JSON.parse(localStorage.getItem('va_read_notifs') || '[]');
      if (Array.isArray(saved)) setReadIds(saved);
      const dis = JSON.parse(localStorage.getItem('va_dismissed_notifs') || '[]');
      if (Array.isArray(dis)) setDismissedIds(dis);
      const sbId = localStorage.getItem('va_seen_bday_id') || '';
      if (sbId) setSeenBdayId(sbId);
    } catch {}

    if ('serviceWorker' in navigator) {
      navigator.serviceWorker.register('/sw.js', { updateViaCache: 'none' }).then(reg => {
        swRegRef.current = reg;
        reg.update().catch(() => {});
      }).catch(() => {});
    }

    const checkUrlNotif = () => {
      try {
        const nid = new URLSearchParams(window.location.search).get('notif');
        if (nid) {
          setInitialNotifId(nid);
          setNotifOpen(true);
          window.history.replaceState({}, '', '/');
        }
      } catch {}
    };
    checkUrlNotif();

    const onSwMsg = ev => {
      if (ev?.data?.type === 'OPEN_NOTIF' && ev.data.url) {
        try {
          const u = new URL(ev.data.url, window.location.origin);
          const nid = u.searchParams.get('notif');
          if (nid) setInitialNotifId(nid);
          setNotifOpen(true);
        } catch {}
      }
    };
    navigator.serviceWorker?.addEventListener('message', onSwMsg);

    const onPrompt = e => { e.preventDefault(); setInstallPrompt(e); };
    const onInstalled = () => { setIsInstalled(true); setInstallPrompt(null); say('تم تثبيت التطبيق بنجاح ✅'); };
    const onOn = () => setIsOffline(false);
    const onOff = () => setIsOffline(true);
    window.addEventListener('beforeinstallprompt', onPrompt);
    window.addEventListener('appinstalled', onInstalled);
    window.addEventListener('online', onOn);
    window.addEventListener('offline', onOff);

    const timer = setInterval(() => setTick(t => t + 1), 60000);
    let lastNotifSync = 0;
    const refreshNotifs = () => {
      if (document.visibilityState === 'hidden' || !navigator.onLine) return;
      const now = Date.now();
      if (now - lastNotifSync < 20000) return;
      lastNotifSync = now;
      sb.auth.getSession().then(({ data }) => {
        if (!data?.session) return;
        sb.rpc('my_notifications').then(({ data: rows }) => {
          if (rows) setDbNotifs(applyReadOverlay(rows));
        });
        sb.rpc('my_broadcasts').then(({ data: bs }) => {
          if (Array.isArray(bs)) setBroadcasts(bs);
        });
      });
    };
    window.addEventListener('focus', refreshNotifs);
    document.addEventListener('visibilitychange', refreshNotifs);
    return () => {
      window.removeEventListener('beforeinstallprompt', onPrompt);
      window.removeEventListener('appinstalled', onInstalled);
      window.removeEventListener('online', onOn);
      window.removeEventListener('offline', onOff);
      window.removeEventListener('focus', refreshNotifs);
      document.removeEventListener('visibilitychange', refreshNotifs);
      navigator.serviceWorker?.removeEventListener('message', onSwMsg);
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
      const synced = await syncPushSubscription();
      say(synced ? 'تم ربط إشعارات الموبايل بنجاح 🔔' : 'تم تفعيل الإشعارات بنجاح 🔔');
      const title = 'فريق المتطوعين';
      const opts = { body: 'ستصلك تنبيهات الفاعليات والرسائل حتى والموقع مغلق 🔔', icon: '/emblem-192.png', badge: '/emblem-badge-96.png', dir: 'rtl', lang: 'ar' };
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
    if (role !== 'high_board' && role !== 'head') {
      setAlerts(0);
      setComplaintAlerts(0);
      setBdaySoon([]);
      return;
    }
    try {
      const [{ count: cCount }, { data: bdays }] = await Promise.all([
        sb.from('complaints').select('*', { count: 'exact', head: true }).eq('status', 'new'),
        sb.rpc('team_birthdays')
      ]);
      setComplaintAlerts(cCount || 0);
      if (Array.isArray(bdays)) {
        setBdaySoon(bdays.filter(b => b.days_until === 0 || b.days_until === 1));
      }
    } catch {}
    if (role !== 'high_board') return setAlerts(0);
    const [{ count: rCount }, { count: pCount }, { count: eCount }, { count: lCount }] = await Promise.all([
      sb.from('registration_requests').select('*', { count: 'exact', head: true }).eq('status', 'pending'),
      sb.from('profiles').select('*', { count: 'exact', head: true }).eq('status', 'pending'),
      sb.from('excuse_requests').select('*', { count: 'exact', head: true }).eq('status', 'pending'),
      sb.from('late_requests').select('*', { count: 'exact', head: true }).eq('status', 'pending')
    ]);
    setAlerts((rCount || 0) + (pCount || 0) + (eCount || 0) + (lCount || 0));
  }, []);

  const runAutoMessages = useCallback(async () => {
    try {
      if (typeof navigator !== 'undefined' && !navigator.onLine) return;
      const last = Number(sessionStorage.getItem('va_auto_msg_at') || 0);
      if (Date.now() - last < 90000) return;
      sessionStorage.setItem('va_auto_msg_at', String(Date.now()));
      const { data: res } = await sb.rpc('process_auto_event_messages');
      if (res && Array.isArray(res.queued) && res.queued.length > 0) {
        for (const q of res.queued) {
          triggerPush(sb, q.kind, q.eventId);
        }
        const { data: n } = await sb.rpc('my_notifications');
        if (n) setDbNotifs(applyReadOverlay(n));
      }
    } catch {}
  }, []);

  const restoreOfflineCache = useCallback(() => {
    try {
      const raw = localStorage.getItem('va_offline_cache');
      if (!raw) return false;
      const c = JSON.parse(raw);
      if (c && c.me) {
        setMe(c.me);
        setHistData(c.histData || []);
        setUpData(c.upData || []);
        setBroadcasts(c.broadcasts || []);
        setDbNotifs(applyReadOverlay(c.dbNotifs || []));
        setS({ user: { id: c.me.id } });
        return true;
      }
    } catch {}
    return false;
  }, []);

  const load = useCallback(async ss => {
    if (!ss) {
      if (typeof navigator !== 'undefined' && !navigator.onLine && restoreOfflineCache()) return;
      setMe(null); setReq(null); setAlerts(0); setHistData([]); setUpData([]); setBroadcasts([]); setDbNotifs([]);
      return;
    }
    try {
      const { data, error } = await sb.from('profiles').select('*').eq('id', ss.user.id).maybeSingle();
      if (error && !navigator.onLine && restoreOfflineCache()) return;
      if (data) {
        setMe(data);
        setReq(null);
        loadAlerts(data.role);
        syncPushSubscription();
        if (data.status === 'approved') {
          await runAutoMessages();
          const [{ data: h }, { data: u }, { data: bs }, { data: n }] = await Promise.all([
            sb.rpc('my_history'),
            sb.rpc('my_upcoming'),
            sb.rpc('my_broadcasts'),
            sb.rpc('my_notifications')
          ]);
          const hList = h || [];
          const uList = u || [];
          const bList = Array.isArray(bs) ? bs : [];
          const nList = applyReadOverlay(n || []);
          setHistData(hList);
          setUpData(uList);
          setBroadcasts(bList);
          setDbNotifs(nList);
          setDataLoadedAt(Date.now());
          try {
            localStorage.setItem('va_offline_cache', JSON.stringify({ me: data, histData: hList, upData: uList, broadcasts: bList, dbNotifs: nList, at: Date.now() }));
          } catch {}
        }
      } else {
        const { data: rr } = await sb.from('registration_requests').select('*').eq('id', ss.user.id).maybeSingle();
        setReq(rr || null);
        setMe(false);
      }
    } catch {
      if (restoreOfflineCache()) setIsOffline(true);
    }
  }, [loadAlerts, restoreOfflineCache, runAutoMessages, syncPushSubscription]);

  useEffect(() => {
    let active = true;
    const handleSession = (ss, force = false) => {
      if (!active) return;
      if (!ss && typeof navigator !== 'undefined' && !navigator.onLine) {
        restoreOfflineCache();
        return;
      }
      const nextKey = ss?.user?.id || 'none';
      if (!force && lastAuthKeyRef.current === nextKey) return;
      lastAuthKeyRef.current = nextKey;
      setS(ss);
      loadingInFlightRef.current = load(ss);
    };

    const { data: l } = sb.auth.onAuthStateChange((_ev, x) => {
      handleSession(x);
    });

    sb.auth.getSession()
      .then(({ data }) => handleSession(data.session))
      .catch(() => { restoreOfflineCache(); });

    return () => {
      active = false;
      l.subscription.unsubscribe();
    };
  }, [load, restoreOfflineCache]);

  const signOut = async () => {
    try { localStorage.removeItem('va_offline_cache'); } catch {}
    await sb.auth.signOut();
  };

  const approved = !!(me && me.status === 'approved');
  const bdayNotif = useMemo(
    () => (approved ? buildBirthdayNotification(me, bdaySoon) : null),
    [approved, me, bdaySoon, tick]
  );

  const markBdaySeen = useCallback((bid = bdayNotif?.id) => {
    const targetId = bid || bdayNotif?.id;
    if (!targetId) return;
    setSeenBdayId(targetId);
    try { localStorage.setItem('va_seen_bday_id', targetId); } catch {}
    setReadIds(prev => {
      if (prev.includes(targetId)) return prev;
      const next = [...prev, targetId].slice(-250);
      try { localStorage.setItem('va_read_notifs', JSON.stringify(next)); } catch {}
      return next;
    });
  }, [bdayNotif?.id]);

  const selectTab = useCallback(nextTab => {
    setTab(nextTab);
    if (nextTab === 'birthdays') markBdaySeen();
  }, [markBdaySeen]);

  const notifications = useMemo(() => {
    if (!approved) return [];
    const activeDb = dbNotifs.filter(n => isNotExpired(n.expires_at));
    const local = buildMemberNotifications(me, histData, upData, activeDb);
    if (bdayNotif) local.unshift(bdayNotif);
    return [...activeDb, ...local.filter(n => !dismissedIds.includes(n.id))];
  }, [approved, me, histData, upData, dbNotifs, bdayNotif, dismissedIds, tick]);

  const bdayUnread = !!(
    bdayNotif &&
    seenBdayId !== bdayNotif.id &&
    !dismissedIds.includes(bdayNotif.id) &&
    !readIds.includes(bdayNotif.id)
  );

  const unreadCount = useMemo(
    () => notifications.filter(n => !n.is_read && !readIds.includes(n.id)).length,
    [notifications, readIds]
  );

  useEffect(() => {
    if (!approved || !me?.id || isOffline) return;
    let timerId = null;
    const triggerRefresh = () => {
      if (timerId) clearTimeout(timerId);
      timerId = setTimeout(() => {
        setLiveTick(t => t + 1);
        loadAlerts(me.role);
        sb.rpc('my_notifications').then(({ data }) => {
          if (data) setDbNotifs(applyReadOverlay(data));
        });
        sb.rpc('my_broadcasts').then(({ data: bs }) => {
          if (Array.isArray(bs)) setBroadcasts(bs);
        });
      }, 350);
    };

    const ch = sb.channel('va-live-sync-' + me.id);
    const liveTables = [
      'notifications', 'broadcast_logs', 'broadcast_reactions',
      'events', 'event_days', 'attendance', 'excused',
      'excuse_requests', 'late_requests', 'registration_requests',
      'profiles', 'roster', 'event_rsvps', 'complaints'
    ];
    for (const tbl of liveTables) {
      ch.on('postgres_changes', { event: '*', schema: 'public', table: tbl }, triggerRefresh);
    }
    ch.subscribe();

    return () => {
      if (timerId) clearTimeout(timerId);
      sb.removeChannel(ch);
    };
  }, [approved, me?.id, me?.role, isOffline, applyReadOverlay, loadAlerts]);

  useEffect(() => {
    if (!approved || typeof window === 'undefined' || !('Notification' in window) || Notification.permission !== 'granted') return;
    let pushed = [];
    try { pushed = JSON.parse(localStorage.getItem('va_notified_keys') || '[]'); } catch {}
    // إشعارات قاعدة البيانات يصلها Web Push تلقائياً من السيرفر؛ هنا نظهر التنبيهات الفورية المحلية فقط لمنع التكرار
    const fresh = notifications.filter(
      n => !n.fromDb && !pushed.includes(n.id) && (n.id.startsWith('rem_') || n.id.startsWith('warn3_'))
    );
    if (fresh.length === 0) return;

    (async () => {
      const next = [...pushed];
      for (const n of fresh.slice(0, 3)) {
        next.push(n.id);
        try {
          const reg = swRegRef.current || await navigator.serviceWorker?.ready;
          const opts = { body: n.body, icon: '/emblem-192.png', badge: '/emblem-badge-96.png', vibrate: [140, 60, 140], dir: 'rtl', lang: 'ar', tag: n.id };
          if (reg && reg.showNotification) await reg.showNotification(n.title, opts);
          else new Notification(n.title, opts);
        } catch {}
      }
      try { localStorage.setItem('va_notified_keys', JSON.stringify(next.slice(-100))); } catch {}
    })();
  }, [approved, notifications]);

  const handleReadNotif = useCallback(n => {
    if (!n) return;
    if (n.kind === 'birthday') {
      setSeenBdayId(n.id);
      try { localStorage.setItem('va_seen_bday_id', n.id); } catch {}
    }
    setReadIds(prev => {
      if (prev.includes(n.id)) return prev;
      const next = [...prev, n.id].slice(-250);
      try { localStorage.setItem('va_read_notifs', JSON.stringify(next)); } catch {}
      return next;
    });
    if (n.fromDb) {
      pendingReadIdsRef.current.add(n.id);
      setDbNotifs(prev => prev.map(x => (x.id === n.id ? { ...x, is_read: true } : x)));
      sb.rpc('mark_notification_read', { p_id: n.id }).then(() => {}, () => {});
    }
  }, []);

  const markAllRead = useCallback(() => {
    markAllBeforeRef.current = Date.now();
    if (bdayNotif?.id) {
      setSeenBdayId(bdayNotif.id);
      try { localStorage.setItem('va_seen_bday_id', bdayNotif.id); } catch {}
    }
    const ids = Array.from(new Set([...readIds, ...notifications.map(n => n.id)]));
    notifications.forEach(n => { if (n.fromDb) pendingReadIdsRef.current.add(n.id); });
    setReadIds(ids);
    setDbNotifs(prev => prev.map(x => ({ ...x, is_read: true })));
    sb.rpc('mark_all_notifications_read').then(() => {}, () => {});
    try { localStorage.setItem('va_read_notifs', JSON.stringify(ids.slice(-250))); } catch {}
  }, [readIds, notifications]);

  const handleDeleteNotif = useCallback(n => {
    if (!n) return;
    if (n.fromDb) {
      pendingReadIdsRef.current.delete(n.id);
      setDbNotifs(prev => prev.filter(x => x.id !== n.id));
      sb.rpc('delete_notification', { p_id: n.id }).then(() => {}, () => {});
    } else {
      setDismissedIds(prev => {
        if (prev.includes(n.id)) return prev;
        const next = [...prev, n.id].slice(-250);
        try { localStorage.setItem('va_dismissed_notifs', JSON.stringify(next)); } catch {}
        return next;
      });
    }
    say('تم حذف الإشعار');
  }, [say]);

  const handleDeleteAllNotifs = useCallback(onlyRead => {
    const targets = onlyRead
      ? notifications.filter(n => n.is_read || readIds.includes(n.id))
      : notifications;
    if (targets.length === 0) return;

    const targetIds = new Set(targets.map(n => n.id));
    setDbNotifs(prev => prev.filter(x => !targetIds.has(x.id)));

    const localIds = targets.filter(n => !n.fromDb).map(n => n.id);
    if (localIds.length > 0) {
      setDismissedIds(prev => {
        const next = Array.from(new Set([...prev, ...localIds])).slice(-250);
        try { localStorage.setItem('va_dismissed_notifs', JSON.stringify(next)); } catch {}
        return next;
      });
    }
    sb.rpc('delete_all_notifications', { p_only_read: !!onlyRead }).then(() => {}, () => {});
    say(onlyRead ? 'تم مسح الإشعارات المقروءة 🧹' : 'تم حذف جميع الإشعارات 🗑️');
  }, [notifications, readIds, say]);

  const handleReactBroadcast = useCallback(async (broadcastId, reactionKey, linkedNotifId = null) => {
    if (!broadcastId) return;
    const { data, error } = await sb.rpc('react_broadcast', { p_broadcast_id: broadcastId, p_reaction: reactionKey });
    if (error) {
      say(error.message);
      return;
    }
    setBroadcasts(prev => prev.map(b => (
      b.id === broadcastId
        ? { ...b, my_reaction: data?.my_reaction ?? null, reactions: data?.reactions || b.reactions, is_read: true }
        : b
    )));
    const matchingIds = [
      ...(linkedNotifId ? [linkedNotifId] : []),
      ...dbNotifsRef.current.filter(x => x.broadcast_id === broadcastId).map(x => x.id)
    ];
    if (matchingIds.length > 0) {
      matchingIds.forEach(id => pendingReadIdsRef.current.add(id));
      setDbNotifs(prev => prev.map(x => (matchingIds.includes(x.id) ? { ...x, is_read: true } : x)));
      setReadIds(prev => {
        const next = Array.from(new Set([...prev, ...matchingIds])).slice(-250);
        try { localStorage.setItem('va_read_notifs', JSON.stringify(next)); } catch {}
        return next;
      });
    }
  }, [say]);

  const handleNotifAction = useCallback(n => {
    if (!n) return;
    if (n.action_type === 'card') {
      setShowCard(true);
      return;
    }
    if (n.action_type === 'scan') {
      setTab('home');
      setAutoScanTick(t => t + 1);
      return;
    }
    if (n.action_type === 'calendar') {
      setTab('home');
      setTimeout(() => document.getElementById('upcoming-calendar')?.scrollIntoView({ behavior: 'smooth', block: 'start' }), 140);
      return;
    }
    if (n.action_type === 'broadcast') {
      setTab('home');
      setTimeout(() => document.getElementById('broadcasts-section')?.scrollIntoView({ behavior: 'smooth', block: 'start' }), 140);
      return;
    }
    if (n.action_type === 'history') {
      setTab('home');
      setTimeout(() => document.getElementById('history-section')?.scrollIntoView({ behavior: 'smooth', block: 'start' }), 140);
      return;
    }
    const isStaff = !!(me && me.status === 'approved' && me.role !== 'member');
    const isHb = !!(me && me.status === 'approved' && me.role === 'high_board');
    if (n.action_tab === 'admin' && isHb) selectTab('admin');
    else if (n.action_tab === 'complaints') selectTab('complaints');
    else if (n.action_tab === 'birthdays' && isStaff) selectTab('birthdays');
    else if (n.action_tab === 'report' && isStaff) {
      if (n.day_id) setFocusDayId(n.day_id);
      selectTab('report');
    } else if ((n.action_tab === 'dash' || n.action_tab === 'events') && isStaff) {
      selectTab(n.action_tab);
    } else if (n.action_tab === 'me') selectTab('me');
    else selectTab('home');
  }, [me, selectTab]);

  const myStats = useMemo(() => {
    const attended = histData.filter(x => x.status === 'present' || x.status === 'late').length;
    const hours = histData.reduce((a, x) => a + Number(x.hours || 0), 0).toFixed(1);
    const points = histData.reduce((a, x) => a + Number(x.points || 0), 0);
    return { attended, hours, points };
  }, [histData]);

  const onHomeData = useCallback((h, u, b = broadcastsRef.current) => {
    setHistData(h);
    setUpData(u);
    if (Array.isArray(b)) setBroadcasts(b);
    try {
      if (meRef.current) {
        localStorage.setItem('va_offline_cache', JSON.stringify({
          me: meRef.current,
          histData: h,
          upData: u,
          broadcasts: Array.isArray(b) ? b : broadcastsRef.current,
          dbNotifs: dbNotifsRef.current,
          at: Date.now()
        }));
      }
    } catch {}
  }, []);

  const out = (
    <button className="btn ghost" onClick={signOut}>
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
    ['complaints', 'chat', 'الشكاوي', staff ? complaintAlerts : 0],
    ...(staff ? [['stats', 'chart', 'إحصائيات الفريق'], ['birthdays', 'cake', 'أعياد الميلاد', bdayUnread ? bdaySoon.length : 0]] : []),
    ...(hb ? [['admin', 'admin', 'الإدارة', alerts]] : []),
    ['me', 'me', 'حسابي']
  ] : [];
  const navTabs = allTabs.filter(([k]) => {
    if (k === 'birthdays' || k === 'stats') return false;
    if (hb && k === 'me') return false;
    return true;
  });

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
        {isOffline && (
          <div className="card warn" style={{ marginTop: 0 }}>
            <b>📡 وضع عدم الاتصال (Offline)</b>
            <small style={{ display: 'block' }}>يمكنك فتح «🪪 كارنيهي» ليمسحه المسؤول أو مراجعة سجلك المحفوظ.</small>
          </div>
        )}
        {tab === 'home' && (
          <Home
            say={say}
            me={me}
            alerts={alerts}
            onGoAdmin={() => selectTab('admin')}
            onGoTab={selectTab}
            ask={ask}
            onOpenCard={() => setShowCard(true)}
            onData={onHomeData}
            isOffline={isOffline}
            cachedHist={histData}
            cachedUp={upData}
            cachedBroadcasts={broadcasts}
            dataLoadedAt={dataLoadedAt}
            autoScanTick={autoScanTick}
            onReactBroadcast={handleReactBroadcast}
            liveTick={liveTick}
            bdaySoon={bdaySoon}
            showBdayBanner={bdayUnread}
            onOpenBday={() => selectTab('birthdays')}
            onDismissBday={() => markBdaySeen()}
          />
        )}
        {tab === 'dash' && staff && <Dashboard say={say} me={me} ask={ask} onGoAdmin={() => selectTab('admin')} onGoTab={selectTab} liveTick={liveTick} />}
        {tab === 'events' && staff && <Events say={say} me={me} ask={ask} liveTick={liveTick} />}
        {tab === 'report' && staff && <Report say={say} me={me} ask={ask} focusDayId={focusDayId} liveTick={liveTick} />}
        {tab === 'complaints' && <Complaints say={say} me={me} ask={ask} liveTick={liveTick} />}
        {tab === 'stats' && staff && <Stats say={say} me={me} liveTick={liveTick} />}
        {tab === 'birthdays' && staff && <Birthdays say={say} me={me} liveTick={liveTick} />}
        {tab === 'admin' && hb && <Admin say={say} onChanged={loadAlerts} ask={ask} liveTick={liveTick} />}
        {tab === 'me' && <Me me={me} say={say} reload={() => load(s)} out={out} />}
      </main>
      <nav>
        {navTabs.map(([k, ic, t, b]) => (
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
            onClick={() => {
              setInitialNotifId(null);
              setNotifOpen(true);
              if (navigator.onLine) {
                sb.rpc('my_notifications').then(({ data }) => {
                  if (data) setDbNotifs(applyReadOverlay(data));
                });
                sb.rpc('my_broadcasts').then(({ data: bs }) => {
                  if (Array.isArray(bs)) setBroadcasts(bs);
                });
              }
            }}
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
      onClose={() => { setNotifOpen(false); setInitialNotifId(null); }}
      items={notifications}
      readIds={readIds}
      onReadOne={handleReadNotif}
      onMarkAllRead={markAllRead}
      onDeleteOne={handleDeleteNotif}
      onDeleteAll={handleDeleteAllNotifs}
      onAction={handleNotifAction}
      initialNotifId={initialNotifId}
      broadcasts={broadcasts}
      onReactBroadcast={handleReactBroadcast}
    />
    <SideDrawer
      open={drawer}
      onClose={() => setDrawer(false)}
      me={approved ? me : null}
      stats={myStats}
      tabs={allTabs}
      activeTab={tab}
      onSelectTab={selectTab}
      onOpenCard={() => setShowCard(true)}
      canInstall={!!installPrompt}
      isInstalled={isInstalled}
      onInstall={handleInstall}
      notifState={notifState}
      onEnableNotifs={handleEnableNotifs}
      onSignOut={signOut}
    />
    {body}
  </>;
}

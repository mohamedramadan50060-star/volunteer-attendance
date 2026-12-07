'use client';
import { useEffect, useState, useCallback } from 'react';
import { QRCodeSVG } from 'qrcode.react';
import * as XLSX from 'xlsx';
import { sb } from '../lib/supabase';

const COMMS = ['OC', 'HR', 'Media'];
const ST = { present: 'حضر', late: 'متأخر', excused: 'غياب بعذر', absent: 'غائب', open: 'اليوم' };
const ACC_ST = { approved: 'مفعل', pending: 'معلق', rejected: 'مرفوض', unregistered: 'غير مسجل بالتطبيق' };
const fmt = t => t ? new Date(t).toLocaleString('ar-EG', { dateStyle: 'medium', timeStyle: 'short', timeZone: 'Africa/Cairo' }) : '';
const today = () => new Date().toLocaleDateString('en-CA', { timeZone: 'Africa/Cairo' });
const dig = s => (s || '').replace(/[٠-٩]/g, d => '٠١٢٣٤٥٦٧٨٩'.indexOf(d)).replace(/\D/g, '');
const Tag = ({ s, text }) => <span className={'tag ' + s}>{text || ST[s] || s}</span>;

export default function App() {
  const [s, setS] = useState(undefined);
  const [me, setMe] = useState(null);
  const [req, setReq] = useState(null);
  const [pendingNid, setPendingNid] = useState('');
  const [alerts, setAlerts] = useState(0);
  const [tab, setTab] = useState('home');
  const [msg, setMsg] = useState('');

  const say = useCallback(m => { setMsg(m); setTimeout(() => setMsg(''), 4000); }, []);

  const loadAlerts = useCallback(async role => {
    if (role !== 'high_board') return setAlerts(0);
    const [{ count: rCount }, { count: pCount }] = await Promise.all([
      sb.from('registration_requests').select('*', { count: 'exact', head: true }).eq('status', 'pending'),
      sb.from('profiles').select('*', { count: 'exact', head: true }).eq('status', 'pending')
    ]);
    setAlerts((rCount || 0) + (pCount || 0));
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

  const out = <button className="btn ghost" onClick={() => sb.auth.signOut()}>تسجيل الخروج</button>;

  let body;
  if (s === undefined || (s && me === null)) {
    body = <p className="center">جاري التحميل…</p>;
  } else if (!s) {
    body = <Auth say={say} onNeedRequest={nid => setPendingNid(nid)} onDone={() => sb.auth.getSession().then(({ data }) => load(data.session))} />;
  } else if (me === false) {
    if (req && req.status === 'pending') {
      body = (
        <div className="center">
          <img src="/logo.png" alt="" />
          <h3>طلب انضمامك قيد المراجعة</h3>
          <p>رقمك القومي غير مضاف في قاعدة البيانات الحالية، وتم إرسال بياناتك (<b>{req.name}</b> — لجنة <b>{req.committee}</b>) للـ High Board لإضافتك وقبول عضويتك.</p>
          {out}
        </div>
      );
    } else if (req && req.status === 'rejected') {
      body = (
        <div className="center">
          <img src="/logo.png" alt="" />
          <h3>تم رفض طلب الانضمام</h3>
          <p>تواصل مع الـ High Board للمراجعة.</p>
          {out}
        </div>
      );
    } else {
      body = <LinkNid say={say} out={out} initialNid={pendingNid} onDone={() => load(s)} />;
    }
  } else if (me.status !== 'approved') {
    body = (
      <div className="center">
        <img src="/logo.png" alt="" />
        <h3>{me.status === 'rejected' ? 'تم رفض طلبك' : 'حسابك قيد المراجعة'}</h3>
        <p>{me.status === 'rejected' ? 'تواصل مع الـ High Board.' : 'سيتم تفعيل حسابك بعد موافقة الـ High Board.'}</p>
        {out}
      </div>
    );
  } else {
    const staff = me.role !== 'member', hb = me.role === 'high_board';
    const tabs = [
      ['home', '🏠', 'الرئيسية'],
      ...(staff ? [['dash', '📈', 'الداشبورد'], ['events', '📅', 'الفاعليات'], ['report', '📊', 'الحضور']] : []),
      ...(hb ? [['admin', '⚙️', 'الإدارة', alerts]] : []),
      ['me', '👤', 'حسابي']
    ];
    body = <>
      <main>
        {tab === 'home' && <Home say={say} me={me} alerts={alerts} onGoAdmin={() => setTab('admin')} />}
        {tab === 'dash' && staff && <Dashboard say={say} me={me} onGoAdmin={() => setTab('admin')} />}
        {tab === 'events' && staff && <Events say={say} hb={hb} />}
        {tab === 'report' && staff && <Report say={say} me={me} />}
        {tab === 'admin' && hb && <Admin say={say} onChanged={loadAlerts} />}
        {tab === 'me' && <Me me={me} say={say} reload={() => load(s)} out={out} />}
      </main>
      <nav>
        {tabs.map(([k, i, t, b]) => (
          <button key={k} className={tab === k ? 'on' : ''} onClick={() => setTab(k)}>
            {b > 0 && <span className="badge">{b}</span>}
            {i}<br />{t}
          </button>
        ))}
      </nav>
    </>;
  }

  return <>
    <header>
      <img src="/logo.png" alt="logo" />
      <div><b>فريق المتطوعين</b><small>اتحاد طلاب جامعة الإسكندرية</small></div>
    </header>
    {msg && <div className="toast">{msg}</div>}
    {body}
  </>;
}

function Auth({ say, onNeedRequest, onDone }) {
  const [m, setM] = useState('in'), [f, setF] = useState({ email: '', pw: '', nid: '' }), [b, setB] = useState(false);
  const set = k => e => setF({ ...f, [k]: e.target.value });
  const go = async () => {
    setB(true);
    if (m === 'in') {
      const { error } = await sb.auth.signInWithPassword({ email: f.email.trim(), password: f.pw });
      if (error) say('الإيميل أو الباسورد غير صحيح');
    } else {
      const nid = dig(f.nid);
      if (!/^\d{14}$/.test(nid)) { say('الرقم القومي لازم 14 رقم'); return setB(false); }
      if (f.pw.length < 6) { say('الباسورد 6 أحرف على الأقل'); return setB(false); }
      const { data, error } = await sb.auth.signUp({ email: f.email.trim(), password: f.pw });
      if (error) { say(error.message); return setB(false); }
      if (!data.session) {
        say('تم إنشاء الحساب — تأكد من تفعيل الإيميل أو إطفاء Confirm email من إعدادات Supabase');
      } else {
        const r = await sb.rpc('register_profile', { p_nid: nid });
        if (r.error) say(r.error.message);
        else if (r.data === 'not_in_roster') {
          onNeedRequest(nid);
          await onDone();
        } else {
          await onDone();
        }
      }
    }
    setB(false);
  };
  return <div className="center">
    <img src="/logo.png" alt="" />
    <h3>{m === 'in' ? 'تسجيل الدخول' : 'إنشاء حساب'}</h3>
    {m === 'up' && <><label>الرقم القومي</label><input inputMode="numeric" value={f.nid} onChange={set('nid')} /></>}
    <label>الإيميل (Gmail)</label><input type="email" value={f.email} onChange={set('email')} />
    <label>الباسورد</label><input type="password" value={f.pw} onChange={set('pw')} />
    <button className="btn big" disabled={b} onClick={go}>{m === 'in' ? 'دخول' : 'إنشاء الحساب'}</button>
    <p><button className="btn ghost" onClick={() => setM(m === 'in' ? 'up' : 'in')}>{m === 'in' ? 'ليس لديك حساب؟ سجّل' : 'لديك حساب؟ ادخل'}</button></p>
  </div>;
}

function LinkNid({ say, out, initialNid, onDone }) {
  const [nid, setNid] = useState(initialNid || '');
  const [askDetails, setAskDetails] = useState(!!initialNid);
  const [f, setF] = useState({ name: '', year: '', faculty: '', whatsapp: '', committee: 'OC' });
  const [b, setB] = useState(false);
  const set = k => e => setF({ ...f, [k]: e.target.value });

  const checkNid = async () => {
    const clean = dig(nid);
    if (!/^\d{14}$/.test(clean)) return say('الرقم القومي لازم 14 رقم');
    setB(true);
    const { data, error } = await sb.rpc('register_profile', { p_nid: clean });
    setB(false);
    if (error) return say(error.message);
    if (data === 'not_in_roster') {
      setAskDetails(true);
      say('رقمك غير مسجل بقاعدة البيانات — أكمل بياناتك لإرسال طلب للـ High Board');
    } else {
      onDone();
    }
  };

  const sendReq = async () => {
    const clean = dig(nid);
    if (!/^\d{14}$/.test(clean)) return say('الرقم القومي لازم 14 رقم');
    if (f.name.trim().length < 2) return say('اكتب الاسم بالكامل');
    setB(true);
    const { error } = await sb.rpc('submit_registration_request', {
      p_nid: clean,
      p_name: f.name,
      p_year: f.year,
      p_faculty: f.faculty,
      p_whatsapp: dig(f.whatsapp),
      p_committee: f.committee
    });
    setB(false);
    if (error) return say(error.message);
    say('تم إرسال طلبك للـ High Board بنجاح ✅');
    onDone();
  };

  return <div className="center" style={{ textAlign: 'right' }}>
    <h3 style={{ textAlign: 'center' }}>{askDetails ? 'طلب انضمام لقاعدة البيانات' : 'اربط حسابك ببياناتك'}</h3>
    {askDetails && (
      <div className="card warn">
        رقمك القومي غير موجود حالياً في قاعدة بيانات الفريق. اكتب بياناتك وهيتبعت طلب للـ High Board لإضافتها والموافقة على عضويتك.
      </div>
    )}
    <label>الرقم القومي (14 رقم)</label>
    <input inputMode="numeric" value={nid} onChange={e => setNid(e.target.value)} disabled={askDetails && !!initialNid} />
    {!askDetails ? (
      <button className="btn big" disabled={b} onClick={checkNid}>التحقق والربط</button>
    ) : <>
      <label>الاسم رباعي</label><input value={f.name} onChange={set('name')} />
      <label>الكلية</label><input value={f.faculty} onChange={set('faculty')} />
      <label>الفرقة</label><input value={f.year} onChange={set('year')} />
      <label>رقم الواتساب</label><input inputMode="tel" value={f.whatsapp} onChange={set('whatsapp')} />
      <label>اللجنة</label>
      <select value={f.committee} onChange={set('committee')}>{COMMS.map(c => <option key={c}>{c}</option>)}</select>
      <button className="btn big" disabled={b} onClick={sendReq}>إرسال الطلب للـ High Board</button>
    </>}
    <p style={{ textAlign: 'center' }}>{out}</p>
  </div>;
}

function Home({ say, me, alerts, onGoAdmin }) {
  const [h, setH] = useState([]), [scan, setScan] = useState(false);
  const load = () => sb.rpc('my_history').then(({ data }) => setH(data || []));
  useEffect(() => { load(); }, []);
  const att = h.filter(x => x.status === 'present' || x.status === 'late').length;
  return <>
    {me.role === 'high_board' && alerts > 0 && (
      <div className="card warn row">
        <div><b>🔔 يوجد {alerts} طلب معلق</b><small>طلبات انضمام جديدة أو حسابات تنتظر المراجعة</small></div>
        <button className="btn sm" onClick={onGoAdmin}>مراجعة</button>
      </div>
    )}
    <button className="btn big" onClick={() => setScan(true)}>📷 تسجيل الحضور عبر مسح QR</button>
    {scan && <Scanner say={say} onClose={() => { setScan(false); load(); }} />}
    <div className="stats">
      <div><b>{att}</b>مرات الحضور</div>
      <div><b>{h.filter(x => x.status === 'absent').length}</b>مرات الغياب</div>
    </div>
    <div className="card">
      {h.length === 0 && <p>لا توجد فاعليات بعد.</p>}
      {h.map((x, i) => <div className="row" key={i}>
        <div>{x.event_name}<small>{x.day}{x.place ? ' • ' + x.place : ''}{x.scanned_at ? ' • ' + fmt(x.scanned_at) : ''}</small></div>
        <Tag s={x.status} />
      </div>)}
    </div>
  </>;
}

function Dashboard({ say, me, onGoAdmin }) {
  const [d, setD] = useState(null);
  const [q, setQ] = useState('');
  const [flt, setFlt] = useState('all');
  const hb = me.role === 'high_board';

  const load = useCallback(() => {
    sb.rpc('team_dashboard').then(({ data, error }) => {
      if (error) say(error.message);
      else setD(data);
    });
  }, [say]);

  useEffect(() => { load(); }, [load]);

  if (!d) return <p className="center">جاري تحميل الداشبورد…</p>;

  const s = d.summary || {};
  const totalRate = s.total_closed > 0 ? Math.round((100 * (s.total_present + s.total_late)) / s.total_closed) : 0;

  const members = (d.members || []).filter(m => {
    const matchText = !q || m.name.includes(q) || m.national_id.includes(q) || (m.faculty || '').includes(q);
    if (!matchText) return false;
    if (flt === 'absent_top') return m.absent > 0;
    if (flt === 'unregistered') return m.account_status === 'unregistered';
    if (flt === 'pending') return m.account_status === 'pending';
    return true;
  });

  if (flt === 'absent_top') {
    members.sort((a, b) => b.absent - a.absent);
  }

  return <>
    <div className="card row">
      <div>
        <b>{hb ? 'داشبورد الفريق بالكامل (High Board)' : `داشبورد لجنة ${me.committee || 'غير محددة'}`}</b>
        <small>{hb ? 'إحصائيات شاملة لجميع اللجان والفاعليات والأعضاء' : `مخصص لبيانات أعضاء لجنة ${me.committee || '—'} فقط`}</small>
      </div>
      <button className="btn sm ghost" onClick={load}>تحديث</button>
    </div>

    {hb && (s.pending_requests > 0 || s.pending_accounts > 0) && (
      <div className="card warn row">
        <div>
          <b>🔔 تنبيهات الإدارة</b>
          <small>{s.pending_requests || 0} طلب إضافة لقاعدة البيانات • {s.pending_accounts || 0} حساب بانتظار التفعيل</small>
        </div>
        <button className="btn sm" onClick={onGoAdmin}>افتح الإدارة</button>
      </div>
    )}

    <div className="stats">
      <div><b>{s.total_roster || 0}</b>إجمالي الأعضاء</div>
      <div><b>{s.approved_accounts || 0}</b>حسابات مفعلة</div>
      <div><b>{totalRate}%</b>نسبة الحضور</div>
      <div><b>{s.total_events || 0}</b>الفاعليات ({s.total_days || 0} يوم)</div>
    </div>

    <div className="stats">
      <div><b>{s.total_present || 0}</b>حضر في الموعد</div>
      <div><b>{s.total_late || 0}</b>متأخر</div>
      <div><b>{s.total_excused || 0}</b>بعذر</div>
      <div><b>{s.total_absent || 0}</b>غائب</div>
    </div>

    <div className="card">
      <b>{hb ? 'أداء اللجان' : 'أداء اللجنة'}</b>
      {(d.committees || []).length === 0 && <p>لا توجد بيانات لجان بعد.</p>}
      {(d.committees || []).map(c => (
        <div key={c.committee} style={{ padding: '10px 0', borderBottom: '1px solid var(--tint)' }}>
          <div className="row" style={{ padding: 0, borderBottom: 0 }}>
            <div><b>{c.committee}</b><small>{c.members} عضو ({c.approved} مفعل)</small></div>
            <div className="gap">
              <Tag s="present" text={`${c.present} حضر`} />
              <Tag s="late" text={`${c.late} تأخير`} />
              <Tag s="absent" text={`${c.absent} غياب`} />
              <Tag s="gold" text={`${c.rate}%`} />
            </div>
          </div>
          <div className="bar"><span style={{ width: `${c.rate}%` }} /></div>
        </div>
      ))}
    </div>

    <div className="card">
      <b>ملخص الفاعليات</b>
      {(d.events || []).length === 0 && <p>لا توجد فاعليات بدأت حتى الآن.</p>}
      {(d.events || []).map(ev => (
        <div key={ev.id} style={{ padding: '10px 0', borderBottom: '1px solid var(--tint)' }}>
          <div className="row" style={{ padding: 0, borderBottom: 0 }}>
            <div>
              <b>{ev.name}</b>
              <small>{ev.place ? ev.place + ' • ' : ''}{ev.start_date} ← {ev.end_date} ({ev.active_days} يوم)</small>
            </div>
            <Tag s="gold" text={`التزام ${ev.rate}%`} />
          </div>
          <div className="gap" style={{ marginTop: 6 }}>
            <Tag s="present" text={`${ev.present} حضر`} />
            <Tag s="late" text={`${ev.late} متأخر`} />
            <Tag s="excused" text={`${ev.excused} بعذر`} />
            <Tag s="absent" text={`${ev.absent} غائب`} />
          </div>
          <div className="bar"><span style={{ width: `${ev.rate}%` }} /></div>
        </div>
      ))}
    </div>

    <div className="card">
      <b>تفاصيل التزام الأعضاء ({members.length})</b>
      <div className="gap" style={{ marginTop: 8 }}>
        <input placeholder="ابحث بالاسم أو الرقم القومي أو الكلية…" value={q} onChange={e => setQ(e.target.value)} style={{ flex: 2, minWidth: 160, margin: 0 }} />
        <select value={flt} onChange={e => setFlt(e.target.value)} style={{ flex: 1, minWidth: 130, margin: 0 }}>
          <option value="all">كل الأعضاء (الأعلى التزاماً)</option>
          <option value="absent_top">الأكثر غياباً</option>
          <option value="unregistered">لم يسجلوا بالتطبيق</option>
          <option value="pending">بانتظار التفعيل</option>
        </select>
      </div>
      {members.length === 0 && <p>لا توجد نتائج مطابقة.</p>}
      {members.map(m => (
        <div className="row" key={m.national_id}>
          <div>
            <b>{m.name}</b>
            <small>{m.committee} • {m.faculty || '—'} {m.year ? '• ' + m.year : ''}</small>
            <small>{m.present} حضر • {m.late} تأخير • {m.excused} بعذر • {m.absent} غياب</small>
          </div>
          <div className="gap">
            <Tag s={m.account_status === 'approved' ? 'present' : m.account_status === 'pending' ? 'late' : 'absent'} text={ACC_ST[m.account_status] || m.account_status} />
            <Tag s="gold" text={`${m.rate}%`} />
          </div>
        </div>
      ))}
    </div>
  </>;
}

function Scanner({ say, onClose }) {
  useEffect(() => {
    let sc, done = false;
    (async () => {
      const { Html5Qrcode } = await import('html5-qrcode');
      sc = new Html5Qrcode('reader');
      try {
        await sc.start({ facingMode: 'environment' }, { fps: 10, qrbox: 240 }, async t => {
          if (done) return; done = true;
          try { await sc.stop(); } catch {}
          const { data, error } = await sb.rpc('scan', { p_token: t });
          say(error ? error.message : data === 'late' ? 'تم التسجيل (متأخر)' : 'تم تسجيل حضورك ✅');
          onClose();
        }, () => {});
      } catch { say('تعذر فتح الكاميرا، اسمح بالوصول إليها'); onClose(); }
    })();
    return () => { done = true; try { sc && sc.isScanning && sc.stop(); } catch {} };
  }, []);
  return <div className="modal"><div id="reader" /><button className="btn ghost" onClick={onClose}>إلغاء</button></div>;
}

function QR({ day, title, onClose }) {
  const [t, setT] = useState(''), [n, setN] = useState(45);
  useEffect(() => {
    const g = async () => { const { data } = await sb.rpc('new_qr', { p_day: day }); setT(data || ''); setN(45); };
    g();
    const a = setInterval(g, 45000), b = setInterval(() => setN(x => (x > 0 ? x - 1 : 0)), 1000);
    return () => { clearInterval(a); clearInterval(b); };
  }, [day]);
  return <div className="modal"><h3>{title}</h3>{t && <QRCodeSVG value={t} size={270} />}
    <p>يتجدد الكود خلال {n} ثانية</p><button className="btn ghost" onClick={onClose}>إغلاق</button></div>;
}

function Events({ say, hb }) {
  const [f, setF] = useState({ name: '', place: '', start: today(), end: today(), late: '' }), [ev, setEv] = useState([]), [qr, setQr] = useState(null);
  const set = k => e => setF({ ...f, [k]: e.target.value });
  const load = () => sb.from('events').select('*,event_days(id,day)').order('start_date', { ascending: false }).then(({ data }) => setEv(data || []));
  useEffect(() => { load(); }, []);
  const create = async () => {
    if (!f.name) return say('اكتب اسم الفاعلية');
    const { error } = await sb.rpc('create_event', { p_name: f.name, p_place: f.place, p_start: f.start, p_end: f.end, p_late: f.late || null });
    if (error) return say(error.message);
    say('تم إنشاء الفاعلية ✅'); setF({ ...f, name: '', place: '' }); load();
  };
  const del = async e => { if (confirm('مسح الفاعلية وكل حضورها؟')) { await sb.from('events').delete().eq('id', e.id); load(); } };
  return <>
    {qr && <QR {...qr} onClose={() => setQr(null)} />}
    <div className="card"><h3>فاعلية جديدة</h3>
      <label>اسم الفاعلية</label><input value={f.name} onChange={set('name')} />
      <label>المكان</label><input value={f.place} onChange={set('place')} />
      <label>تاريخ البداية</label><input type="date" value={f.start} onChange={set('start')} />
      <label>تاريخ النهاية</label><input type="date" value={f.end} onChange={set('end')} />
      <label>وقت التأخير (بعده يُسجَّل متأخر، اختياري)</label><input type="time" value={f.late} onChange={set('late')} />
      <button className="btn big" onClick={create}>إنشاء الفاعلية</button></div>
    {ev.map(e => <div className="card" key={e.id}>
      <b>{e.name}</b><small style={{ display: 'block', color: '#6b7f99' }}>{e.place} • {e.start_date} ← {e.end_date}{e.late_time ? ' • تأخير بعد ' + e.late_time.slice(0, 5) : ''}</small>
      <div className="gap" style={{ marginTop: 8 }}>
        {[...e.event_days].sort((a, b) => a.day.localeCompare(b.day)).map(d =>
          <button key={d.id} className={'btn sm' + (d.day === today() ? '' : ' ghost')} onClick={() => setQr({ day: d.id, title: e.name + ' — ' + d.day })}>QR {d.day}</button>)}
        {hb && <button className="btn sm red" onClick={() => del(e)}>مسح</button>}
      </div></div>)}
  </>;
}

function Report({ say, me }) {
  const [days, setDays] = useState([]), [day, setDay] = useState(''), [rows, setRows] = useState([]), [c, setC] = useState('');
  const hb = me.role === 'high_board';
  useEffect(() => {
    sb.from('event_days').select('id,day,events(name,place)').lte('day', today()).order('day', { ascending: false })
      .then(({ data }) => { setDays(data || []); if (data && data[0]) setDay(data[0].id); });
  }, []);
  const load = useCallback(() => {
    if (day) sb.rpc('day_report', { p_day: day }).then(({ data, error }) => error ? say(error.message) : setRows(data || []));
  }, [day, say]);
  useEffect(() => { load(); }, [load]);
  const d = days.find(x => x.id === day);
  const view = hb && c ? rows.filter(r => r.committee === c) : rows;
  const n = k => view.filter(r => r.status === k).length;
  const exp = (kind, com) => {
    let r = com ? rows.filter(x => x.committee === com) : rows;
    const ab = kind === 'absent';
    r = ab ? r.filter(x => x.status === 'absent' || x.status === 'excused') : r.filter(x => x.status === 'present' || x.status === 'late');
    const cols = ['الاسم', 'الفرقة', 'الكلية', 'الرقم القومي', 'الواتساب', 'اللجنة', 'الحالة', 'وقت التسجيل', ...(ab ? ['العذر'] : [])];
    const aoa = [['الفاعلية', d.events.name], ['التاريخ', d.day], ['المكان', d.events.place || ''], [], cols,
      ...r.map(x => [x.name, x.year, x.faculty, x.national_id, x.whatsapp, x.committee, ST[x.status], fmt(x.scanned_at), ...(ab ? [x.reason || ''] : [])])];
    const wb = XLSX.utils.book_new(); wb.Workbook = { Views: [{ RTL: true }] };
    XLSX.utils.book_append_sheet(wb, XLSX.utils.aoa_to_sheet(aoa), 'Sheet1');
    XLSX.writeFile(wb, `${d.events.name}-${d.day}-${com || 'ALL'}-${ab ? 'absent' : 'present'}.xlsx`);
  };
  const excuse = async r => {
    const reason = prompt('سبب الغياب بعذر؟'); if (!reason) return;
    const { error } = await sb.rpc('set_excused', { p_day: day, p_member: r.member_id, p_reason: reason });
    error ? say(error.message) : load();
  };
  const del = async r => { if (confirm('مسح تسجيل الحضور؟')) { await sb.from('attendance').delete().eq('day_id', day).eq('member_id', r.member_id); load(); } };
  if (!d) return <p>لا توجد أيام فاعليات حتى الآن.</p>;
  return <>
    <label>اليوم</label>
    <select value={day} onChange={e => setDay(e.target.value)}>{days.map(x => <option key={x.id} value={x.id}>{x.events.name} — {x.day}</option>)}</select>
    {hb ? <>
      <label>اللجنة</label>
      <select value={c} onChange={e => setC(e.target.value)}><option value="">كل التيم</option>{COMMS.map(x => <option key={x}>{x}</option>)}</select>
    </> : <p><Tag s="gold" text={`تقرير لجنة ${me.committee || '—'} فقط`} /></p>}
    <div className="stats"><div><b>{n('present')}</b>حضر</div><div><b>{n('late')}</b>متأخر</div><div><b>{n('excused')}</b>بعذر</div><div><b>{n('absent')}</b>غائب</div></div>
    <div className="card"><b>تصدير Excel</b><div className="gap" style={{ marginTop: 8 }}>
      {hb ? <>
        <button className="btn sm" onClick={() => exp('present')}>كل الحضور</button>
        {COMMS.map(x => <button key={x} className="btn sm" onClick={() => exp('present', x)}>حضور {x}</button>)}
        <button className="btn sm red" onClick={() => exp('absent')}>الغياب</button>
      </> : <>
        <button className="btn sm" onClick={() => exp('present', me.committee)}>حضور {me.committee}</button>
        <button className="btn sm red" onClick={() => exp('absent', me.committee)}>غياب {me.committee}</button>
      </>}</div></div>
    <div className="card">{view.map(r => <div className="row" key={r.national_id}>
      <div>{r.name}<small>{r.committee} • {r.faculty}{r.scanned_at ? ' • ' + fmt(r.scanned_at) : ''}{r.reason ? ' • ' + r.reason : ''}</small></div>
      <div className="gap"><Tag s={r.status} />
        {r.status === 'absent' && r.member_id && <button className="btn sm ghost" onClick={() => excuse(r)}>بعذر</button>}
        {hb && (r.status === 'present' || r.status === 'late') && <button className="btn sm red" onClick={() => del(r)}>مسح</button>}
      </div></div>)}</div>
  </>;
}

function Admin({ say, onChanged }) {
  const [u, setU] = useState([]);
  const [reqs, setReqs] = useState([]);

  const load = useCallback(async () => {
    const [{ data: users }, { data: requests }] = await Promise.all([
      sb.from('profiles').select('*').order('status', { ascending: false }).order('created_at', { ascending: false }),
      sb.from('registration_requests').select('*').eq('status', 'pending').order('created_at', { ascending: false })
    ]);
    setU(users || []);
    setReqs(requests || []);
    onChanged && onChanged('high_board');
  }, [onChanged]);

  useEffect(() => { load(); }, [load]);

  const up = async (id, p) => { const { error } = await sb.from('profiles').update(p).eq('id', id); error ? say(error.message) : load(); };
  const del = async id => { if (confirm('حذف هذا الحساب؟')) { await sb.from('profiles').delete().eq('id', id); load(); } };
  const reviewReq = async (id, approve) => {
    const { error } = await sb.rpc('review_registration_request', { p_req_id: id, p_approve: approve });
    if (error) return say(error.message);
    say(approve ? 'تمت إضافة العضو لقاعدة البيانات وتفعيله ✅' : 'تم رفض الطلب');
    load();
  };

  const imp = async e => {
    const f = e.target.files[0]; if (!f) return;
    const wb = XLSX.read(await f.arrayBuffer());
    const j = XLSX.utils.sheet_to_json(wb.Sheets[wb.SheetNames[0]], { raw: false, defval: '' });
    const g = (o, ...k) => { for (const x of k) if (String(o[x] || '').trim()) return String(o[x]).trim(); return ''; };
    const cm = { oc: 'OC', hr: 'HR', media: 'Media' };
    const rows = j.map(o => ({ national_id: dig(g(o, 'الرقم القومي', 'الرقم القومى', 'national_id')), name: g(o, 'الاسم', 'name'), year: g(o, 'الفرقة'), faculty: g(o, 'الكلية'), whatsapp: dig(g(o, 'رقم الواتساب', 'الواتساب')), committee: cm[g(o, 'اللجنة', 'committee').toLowerCase()] || null })).filter(r => r.national_id && r.name);
    const { error } = await sb.from('roster').upsert(rows);
    say(error ? error.message : `تم استيراد ${rows.length} عضو ✅`); e.target.value = '';
  };

  return <>
    {reqs.length > 0 && (
      <div className="card warn">
        <h3>🔔 طلبات إضافة غير مسجلين بقاعدة البيانات ({reqs.length})</h3>
        <p style={{ margin: '4px 0 8px', fontSize: '.85rem' }}>أشخاص سجلوا لأول مرة وبياناتهم غير موجودة في الشيت — هل تريد إضافتهم لقاعدة البيانات وقبولهم كأعضاء؟</p>
        {reqs.map(r => (
          <div className="card" key={r.id} style={{ margin: '8px 0' }}>
            <div className="row" style={{ paddingTop: 0 }}>
              <div>
                <b>{r.name}</b>
                <small>قومي: {r.national_id} • {r.email || '—'}</small>
                <small>{r.faculty || '—'} • {r.year || '—'} • واتساب: {r.whatsapp || '—'}</small>
              </div>
              <Tag s="gold" text={r.committee} />
            </div>
            <div className="gap" style={{ marginTop: 8 }}>
              <button className="btn sm green" onClick={() => reviewReq(r.id, true)}>قبول وإضافة لقاعدة البيانات ✅</button>
              <button className="btn sm red" onClick={() => reviewReq(r.id, false)}>رفض</button>
            </div>
          </div>
        ))}
      </div>
    )}

    <div className="card"><h3>استيراد شيت الأعضاء (Excel)</h3>
      <p>الأعمدة: الاسم، الفرقة، الكلية، الرقم القومي، رقم الواتساب، اللجنة (OC / HR / Media)</p>
      <input type="file" accept=".xlsx,.xls,.csv" onChange={imp} /></div>

    <h3>الحسابات ({u.length})</h3>
    {u.map(x => <div className="card" key={x.id}>
      <div className="row"><div>{x.name}<small>{x.committee || 'بدون لجنة'} • {x.national_id}</small></div><Tag s={x.status === 'approved' ? 'present' : x.status === 'rejected' ? 'absent' : 'late'} /></div>
      <div className="gap">
        {x.status !== 'approved' && <button className="btn sm" onClick={() => up(x.id, { status: 'approved' })}>موافقة</button>}
        {x.status !== 'rejected' && <button className="btn sm ghost" onClick={() => up(x.id, { status: 'rejected' })}>رفض</button>}
        <select style={{ width: 'auto', margin: 0 }} value={x.role} onChange={e => up(x.id, { role: e.target.value })}>
          <option value="member">Member</option><option value="head">Head</option><option value="high_board">High Board</option></select>
        <select style={{ width: 'auto', margin: 0 }} value={x.committee || ''} onChange={e => up(x.id, { committee: e.target.value || null })}>
          <option value="">بدون لجنة</option>
          {COMMS.map(c => <option key={c}>{c}</option>)}</select>
        <button className="btn sm red" onClick={() => del(x.id)}>حذف</button>
      </div></div>)}
  </>;
}

function Me({ me, say, reload, out }) {
  const [f, setF] = useState({ name: me.name || '', year: me.year || '', faculty: me.faculty || '', whatsapp: me.whatsapp || '', committee: me.committee || '' });
  const set = k => e => setF({ ...f, [k]: e.target.value });
  const save = async () => {
    const payload = { ...f, committee: f.committee || null };
    const { error } = await sb.from('profiles').update(payload).eq('id', me.id);
    say(error ? error.message : 'تم حفظ بياناتك ✅');
    reload();
  };
  return <><div className="card">
    <label>الرقم القومي</label><input value={me.national_id} disabled />
    <label>الاسم</label><input value={f.name} onChange={set('name')} />
    <label>الفرقة</label><input value={f.year} onChange={set('year')} />
    <label>الكلية</label><input value={f.faculty} onChange={set('faculty')} />
    <label>رقم الواتساب</label><input inputMode="tel" value={f.whatsapp} onChange={set('whatsapp')} />
    <label>اللجنة</label><select value={f.committee} onChange={set('committee')}><option value="">بدون لجنة</option>{COMMS.map(c => <option key={c}>{c}</option>)}</select>
    <button className="btn big" onClick={save}>حفظ بياناتي</button></div>{out}</>;
}

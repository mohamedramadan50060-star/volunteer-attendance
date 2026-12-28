import { useState } from 'react';
import { sb } from '../lib/supabase';
import { OFFICIAL_FACULTIES, PREP_FACULTIES, TEAM_COMMS, dig, getYearOptions, isArabicFullName, triggerPush } from './utils';

export function Auth({ say, onNeedRequest, onDone }) {
  const [m, setM] = useState('in');
  const [f, setF] = useState({ email: '', pw: '', pw2: '', nid: '' });
  const [b, setB] = useState(false);
  const set = k => e => setF({ ...f, [k]: e.target.value });

  const go = async e => {
    e.preventDefault();
    if (b) return;
    setB(true);
    try {
      if (m === 'in') {
        const { error } = await sb.auth.signInWithPassword({ email: f.email.trim(), password: f.pw });
        if (error) say('الإيميل أو الباسورد غير صحيح — يمكنك استخدام "نسيت كلمة المرور؟"');
      } else if (m === 'forgot') {
        const nid = dig(f.nid);
        const email = f.email.trim();
        if (!email) { say('اكتب البريد الإلكتروني'); return; }
        if (!/^\d{14}$/.test(nid)) { say('الرقم القومي لازم 14 رقم لتأكيد هويتك'); return; }
        if (f.pw.length < 6) { say('كلمة المرور الجديدة لازم 6 أحرف على الأقل'); return; }
        if (f.pw !== f.pw2) { say('كلمتا المرور غير متطابقتين'); return; }
        const { error: resetErr } = await sb.rpc('reset_password_with_nid', {
          p_email: email,
          p_nid: nid,
          p_new_password: f.pw
        });
        if (resetErr) { say(resetErr.message); return; }
        say('تم تعيين كلمة المرور الجديدة بنجاح ✅ جاري تسجيل الدخول…');
        const { error: signErr } = await sb.auth.signInWithPassword({ email, password: f.pw });
        if (signErr) {
          setM('in');
          say('تم تغيير كلمة المرور ✅ يمكنك الآن تسجيل الدخول');
        } else {
          await onDone();
        }
      } else {
        const nid = dig(f.nid);
        if (!/^\d{14}$/.test(nid)) { say('الرقم القومي لازم 14 رقم'); return; }
        if (f.pw.length < 6) { say('الباسورد 6 أحرف على الأقل'); return; }
        const { data, error } = await sb.auth.signUp({ email: f.email.trim(), password: f.pw });
        if (error) {
          const msgLow = (error.message || '').toLowerCase();
          if (msgLow.includes('already registered') || msgLow.includes('exists')) {
            say('هذا البريد الإلكتروني مسجل بالفعل — جرّب تسجيل الدخول أو اضغط "نسيت كلمة المرور؟"');
          } else {
            say(error.message);
          }
          return;
        }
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
    } finally {
      setB(false);
    }
  };

  return (
    <form className="center card anim-up" onSubmit={go} style={{ padding: 22 }}>
      <img src="/logo.png" alt="شعار الفريق" className="logo-hero" />
      <h2 style={{ margin: '6px 0 14px', color: 'var(--navy)' }}>
        {m === 'in' ? 'تسجيل الدخول' : m === 'forgot' ? 'إعادة تعيين كلمة المرور' : 'إنشاء حساب جديد'}
      </h2>
      {(m === 'up' || m === 'forgot') && (
        <>
          <label>الرقم القومي (14 رقم {m === 'forgot' ? '— لتأكيد الحساب' : ''})</label>
          <input inputMode="numeric" placeholder="مثال: 30105010201693" value={f.nid} onChange={set('nid')} required />
        </>
      )}
      <label>البريد الإلكتروني (Gmail)</label>
      <input type="email" placeholder="name@gmail.com" value={f.email} onChange={set('email')} required />
      <label>{m === 'forgot' ? 'كلمة المرور الجديدة (6 أحرف فأكثر)' : 'كلمة المرور'}</label>
      <input type="password" placeholder="••••••••" value={f.pw} onChange={set('pw')} required />
      {m === 'forgot' && (
        <>
          <label>تأكيد كلمة المرور الجديدة</label>
          <input type="password" placeholder="••••••••" value={f.pw2} onChange={set('pw2')} required />
        </>
      )}
      <button type="submit" className="btn big" disabled={b}>
        {b ? 'جاري التنفيذ…' : m === 'in' ? 'دخول' : m === 'forgot' ? 'تأكيد الرقم القومي وحفظ كلمة المرور 🔑' : 'إنشاء الحساب'}
      </button>

      {m === 'in' && (
        <button
          type="button"
          className="btn ghost"
          style={{ width: '100%', marginTop: 10 }}
          onClick={() => setM('forgot')}
        >
          🔑 نسيت كلمة المرور؟ (استرجاع بالرقم القومي)
        </button>
      )}

      <button
        type="button"
        className="btn ghost"
        style={{ width: '100%', marginTop: 8 }}
        onClick={() => setM(m === 'in' ? 'up' : 'in')}
      >
        {m === 'in' ? 'ليس لديك حساب؟ سجّل الآن' : 'العودة لتسجيل الدخول'}
      </button>
    </form>
  );
}

export function LinkNid({ say, out, initialNid, onDone }) {
  const [nid, setNid] = useState(initialNid || '');
  const [askDetails, setAskDetails] = useState(!!initialNid);
  const [f, setF] = useState({ name: '', year: '', faculty: '', whatsapp: '', committee: 'OC' });
  const [b, setB] = useState(false);
  const set = k => e => setF({ ...f, [k]: e.target.value });
  const yearOptions = getYearOptions(f.faculty);

  const changeFaculty = e => {
    const fac = e.target.value;
    const valid = getYearOptions(fac);
    setF(prev => ({ ...prev, faculty: fac, year: valid.includes(prev.year) ? prev.year : '' }));
  };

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
    const cleanName = f.name.replace(/\s+/g, ' ').trim();
    if (!/^\d{14}$/.test(clean)) return say('الرقم القومي لازم 14 رقم');
    if (!isArabicFullName(cleanName)) {
      return say('يجب كتابة الاسم بالكامل باللغة العربية فقط (ثنائي على الأقل وبدون حروف إنجليزية أو أرقام)');
    }
    if (!OFFICIAL_FACULTIES.includes(f.faculty)) {
      return say('اختر الكلية من القائمة الرسمية (21 كلية)');
    }
    if (!yearOptions.includes(f.year)) {
      return say('اختر الفرقة الدراسية المناسبة للكلية');
    }
    setB(true);
    const { error } = await sb.rpc('submit_registration_request', {
      p_nid: clean,
      p_name: cleanName,
      p_year: f.year,
      p_faculty: f.faculty,
      p_whatsapp: dig(f.whatsapp),
      p_committee: f.committee
    });
    setB(false);
    if (error) return say(error.message);
    triggerPush(sb, 'new_registration');
    say('تم إرسال طلبك للـ High Board بنجاح ✅');
    onDone();
  };

  return (
    <div className="center card anim-up" style={{ textAlign: 'right', padding: 20 }}>
      <h3 style={{ textAlign: 'center', marginTop: 0 }}>
        {askDetails ? 'طلب انضمام لقاعدة البيانات' : 'اربط حسابك ببياناتك'}
      </h3>
      {askDetails && (
        <div className="card warn" style={{ marginBottom: 12 }}>
          رقمك القومي غير موجود في قاعدة البيانات الحالية. اكتب بياناتك وهيتبعت طلب للـ High Board لإضافتك والموافقة على عضويتك.
        </div>
      )}
      <label>الرقم القومي (14 رقم)</label>
      <input inputMode="numeric" value={nid} onChange={e => setNid(e.target.value)} />
      {!askDetails ? (
        <button className="btn big" disabled={b} onClick={checkNid}>التحقق والربط</button>
      ) : (
        <>
          <label>الاسم رباعي (باللغة العربية فقط)</label>
          <input placeholder="مثال: محمد أحمد علي حسن" value={f.name} onChange={set('name')} />
          <label>الكلية (جامعة الإسكندرية)</label>
          <select value={f.faculty} onChange={changeFaculty}>
            <option value="">اختر الكلية…</option>
            {OFFICIAL_FACULTIES.map(fc => <option key={fc} value={fc}>{fc}</option>)}
          </select>
          <label>
            الفرقة الدراسية
            {f.faculty && !PREP_FACULTIES.includes(f.faculty) ? '' : ' (إعدادي للهندسة وفنون جميلة فقط)'}
          </label>
          <select value={f.year} onChange={set('year')} disabled={!f.faculty}>
            <option value="">{f.faculty ? 'اختر الفرقة الدراسية…' : 'اختر الكلية أولاً'}</option>
            {yearOptions.map(yr => <option key={yr} value={yr}>{yr}</option>)}
          </select>
          <label>رقم الواتساب</label><input inputMode="tel" placeholder="01xxxxxxxxx" value={f.whatsapp} onChange={set('whatsapp')} />
          <label>اللجنة</label>
          <select value={f.committee} onChange={set('committee')}>
            {TEAM_COMMS.map(c => <option key={c}>{c}</option>)}
            <option value="High Board">High Board</option>
          </select>
          <button className="btn big" disabled={b} onClick={sendReq}>إرسال الطلب للـ High Board</button>
        </>
      )}
      <div style={{ textAlign: 'center', marginTop: 12 }}>{out}</div>
    </div>
  );
}

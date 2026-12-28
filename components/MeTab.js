import { useState } from 'react';
import { sb } from '../lib/supabase';
import { COMMS, OFFICIAL_FACULTIES, PREP_FACULTIES, dig, getYearOptions, normalizeFaculty, normalizeYear } from './utils';
import { Icon } from './Icons';

export function Me({ me, say, reload, out }) {
  const hb = me.role === 'high_board';
  const initFacRaw = normalizeFaculty(me.faculty, me.national_id);
  const initFac = OFFICIAL_FACULTIES.includes(initFacRaw) ? initFacRaw : '';
  const initYrRaw = normalizeYear(me.year, initFac, me.national_id);
  const initYr = getYearOptions(initFac).includes(initYrRaw) ? initYrRaw : '';
  const [f, setF] = useState({
    national_id: me.national_id || '',
    name: me.name || '',
    year: initYr,
    faculty: initFac,
    whatsapp: me.whatsapp || '',
    committee: me.committee || (hb ? 'High Board' : '')
  });
  const [busy, setBusy] = useState(false);
  const set = k => e => setF({ ...f, [k]: e.target.value });
  const yearOptions = getYearOptions(f.faculty);

  const changeFaculty = e => {
    const fac = e.target.value;
    const valid = getYearOptions(fac);
    setF(prev => ({ ...prev, faculty: fac, year: valid.includes(prev.year) ? prev.year : '' }));
  };

  const save = async e => {
    e.preventDefault();
    const cleanNid = dig(f.national_id);
    if (!/^\d{14}$/.test(cleanNid)) return say('الرقم القومي لازم 14 رقم');
    if (f.name.trim().length < 2) return say('اكتب الاسم بالكامل');
    if (f.faculty && !OFFICIAL_FACULTIES.includes(f.faculty)) return say('اختر الكلية من القائمة الرسمية');
    if (f.year && !yearOptions.includes(f.year)) return say('الفرقة غير متوافقة مع الكلية المختارة');
    setBusy(true);

    if (cleanNid !== me.national_id) {
      const { error: nidErr } = await sb.rpc('update_national_id', {
        p_target_id: me.id,
        p_new_nid: cleanNid
      });
      if (nidErr) { setBusy(false); return say(nidErr.message); }
    }

    const payload = {
      name: f.name.trim(),
      year: f.year || null,
      faculty: f.faculty || null,
      whatsapp: dig(f.whatsapp)
    };
    if (hb) payload.committee = f.committee || null;

    const { error } = await sb.from('profiles').update(payload).eq('id', me.id);
    setBusy(false);
    if (error) return say(error.message);
    say('تم حفظ بياناتك بنجاح ✅');
    reload();
  };

  return (
    <div className="anim-up">
      <form className="card" onSubmit={save}>
        <h3 style={{ marginTop: 0 }} className="gap"><Icon name="me" /> بيانات حسابي</h3>
        <label>الرقم القومي (يمكنك تعديله لو فيه خطأ)</label>
        <input inputMode="numeric" value={f.national_id} onChange={set('national_id')} />
        <label>الاسم</label>
        <input value={f.name} onChange={set('name')} />
        <div className="grid-2">
          <div>
            <label>الكلية (21 كلية رسمية)</label>
            <select value={f.faculty} onChange={changeFaculty}>
              <option value="">اختر الكلية…</option>
              {OFFICIAL_FACULTIES.map(fc => <option key={fc} value={fc}>{fc}</option>)}
            </select>
          </div>
          <div>
            <label>
              الفرقة الدراسية {f.faculty && !PREP_FACULTIES.includes(f.faculty) ? '' : '(إعدادي للهندسة وفنون جميلة)'}
            </label>
            <select value={f.year} onChange={set('year')} disabled={!f.faculty}>
              <option value="">{f.faculty ? 'اختر الفرقة…' : 'اختر الكلية أولاً'}</option>
              {yearOptions.map(yr => <option key={yr} value={yr}>{yr}</option>)}
            </select>
          </div>
        </div>
        <label>رقم الواتساب</label>
        <input inputMode="tel" placeholder="01xxxxxxxxx" value={f.whatsapp} onChange={set('whatsapp')} />
        <label>اللجنة {!hb && <small>(التعديل من High Board فقط)</small>}</label>
        {hb ? (
          <select value={f.committee} onChange={set('committee')}>
            <option value="">بدون لجنة</option>
            {COMMS.map(c => <option key={c}>{c}</option>)}
          </select>
        ) : (
          <input value={me.committee || 'بدون لجنة'} disabled />
        )}
        <button type="submit" className="btn big" disabled={busy}>
          {busy ? 'جاري الحفظ…' : 'حفظ بياناتي'}
        </button>
      </form>
      <div style={{ marginTop: 12 }}>{out}</div>
    </div>
  );
}

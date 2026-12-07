import { useState } from 'react';
import { sb } from '../lib/supabase';
import { COMMS, dig } from './utils';
import { Icon } from './Icons';

export function Me({ me, say, reload, out }) {
  const hb = me.role === 'high_board';
  const [f, setF] = useState({
    national_id: me.national_id || '',
    name: me.name || '',
    year: me.year || '',
    faculty: me.faculty || '',
    whatsapp: me.whatsapp || '',
    committee: me.committee || (hb ? 'High Board' : '')
  });
  const [busy, setBusy] = useState(false);
  const set = k => e => setF({ ...f, [k]: e.target.value });

  const save = async e => {
    e.preventDefault();
    const cleanNid = dig(f.national_id);
    if (!/^\d{14}$/.test(cleanNid)) return say('الرقم القومي لازم 14 رقم');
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
      year: f.year.trim(),
      faculty: f.faculty.trim(),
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
            <label>الكلية</label>
            <input value={f.faculty} onChange={set('faculty')} />
          </div>
          <div>
            <label>الفرقة</label>
            <input value={f.year} onChange={set('year')} />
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

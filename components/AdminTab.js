import { useEffect, useState, useCallback } from 'react';
import * as XLSX from 'xlsx';
import { sb } from '../lib/supabase';
import { COMMS, dig } from './utils';
import { MemberLine, Tag } from './ui';
import { Icon } from './Icons';

export function Admin({ say, onChanged, ask }) {
  const [u, setU] = useState([]);
  const [reqs, setReqs] = useState([]);
  const [q, setQ] = useState('');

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

  const up = async (id, p) => {
    const { error } = await sb.from('profiles').update(p).eq('id', id);
    if (error) return say(error.message);
    say('تم التحديث ✅');
    load();
  };

  const editNid = x => {
    ask({
      type: 'prompt',
      title: `تعديل الرقم القومي — ${x.name}`,
      defaultValue: x.national_id,
      placeholder: 'أدخل 14 رقم بالضبط',
      confirmText: 'تحديث الرقم القومي',
      onConfirm: async newNid => {
        const clean = dig(newNid);
        if (!/^\d{14}$/.test(clean)) return say('الرقم القومي لازم 14 رقم');
        const { error } = await sb.rpc('update_national_id', { p_target_id: x.id, p_new_nid: clean });
        if (error) return say(error.message);
        say('تم تحديث الرقم القومي ✅');
        load();
      }
    });
  };

  const del = x => {
    ask({
      type: 'confirm',
      danger: true,
      title: `حذف حساب ${x.name}؟`,
      body: 'سيتم حذف ملف العضو من التطبيق (مع بقائه في شيت roster).',
      confirmText: 'حذف الحساب',
      onConfirm: async () => {
        const { error } = await sb.from('profiles').delete().eq('id', x.id);
        if (error) return say(error.message);
        say('تم حذف الحساب');
        load();
      }
    });
  };

  const reviewReq = async (id, approve) => {
    const { error } = await sb.rpc('review_registration_request', { p_req_id: id, p_approve: approve });
    if (error) return say(error.message);
    say(approve ? 'تمت إضافة العضو لقاعدة البيانات وتفعيله ✅' : 'تم رفض الطلب');
    load();
  };

  const imp = async e => {
    const f = e.target.files[0];
    if (!f) return;
    const wb = XLSX.read(await f.arrayBuffer());
    const j = XLSX.utils.sheet_to_json(wb.Sheets[wb.SheetNames[0]], { raw: false, defval: '' });
    const g = (o, ...k) => { for (const x of k) if (String(o[x] || '').trim()) return String(o[x]).trim(); return ''; };
    const cm = { oc: 'OC', hr: 'HR', media: 'Media', 'high board': 'High Board', high_board: 'High Board', hb: 'High Board' };
    const rows = j.map(o => ({
      national_id: dig(g(o, 'الرقم القومي', 'الرقم القومى', 'national_id')),
      name: g(o, 'الاسم', 'name'),
      year: g(o, 'الفرقة'),
      faculty: g(o, 'الكلية'),
      whatsapp: dig(g(o, 'رقم الواتساب', 'الواتساب')),
      committee: cm[g(o, 'اللجنة', 'committee').toLowerCase()] || null
    })).filter(r => r.national_id && r.name);
    const { error } = await sb.from('roster').upsert(rows);
    say(error ? error.message : `تم استيراد ${rows.length} عضو لقاعدة البيانات ✅`);
    e.target.value = '';
  };

  const filtered = u.filter(x => !q || (x.name || '').includes(q) || x.national_id.includes(q) || (x.committee || '').includes(q));

  return (
    <div className="anim-up">
      {reqs.length > 0 && (
        <div className="card warn">
          <h3 style={{ marginTop: 0 }} className="gap">
            <Icon name="bell" /> طلبات إضافة غير مسجلين بقاعدة البيانات ({reqs.length})
          </h3>
          <p style={{ margin: '4px 0 8px', fontSize: '.85rem' }}>
            أشخاص سجلوا لأول مرة وبياناتهم غير موجودة في الشيت — عند القبول يتم إضافتهم إلى `roster` وقبولهم كأعضاء تلقائياً:
          </p>
          {reqs.map(r => (
            <div className="card" key={r.id} style={{ margin: '8px 0' }}>
              <div className="row" style={{ paddingTop: 0, borderBottom: 0 }}>
                <MemberLine m={r} extra={`قومي: ${r.national_id} • ${r.email || '—'}`} />
              </div>
              <div className="gap" style={{ marginTop: 8 }}>
                <button className="btn sm green" onClick={() => reviewReq(r.id, true)}>قبول وإضافة لقاعدة البيانات ✅</button>
                <button className="btn sm red" onClick={() => reviewReq(r.id, false)}>رفض</button>
              </div>
            </div>
          ))}
        </div>
      )}

      <div className="card">
        <h3 style={{ marginTop: 0 }} className="gap"><Icon name="excel" /> استيراد شيت الأعضاء (Excel / CSV)</h3>
        <p style={{ fontSize: '.85rem', color: 'var(--muted)' }}>
          الأعمدة: الاسم، الفرقة، الكلية، الرقم القومي، رقم الواتساب، اللجنة (OC / HR / Media / High Board)
        </p>
        <input type="file" accept=".xlsx,.xls,.csv" onChange={imp} />
      </div>

      <div className="card">
        <div className="row" style={{ paddingTop: 0 }}>
          <b>الحسابات المسجلة ({filtered.length})</b>
        </div>
        <input
          placeholder="ابحث بالاسم أو الرقم القومي أو اللجنة…"
          value={q}
          onChange={e => setQ(e.target.value)}
        />
        {filtered.map(x => (
          <div className="card" key={x.id} style={{ background: '#fbfdff' }}>
            <div className="row" style={{ paddingTop: 0 }}>
              <MemberLine m={x} extra={`قومي: ${x.national_id}`} />
              <Tag s={x.status === 'approved' ? 'present' : x.status === 'rejected' ? 'absent' : 'late'} text={x.status === 'approved' ? 'مفعل' : x.status === 'rejected' ? 'مرفوض' : 'معلق'} />
            </div>
            <div className="gap" style={{ marginTop: 8 }}>
              {x.status !== 'approved' && <button className="btn sm green" onClick={() => up(x.id, { status: 'approved' })}>موافقة</button>}
              {x.status !== 'rejected' && <button className="btn sm ghost" onClick={() => up(x.id, { status: 'rejected' })}>رفض</button>}
              <select
                style={{ width: 'auto', margin: 0 }}
                value={x.role}
                onChange={e => {
                  const nextRole = e.target.value;
                  const patch = { role: nextRole };
                  if (nextRole === 'high_board' && !x.committee) patch.committee = 'High Board';
                  up(x.id, patch);
                }}
              >
                <option value="member">Member</option>
                <option value="head">Head</option>
                <option value="high_board">High Board</option>
              </select>
              <select
                style={{ width: 'auto', margin: 0 }}
                value={x.committee || ''}
                onChange={e => up(x.id, { committee: e.target.value || null })}
              >
                <option value="">بدون لجنة</option>
                {COMMS.map(c => <option key={c}>{c}</option>)}
              </select>
              <button className="btn sm ghost" onClick={() => editNid(x)}>تعديل الرقم القومي</button>
              <button className="btn sm red" onClick={() => del(x)}>حذف</button>
            </div>
          </div>
        ))}
      </div>
    </div>
  );
}

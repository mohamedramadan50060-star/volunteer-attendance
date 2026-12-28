import { useEffect, useState, useCallback } from 'react';
import { sb } from '../lib/supabase';
import { exportXlsx, readTableFile } from './excel';
import { ACC_ST, COMMS, OFFICIAL_FACULTIES, dig, exportAuditExcel, exportRosterExcel, fmt, getYearOptions, normalizeFaculty, normalizeYear, triggerPush } from './utils';
import { MemberLine, Tag } from './ui';
import { Icon } from './Icons';

export function Admin({ say, onChanged, ask, liveTick }) {
  const [sub, setSub] = useState('accounts');
  const [u, setU] = useState([]);
  const [reqs, setReqs] = useState([]);
  const [roster, setRoster] = useState([]);
  const [logs, setLogs] = useState([]);
  const [q, setQ] = useState('');
  const [logAction, setLogAction] = useState('');
  const [rf, setRf] = useState({ national_id: '', name: '', faculty: '', year: '', whatsapp: '', committee: 'OC' });
  const [savingRoster, setSavingRoster] = useState(false);
  const [syncingRoster, setSyncingRoster] = useState(false);

  const load = useCallback(async () => {
    const [
      { data: users, error: uErr },
      { data: requests, error: reqErr },
      { data: rList, error: rErr },
      { data: aLogs, error: lErr }
    ] = await Promise.all([
      sb.from('profiles').select('*').order('status', { ascending: false }).order('created_at', { ascending: false }),
      sb.from('registration_requests').select('*').eq('status', 'pending').order('created_at', { ascending: false }),
      sb.rpc('roster_directory'),
      sb.from('audit_logs').select('*').order('created_at', { ascending: false }).limit(120)
    ]);
    const err = uErr || reqErr || rErr || lErr;
    if (err && say) say(err.message);
    if (Array.isArray(users)) setU(users);
    if (Array.isArray(requests)) setReqs(requests);
    if (Array.isArray(rList)) setRoster(rList);
    if (Array.isArray(aLogs)) setLogs(aLogs);
    onChanged && onChanged('high_board');
  }, [onChanged, say]);

  useEffect(() => { load(); }, [load, liveTick]);

  const upProfile = async (x, patch) => {
    const nextRole = patch.role ?? x.role;
    const nextStatus = patch.status ?? x.status;
    const nextComm = 'committee' in patch ? patch.committee : x.committee;
    const { error } = await sb.rpc('admin_update_profile', {
      p_id: x.id,
      p_role: nextRole,
      p_status: nextStatus,
      p_committee: nextComm || null
    });
    if (error) return say(error.message);
    if (patch.status === 'approved') triggerPush(sb, 'user_approved', null, x.id);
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

  const delProfile = x => {
    ask({
      type: 'confirm',
      danger: true,
      title: `حذف حساب ${x.name}؟`,
      body: 'سيتم حذف ملف العضو من التطبيق (مع بقائه في شيت roster وتسجيل الإجراء في السجل الرقابي).',
      confirmText: 'حذف الحساب',
      onConfirm: async () => {
        const { error } = await sb.rpc('admin_delete_profile', { p_id: x.id });
        if (error) return say(error.message);
        say('تم حذف الحساب');
        load();
      }
    });
  };

  const reviewReq = async (id, approve) => {
    const { error } = await sb.rpc('review_registration_request', { p_req_id: id, p_approve: approve });
    if (error) return say(error.message);
    if (approve) triggerPush(sb, 'user_approved', null, id);
    say(approve ? 'تمت إضافة العضو لقاعدة البيانات وتفعيله ✅' : 'تم رفض الطلب');
    load();
  };

  const downloadTemplate = async () => {
    const aoa = [
      ['الاسم', 'الفرقة', 'الكلية', 'الرقم القومي', 'رقم الواتساب', 'اللجنة'],
      ['أحمد محمد علي', 'الفرقة الثالثة', 'الهندسة', '30201010203040', '01012345678', 'OC'],
      ['سارة محمود حسن', 'الفرقة الثانية', 'الاداب', '30305050204050', '01123456789', 'HR']
    ];
    await exportXlsx('نموذج-استيراد-الأعضاء.xlsx', 'الأعضاء', aoa);
    say('تم تحميل نموذج Excel الجاهز ✅');
  };

  const imp = async e => {
    const f = e.target.files[0];
    if (!f) return;
    try {
      const j = await readTableFile(f);
      const g = (o, ...k) => { for (const x of k) if (String(o[x] || '').trim()) return String(o[x]).trim(); return ''; };
      const cm = { oc: 'OC', hr: 'HR', media: 'Media', 'high board': 'High Board', high_board: 'High Board', hb: 'High Board' };
      const rows = j.map(o => {
        const nid = dig(g(o, 'الرقم القومي', 'الرقم القومى', 'national_id'));
        const normFac = normalizeFaculty(g(o, 'الكلية'), nid);
        const normYr = normalizeYear(g(o, 'الفرقة'), normFac, nid);
        return {
          national_id: nid,
          name: g(o, 'الاسم', 'name'),
          year: normYr === 'غير محددة' ? '' : normYr,
          faculty: normFac === 'غير محددة' ? '' : normFac,
          whatsapp: dig(g(o, 'رقم الواتساب', 'الواتساب')),
          committee: cm[g(o, 'اللجنة', 'committee').toLowerCase()] || null
        };
      }).filter(r => /^\d{14}$/.test(r.national_id) && r.name);
      if (rows.length === 0) {
        say('لم يتم العثور على صفوف صالحة (تأكد من أسماء الأعمدة والرقم القومي 14 رقم)');
      } else {
        const { data: cnt, error } = await sb.rpc('import_roster_batch', { p_rows: rows });
        say(error ? error.message : `تم استيراد/تحديث ${cnt ?? rows.length} عضو في قاعدة البيانات ✅`);
        load();
      }
    } catch {
      say('تعذر قراءة الملف — تأكد إنه بصيغة .xlsx أو .csv');
    }
    e.target.value = '';
  };

  const saveRosterMember = async e => {
    e.preventDefault();
    if (savingRoster) return;
    const cleanNid = dig(rf.national_id);
    if (!/^\d{14}$/.test(cleanNid)) return say('الرقم القومي لازم 14 رقم');
    if (rf.name.trim().length < 2) return say('اكتب الاسم بالكامل');
    setSavingRoster(true);
    try {
      const { error } = await sb.rpc('upsert_roster_member', {
        p_nid: cleanNid,
        p_name: rf.name.trim(),
        p_year: rf.year.trim(),
        p_faculty: rf.faculty.trim(),
        p_whatsapp: dig(rf.whatsapp),
        p_committee: rf.committee || null
      });
      if (error) return say(error.message);
      say('تم حفظ بيانات العضو في قاعدة البيانات ✅');
      setRf({ national_id: '', name: '', faculty: '', year: '', whatsapp: '', committee: 'OC' });
      load();
    } finally {
      setSavingRoster(false);
    }
  };

  const syncFromAccounts = async () => {
    if (syncingRoster) return;
    setSyncingRoster(true);
    try {
      const { data, error } = await sb.rpc('sync_accounts_to_roster');
      if (error) return say(error.message);
      const res = data || {};
      say(`تم سحب ومزامنة بيانات الحسابات ✅ (إجمالي ${res.total || 0} • إضافة ${res.inserted || 0} • تحديث ${res.updated_roster || 0})`);
      load();
    } finally {
      setSyncingRoster(false);
    }
  };

  const deleteRoster = r => {
    const hasAcc = r.account_status && r.account_status !== 'unregistered';
    ask({
      type: 'confirm',
      danger: true,
      title: `حذف ${r.name} من قاعدة البيانات (Roster)؟`,
      body: hasAcc
        ? `الرقم القومي: ${r.national_id} — العضو لديه حساب بالتطبيق وسيتم حذف بياناته وحسابه بالكامل ليتمكن من إعادة التسجيل من جديد إذا رغب.`
        : `الرقم القومي: ${r.national_id}`,
      confirmText: hasAcc ? 'حذف العضو وحسابه نهائياً' : 'حذف من القاعدة',
      onConfirm: async () => {
        const { error } = await sb.rpc('delete_roster_member', { p_nid: r.national_id, p_force: !!hasAcc });
        if (error) return say(error.message);
        say('تم الحذف بنجاح — ويمكنه الآن إعادة التسجيل من جديد إذا رغب ✅');
        load();
      }
    });
  };

  const filteredUsers = u.filter(x => !q || (x.name || '').includes(q) || x.national_id.includes(q) || (x.committee || '').includes(q));
  const filteredRoster = roster.filter(r => !q || (r.name || '').includes(q) || r.national_id.includes(q) || (r.committee || '').includes(q) || (r.faculty || '').includes(q));
  const filteredLogs = logs.filter(l => {
    if (logAction && l.action !== logAction) return false;
    return !q || (l.actor_name || '').includes(q) || (l.action || '').includes(q) || (l.target_name || '').includes(q) || (l.details || '').includes(q);
  });
  const actionOptions = Array.from(new Set(logs.map(l => l.action).filter(Boolean)));

  return (
    <div className="anim-up">
      <div className="card">
        <div className="gap">
          <button type="button" className={'btn sm ' + (sub === 'accounts' ? '' : 'ghost')} onClick={() => setSub('accounts')}>
            👤 الحسابات والطلبات ({u.length})
          </button>
          <button type="button" className={'btn sm ' + (sub === 'roster' ? '' : 'ghost')} onClick={() => setSub('roster')}>
            📋 قاعدة البيانات ({roster.length})
          </button>
          <button type="button" className={'btn sm ' + (sub === 'audit' ? '' : 'ghost')} onClick={() => setSub('audit')}>
            🛡️ السجل الرقابي ({logs.length})
          </button>
        </div>
      </div>

      {sub === 'accounts' && (
        <>
          {reqs.length > 0 && (
            <div className="card warn">
              <h3 style={{ marginTop: 0 }} className="gap">
                <Icon name="bell" /> طلبات إضافة غير مسجلين بقاعدة البيانات ({reqs.length})
              </h3>
              <p style={{ margin: '4px 0 8px', fontSize: '.85rem' }}>
                أشخاص سجلوا لأول مرة وبياناتهم غير موجودة في الشيت — عند القبول يتم إضافتهم إلى Roster وقبولهم تلقائياً:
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
            <div className="row" style={{ paddingTop: 0 }}>
              <h3 style={{ margin: 0 }} className="gap"><Icon name="excel" /> استيراد شيت الأعضاء</h3>
              <button type="button" className="btn sm ghost" onClick={downloadTemplate}>
                <Icon name="download" size={14} /> تحميل نموذج Excel
              </button>
            </div>
            <p style={{ fontSize: '.84rem', color: 'var(--muted)' }}>
              الأعمدة: الاسم، الفرقة، الكلية، الرقم القومي، رقم الواتساب، اللجنة (OC / HR / Media / High Board)
            </p>
            <input type="file" accept=".xlsx,.csv" onChange={imp} />
          </div>

          <div className="card">
            <div className="row" style={{ paddingTop: 0 }}>
              <b>الحسابات المسجلة ({filteredUsers.length})</b>
            </div>
            <input
              placeholder="ابحث بالاسم أو الرقم القومي أو اللجنة…"
              value={q}
              onChange={e => setQ(e.target.value)}
            />
            {filteredUsers.map(x => (
              <div className="card" key={x.id} style={{ background: '#fbfdff' }}>
                <div className="row" style={{ paddingTop: 0 }}>
                  <MemberLine m={x} extra={`قومي: ${x.national_id}`} />
                  <Tag s={x.status === 'approved' ? 'present' : x.status === 'rejected' ? 'absent' : 'late'} text={x.status === 'approved' ? 'مفعل' : x.status === 'rejected' ? 'مرفوض' : 'معلق'} />
                </div>
                <div className="gap" style={{ marginTop: 8 }}>
                  {x.status !== 'approved' && <button className="btn sm green" onClick={() => upProfile(x, { status: 'approved' })}>موافقة</button>}
                  {x.status !== 'rejected' && <button className="btn sm ghost" onClick={() => upProfile(x, { status: 'rejected' })}>رفض</button>}
                  <select
                    style={{ width: 'auto', margin: 0 }}
                    value={x.role}
                    onChange={e => {
                      const nextRole = e.target.value;
                      const patch = { role: nextRole };
                      if (nextRole === 'high_board' && !x.committee) patch.committee = 'High Board';
                      upProfile(x, patch);
                    }}
                  >
                    <option value="member">Member</option>
                    <option value="head">Head</option>
                    <option value="high_board">High Board</option>
                  </select>
                  <select
                    style={{ width: 'auto', margin: 0 }}
                    value={x.committee || ''}
                    onChange={e => upProfile(x, { committee: e.target.value || null })}
                  >
                    <option value="">بدون لجنة</option>
                    {COMMS.map(c => <option key={c}>{c}</option>)}
                  </select>
                  <button className="btn sm ghost" onClick={() => editNid(x)}>تعديل الرقم القومي</button>
                  <button className="btn sm red" onClick={() => delProfile(x)}>حذف</button>
                </div>
              </div>
            ))}
          </div>
        </>
      )}

      {sub === 'roster' && (
        <>
          <form className="card" onSubmit={saveRosterMember}>
            <div className="row" style={{ paddingTop: 0 }}>
              <h3 style={{ margin: 0 }}>➕ إضافة / تعديل عضو في الـ Roster</h3>
              <button type="button" className="btn sm ghost" onClick={downloadTemplate}>نموذج Excel</button>
            </div>
            <label style={{ marginTop: 8 }}>الرقم القومي (14 رقم)</label>
            <input inputMode="numeric" value={rf.national_id} onChange={e => setRf({ ...rf, national_id: e.target.value })} placeholder="30105010201693" />
            <label>الاسم بالكامل</label>
            <input value={rf.name} onChange={e => setRf({ ...rf, name: e.target.value })} />
            <div className="grid-2">
              <div>
                <label>الكلية (21 كلية رسمية)</label>
                <select
                  value={rf.faculty}
                  onChange={e => {
                    const fac = e.target.value;
                    const valid = getYearOptions(fac);
                    setRf(prev => ({ ...prev, faculty: fac, year: valid.includes(prev.year) ? prev.year : '' }));
                  }}
                >
                  <option value="">بدون / اختر الكلية…</option>
                  {OFFICIAL_FACULTIES.map(fc => <option key={fc} value={fc}>{fc}</option>)}
                </select>
              </div>
              <div>
                <label>الفرقة الدراسية</label>
                <select value={rf.year} onChange={e => setRf({ ...rf, year: e.target.value })}>
                  <option value="">اختر الفرقة…</option>
                  {getYearOptions(rf.faculty).map(yr => <option key={yr} value={yr}>{yr}</option>)}
                </select>
              </div>
            </div>
            <div className="grid-2">
              <div>
                <label>رقم الواتساب</label>
                <input inputMode="tel" value={rf.whatsapp} onChange={e => setRf({ ...rf, whatsapp: e.target.value })} placeholder="01xxxxxxxxx" />
              </div>
              <div>
                <label>اللجنة</label>
                <select value={rf.committee} onChange={e => setRf({ ...rf, committee: e.target.value })}>
                  <option value="">بدون لجنة</option>
                  {COMMS.map(c => <option key={c}>{c}</option>)}
                </select>
              </div>
            </div>
            <button type="submit" disabled={savingRoster} className="btn big">
              {savingRoster ? 'جاري الحفظ…' : 'حفظ في قاعدة البيانات'}
            </button>
          </form>

          <div className="card">
            <div className="row" style={{ paddingTop: 0 }}>
              <b>أعضاء قاعدة البيانات ({filteredRoster.length})</b>
              <div className="gap">
                <button
                  type="button"
                  className="btn sm ghost"
                  disabled={syncingRoster}
                  onClick={syncFromAccounts}
                >
                  <Icon name="refresh" size={14} /> {syncingRoster ? 'جاري السحب…' : 'سحب بيانات الحسابات'}
                </button>
                <button
                  type="button"
                  className="btn sm green"
                  onClick={() => exportRosterExcel(filteredRoster, say)}
                >
                  <Icon name="excel" size={14} /> تصدير قاعدة البيانات Excel
                </button>
              </div>
            </div>
            <input
              placeholder="ابحث بالاسم أو الرقم القومي أو اللجنة…"
              value={q}
              onChange={e => setQ(e.target.value)}
            />
            {filteredRoster.map(r => (
              <div className="row" key={r.national_id}>
                <MemberLine
                  m={r}
                  extra={`قومي: ${r.national_id}${r.updated_at ? ' • آخر تحديث: ' + fmt(r.updated_at) : ''}`}
                />
                <div className="gap">
                  <Tag
                    s={r.account_status === 'approved' ? 'present' : r.account_status === 'pending' ? 'late' : 'absent'}
                    text={ACC_ST[r.account_status] || 'غير مسجل'}
                  />
                  <button
                    type="button"
                    className="btn sm ghost"
                    onClick={() => {
                      const normFacRaw = normalizeFaculty(r.faculty, r.national_id);
                      const facVal = OFFICIAL_FACULTIES.includes(normFacRaw) ? normFacRaw : '';
                      const normYrRaw = normalizeYear(r.year, facVal, r.national_id);
                      const yrVal = getYearOptions(facVal).includes(normYrRaw) ? normYrRaw : '';
                      setRf({
                        national_id: r.national_id,
                        name: r.name || '',
                        faculty: facVal,
                        year: yrVal,
                        whatsapp: r.whatsapp || '',
                        committee: r.committee || ''
                      });
                      window.scrollTo({ top: 0, behavior: 'smooth' });
                    }}
                  >
                    ✏️ تعديل
                  </button>
                  <button type="button" className="btn sm red" onClick={() => deleteRoster(r)}>حذف</button>
                </div>
              </div>
            ))}
          </div>
        </>
      )}

      {sub === 'audit' && (
        <div className="card">
          <div className="row" style={{ paddingTop: 0 }}>
            <b>🛡️ السجل الرقابي للإدارة ({filteredLogs.length})</b>
            <div className="gap">
              <button
                type="button"
                className="btn sm green"
                onClick={() => exportAuditExcel(filteredLogs, say)}
              >
                <Icon name="excel" size={14} /> تصدير Excel
              </button>
              <button type="button" className="btn sm ghost" onClick={load}>تحديث</button>
            </div>
          </div>
          <div className="gap" style={{ marginTop: 8 }}>
            <input
              placeholder="ابحث باسم المسؤول أو العضو أو التفاصيل…"
              value={q}
              onChange={e => setQ(e.target.value)}
              style={{ flex: 2, minWidth: 160, margin: 0 }}
            />
            <select value={logAction} onChange={e => setLogAction(e.target.value)} style={{ flex: 1, minWidth: 140, margin: 0 }}>
              <option value="">كل الحركات ({logs.length})</option>
              {actionOptions.map(a => <option key={a} value={a}>{a}</option>)}
            </select>
          </div>
          {filteredLogs.length === 0 && <p className="muted">لا توجد حركات مسجلة بعد.</p>}
          {filteredLogs.map(l => (
            <div className="row" key={l.id}>
              <div>
                <div className="gap">
                  <span className="tag comm">{l.action}</span>
                  {l.target_name && <b>{l.target_name}</b>}
                  {l.target_committee && <span className="tag">{l.target_committee}</span>}
                </div>
                <small>
                  بواسطة: <b>{l.actor_name || 'النظام'}</b>
                  {l.actor_role ? ` (${l.actor_role})` : ''}
                  {l.actor_committee ? ` • لجنة ${l.actor_committee}` : ''}
                  {' • '}{fmt(l.created_at)}
                </small>
                {l.details && <small style={{ display: 'block', color: '#243b57' }}>{l.details}</small>}
              </div>
            </div>
          ))}
        </div>
      )}
    </div>
  );
}

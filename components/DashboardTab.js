import { useEffect, useState, useCallback } from 'react';
import { sb } from '../lib/supabase';
import {
  ACC_ST, COMMS, TARGET_LABELS, daysAgo, exportEventReportExcel,
  getTier, monthStart, today, triggerPush, waLink, waWarningText
} from './utils';
import { exportXlsx } from './excel';
import { MemberLine, Ring, Tag } from './ui';
import { Icon } from './Icons';
import { EventAttendeesModal } from './EventAttendeesModal';
import { CommitteeRosterModal } from './CommitteeRosterModal';

export function Dashboard({ say, me, onGoAdmin }) {
  const [d, setD] = useState(null);
  const [from, setFrom] = useState('');
  const [to, setTo] = useState(today());
  const [q, setQ] = useState('');
  const [flt, setFlt] = useState('all');
  const [viewEv, setViewEv] = useState(null);
  const [viewComm, setViewComm] = useState(null);
  const [bTarget, setBTarget] = useState(() => (me.role === 'high_board' ? 'ALL' : (me.committee || 'OC')));
  const [bTitle, setBTitle] = useState('');
  const [bBody, setBBody] = useState('');
  const [bBusy, setBBusy] = useState(false);
  const hb = me.role === 'high_board';

  const load = useCallback((fDate = from, tDate = to) => {
    sb.rpc('team_dashboard', {
      p_from: fDate || null,
      p_to: tDate || null
    }).then(({ data, error }) => {
      if (error) say(error.message);
      else setD(data);
    });
  }, [from, to, say]);

  useEffect(() => { load(); }, [load]);

  const setPreset = (fVal, tVal) => {
    setFrom(fVal);
    setTo(tVal);
    load(fVal, tVal);
  };

  if (!d) return <p className="center">جاري تحميل الداشبورد…</p>;

  const s = d.summary || {};
  const totalRate = s.total_closed > 0 ? Math.round((100 * (s.total_present + s.total_late)) / s.total_closed) : 0;
  const allMembers = d.members || [];
  const hrAlerts = allMembers.filter(m => m.absent >= 3).sort((a, b) => b.absent - a.absent);
  const topVolunteers = allMembers.filter(m => (m.present + m.late) > 0).slice(0, 5);

  const members = allMembers.filter(m => {
    const matchText = !q || m.name.includes(q) || m.national_id.includes(q) || (m.faculty || '').includes(q) || (m.committee || '').includes(q);
    if (!matchText) return false;
    if (flt === 'absent_top') return m.absent > 0;
    if (flt === 'alerts') return m.absent >= 3;
    if (flt === 'unregistered') return m.account_status === 'unregistered';
    if (flt === 'pending') return m.account_status === 'pending';
    return true;
  });

  if (flt === 'absent_top') members.sort((a, b) => b.absent - a.absent);

  const exportSeason = async () => {
    const rangeLabel = `${from || 'البداية'} إلى ${to || today()}`;
    const cols = ['الاسم', 'الرقم القومي', 'اللجنة', 'الكلية', 'الفرقة', 'الواتساب', 'حالة الحساب', 'الحضور', 'تأخير بعذر', 'تأخير بدون عذر (خصم)', 'الأعذار', 'الغياب', 'ساعات التطوع', 'النقاط', 'الوسام', 'نسبة الالتزام %'];
    const aoa = [
      ['تقرير تقييم الالتزام الشامل', hb ? 'كل الفريق' : `لجنة ${me.committee || ''}`],
      ['الفترة الزمنية', rangeLabel],
      ['نسبة الحضور العامة', `${totalRate}%`],
      [],
      cols,
      ...allMembers.map(m => {
        const t = getTier(m.points);
        return [
          m.name, m.national_id, m.committee, m.faculty || '', m.year || '', m.whatsapp || '',
          ACC_ST[m.account_status] || m.account_status, Number(m.present || 0), Number(m.late_excused || 0),
          Number(m.late_unexcused ?? m.late ?? 0), Number(m.excused || 0), Number(m.absent || 0),
          Number(m.hours || 0), Number(m.points || 0), t.label, `${m.rate}%`
        ];
      })
    ];
    await exportXlsx(`التقييم-الشامل-${hb ? 'ALL' : me.committee}-${from || 'all'}-${to || today()}.xlsx`, 'التقييم الشامل', aoa);
    say('تم تصدير ملف التقييم الشامل ✅');
  };

  const downloadEventSheet = async evId => {
    const { data, error } = await sb.rpc('event_report', { p_event: evId });
    if (error) return say(error.message);
    await exportEventReportExcel(data, say);
  };

  const copyWarning = async m => {
    const txt = waWarningText(m);
    try {
      await navigator.clipboard.writeText(txt);
      say(`تم نسخ رسالة إنذار ${m.name} ✅`);
    } catch {
      say(txt);
    }
  };

  const pushAllWarnings = async () => {
    const res = await triggerPush(sb, 'warn_3_absences');
    if (!res || res.error) return say(res?.error || 'تعذر إرسال التنبيهات');
    say(`تم إرسال رسائل التحذير لجميع المتغيبين 3+ مرات (+ ${res.sent || 0} إشعار Push) 🔔`);
  };

  const sendBroadcast = async e => {
    e.preventDefault();
    if (!bTitle.trim() || !bBody.trim()) return say('اكتب عنوان ونص الرسالة الجماعية');
    setBBusy(true);
    const { data: res, error } = await sb.rpc('send_broadcast', {
      p_target: hb ? bTarget : (me.committee || ''),
      p_title: bTitle.trim(),
      p_body: bBody.trim()
    });
    if (error) {
      setBBusy(false);
      return say(error.message);
    }
    const pushRes = await triggerPush(sb, 'broadcast');
    setBBusy(false);
    setBTitle('');
    setBBody('');
    say(`تم إرسال الرسالة الجماعية إلى ${res?.count || 0} عضو (+ ${pushRes?.sent || 0} إشعار Push) 📢`);
  };

  return (
    <div className="anim-up">
      {viewEv && <EventAttendeesModal eventId={viewEv} me={me} say={say} onClose={() => setViewEv(null)} />}
      {viewComm && <CommitteeRosterModal committee={viewComm} members={allMembers} say={say} onClose={() => setViewComm(null)} />}

      <div className="card hero-dash">
        <div className="row" style={{ padding: 0, borderBottom: 0 }}>
          <div>
            <h3 style={{ margin: 0 }}>{hb ? 'داشبورد الفريق بالكامل' : `داشبورد لجنة ${me.committee || '—'}`}</h3>
            <small>{hb ? 'كل اللجان والفاعليات والنقاط والساعات' : `مقيد ببيانات أعضاء لجنة ${me.committee || '—'} فقط`}</small>
          </div>
          <Ring pct={totalRate} label="الالتزام" />
        </div>
      </div>

      {hb && (s.pending_requests > 0 || s.pending_accounts > 0 || s.pending_excuses > 0 || s.pending_late > 0) && (
        <div className="card warn row">
          <div className="gap">
            <Icon name="bell" />
            <div>
              <b>تنبيهات الإدارة</b>
              <small>
                {s.pending_requests || 0} انضمام • {s.pending_accounts || 0} حساب • {s.pending_excuses || 0} عذر • {s.pending_late || 0} دخول متأخر
              </small>
            </div>
          </div>
          <button className="btn sm" onClick={onGoAdmin}>الإدارة</button>
        </div>
      )}

      <form className="card" onSubmit={sendBroadcast}>
        <div className="row" style={{ paddingTop: 0 }}>
          <b className="gap"><Icon name="bell" size={16} /> 📢 إرسال رسالة جماعية</b>
          <span className="tag comm">
            {hb ? 'صلاحية High Board' : `لجنة ${me.committee || '—'} فقط`}
          </span>
        </div>
        {hb && (
          <div style={{ marginTop: 8 }}>
            <label>موجهة إلى</label>
            <select value={bTarget} onChange={e => setBTarget(e.target.value)}>
              <option value="ALL">كل الفريق بالكامل</option>
              {COMMS.map(c => <option key={c} value={c}>لجنة {c} فقط</option>)}
              <option value="BOARD">Heads و High Board فقط</option>
            </select>
          </div>
        )}
        <label style={{ marginTop: 6 }}>عنوان الرسالة</label>
        <input value={bTitle} onChange={e => setBTitle(e.target.value)} placeholder="مثال: تعليمات هامة للاجتماع القادم" />
        <label>نص الرسالة (تصل باسم كل عضو ولجنته)</label>
        <textarea
          rows={3}
          value={bBody}
          onChange={e => setBBody(e.target.value)}
          placeholder="اكتب رسالتك للفريق أو اللجنة هنا…"
        />
        <button type="submit" disabled={bBusy} className="btn big">
          {bBusy ? 'جاري الإرسال…' : 'إرسال الرسالة الجماعية الآن 📢'}
        </button>
      </form>

      <div className="card">
        <div className="row" style={{ paddingTop: 0 }}>
          <b className="gap"><Icon name="events" size={16} /> تصفية حسب الفترة وتصدير Excel</b>
          <button className="btn sm green gap" onClick={exportSeason}>
            <Icon name="excel" size={15} /> التقييم الشامل
          </button>
        </div>
        <div className="grid-2" style={{ marginTop: 8 }}>
          <div>
            <label>من تاريخ</label>
            <input type="date" value={from} onChange={e => setFrom(e.target.value)} />
          </div>
          <div>
            <label>إلى تاريخ</label>
            <input type="date" value={to} onChange={e => setTo(e.target.value)} />
          </div>
        </div>
        <div className="gap">
          <button className="btn sm ghost" onClick={() => setPreset(monthStart(), today())}>الشهر الحالي</button>
          <button className="btn sm ghost" onClick={() => setPreset(daysAgo(30), today())}>آخر 30 يوم</button>
          <button className="btn sm ghost" onClick={() => setPreset(daysAgo(90), today())}>آخر 3 شهور</button>
          <button className="btn sm ghost" onClick={() => setPreset('', today())}>كل الموسم</button>
          <button className="btn sm" onClick={() => load()}>تطبيق</button>
        </div>
      </div>

      <div className="stats">
        <div><b>{s.total_roster || 0}</b>إجمالي الأعضاء</div>
        <div><b>{s.approved_accounts || 0}</b>حسابات مفعلة</div>
        <div><b>{s.total_hours || 0}</b>ساعات التطوع</div>
        <div><b>{s.total_events || 0}</b>فاعليات ({s.total_days || 0} يوم)</div>
      </div>

      <div className="stats">
        <div><b>{s.total_present || 0}</b>حضر</div>
        <div><b>{s.total_late || 0}</b>متأخر</div>
        <div><b>{s.total_excused || 0}</b>بعذر</div>
        <div><b>{s.total_absent || 0}</b>غائب</div>
      </div>

      {hrAlerts.length > 0 && (
        <div className="card danger-soft">
          <div className="row" style={{ paddingTop: 0 }}>
            <b className="gap" style={{ color: '#9e1c15' }}>
              <Icon name="alert" /> تنبيهات الغياب — أعضاء تعدّوا 3 غيابات ({hrAlerts.length})
            </b>
            <button type="button" className="btn sm red" onClick={pushAllWarnings}>
              🔔 إشعار تحذير للكل
            </button>
          </div>
          {hrAlerts.map(m => {
            const warnHref = waLink(m.whatsapp, waWarningText(m));
            return (
              <div className="row" key={'al_' + m.national_id}>
                <MemberLine m={m} />
                <div className="gap">
                  <Tag s="absent" text={`${m.absent} غياب`} />
                  {warnHref ? (
                    <a className="btn sm red" href={warnHref} target="_blank" rel="noopener noreferrer" style={{ textDecoration: 'none' }}>
                      <Icon name="wa" size={14} /> إنذار واتساب
                    </a>
                  ) : (
                    <button className="btn sm ghost" onClick={() => copyWarning(m)}>نسخ الإنذار</button>
                  )}
                </div>
              </div>
            );
          })}
        </div>
      )}

      {topVolunteers.length > 0 && (
        <div className="card">
          <b className="gap" style={{ color: 'var(--navy)' }}>
            <Icon name="trophy" /> لوحة الشرف والأكثر التزاماً
          </b>
          {topVolunteers.map((m, idx) => {
            const t = getTier(m.points);
            return (
              <div className="row" key={'top_' + m.national_id}>
                <div className="gap">
                  <span className="rank-badge">#{idx + 1}</span>
                  <MemberLine m={m} />
                </div>
                <div className="gap">
                  <span className={'tag ' + t.cls}>{t.icon} {m.points || 0} نقطة</span>
                  <Tag s="gold" text={`${m.rate}%`} />
                </div>
              </div>
            );
          })}
        </div>
      )}

      <form className="card" onSubmit={sendBroadcast}>
        <div className="row" style={{ paddingTop: 0 }}>
          <b className="gap"><Icon name="bell" size={16} /> 📢 إرسال رسالة جماعية</b>
          <span className="tag comm">
            {hb ? 'صلاحية High Board' : `لجنة ${me.committee || '—'} فقط`}
          </span>
        </div>
        {hb && (
          <div style={{ marginTop: 8 }}>
            <label>موجهة إلى</label>
            <select value={bTarget} onChange={e => setBTarget(e.target.value)}>
              <option value="ALL">كل الفريق بالكامل</option>
              {COMMS.map(c => <option key={c} value={c}>لجنة {c} فقط</option>)}
              <option value="BOARD">Heads و High Board فقط</option>
            </select>
          </div>
        )}
        <label style={{ marginTop: 6 }}>عنوان الرسالة</label>
        <input value={bTitle} onChange={e => setBTitle(e.target.value)} placeholder="مثال: تعليمات هامة للاجتماع القادم" />
        <label>نص الرسالة (تصل باسم كل عضو ولجنته)</label>
        <textarea
          rows={3}
          value={bBody}
          onChange={e => setBBody(e.target.value)}
          placeholder="اكتب رسالتك للفريق أو اللجنة هنا…"
        />
        <button type="submit" disabled={bBusy} className="btn big">
          {bBusy ? 'جاري الإرسال…' : 'إرسال الرسالة الجماعية الآن 📢'}
        </button>
      </form>

      <div className="card">
        <b>{hb ? 'أداء اللجان' : 'أداء اللجنة'}</b>
        {(d.committees || []).length === 0 && <p className="muted">لا توجد بيانات لجان بعد.</p>}
        {(d.committees || []).map(c => (
          <div key={c.committee} style={{ padding: '10px 0', borderBottom: '1px solid var(--tint)' }}>
            <div className="row" style={{ padding: 0, borderBottom: 0 }}>
              <div>
                <div className="gap">
                  <b>{c.committee}</b>
                  <button type="button" className="btn sm ghost" onClick={() => setViewComm(c.committee)}>
                    👥 كشف اللجنة
                  </button>
                </div>
                <small>{c.members} عضو ({c.approved} مفعل) • {c.hours} ساعة تطوع</small>
              </div>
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

      <form className="card" onSubmit={sendBroadcast}>
        <div className="row" style={{ paddingTop: 0 }}>
          <b className="gap"><Icon name="bell" size={16} /> 📢 إرسال رسالة جماعية</b>
          <span className="tag comm">
            {hb ? 'صلاحية High Board' : `لجنة ${me.committee || '—'} فقط`}
          </span>
        </div>
        {hb && (
          <div style={{ marginTop: 8 }}>
            <label>موجهة إلى</label>
            <select value={bTarget} onChange={e => setBTarget(e.target.value)}>
              <option value="ALL">كل الفريق بالكامل</option>
              {COMMS.map(c => <option key={c} value={c}>لجنة {c} فقط</option>)}
              <option value="BOARD">Heads و High Board فقط</option>
            </select>
          </div>
        )}
        <label style={{ marginTop: 6 }}>عنوان الرسالة</label>
        <input value={bTitle} onChange={e => setBTitle(e.target.value)} placeholder="مثال: تعليمات هامة للاجتماع القادم" />
        <label>نص الرسالة (تصل باسم كل عضو ولجنته)</label>
        <textarea
          rows={3}
          value={bBody}
          onChange={e => setBBody(e.target.value)}
          placeholder="اكتب رسالتك للفريق أو اللجنة هنا…"
        />
        <button type="submit" disabled={bBusy} className="btn big">
          {bBusy ? 'جاري الإرسال…' : 'إرسال الرسالة الجماعية الآن 📢'}
        </button>
      </form>

      <div className="card">
        <b>ملخص الفاعليات وكشوف الحضور</b>
        {(d.events || []).length === 0 && <p className="muted">لا توجد فاعليات في هذه الفترة.</p>}
        {(d.events || []).map(ev => (
          <div key={ev.id} style={{ padding: '10px 0', borderBottom: '1px solid var(--tint)' }}>
            <div className="row" style={{ padding: 0, borderBottom: 0 }}>
              <div>
                <div className="gap">
                  <b>{ev.name}</b>
                  <span className="tag comm">{TARGET_LABELS[ev.target_scope] || ev.target_scope}</span>
                </div>
                <small>{ev.place ? ev.place + ' • ' : ''}{ev.start_date} ← {ev.end_date} ({ev.active_days} يوم)</small>
              </div>
              <div className="gap">
                <button className="btn sm" onClick={() => setViewEv(ev.id)}>👥 كشف الحضور</button>
                <button className="btn sm green" onClick={() => downloadEventSheet(ev.id)}>
                  <Icon name="excel" size={14} /> Excel
                </button>
              </div>
            </div>
            <div className="gap" style={{ marginTop: 6 }}>
              <Tag s="present" text={`${ev.present} حضر`} />
              <Tag s="late" text={`${ev.late} متأخر`} />
              <Tag s="excused" text={`${ev.excused} بعذر`} />
              <Tag s="absent" text={`${ev.absent} غائب`} />
              {Number(ev.hours) > 0 && <Tag s="comm" text={`${ev.hours} ساعة`} />}
              <Tag s="gold" text={`التزام ${ev.rate}%`} />
            </div>
            <div className="bar"><span style={{ width: `${ev.rate}%` }} /></div>
          </div>
        ))}
      </div>

      <form className="card" onSubmit={sendBroadcast}>
        <div className="row" style={{ paddingTop: 0 }}>
          <b className="gap"><Icon name="bell" size={16} /> 📢 إرسال رسالة جماعية</b>
          <span className="tag comm">
            {hb ? 'صلاحية High Board' : `لجنة ${me.committee || '—'} فقط`}
          </span>
        </div>
        {hb && (
          <div style={{ marginTop: 8 }}>
            <label>موجهة إلى</label>
            <select value={bTarget} onChange={e => setBTarget(e.target.value)}>
              <option value="ALL">كل الفريق بالكامل</option>
              {COMMS.map(c => <option key={c} value={c}>لجنة {c} فقط</option>)}
              <option value="BOARD">Heads و High Board فقط</option>
            </select>
          </div>
        )}
        <label style={{ marginTop: 6 }}>عنوان الرسالة</label>
        <input value={bTitle} onChange={e => setBTitle(e.target.value)} placeholder="مثال: تعليمات هامة للاجتماع القادم" />
        <label>نص الرسالة (تصل باسم كل عضو ولجنته)</label>
        <textarea
          rows={3}
          value={bBody}
          onChange={e => setBBody(e.target.value)}
          placeholder="اكتب رسالتك للفريق أو اللجنة هنا…"
        />
        <button type="submit" disabled={bBusy} className="btn big">
          {bBusy ? 'جاري الإرسال…' : 'إرسال الرسالة الجماعية الآن 📢'}
        </button>
      </form>

      <div className="card">
        <b>سجل جميع الأعضاء ({members.length})</b>
        <div className="gap" style={{ marginTop: 8 }}>
          <input
            placeholder="ابحث بالاسم، اللجنة، الكلية، أو الرقم القومي…"
            value={q}
            onChange={e => setQ(e.target.value)}
            style={{ flex: 2, minWidth: 160, margin: 0 }}
          />
          <select value={flt} onChange={e => setFlt(e.target.value)} style={{ flex: 1, minWidth: 140, margin: 0 }}>
            <option value="all">كل الأعضاء (الأعلى نقاطاً)</option>
            <option value="absent_top">الأكثر غياباً</option>
            <option value="alerts">تنبيهات (3+ غيابات)</option>
            <option value="unregistered">لم يسجلوا بالتطبيق</option>
            <option value="pending">بانتظار التفعيل</option>
          </select>
        </div>
        {members.length === 0 && <p className="muted">لا توجد نتائج مطابقة.</p>}
        {members.map(m => {
          const t = getTier(m.points);
          return (
            <div className="row" key={m.national_id}>
              <MemberLine m={m} extra={`${m.present} حضر • ${Number(m.late_excused || 0)} تأخير بعذر • ${Number(m.late_unexcused ?? m.late ?? 0)} تأخير بخصم • ${m.excused} بعذر • ${m.absent} غياب${Number(m.hours) > 0 ? ' • ' + m.hours + ' س' : ''}`} />
              <div className="gap">
                <span className={'tag ' + t.cls}>{t.icon} {m.points || 0} ن</span>
                <Tag s={m.account_status === 'approved' ? 'present' : m.account_status === 'pending' ? 'late' : 'absent'} text={ACC_ST[m.account_status] || m.account_status} />
                <Tag s="gold" text={`${m.rate}%`} />
              </div>
            </div>
          );
        })}
      </div>
    </div>
  );
}

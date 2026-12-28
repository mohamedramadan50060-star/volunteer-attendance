import { useEffect, useState, useCallback } from 'react';
import { sb } from '../lib/supabase';
import { AR_MONTH_NAMES, exportBirthdaysExcel, waLink } from './utils';
import { Icon } from './Icons';
import { MemberLine, Tag } from './ui';

const bdayWishText = m =>
  `كل سنة وأنت طيب يا ${m.name} 🎉🎂\nباسم أسرة فريق المتطوعين (لجنة ${m.committee || 'الفريق'}) نتمنى لك عام جديد مليان سعادة وتوفيق ونجاح دائماً 💙✨`;

export function Birthdays({ say, me, liveTick }) {
  const [rows, setRows] = useState([]);
  const [loading, setLoading] = useState(true);
  const [monthFlt, setMonthFlt] = useState('');
  const [q, setQ] = useState('');
  const hb = me.role === 'high_board';

  const load = useCallback(() => {
    sb.rpc('team_birthdays').then(({ data, error }) => {
      setLoading(false);
      if (error) return say(error.message);
      setRows(Array.isArray(data) ? data : []);
    });
  }, [say]);

  useEffect(() => { load(); }, [load, liveTick]);

  const todayList = rows.filter(r => r.days_until === 0);
  const tomorrowList = rows.filter(r => r.days_until === 1);
  const weekList = rows.filter(r => r.days_until >= 2 && r.days_until <= 7);

  const filtered = rows.filter(r => {
    if (monthFlt && Number(r.birth_month) !== Number(monthFlt)) return false;
    if (q && !(r.name || '').includes(q) && !(r.committee || '').includes(q) && !(r.faculty || '').includes(q)) return false;
    return true;
  });

  if (loading) return <p className="center muted">جاري تحميل أعياد الميلاد…</p>;

  return (
    <div className="anim-up">
      <div className="card hero-dash">
        <div className="row" style={{ padding: 0, borderBottom: 0 }}>
          <div>
            <h3 style={{ margin: 0 }} className="gap">
              <Icon name="cake" /> أعياد ميلاد {hb ? 'الفريق بالكامل' : `لجنة ${me.committee || '—'}`}
            </h3>
            <small>مستخرجة تلقائياً من الرقم القومي المسجل • {rows.length} عضو</small>
          </div>
          <button
            type="button"
            className="btn sm green"
            onClick={() => exportBirthdaysExcel(filtered, say)}
          >
            <Icon name="excel" size={14} /> Excel
          </button>
        </div>
      </div>

      {todayList.length > 0 && (
        <div className="card warn">
          <b className="gap" style={{ color: '#8a5a00' }}>
            🎂 أعياد ميلاد اليوم! ({todayList.length})
          </b>
          {todayList.map(m => {
            const href = waLink(m.whatsapp, bdayWishText(m));
            return (
              <div className="row" key={'td_' + m.national_id}>
                <MemberLine
                  m={m}
                  extra={`🎉 يُتم اليوم ${m.age_turning} سنة (${m.birth_day} ${AR_MONTH_NAMES[(m.birth_month || 1) - 1]})`}
                />
                <div className="gap">
                  <Tag s="gold" text="اليوم 🎂" />
                  {href && (
                    <a className="btn sm green" href={href} target="_blank" rel="noopener noreferrer" style={{ textDecoration: 'none' }}>
                      <Icon name="wa" size={14} /> تهنئة واتساب
                    </a>
                  )}
                </div>
              </div>
            );
          })}
        </div>
      )}

      {tomorrowList.length > 0 && (
        <div className="card" style={{ background: '#f3f8fe', borderColor: '#bcd6f7' }}>
          <b className="gap" style={{ color: 'var(--navy)' }}>
            🎁 أعياد ميلاد بكرة (غداً) ({tomorrowList.length})
          </b>
          {tomorrowList.map(m => {
            const href = waLink(m.whatsapp, bdayWishText(m));
            return (
              <div className="row" key={'tm_' + m.national_id}>
                <MemberLine
                  m={m}
                  extra={`يُتم غداً ${m.age_turning} سنة (${m.birth_day} ${AR_MONTH_NAMES[(m.birth_month || 1) - 1]})`}
                />
                <div className="gap">
                  <Tag s="comm" text="بكرة 🎁" />
                  {href && (
                    <a className="btn sm ghost" href={href} target="_blank" rel="noopener noreferrer" style={{ textDecoration: 'none' }}>
                      <Icon name="wa" size={14} /> واتساب
                    </a>
                  )}
                </div>
              </div>
            );
          })}
        </div>
      )}

      {weekList.length > 0 && (
        <div className="card">
          <b>📅 خلال الـ 7 أيام القادمة ({weekList.length})</b>
          {weekList.map(m => (
            <div className="row" key={'wk_' + m.national_id}>
              <MemberLine
                m={m}
                extra={`${m.birth_day} ${AR_MONTH_NAMES[(m.birth_month || 1) - 1]} • يُتم ${m.age_turning} سنة`}
              />
              <Tag s="excused" text={`بعد ${m.days_until} يوم`} />
            </div>
          ))}
        </div>
      )}

      <div className="card">
        <b>جميع أعياد الميلاد مرتبة بالأقرب ({filtered.length})</b>
        <div className="gap" style={{ marginTop: 8 }}>
          <input
            placeholder="ابحث بالاسم أو اللجنة أو الكلية…"
            value={q}
            onChange={e => setQ(e.target.value)}
            style={{ flex: 2, minWidth: 160, margin: 0 }}
          />
          <select value={monthFlt} onChange={e => setMonthFlt(e.target.value)} style={{ flex: 1, minWidth: 130, margin: 0 }}>
            <option value="">كل الشهور ({rows.length})</option>
            {AR_MONTH_NAMES.map((mn, i) => (
              <option key={mn} value={String(i + 1)}>شهر {i + 1} — {mn}</option>
            ))}
          </select>
        </div>

        {filtered.length === 0 && <p className="muted">لا توجد نتائج مطابقة.</p>}
        {filtered.map(m => {
          const href = waLink(m.whatsapp, bdayWishText(m));
          return (
            <div className="row" key={'all_' + m.national_id}>
              <MemberLine
                m={m}
                extra={`🎂 ${m.birth_day} ${AR_MONTH_NAMES[(m.birth_month || 1) - 1]} (${m.birth_year}) • السن القادم: ${m.age_turning} سنة`}
              />
              <div className="gap">
                <Tag
                  s={m.days_until === 0 ? 'gold' : m.days_until === 1 ? 'comm' : m.days_until <= 7 ? 'present' : 'excused'}
                  text={m.days_until === 0 ? 'اليوم 🎂' : m.days_until === 1 ? 'بكرة 🎁' : `بعد ${m.days_until} يوم`}
                />
                {href && m.days_until <= 1 && (
                  <a className="btn sm green" href={href} target="_blank" rel="noopener noreferrer" style={{ textDecoration: 'none' }}>
                    <Icon name="wa" size={14} /> تهنئة
                  </a>
                )}
              </div>
            </div>
          );
        })}
      </div>
    </div>
  );
}

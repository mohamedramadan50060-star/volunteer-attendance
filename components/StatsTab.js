import { useEffect, useMemo, useState, useCallback } from 'react';
import { sb } from '../lib/supabase';
import {
  COMMS,
  YEAR_ORDER,
  exportFullDemographicsExcel,
  exportStatsBreakdownExcel,
  exportStatsSubsetExcel,
  normalizeFaculty,
  normalizeYear
} from './utils';
import { Icon } from './Icons';
import { MemberLine, Tag } from './ui';

export function Stats({ say, me, liveTick }) {
  const hb = me.role === 'high_board';
  const [rawRows, setRawRows] = useState([]);
  const [loading, setLoading] = useState(true);
  const [sub, setSub] = useState('faculty'); // 'faculty' | 'year' | 'age'
  const [commFlt, setCommFlt] = useState('all');
  const [selectedKey, setSelectedKey] = useState('');
  const [q, setQ] = useState('');

  const load = useCallback(() => {
    sb.rpc('team_demographics').then(({ data, error }) => {
      setLoading(false);
      if (error) return say(error.message);
      setRawRows(Array.isArray(data) ? data : []);
    });
  }, [say]);

  useEffect(() => { load(); }, [load, liveTick]);

  const enriched = useMemo(() => {
    return rawRows.map(m => {
      const normFaculty = normalizeFaculty(m.faculty, m.national_id);
      const normYear = normalizeYear(m.year, normFaculty, m.national_id);
      return {
        ...m,
        normFaculty,
        normYear,
        ageLabel: m.age !== null && m.age !== undefined ? `${m.age} سنة` : 'غير محدد'
      };
    });
  }, [rawRows]);

  const scoped = useMemo(() => {
    if (!hb || commFlt === 'all') return enriched;
    return enriched.filter(m => m.committee === commFlt);
  }, [enriched, hb, commFlt]);

  const total = scoped.length;

  const facRows = useMemo(() => {
    const map = new Map();
    for (const m of scoped) {
      map.set(m.normFaculty, (map.get(m.normFaculty) || 0) + 1);
    }
    return Array.from(map.entries())
      .map(([label, count]) => ({
        label,
        count,
        pct: total ? Math.round((count * 100) / total) : 0
      }))
      .sort((a, b) => {
        if (a.label === 'غير محددة') return 1;
        if (b.label === 'غير محددة') return -1;
        return b.count - a.count || a.label.localeCompare(b.label, 'ar');
      });
  }, [scoped, total]);

  const yearRows = useMemo(() => {
    const map = new Map();
    for (const m of scoped) {
      map.set(m.normYear, (map.get(m.normYear) || 0) + 1);
    }
    return Array.from(map.entries())
      .map(([label, count]) => ({
        label,
        count,
        pct: total ? Math.round((count * 100) / total) : 0
      }))
      .sort((a, b) => {
        const ia = YEAR_ORDER.indexOf(a.label);
        const ib = YEAR_ORDER.indexOf(b.label);
        if (ia !== -1 || ib !== -1) {
          return (ia === -1 ? 99 : ia) - (ib === -1 ? 99 : ib);
        }
        return b.count - a.count;
      });
  }, [scoped, total]);

  const ageRows = useMemo(() => {
    const map = new Map();
    for (const m of scoped) {
      const k = m.age !== null && m.age !== undefined ? String(m.age) : 'غير محدد';
      map.set(k, (map.get(k) || 0) + 1);
    }
    return Array.from(map.entries())
      .map(([key, count]) => ({
        key,
        label: key === 'غير محدد' ? 'غير محدد' : `${key} سنة`,
        count,
        pct: total ? Math.round((count * 100) / total) : 0
      }))
      .sort((a, b) => {
        if (a.key === 'غير محدد') return 1;
        if (b.key === 'غير محدد') return -1;
        return Number(a.key) - Number(b.key);
      });
  }, [scoped, total]);

  const ageSummary = useMemo(() => {
    const ages = scoped.map(m => m.age).filter(a => a !== null && a !== undefined);
    const avg = ages.length ? (ages.reduce((s, x) => s + x, 0) / ages.length).toFixed(1) : '—';
    const b1 = ages.filter(a => a < 20).length;
    const b2 = ages.filter(a => a >= 20 && a <= 21).length;
    const b3 = ages.filter(a => a >= 22 && a <= 23).length;
    const b4 = ages.filter(a => a >= 24).length;
    return { avg, validCount: ages.length, b1, b2, b3, b4 };
  }, [scoped]);

  const activeGroups = sub === 'faculty' ? facRows : sub === 'year' ? yearRows : ageRows;

  const selectedLabel = useMemo(() => {
    if (!selectedKey) return '';
    if (sub === 'age') return selectedKey === 'غير محدد' ? 'عمر غير محدد' : `سن ${selectedKey} سنة`;
    return selectedKey;
  }, [selectedKey, sub]);

  const displayedMembers = useMemo(() => {
    return scoped.filter(m => {
      if (selectedKey) {
        const key = sub === 'faculty'
          ? m.normFaculty
          : sub === 'year'
            ? m.normYear
            : (m.age !== null && m.age !== undefined ? String(m.age) : 'غير محدد');
        if (key !== selectedKey) return false;
      }
      if (q) {
        const ql = q.toLowerCase();
        const hay = [m.name, m.faculty, m.normFaculty, m.year, m.normYear, m.committee, m.whatsapp, m.national_id]
          .filter(Boolean)
          .join(' ')
          .toLowerCase();
        if (!hay.includes(ql)) return false;
      }
      return true;
    });
  }, [scoped, selectedKey, sub, q]);

  const switchSub = nextSub => {
    setSub(nextSub);
    setSelectedKey('');
    setQ('');
  };

  if (loading) return <p className="center muted">جاري تحليل إحصائيات الفريق…</p>;

  const maxCount = Math.max(1, ...activeGroups.map(g => g.count));
  const approvedCnt = scoped.filter(m => m.account_status === 'approved').length;

  return (
    <div className="anim-up">
      <div className="card hero-dash">
        <div className="row" style={{ padding: 0, borderBottom: 0 }}>
          <div>
            <h3 style={{ margin: 0 }} className="gap">
              <Icon name="chart" /> إحصائيات {hb ? (commFlt === 'all' ? 'الفريق بالكامل' : `لجنة ${commFlt}`) : `لجنة ${me.committee || '—'}`}
            </h3>
            <small>توزيع الـ 21 كلية الرسمية لجامعة الإسكندرية والفرق الدراسية والأعمار • {total} عضو</small>
          </div>
          <button
            type="button"
            className="btn sm green"
            onClick={() => exportFullDemographicsExcel(scoped, facRows, yearRows, ageRows, say)}
          >
            <Icon name="excel" size={14} /> التقرير الشامل Excel
          </button>
        </div>

        {hb && (
          <div className="gap" style={{ marginTop: 10 }}>
            <button type="button" className={'btn sm ' + (commFlt === 'all' ? '' : 'ghost')} onClick={() => { setCommFlt('all'); setSelectedKey(''); }}>
              الكل ({enriched.length})
            </button>
            {COMMS.map(c => {
              const cnt = enriched.filter(m => m.committee === c).length;
              if (!cnt) return null;
              return (
                <button key={c} type="button" className={'btn sm ' + (commFlt === c ? '' : 'ghost')} onClick={() => { setCommFlt(c); setSelectedKey(''); }}>
                  {c} ({cnt})
                </button>
              );
            })}
          </div>
        )}
      </div>

      <div className="stats">
        <div><b>{total}</b>إجمالي الأعضاء</div>
        <div><b>{facRows.filter(f => f.label !== 'غير محددة').length}</b>عدد الكليات</div>
        <div><b>{ageSummary.avg}</b>متوسط السن</div>
        <div><b>{approvedCnt}</b>حساب مفعل</div>
      </div>

      <div className="card">
        <div className="gap">
          <button type="button" className={'btn sm ' + (sub === 'faculty' ? '' : 'ghost')} onClick={() => switchSub('faculty')}>
            🎓 الكليات ({facRows.length})
          </button>
          <button type="button" className={'btn sm ' + (sub === 'year' ? '' : 'ghost')} onClick={() => switchSub('year')}>
            📚 الفرق الدراسية ({yearRows.length})
          </button>
          <button type="button" className={'btn sm ' + (sub === 'age' ? '' : 'ghost')} onClick={() => switchSub('age')}>
            🎂 الأعمار / السن ({ageRows.length})
          </button>
        </div>
      </div>

      {sub === 'age' && (
        <div className="card" style={{ background: '#f5f9ff', borderColor: '#bcd6f7' }}>
          <b style={{ display: 'block', marginBottom: 8 }}>📊 توزيع الفئات العمرية (من الرقم القومي)</b>
          <div className="stats" style={{ marginBottom: 0 }}>
            <div><b>{ageSummary.b1}</b>أقل من 20 سنة</div>
            <div><b>{ageSummary.b2}</b>20 – 21 سنة</div>
            <div><b>{ageSummary.b3}</b>22 – 23 سنة</div>
            <div><b>{ageSummary.b4}</b>24 سنة فأكثر</div>
          </div>
        </div>
      )}

      <div className="card">
        <div className="row" style={{ paddingTop: 0 }}>
          <b>
            {sub === 'faculty' && `🎓 إحصائية الكليات (${facRows.length})`}
            {sub === 'year' && `📚 إحصائية الفرق الدراسية (${yearRows.length})`}
            {sub === 'age' && `🎂 إحصائية السن (${ageRows.length})`}
          </b>
          <div className="gap">
            {selectedKey && (
              <button type="button" className="btn sm ghost" onClick={() => setSelectedKey('')}>
                عرض الكل
              </button>
            )}
            <button
              type="button"
              className="btn sm green"
              onClick={() => {
                if (sub === 'faculty') exportStatsBreakdownExcel('إحصائية-الكليات', 'الكلية', facRows, scoped, m => m.normFaculty, say);
                else if (sub === 'year') exportStatsBreakdownExcel('إحصائية-الفرق-الدراسية', 'الفرقة الدراسية', yearRows, scoped, m => m.normYear, say);
                else exportStatsBreakdownExcel('إحصائية-الأعمار', 'السن', ageRows, scoped, m => m.ageLabel, say);
              }}
            >
              <Icon name="excel" size={14} /> Excel {sub === 'faculty' ? 'الكليات' : sub === 'year' ? 'الفرق' : 'الأعمار'}
            </button>
          </div>
        </div>
        <small className="muted" style={{ display: 'block', marginTop: 4 }}>
          اضغط على أي بند بالأسفل لعرض قائمة أعضائه وتصديرها مباشرة:
        </small>

        <div className="stats-bars" style={{ marginTop: 10 }}>
          {activeGroups.map(g => {
            const k = g.key ?? g.label;
            const isSel = selectedKey === k;
            const widthPct = Math.max(6, Math.round((g.count * 100) / maxCount));
            return (
              <button
                type="button"
                key={k}
                className={'stat-bar-row ' + (isSel ? 'on' : '')}
                onClick={() => setSelectedKey(prev => (prev === k ? '' : k))}
              >
                <div className="stat-bar-head">
                  <b>{g.label}</b>
                  <span><b>{g.count}</b> عضو ({g.pct}%)</span>
                </div>
                <div className="stat-bar-track">
                  <div className="stat-bar-fill" style={{ width: `${widthPct}%` }} />
                </div>
              </button>
            );
          })}
        </div>
      </div>

      <div className="card">
        <div className="row" style={{ paddingTop: 0 }}>
          <b>
            📋 {selectedLabel ? `قائمة أعضاء: ${selectedLabel}` : 'قائمة الأعضاء الكاملة'} ({displayedMembers.length})
          </b>
          <button
            type="button"
            className="btn sm green"
            onClick={() => exportStatsSubsetExcel(selectedLabel || 'جميع-الأعضاء', displayedMembers, say)}
          >
            <Icon name="excel" size={14} /> تصدير القائمة Excel
          </button>
        </div>

        <input
          placeholder="ابحث بالاسم أو الكلية أو الفرقة أو الواتساب…"
          value={q}
          onChange={e => setQ(e.target.value)}
        />

        {displayedMembers.length === 0 && <p className="muted">لا توجد نتائج مطابقة.</p>}
        {displayedMembers.map(m => (
          <div className="row" key={m.national_id}>
            <MemberLine
              m={m}
              extra={`تصنيف: ${m.normFaculty} • ${m.normYear}${m.age !== null && m.age !== undefined ? ` • السن: ${m.age} سنة` : ''}`}
            />
            <div className="gap">
              {m.age !== null && m.age !== undefined && <Tag s="comm" text={`${m.age} سنة`} />}
              <Tag s={m.normYear === 'غير محددة' ? 'late' : 'present'} text={m.normYear} />
            </div>
          </div>
        ))}
      </div>
    </div>
  );
}

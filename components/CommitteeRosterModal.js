import { useState } from 'react';
import { ACC_ST, getTier } from './utils';
import { exportXlsx } from './excel';
import { MemberLine, Portal, Tag } from './ui';
import { Icon } from './Icons';

export function CommitteeRosterModal({ committee, members, onClose, say }) {
  const [q, setQ] = useState('');
  if (!committee) return null;

  const list = (members || []).filter(m =>
    m.committee === committee &&
    (!q || (m.name || '').includes(q) || m.national_id.includes(q) || (m.faculty || '').includes(q))
  );

  const exportCommittee = async () => {
    const cols = ['الاسم', 'الرقم القومي', 'اللجنة', 'الكلية', 'الفرقة', 'الواتساب', 'حالة الحساب', 'الحضور', 'تأخير بعذر', 'تأخير بدون عذر (خصم)', 'الأعذار', 'الغياب', 'الساعات', 'النقاط', 'النسبة %'];
    const aoa = [
      ['كشف أعضاء اللجنة', committee],
      ['إجمالي الأعضاء', list.length],
      [],
      cols,
      ...list.map(m => [
        m.name, m.national_id, m.committee, m.faculty || '', m.year || '', m.whatsapp || '',
        ACC_ST[m.account_status] || m.account_status, Number(m.present || 0), Number(m.late_excused || 0),
        Number(m.late_unexcused ?? m.late ?? 0), Number(m.excused || 0), Number(m.absent || 0),
        Number(m.hours || 0), Number(m.points || 0), `${m.rate || 0}%`
      ])
    ];
    await exportXlsx(`كشف-لجنة-${committee}.xlsx`, committee, aoa);
    say && say(`تم تصدير كشف لجنة ${committee} ✅`);
  };

  return (
    <Portal>
      <div className="dialog-backdrop" onClick={onClose}>
        <div className="dialog-box event-sheet-modal" onClick={e => e.stopPropagation()}>
          <div className="row" style={{ paddingTop: 0 }}>
            <div>
              <b>👥 كشف أعضاء لجنة {committee}</b>
              <small>{list.length} عضو</small>
            </div>
            <div className="gap">
              <button type="button" className="btn sm green" onClick={exportCommittee}>
                <Icon name="excel" size={14} /> Excel
              </button>
              <button type="button" className="icon-btn" onClick={onClose} aria-label="إغلاق">
                <Icon name="close" size={18} />
              </button>
            </div>
          </div>

          <input
            placeholder="ابحث بالاسم، الرقم القومي، أو الكلية…"
            value={q}
            onChange={e => setQ(e.target.value)}
            style={{ marginTop: 6 }}
          />

          <div className="sheet-list">
            {list.length === 0 && <p className="muted" style={{ textAlign: 'center' }}>لا يوجد أعضاء مطابقون.</p>}
            {list.map(m => {
              const t = getTier(m.points);
              return (
                <div className="row" key={m.national_id}>
                  <MemberLine
                    m={m}
                    extra={`قومي: ${m.national_id} • ${m.present} حضر • ${Number(m.late_excused || 0)} تأخير بعذر • ${Number(m.late_unexcused ?? m.late ?? 0)} تأخير بخصم • ${m.absent} غياب`}
                  />
                  <div className="gap">
                    <span className={'tag ' + t.cls}>{t.icon} {m.points || 0} ن</span>
                    <Tag s={m.account_status === 'approved' ? 'present' : m.account_status === 'pending' ? 'late' : 'absent'} text={ACC_ST[m.account_status] || m.account_status} />
                    <Tag s="gold" text={`${m.rate || 0}%`} />
                  </div>
                </div>
              );
            })}
          </div>
        </div>
      </div>
    </Portal>
  );
}

import { useEffect, useRef, useState } from 'react';
import { sb } from '../lib/supabase';
import { REACTIONS, REACT_MAP, TARGET_LABELS, fmt, today } from './utils';
import { exportXlsx } from './excel';
import { MemberLine, Portal, Tag } from './ui';
import { Icon } from './Icons';

export function BroadcastStatsModal({ broadcastId, onClose, say }) {
  const [data, setData] = useState(null);
  const [flt, setFlt] = useState('all');
  const [q, setQ] = useState('');
  const refs = useRef({ onClose, say });
  refs.current = { onClose, say };

  useEffect(() => {
    if (!broadcastId) return;
    let alive = true;
    sb.rpc('broadcast_stats', { p_broadcast_id: broadcastId }).then(({ data: res, error }) => {
      if (!alive) return;
      if (error) { refs.current.say && refs.current.say(error.message); refs.current.onClose(); return; }
      setData(res);
    });
    return () => { alive = false; };
  }, [broadcastId]);

  if (!broadcastId) return null;

  const bl = data?.broadcast || {};
  const s = data?.summary || {};
  const members = (data?.members || []).filter(m => {
    if (q && !(m.name || '').includes(q) && !(m.committee || '').includes(q) && !(m.national_id || '').includes(q)) return false;
    if (flt === 'reacted') return !!m.reaction;
    if (flt === 'none') return !m.reaction;
    if (flt === 'unread') return !m.is_read;
    if (REACT_MAP[flt]) return m.reaction === flt;
    return true;
  });

  const exportStats = async () => {
    if (!data) return;
    const cols = ['الاسم', 'اللجنة', 'الكلية', 'الفرقة', 'الواتساب', 'حالة القراءة', 'وقت القراءة', 'التفاعل (الريأكت)', 'وقت التفاعل'];
    const aoa = [
      ['إحصائية التفاعل على الرسالة الجماعية', bl.title || ''],
      ['الفئة المستهدفة', TARGET_LABELS[bl.target_scope] || bl.target_scope || 'الكل'],
      ['إجمالي المستهدفين', Number(s.total || 0), 'تفاعلوا', Number(s.reacted || 0), 'قرأوها', Number(s.read || 0)],
      [],
      cols,
      ...(data.members || []).map(m => {
        const r = REACT_MAP[m.reaction];
        return [
          m.name,
          m.committee || '',
          m.faculty || '',
          m.year || '',
          m.whatsapp || '',
          m.is_read ? 'قرأها' : 'لم يقرأها',
          m.read_at ? fmt(m.read_at) : '',
          r ? `${r.emoji} ${r.label}` : 'لم يتفاعل',
          m.reacted_at ? fmt(m.reacted_at) : ''
        ];
      })
    ];
    await exportXlsx(`تفاعل-رسالة-${today()}.xlsx`, 'إحصائية التفاعل', aoa);
    say && say('تم تصدير إحصائية التفاعل بنجاح ✅');
  };

  return (
    <Portal>
      <div className="dialog-backdrop" onClick={onClose}>
        <div className="dialog-box event-sheet-modal" onClick={e => e.stopPropagation()}>
          <div className="row" style={{ paddingTop: 0 }}>
            <div>
              <b>📊 إحصائية التفاعل والقراءة</b>
              <small>{bl.title || 'جاري التحميل…'}</small>
            </div>
            <div className="gap">
              {data && (
                <button type="button" className="btn sm green" onClick={exportStats}>
                  <Icon name="excel" size={14} /> Excel
                </button>
              )}
              <button type="button" className="icon-btn" onClick={onClose} aria-label="إغلاق">
                <Icon name="close" size={18} />
              </button>
            </div>
          </div>

          {!data ? (
            <p className="center muted">جاري تحميل الإحصائية…</p>
          ) : (
            <>
              <div className="gap" style={{ margin: '8px 0' }}>
                <Tag s="comm" text={`المستلمون: ${s.total || 0}`} />
                <Tag s="present" text={`قرأوها: ${s.read || 0}`} />
                <Tag s="gold" text={`تفاعلوا: ${s.reacted || 0}`} />
                <Tag s="absent" text={`بدون تفاعل: ${s.none || 0}`} />
              </div>

              <div className="gap" style={{ marginBottom: 8 }}>
                <button type="button" className={'btn sm ' + (flt === 'all' ? '' : 'ghost')} onClick={() => setFlt('all')}>
                  الكل ({s.total || 0})
                </button>
                <button type="button" className={'btn sm ' + (flt === 'reacted' ? '' : 'ghost')} onClick={() => setFlt('reacted')}>
                  متفاعلون ({s.reacted || 0})
                </button>
                <button type="button" className={'btn sm ' + (flt === 'none' ? '' : 'ghost')} onClick={() => setFlt('none')}>
                  لم يتفاعلوا ({s.none || 0})
                </button>
                <button type="button" className={'btn sm ' + (flt === 'unread' ? '' : 'ghost')} onClick={() => setFlt('unread')}>
                  لم يقرأوا ({s.unread || 0})
                </button>
                {REACTIONS.map(r => (
                  <button
                    key={r.key}
                    type="button"
                    className={'btn sm ' + (flt === r.key ? '' : 'ghost')}
                    onClick={() => setFlt(r.key)}
                  >
                    {r.emoji} {s[r.key] || 0}
                  </button>
                ))}
              </div>

              <input
                placeholder="ابحث بالاسم أو اللجنة…"
                value={q}
                onChange={e => setQ(e.target.value)}
              />

              <div className="sheet-list">
                {members.length === 0 && <p className="muted" style={{ textAlign: 'center' }}>لا يوجد أعضاء مطابقون.</p>}
                {members.map(m => {
                  const r = REACT_MAP[m.reaction];
                  return (
                    <div className="row" key={m.member_id}>
                      <MemberLine
                        m={m}
                        extra={
                          (m.is_read ? `✓ قرأها${m.read_at ? ' (' + fmt(m.read_at) + ')' : ''}` : '⏳ لم يقرأها بعد') +
                          (m.reacted_at ? ' • تفاعل: ' + fmt(m.reacted_at) : '')
                        }
                      />
                      <div className="gap">
                        {r ? (
                          <span className="tag gold">{r.emoji} {r.label}</span>
                        ) : (
                          <span className="tag">بدون تفاعل</span>
                        )}
                      </div>
                    </div>
                  );
                })}
              </div>
            </>
          )}
        </div>
      </div>
    </Portal>
  );
}

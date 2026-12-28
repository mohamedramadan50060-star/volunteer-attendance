import { useEffect, useRef, useState } from 'react';
import { Icon } from './Icons';
import { Portal } from './ui';
import { REACTIONS, TARGET_LABELS, fmt, formatRemaining } from './utils';

const KIND_TONE = {
  thanks: 'success',
  excuse_approved: 'success',
  late_approved: 'success',
  broadcast: 'info',
  success: 'success',
  missed: 'warn',
  birthday: 'warn',
  reminder: 'info',
  request: 'warn',
  late_rejected: 'danger',
  excuse_rejected: 'danger',
  late_penalty: 'danger',
  warning: 'danger',
  danger: 'danger',
  warn: 'warn',
  info: 'info'
};

const KIND_LABEL = {
  thanks: '🌟 رسالة شكر',
  missed: '💙 افتقاد وتشجيع',
  warning: '⚠️ تنبيه غياب',
  broadcast: '📢 رسالة جماعية',
  excuse_approved: '✅ قبول عذر غياب',
  excuse_rejected: '❌ رفض عذر غياب',
  late_approved: '⏱️ قبول عذر تأخير',
  late_rejected: '❌ رفض طلب تأخير',
  late_penalty: '⏱️ خصم تأخير بدون عذر',
  reminder: '⏰ تذكير / موقف حضور',
  birthday: '🎂 أعياد الميلاد',
  request: '📩 طلب مراجعة',
  info: '🔔 إشعار'
};

export function NotificationsModal({ open, onClose, items, readIds, onReadOne, onMarkAllRead, onDeleteOne, onDeleteAll, onAction, initialNotifId, broadcasts = [], onReactBroadcast }) {
  const [selectedId, setSelectedId] = useState(null);
  const [flt, setFlt] = useState('all');
  const handledInitRef = useRef('');

  useEffect(() => {
    if (!open) {
      setSelectedId(null);
      setFlt('all');
      handledInitRef.current = '';
      return;
    }
    if (initialNotifId && handledInitRef.current !== initialNotifId) {
      const target = items.find(x => x.id === initialNotifId);
      if (target) {
        handledInitRef.current = initialNotifId;
        setSelectedId(target.id);
        onReadOne && onReadOne(target);
      }
    }
  }, [open, initialNotifId, items, onReadOne]);

  if (!open) return null;

  const isItemRead = n => !!(n.is_read || readIds.includes(n.id));
  const selected = items.find(x => x.id === selectedId) || null;
  const openItem = n => {
    setSelectedId(n.id);
    if (!isItemRead(n)) onReadOne && onReadOne(n);
  };

  const unreadCount = items.filter(n => !isItemRead(n)).length;
  const visibleItems = items.filter(n => {
    if (flt === 'unread') return !isItemRead(n);
    if (flt === 'broadcast') return n.kind === 'broadcast';
    return true;
  });

  const matchedBroadcast = selected?.broadcast_id
    ? broadcasts.find(b => b.id === selected.broadcast_id)
    : null;

  return (
    <Portal>
      <div className="dialog-backdrop" onClick={onClose}>
        <div className="dialog-box notif-modal" onClick={e => e.stopPropagation()}>
          <div className="row" style={{ paddingTop: 0 }}>
            <b className="gap">
              <Icon name="bell" />
              {selected ? 'تفاصيل الرسالة' : `الإشعارات والرسائل (${items.length})`}
            </b>
            <div className="gap">
              {!selected && unreadCount > 0 && (
                <button type="button" className="btn sm ghost" onClick={onMarkAllRead}>تحديد الكل كمقروء</button>
              )}
              {!selected && items.length > 0 && onDeleteAll && (
                <button type="button" className="btn sm red" onClick={() => onDeleteAll(false)}>
                  <Icon name="trash" size={14} /> مسح الكل
                </button>
              )}
              {selected && (
                <button type="button" className="btn sm ghost" onClick={() => setSelectedId(null)}>← رجوع للقائمة</button>
              )}
              <button type="button" className="icon-btn" onClick={onClose} aria-label="إغلاق">
                <Icon name="close" size={18} />
              </button>
            </div>
          </div>

          {selected ? (
            <div className={`notif-detail ${KIND_TONE[selected.kind] || 'info'}`}>
              <div className="row" style={{ padding: 0, borderBottom: 0 }}>
                <div className="gap">
                  <span className="tag comm">{KIND_LABEL[selected.kind] || '🔔 إشعار'}</span>
                  {selected.expires_at && <span className="tag gold">⏳ {formatRemaining(selected.expires_at)}</span>}
                </div>
                <small>{selected.created_at ? fmt(selected.created_at) : selected.time}</small>
              </div>
              <h3 style={{ margin: '10px 0 8px', color: 'var(--navy)' }}>{selected.title}</h3>
              <p style={{ margin: 0, lineHeight: 1.8, fontSize: '.95rem', whiteSpace: 'pre-line', color: '#142b47' }}>
                {selected.body}
              </p>

              {matchedBroadcast && (
                <div style={{ marginTop: 12, paddingTop: 10, borderTop: '1px dashed var(--line)' }}>
                  <small style={{ fontWeight: 700, color: 'var(--navy)' }}>
                    تفاعل مع الرسالة ({TARGET_LABELS[matchedBroadcast.target_scope] || matchedBroadcast.target_scope}):
                  </small>
                  <div className="react-bar">
                    {REACTIONS.map(r => {
                      const cnt = Number(matchedBroadcast.reactions?.[r.key] || 0);
                      const mine = matchedBroadcast.my_reaction === r.key;
                      return (
                        <button
                          key={r.key}
                          type="button"
                          className={'react-btn ' + (mine ? 'on' : '')}
                          onClick={() => onReactBroadcast && onReactBroadcast(matchedBroadcast.id, r.key, selected.id)}
                        >
                          <span>{r.emoji}</span>
                          <span>{r.label}</span>
                          {cnt > 0 && <b>{cnt}</b>}
                        </button>
                      );
                    })}
                  </div>
                </div>
              )}

              <div className="gap" style={{ marginTop: 14 }}>
                {(selected.action_label || selected.action_tab || selected.action_type) && onAction && (
                  <button
                    type="button"
                    className="btn notif-action-btn"
                    onClick={() => {
                      if (!isItemRead(selected)) onReadOne && onReadOne(selected);
                      onAction(selected);
                      onClose();
                    }}
                  >
                    {selected.action_label || 'الانتقال للتنفيذ ←'}
                  </button>
                )}
                {onDeleteOne && (
                  <button
                    type="button"
                    className="btn sm red"
                    onClick={() => {
                      const target = selected;
                      setSelectedId(null);
                      onDeleteOne(target);
                    }}
                  >
                    <Icon name="trash" size={14} /> حذف
                  </button>
                )}
                <button type="button" className="btn ghost" onClick={() => setSelectedId(null)}>
                  رجوع للرسائل
                </button>
              </div>
            </div>
          ) : (
            <>
              <div className="notif-tabs">
                <button type="button" className={'btn sm ' + (flt === 'all' ? '' : 'ghost')} onClick={() => setFlt('all')}>
                  الكل ({items.length})
                </button>
                <button type="button" className={'btn sm ' + (flt === 'unread' ? '' : 'ghost')} onClick={() => setFlt('unread')}>
                  غير مقروء ({unreadCount})
                </button>
                <button type="button" className={'btn sm ' + (flt === 'broadcast' ? '' : 'ghost')} onClick={() => setFlt('broadcast')}>
                  الجماعية ({items.filter(x => x.kind === 'broadcast').length})
                </button>
                {items.some(n => isItemRead(n)) && onDeleteAll && (
                  <button type="button" className="btn sm ghost" onClick={() => onDeleteAll(true)}>
                    🧹 مسح المقروءة
                  </button>
                )}
              </div>

              <div className="notif-list">
                {visibleItems.length === 0 && (
                  <p className="muted" style={{ textAlign: 'center', padding: 18 }}>
                    {flt === 'unread' ? 'قرأت كل الإشعارات بنجاح ✅' : 'لا توجد إشعارات أو رسائل جديدة حالياً.'}
                  </p>
                )}
                {visibleItems.map(n => {
                  const unread = !isItemRead(n);
                  const tone = KIND_TONE[n.kind] || 'info';
                  return (
                    <div
                      key={n.id}
                      role="button"
                      tabIndex={0}
                      className={`notif-card clickable ${tone} ${unread ? 'unread' : ''}`}
                      onClick={() => openItem(n)}
                      onKeyDown={e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); openItem(n); } }}
                    >
                      <div className="row" style={{ padding: 0, borderBottom: 0, width: '100%' }}>
                        <b className="gap" style={{ textAlign: 'right' }}>
                          {unread && <span className="unread-dot" />}
                          {n.title}
                        </b>
                        <small style={{ flexShrink: 0 }}>{n.created_at ? fmt(n.created_at) : n.time}</small>
                      </div>
                      <p style={{ textAlign: 'right' }}>{n.body}</p>
                      <div className="row" style={{ padding: '6px 0 0', borderBottom: 0, width: '100%' }}>
                        <div className="gap">
                          <small style={{ color: 'var(--blue)', fontWeight: 700 }}>
                            {unread ? '● اضغط للقراءة' : '✓ مقروءة — عرض التفاصيل'}
                          </small>
                          {n.expires_at && <span className="tag gold">{formatRemaining(n.expires_at)}</span>}
                        </div>
                        <div className="gap">
                          {unread && (
                            <button
                              type="button"
                              className="btn sm ghost"
                              onClick={e => { e.stopPropagation(); onReadOne && onReadOne(n); }}
                            >
                              ✓ تمت القراءة
                            </button>
                          )}
                          {(n.action_label || n.action_tab || n.action_type) && onAction && (
                            <button
                              type="button"
                              className="btn sm"
                              onClick={e => {
                                e.stopPropagation();
                                if (unread) onReadOne && onReadOne(n);
                                onAction(n);
                                onClose();
                              }}
                            >
                              {n.action_label || 'تنفيذ'}
                            </button>
                          )}
                          {onDeleteOne && (
                            <button
                              type="button"
                              className="btn sm red"
                              title="حذف الإشعار"
                              onClick={e => { e.stopPropagation(); onDeleteOne(n); }}
                            >
                              <Icon name="trash" size={14} />
                            </button>
                          )}
                        </div>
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

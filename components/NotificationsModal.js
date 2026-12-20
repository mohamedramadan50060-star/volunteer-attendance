import { useEffect, useRef, useState } from 'react';
import { Icon } from './Icons';
import { Portal } from './ui';
import { fmt } from './utils';

const KIND_TONE = {
  thanks: 'success',
  excuse_approved: 'success',
  late_approved: 'success',
  broadcast: 'info',
  success: 'success',
  missed: 'warn',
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
  request: '📩 طلب مراجعة',
  info: '🔔 إشعار'
};

export function NotificationsModal({ open, onClose, items, readIds, onReadOne, onMarkAllRead, onAction, initialNotifId }) {
  const [selectedId, setSelectedId] = useState(null);
  const handledInitRef = useRef('');

  useEffect(() => {
    if (!open) {
      setSelectedId(null);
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

  const selected = items.find(x => x.id === selectedId) || null;
  const openItem = n => {
    setSelectedId(n.id);
    onReadOne && onReadOne(n);
  };

  const unreadCount = items.filter(n => !n.is_read && !readIds.includes(n.id)).length;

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
                <span className="tag comm">{KIND_LABEL[selected.kind] || '🔔 إشعار'}</span>
                <small>{selected.created_at ? fmt(selected.created_at) : selected.time}</small>
              </div>
              <h3 style={{ margin: '10px 0 8px', color: 'var(--navy)' }}>{selected.title}</h3>
              <p style={{ margin: 0, lineHeight: 1.8, fontSize: '.95rem', whiteSpace: 'pre-line', color: '#142b47' }}>
                {selected.body}
              </p>
              <div className="gap" style={{ marginTop: 14 }}>
                {(selected.action_label || selected.action_tab || selected.action_type) && onAction && (
                  <button
                    type="button"
                    className="btn notif-action-btn"
                    onClick={() => {
                      onAction(selected);
                      onClose();
                    }}
                  >
                    {selected.action_label || 'الانتقال للتنفيذ ←'}
                  </button>
                )}
                <button type="button" className="btn ghost" onClick={() => setSelectedId(null)}>
                  رجوع للرسائل
                </button>
              </div>
            </div>
          ) : (
            <div className="notif-list">
              {items.length === 0 && (
                <p className="muted" style={{ textAlign: 'center', padding: 18 }}>
                  لا توجد إشعارات أو رسائل جديدة حالياً.
                </p>
              )}
              {items.map(n => {
                const unread = !n.is_read && !readIds.includes(n.id);
                const tone = KIND_TONE[n.kind] || 'info';
                return (
                  <button
                    type="button"
                    key={n.id}
                    className={`notif-card clickable ${tone} ${unread ? 'unread' : ''}`}
                    onClick={() => openItem(n)}
                  >
                    <div className="row" style={{ padding: 0, borderBottom: 0, width: '100%' }}>
                      <b className="gap" style={{ textAlign: 'right' }}>
                        {unread && <span className="unread-dot" />}
                        {n.title}
                      </b>
                      <small style={{ flexShrink: 0 }}>{n.created_at ? fmt(n.created_at) : n.time}</small>
                    </div>
                    <p style={{ textAlign: 'right' }}>{n.body}</p>
                    <div className="row" style={{ padding: '4px 0 0', borderBottom: 0, width: '100%' }}>
                      <small style={{ color: 'var(--blue)', fontWeight: 700 }}>
                        {unread ? '● اضغط للقراءة' : '✓ مقروءة — عرض التفاصيل'}
                      </small>
                      {n.action_label && (
                        <small style={{ color: 'var(--navy)', fontWeight: 700 }}>{n.action_label}</small>
                      )}
                    </div>
                  </button>
                );
              })}
            </div>
          )}
        </div>
      </div>
    </Portal>
  );
}

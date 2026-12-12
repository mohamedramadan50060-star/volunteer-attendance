import { Icon } from './Icons';
import { Portal } from './ui';

export function NotificationsModal({ open, onClose, items, readIds, onMarkAllRead }) {
  if (!open) return null;

  return (
    <Portal>
      <div className="dialog-backdrop" onClick={onClose}>
        <div className="dialog-box notif-modal" onClick={e => e.stopPropagation()}>
        <div className="row" style={{ paddingTop: 0 }}>
          <b className="gap"><Icon name="bell" /> الإشعارات والرسائل ({items.length})</b>
          <div className="gap">
            {items.length > 0 && (
              <button type="button" className="btn sm ghost" onClick={onMarkAllRead}>تحديد كمقروء</button>
            )}
            <button type="button" className="icon-btn" onClick={onClose} aria-label="إغلاق">
              <Icon name="close" size={18} />
            </button>
          </div>
        </div>

        <div className="notif-list">
          {items.length === 0 && (
            <p className="muted" style={{ textAlign: 'center', padding: 18 }}>
              لا توجد إشعارات أو رسائل جديدة حالياً.
            </p>
          )}
          {items.map(n => {
            const unread = !readIds.includes(n.id);
            return (
              <div key={n.id} className={`notif-card ${n.kind} ${unread ? 'unread' : ''}`}>
                <div className="row" style={{ padding: 0, borderBottom: 0 }}>
                  <b>{n.title}</b>
                  <small>{n.time}</small>
                </div>
                <p>{n.body}</p>
              </div>
            );
          })}
        </div>
      </div>
    </div>
    </Portal>
  );
}

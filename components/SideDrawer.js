import { getTier } from './utils';
import { Icon } from './Icons';
import { Portal } from './ui';

export function SideDrawer({
  open,
  onClose,
  me,
  stats,
  tabs,
  activeTab,
  onSelectTab,
  onOpenCard,
  canInstall,
  isInstalled,
  onInstall,
  notifState,
  onEnableNotifs,
  onSignOut
}) {
  if (!open) return null;
  const pts = stats?.points ?? 0;
  const tier = getTier(pts);
  const comm = me?.committee || (me?.role === 'high_board' ? 'High Board' : 'متطوع');

  return (
    <Portal>
      <div className="drawer-backdrop" onClick={onClose}>
        <aside className="drawer" onClick={e => e.stopPropagation()} aria-label="القائمة الجانبية">
          <div className="drawer-top">
            <div className="brand">
              <img src="/logo.png" alt="logo" className="logo-badge" />
              <div>
                <b style={{ fontSize: '.92rem' }}>{me?.name || 'فريق المتطوعين'}</b>
                <small>{comm} • {tier.icon} {pts} نقطة</small>
              </div>
            </div>
          <button type="button" className="icon-btn" onClick={onClose} aria-label="إغلاق القائمة">
            <Icon name="close" size={18} />
          </button>
        </div>

        <div className="drawer-links">
          <button type="button" className="drawer-item card-btn" onClick={() => { onClose(); onOpenCard(); }}>
            <Icon name="card" size={18} />
            <span>الكارنيه الرقمي (QR الشخصي)</span>
          </button>

          {tabs.map(([k, ic, label, badge]) => (
            <button
              key={k}
              type="button"
              className={'drawer-item ' + (activeTab === k ? 'on' : '')}
              onClick={() => { onSelectTab(k); onClose(); }}
            >
              <Icon name={ic} size={18} />
              <span style={{ flex: 1, textAlign: 'right' }}>{label}</span>
              {badge > 0 && <span className="drawer-badge">{badge}</span>}
            </button>
          ))}
        </div>

        <div className="drawer-footer">
          <button
            type="button"
            className="btn sm"
            style={{ width: '100%' }}
            disabled={isInstalled}
            onClick={onInstall}
          >
            <Icon name="download" size={16} />
            <span>
              {isInstalled ? 'التطبيق مثبّت بالفعل ✅' : canInstall ? 'تثبيت التطبيق على الموبايل' : 'تثبيت التطبيق (PWA)'}
            </span>
          </button>

          <button
            type="button"
            className={'btn sm ' + (notifState === 'granted' ? 'green' : 'ghost')}
            style={{ width: '100%' }}
            onClick={onEnableNotifs}
          >
            <Icon name="bell" size={16} />
            <span>
              {notifState === 'granted'
                ? 'الإشعارات مفعّلة 🔔'
                : notifState === 'denied'
                  ? 'الإشعارات محظورة من المتصفح'
                  : 'تفعيل الإشعارات'}
            </span>
          </button>

          <button
            type="button"
            className="btn sm red"
            style={{ width: '100%' }}
            onClick={() => { onClose(); onSignOut(); }}
          >
            <Icon name="logout" size={16} />
            <span>تسجيل الخروج</span>
          </button>
        </div>
      </aside>
    </div>
    </Portal>
  );
}

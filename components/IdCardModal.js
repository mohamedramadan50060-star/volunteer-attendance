import { QRCodeSVG } from 'qrcode.react';
import { getTier } from './utils';
import { Icon } from './Icons';
import { Portal } from './ui';

export function IdCardModal({ me, stats, onClose }) {
  if (!me) return null;
  const pts = stats?.points ?? 0;
  const tier = getTier(pts);
  const comm = me.committee || (me.role === 'high_board' ? 'High Board' : 'متطوع');
  const roleLabel = me.role === 'high_board' ? 'High Board' : me.role === 'head' ? 'Head' : 'Member';

  return (
    <Portal>
      <div className="dialog-backdrop" onClick={onClose}>
        <div className="id-card-wrap" onClick={e => e.stopPropagation()}>
          <div className="id-card">
            <div className="id-card-top">
              <div className="brand">
                <img src="/logo.png" alt="logo" className="logo-badge" />
                <div>
                  <b style={{ color: '#fff', fontSize: '.95rem' }}>الكارنيه الرقمي للمتطوع</b>
                  <small style={{ color: '#d8e7fa' }}>اتحاد طلاب جامعة الإسكندرية</small>
                </div>
              </div>
              <button type="button" className="icon-btn light" onClick={onClose} aria-label="إغلاق">
                <Icon name="close" size={18} />
              </button>
            </div>

            <div className="id-card-body">
              <div className="id-name">{me.name}</div>
              <div className="gap" style={{ justifyContent: 'center', margin: '6px 0' }}>
                <span className="tag comm hb">{comm}</span>
                <span className="tag gold">{roleLabel}</span>
                <span className={'tag ' + tier.cls}>{tier.icon} {tier.label}</span>
              </div>
              <div className="id-meta">
                {me.faculty || 'كلية غير محددة'} {me.year ? `• ${me.year}` : ''}
                <br />
                قومي: <b dir="ltr">{me.national_id}</b>
              </div>

              <div className="id-qr-box qr-safe">
                <QRCodeSVG
                  value={`VA:${me.id}`}
                  size={172}
                  bgColor="#ffffff"
                  fgColor="#000000"
                  includeMargin
                  level="M"
                />
              </div>
              <small className="muted">اعرض هذا الكود للمسؤول لتسجيل حضورك أو انصرافك مباشرة</small>

              <div className="id-stats">
                <div><b>{pts}</b><span>نقطة</span></div>
                <div><b>{stats?.attended ?? 0}</b><span>حضور</span></div>
                <div><b>{stats?.hours ?? '0.0'}</b><span>ساعة</span></div>
              </div>
            </div>
          </div>
        </div>
      </div>
    </Portal>
  );
}

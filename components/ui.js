import { useEffect, useState } from 'react';
import { createPortal } from 'react-dom';
import { ST, waLink } from './utils';
import { Icon } from './Icons';

export function Portal({ children }) {
  const [mounted, setMounted] = useState(false);
  useEffect(() => {
    setMounted(true);
    const prev = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    return () => { document.body.style.overflow = prev; };
  }, []);
  if (!mounted) return null;
  return createPortal(children, document.body);
}

export function Tag({ s, text }) {
  return <span className={'tag ' + (s || '')}>{text || ST[s] || s}</span>;
}

export function MemberLine({ m, extra }) {
  const wa = waLink(m.whatsapp);
  const comm = m.committee || (m.role === 'high_board' ? 'High Board' : 'بدون لجنة');
  return (
    <div className="member-line">
      <div className="member-head">
        <b>{m.name}</b>
        <span className={'tag comm ' + (comm === 'High Board' ? 'hb' : '')}>{comm}</span>
      </div>
      <small className="member-sub">
        {m.faculty || 'كلية غير محددة'}
        {m.year ? ' • ' + m.year : ''}
        {extra ? ' • ' + extra : ''}
      </small>
      {m.whatsapp && (
        <div className="wa-wrap">
          {wa ? (
            <a className="wa-chip" href={wa} target="_blank" rel="noopener noreferrer">
              <Icon name="wa" size={14} /> {m.whatsapp}
            </a>
          ) : (
            <span className="tag">{m.whatsapp}</span>
          )}
        </div>
      )}
    </div>
  );
}

export function Ring({ pct = 0, size = 84, label = 'الالتزام' }) {
  const r = (size - 10) / 2;
  const c = 2 * Math.PI * r;
  const off = c - (Math.min(100, Math.max(0, pct)) / 100) * c;
  return (
    <div className="ring-box" style={{ width: size, height: size }}>
      <svg width={size} height={size}>
        <circle cx={size / 2} cy={size / 2} r={r} className="ring-bg" strokeWidth="8" fill="none" />
        <circle
          cx={size / 2}
          cy={size / 2}
          r={r}
          className="ring-fg"
          strokeWidth="8"
          fill="none"
          strokeDasharray={c}
          strokeDashoffset={off}
          strokeLinecap="round"
        />
      </svg>
      <div className="ring-txt">
        <b>{pct}%</b>
        <span>{label}</span>
      </div>
    </div>
  );
}

export function Dialog({ modal, onClose }) {
  const [val, setVal] = useState(modal?.defaultValue || '');
  useEffect(() => { setVal(modal?.defaultValue || ''); }, [modal]);
  if (!modal) return null;
  const submit = e => {
    e.preventDefault();
    if (modal.type === 'prompt' && !modal.optional && !val.trim()) return;
    modal.onConfirm && modal.onConfirm(modal.type === 'prompt' ? val.trim() : true);
    onClose();
  };
  return (
    <Portal>
      <div className="dialog-backdrop" onClick={onClose}>
        <form className="dialog-box" onClick={e => e.stopPropagation()} onSubmit={submit}>
          <h3>{modal.title}</h3>
          {modal.body && <p>{modal.body}</p>}
          {modal.type === 'prompt' && (
            <input
              autoFocus
              placeholder={modal.placeholder || ''}
              value={val}
              onChange={e => setVal(e.target.value)}
            />
          )}
          <div className="dialog-actions">
            <button type="button" className="btn ghost" onClick={onClose}>إلغاء</button>
            <button type="submit" className={'btn ' + (modal.danger ? 'red' : '')}>{modal.confirmText || 'تأكيد'}</button>
          </div>
        </form>
      </div>
    </Portal>
  );
}

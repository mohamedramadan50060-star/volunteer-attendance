import { useEffect, useState } from 'react';

export function SplashScreen({ onDone }) {
  const [leaving, setLeaving] = useState(false);

  useEffect(() => {
    const t1 = setTimeout(() => setLeaving(true), 1250);
    const t2 = setTimeout(() => onDone(), 1650);
    return () => { clearTimeout(t1); clearTimeout(t2); };
  }, [onDone]);

  const skip = () => {
    setLeaving(true);
    setTimeout(() => onDone(), 250);
  };

  return (
    <div className={'splash-screen ' + (leaving ? 'leaving' : '')} onClick={skip}>
      <div className="splash-orb orb1" />
      <div className="splash-orb orb2" />
      <div className="splash-card">
        <div className="splash-ring">
          <div className="splash-logo-frame">
            <img src="/logo.png" alt="شعار فريق المتطوعين" />
          </div>
        </div>
        <h2>فريق المتطوعين</h2>
        <p>اتحاد طلاب جامعة الإسكندرية</p>
        <div className="splash-loader"><span /></div>
        <small>اضغط للمتابعة</small>
      </div>
    </div>
  );
}

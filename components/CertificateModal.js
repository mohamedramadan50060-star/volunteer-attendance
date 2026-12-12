import { useEffect, useState } from 'react';
import { Icon } from './Icons';
import { Portal } from './ui';

export function CertificateModal({ cert, me, onClose, say }) {
  const [url, setUrl] = useState('');

  useEffect(() => {
    if (!cert || !me) return;
    let alive = true;
    (async () => {
      try { if (document.fonts && document.fonts.ready) await document.fonts.ready; } catch {}
      const canvas = document.createElement('canvas');
      canvas.width = 1600;
      canvas.height = 1130;
      const ctx = canvas.getContext('2d');

      // خلفية متدرجة ناعمة
      const bg = ctx.createLinearGradient(0, 0, 1600, 1130);
      bg.addColorStop(0, '#fdfbf4');
      bg.addColorStop(0.5, '#ffffff');
      bg.addColorStop(1, '#f3f7fd');
      ctx.fillStyle = bg;
      ctx.fillRect(0, 0, 1600, 1130);

      // زوايا لونية خفيفة
      const g1 = ctx.createRadialGradient(120, 120, 20, 120, 120, 420);
      g1.addColorStop(0, 'rgba(11,74,143,0.08)');
      g1.addColorStop(1, 'transparent');
      ctx.fillStyle = g1;
      ctx.fillRect(0, 0, 600, 600);

      const g2 = ctx.createRadialGradient(1480, 1010, 20, 1480, 1010, 420);
      g2.addColorStop(0, 'rgba(201,150,31,0.12)');
      g2.addColorStop(1, 'transparent');
      ctx.fillStyle = g2;
      ctx.fillRect(1000, 500, 600, 630);

      // إطارات الشهادة
      ctx.strokeStyle = '#0a2f5c';
      ctx.lineWidth = 14;
      ctx.strokeRect(36, 36, 1528, 1058);

      ctx.strokeStyle = '#c9961f';
      ctx.lineWidth = 5;
      ctx.strokeRect(58, 58, 1484, 1014);

      ctx.strokeStyle = 'rgba(201,150,31,0.45)';
      ctx.lineWidth = 2;
      ctx.strokeRect(70, 70, 1460, 990);

      // شعار الفريق
      await new Promise(res => {
        const img = new Image();
        img.crossOrigin = 'anonymous';
        img.onload = () => {
          ctx.drawImage(img, 710, 92, 180, 180);
          res();
        };
        img.onerror = res;
        img.src = '/logo.png';
      });

      ctx.direction = 'rtl';
      ctx.textAlign = 'center';

      ctx.fillStyle = '#0a2f5c';
      ctx.font = 'bold 62px Cairo, sans-serif';
      ctx.fillText('شهادة شكر وتقدير', 800, 350);

      ctx.fillStyle = '#c9961f';
      ctx.fillRect(620, 376, 360, 5);

      ctx.fillStyle = '#3d5675';
      ctx.font = '600 30px Cairo, sans-serif';
      ctx.fillText('يتشرف فريق المتطوعين — اتحاد طلاب جامعة الإسكندرية', 800, 442);

      ctx.fillStyle = '#5d728d';
      ctx.font = '500 28px Cairo, sans-serif';
      ctx.fillText('بمنح هذه الشهادة تقديراً للمجهود والمشاركة الفعالة إلى المتطوع/ة:', 800, 505);

      ctx.fillStyle = '#0b4a8f';
      ctx.font = 'bold 58px Cairo, sans-serif';
      ctx.fillText(me.name || 'متطوع الفريق', 800, 595);

      const comm = me.committee || (me.role === 'high_board' ? 'High Board' : 'الفريق');
      ctx.fillStyle = '#476182';
      ctx.font = '600 27px Cairo, sans-serif';
      ctx.fillText(`لجنة: ${comm}   •   كلية: ${me.faculty || 'جامعة الإسكندرية'}`, 800, 655);

      ctx.fillStyle = '#3d5675';
      ctx.font = '500 28px Cairo, sans-serif';
      ctx.fillText('وذلك لحضوره ومشاركته المتميزة في فاعلية:', 800, 725);

      ctx.fillStyle = '#0a2f5c';
      ctx.font = 'bold 42px Cairo, sans-serif';
      ctx.fillText(`« ${cert.event_name} »`, 800, 792);

      const hrsTxt = Number(cert.hours) > 0 ? `   •   ساعات التطوع: ${cert.hours} ساعة` : '';
      ctx.fillStyle = '#5d728d';
      ctx.font = '600 26px Cairo, sans-serif';
      ctx.fillText(`التاريخ: ${cert.day}${cert.place ? '   •   المكان: ' + cert.place : ''}${hrsTxt}`, 800, 850);

      // التوقيعات في الأسفل
      ctx.fillStyle = '#0a2f5c';
      ctx.font = 'bold 26px Cairo, sans-serif';
      ctx.fillText('اعتماد High Board', 1240, 965);
      ctx.fillStyle = '#c9961f';
      ctx.fillRect(1130, 982, 220, 3);
      ctx.fillStyle = '#5d728d';
      ctx.font = '500 22px Cairo, sans-serif';
      ctx.fillText('فريق المتطوعين', 1240, 1018);

      ctx.fillStyle = '#0a2f5c';
      ctx.font = 'bold 26px Cairo, sans-serif';
      ctx.fillText('اتحاد طلاب جامعة الإسكندرية', 360, 965);
      ctx.fillStyle = '#c9961f';
      ctx.fillRect(230, 982, 260, 3);
      ctx.fillStyle = '#5d728d';
      ctx.font = '500 21px Cairo, sans-serif';
      ctx.fillText(`كود التحقق: VA-${String(cert.day_id || '').slice(0, 8).toUpperCase()}`, 360, 1018);

      if (alive) setUrl(canvas.toDataURL('image/png'));
    })();
    return () => { alive = false; };
  }, [cert, me]);

  if (!cert) return null;

  const downloadPng = async () => {
    if (!url) return;
    try {
      const res = await fetch(url);
      const blob = await res.blob();
      const file = new File([blob], `شهادة-${cert.event_name}.png`, { type: 'image/png' });
      if (navigator.canShare && navigator.canShare({ files: [file] })) {
        await navigator.share({ files: [file], title: `شهادة شكر — ${cert.event_name}` });
        return;
      }
    } catch {}
    const a = document.createElement('a');
    a.href = url;
    a.download = `شهادة-${cert.event_name}-${cert.day}.png`;
    a.click();
    say && say('تم تحميل الشهادة ✅');
  };

  const printPdf = () => {
    window.print();
  };

  return (
    <Portal>
      <div className="dialog-backdrop" onClick={onClose}>
        <div className="dialog-box cert-modal" onClick={e => e.stopPropagation()}>
        <div className="row" style={{ paddingTop: 0 }}>
          <b>🎓 شهادة الشكر والتقدير</b>
          <button type="button" className="icon-btn" onClick={onClose} aria-label="إغلاق">
            <Icon name="close" size={18} />
          </button>
        </div>
        {url ? (
          <>
            <img src={url} alt="شهادة شكر" className="cert-preview" />
            <div id="print-cert-root">
              <img src={url} alt="شهادة شكر" />
            </div>
            <div className="gap" style={{ marginTop: 12, justifyContent: 'center' }}>
              <button type="button" className="btn green" onClick={downloadPng}>
                <Icon name="download" size={16} /> حفظ / مشاركة الصورة
              </button>
              <button type="button" className="btn ghost" onClick={printPdf}>
                حفظ PDF / طباعة
              </button>
            </div>
          </>
        ) : (
          <p className="muted" style={{ textAlign: 'center', padding: 24 }}>جاري تجهيز الشهادة…</p>
        )}
      </div>
    </div>
    </Portal>
  );
}

import { Cairo } from 'next/font/google';
import './globals.css';

const cairo = Cairo({ subsets: ['arabic', 'latin'] });

export const metadata = {
  title: 'فريق المتطوعين | الحضور',
  description: 'نظام تسجيل ومتابعة حضور فريق المتطوعين — اتحاد طلاب جامعة الإسكندرية',
  appleWebApp: { capable: true, title: 'المتطوعين', statusBarStyle: 'default' },
  other: { 'color-scheme': 'light only' }
};

export const viewport = {
  width: 'device-width',
  initialScale: 1,
  viewportFit: 'cover',
  themeColor: '#0b4a8f',
  colorScheme: 'light'
};

export default function Layout({ children }) {
  return (
    <html lang="ar" dir="rtl">
      <body className={cairo.className}>{children}</body>
    </html>
  );
}

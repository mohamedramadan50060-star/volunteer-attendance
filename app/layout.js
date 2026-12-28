import './globals.css';

export const metadata = {
  title: 'فريق المتطوعين | الحضور',
  description: 'نظام تسجيل ومتابعة حضور فريق المتطوعين — اتحاد طلاب جامعة الإسكندرية',
  icons: {
    icon: '/icon-192.png',
    shortcut: '/icon-192.png',
    apple: '/apple-touch-icon.png'
  },
  appleWebApp: { capable: true, title: 'فريق المتطوعين', statusBarStyle: 'default' },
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
      <head>
        <link rel="preconnect" href="https://fonts.googleapis.com" />
        <link rel="preconnect" href="https://fonts.gstatic.com" crossOrigin="anonymous" />
        <link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Cairo:wght@400;600;700;800;900&display=swap" />
      </head>
      <body>{children}</body>
    </html>
  );
}

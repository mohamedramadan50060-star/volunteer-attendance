export default function manifest() {
  return {
    name: 'فريق المتطوعين | اتحاد طلاب جامعة الإسكندرية',
    short_name: 'المتطوعين',
    description: 'نظام تسجيل ومتابعة حضور فريق المتطوعين — اتحاد طلاب جامعة الإسكندرية',
    start_url: '/',
    display: 'standalone',
    dir: 'rtl',
    lang: 'ar',
    background_color: '#f2f6fc',
    theme_color: '#0b4a8f',
    icons: [
      { src: '/icon-192.png', sizes: '192x192', type: 'image/png', purpose: 'any' },
      { src: '/icon-512.png', sizes: '512x512', type: 'image/png', purpose: 'any' },
      { src: '/icon-maskable-192.png', sizes: '192x192', type: 'image/png', purpose: 'maskable' },
      { src: '/icon-maskable-512.png', sizes: '512x512', type: 'image/png', purpose: 'maskable' },
      { src: '/badge-96.png', sizes: '96x96', type: 'image/png', purpose: 'monochrome' }
    ]
  };
}

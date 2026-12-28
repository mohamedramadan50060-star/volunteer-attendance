export default function manifest() {
  return {
    name: 'فريق المتطوعين',
    short_name: 'فريق المتطوعين',
    description: 'نظام تسجيل ومتابعة حضور فريق المتطوعين — اتحاد طلاب جامعة الإسكندرية',
    start_url: '/',
    display: 'standalone',
    dir: 'rtl',
    lang: 'ar',
    background_color: '#f2f6fc',
    theme_color: '#0b4a8f',
    icons: [
      { src: '/emblem-192.png', sizes: '192x192', type: 'image/png', purpose: 'any' },
      { src: '/emblem-512.png', sizes: '512x512', type: 'image/png', purpose: 'any' },
      { src: '/emblem-maskable-192.png', sizes: '192x192', type: 'image/png', purpose: 'maskable' },
      { src: '/emblem-maskable-512.png', sizes: '512x512', type: 'image/png', purpose: 'maskable' },
      { src: '/emblem-badge-96.png', sizes: '96x96', type: 'image/png', purpose: 'monochrome' }
    ]
  };
}

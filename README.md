# تطبيق حضور فريق المتطوعين
Next.js + Supabase + Vercel

1. **Supabase:**
   - لمشروع جديد: SQL Editor ← شغّل `supabase/schema.sql` كله.
   - لترقية قاعدة بيانات موجودة بدون مسح بيانات: SQL Editor ← شغّل `supabase/migration_v5.sql` (أو الملفات بالترتيب).
   - Authentication ← Providers ← Email ← اطفئ **Confirm email**.
   - Project Settings ← API ← انسخ `URL` و `anon / publishable key`.
   - لـ Web Push الحقيقي: أضف `NEXT_PUBLIC_VAPID_PUBLIC_KEY` و `VAPID_PRIVATE_KEY` و `VAPID_SUBJECT` في `.env.local` وبيئة Vercel.
2. **محليًا:** انسخ `.env.example` إلى `.env.local` وحط القيم، وبعدين `npm install` و `npm run dev`.
3. **أول High Board:** الحساب `mohamed.ramadan50060@gmail.com` (الرقم القومي `30105010201693`) مضاف مسبقًا في `roster` بلجنة `High Board` ويتم اعتماده تلقائيًا كـ `high_board` بمجرد التسجيل من التطبيق.
4. **المميزات:**
   - تخصيص الفاعليات وتعديلها (كل الفريق / لجنة محددة / Board فقط) + تسجيل دخول وانصراف لحساب ساعات التطوع + بصمة الجهاز `device_id`.
   - تسجيل حضور/انصراف يدوي وجماعي (Bulk Check-in) + طلبات اعتذار من العضو ومراجعتها + طلبات انضمام لغير المسجلين في `roster`.
   - الكارنيه الرقمي Offline مع كود QR متوافق مع الوضع الليلي + شهادات الشكر + إشعارات Web Push الحقيقية (VAPID) حتى والموقع مغلق.
   - إدارة الـ Roster بالكامل من الواجهة (قالب Excel + إضافة/تعديل/حذف) + سجل رقابي (Audit Log) للـ High Board.
   - داشبورد شاملة للـ High Board (وللـ Head لجنته فقط) مع تصفية فترة زمنية، تنبيهات الغياب (3+)، الأكثر التزاماً، وتصدير Excel شامل وآمن بدون `xlsx`.
   - روابط واتساب مباشرة للأعضاء، وتعديل الرقم القومي، وتثبيت التطبيق كـ PWA على الموبايل.

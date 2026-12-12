# تطبيق حضور فريق المتطوعين
Next.js + Supabase + Vercel

1. **Supabase:**
   - لمشروع جديد: SQL Editor ← شغّل `supabase/schema.sql` كله.
   - لترقية قاعدة بيانات موجودة بدون مسح بيانات: SQL Editor ← شغّل `supabase/migration_v4.sql` (أو الملفات بالترتيب).
   - Authentication ← Providers ← Email ← اطفئ **Confirm email**.
   - Project Settings ← API ← انسخ `URL` و `anon / publishable key`.
2. **محليًا:** انسخ `.env.example` إلى `.env.local` وحط القيم، وبعدين `npm install` و `npm run dev`.
3. **أول High Board:** الحساب `mohamed.ramadan50060@gmail.com` (الرقم القومي `30105010201693`) مضاف مسبقًا في `roster` بلجنة `High Board` ويتم اعتماده تلقائيًا كـ `high_board` بمجرد التسجيل من التطبيق.
4. **المميزات:**
   - تخصيص الفاعليات (كل الفريق / لجنة محددة / Board فقط) + تسجيل دخول وانصراف لحساب ساعات التطوع + بصمة الجهاز `device_id`.
   - تسجيل حضور/انصراف يدوي + طلبات اعتذار من العضو ومراجعتها + طلبات انضمام لغير المسجلين في `roster`.
   - داشبورد شاملة للـ High Board (وللـ Head لجنته فقط) مع تصفية فترة زمنية، تنبيهات الغياب (3+)، الأكثر التزاماً، وتصدير Excel شامل.
   - روابط واتساب مباشرة للأعضاء، وتعديل الرقم القومي، وتثبيت التطبيق كـ PWA على الموبايل.

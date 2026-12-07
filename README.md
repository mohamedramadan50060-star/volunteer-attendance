# تطبيق حضور فريق المتطوعين
Next.js + Supabase + Vercel

1. **Supabase:** أنشئ مشروع ← SQL Editor ← شغّل `supabase/schema.sql` كله.
   Authentication ← Providers ← Email ← اطفئ **Confirm email**.
   Project Settings ← API ← انسخ `URL` و `anon key`.
2. **محليًا:** انسخ `.env.example` إلى `.env.local` وحط القيم، وبعدين `npm install` و `npm run dev`.
3. **أول High Board:** سجّل حساب من التطبيق (بشرط إن رقمك القومي في شيت الأعضاء)، وبعدين شغّل في SQL Editor:
   `update profiles set role='high_board', status='approved' where national_id='رقمك';`
   (لو الرقم مش في الـ roster ضيفه يدويًا في جدول roster الأول.)
4. **استيراد الأعضاء:** من تبويب الإدارة ارفع شيت الإكسيل (الاسم، الفرقة، الكلية، الرقم القومي، رقم الواتساب، اللجنة).
5. **النشر:** ارفع المجلد على GitHub، واعمل Import في Vercel، وأضف نفس متغيرين البيئة. الكاميرا محتاجة HTTPS وVercel بيوفره.

# KasKita — Supabase setup

The frontend in `index.html` now uses Supabase Auth and the online database. The schema is in `supabase/schema.sql`.

## 1. Database setup
1. Open https://supabase.com/dashboard and select the project.
2. Open **SQL Editor**.
3. Run the complete contents of `supabase/schema.sql`.
4. In **Authentication → URL Configuration**, add the deployed GitHub Pages URL to the allowed redirect URLs.

## 2. Public browser configuration
`supabase-config.js` contains the project URL and the Supabase publishable key. The publishable/anon key is designed to be visible in browser code. Database access must be protected by the RLS policies in `supabase/schema.sql`.

Never place a `service_role` key, secret key, or database password in frontend files or GitHub.

## 3. Create the first administrator
1. Open the website and use **Buat akun anggota** to register your own account.
2. Verify your email if Supabase email confirmation is enabled, then sign in.
3. In Supabase **Authentication → Users**, copy your account UUID.
4. Run this in SQL Editor, replacing the placeholder:
   `update public.profiles set role = 'admin' where id = 'YOUR_AUTH_USER_UUID';`
5. Sign out and sign in again so the website reloads your new role.

New registrations always receive the `member` role. The website does not let a user choose admin privileges.

## 4. Add and link member accounts
1. As admin, use **Data Anggota → Tambah anggota** to add a member's roster record.
2. Ask that member to register their own account on the website and verify their email if required.
3. In **Authentication → Users**, copy the member's Auth user UUID.
4. Find the member row UUID in **Table Editor → members**.
5. Run this SQL, replacing both UUIDs:
   `update public.members set user_id = 'AUTH_USER_UUID' where id = 'MEMBER_ROW_UUID';`

Do not let members choose or edit their own `user_id`. Only the project owner/admin should link accounts.

## 5. How the website works
- Login and registration use Supabase Auth.
- New profiles are created by a database trigger and default to the `member` role.
- Members can view the shared member roster and payment statuses.
- Members can submit one payment per month for the roster row linked to their account.
- Admins can add members and approve pending payments.
- Payment submission records a claim for payment; it does not automatically move money or verify a bank transfer.

## 6. Deploy
In the GitHub repository, open **Settings → Pages** and select **Deploy from a branch**, branch `main`, folder `/(root)`. Save and wait for deployment.

The website is expected at `https://kassekre-alt.github.io/kas/`. Add that exact URL to Supabase **Authentication → URL Configuration → Redirect URLs**.

## Security notes
- RLS is enabled on all three application tables.
- A member can only submit a payment for the member record linked to their own Auth user.
- Only admins can manage member records or verify/update payments.
- Authenticated users can read the roster and payment status, as required for the shared status table.
- Never disable RLS to make the website work. Check the SQL policies and browser console instead.

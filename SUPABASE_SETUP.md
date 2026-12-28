# KasKita — Supabase setup

This repository contains the KasKita frontend. The database schema is in `supabase/schema.sql`.

## 1. Create a Supabase project
1. Create a project at https://supabase.com/dashboard.
2. Choose a strong database password and save it privately.
3. Open **Project Settings → API** and copy the Project URL and the public anon/publishable key.

## 2. Create the database
1. Open **SQL Editor** in the Supabase dashboard.
2. Paste and run all of `supabase/schema.sql`.
3. The script creates profiles, members, payments, indexes, a signup trigger, and Row Level Security policies.

## 3. Configure the browser client
1. Open `supabase-config.js`.
2. Replace the placeholder URL and anon key with the values from your project.
3. Commit the updated file to GitHub.
4. The anon/publishable key is public by design; the database must remain protected by the RLS policies in schema.sql.

**Never** put a Supabase `service_role` key, database password, or other secret in frontend files or GitHub.

## 4. Create the first administrator
1. Register the first account using Supabase Auth (email/password).
2. In Supabase **Authentication → Users**, copy that user's UUID.
3. Run this SQL in SQL Editor, replacing the UUID:
   `update public.profiles set role = 'admin' where id = 'YOUR_AUTH_USER_UUID';`
4. Add a matching row to `public.members` if that admin should also appear in the member roster.

New signups default to the `member` role. Do not allow users to choose their own role at signup.

## 5. Attach member accounts
For each member account, create the Auth user, then link the account to its roster row by setting `members.user_id` to the Auth user's UUID. Do this from the trusted Supabase dashboard or an admin-only backend—not from an unrestricted browser form.

## 6. Deploy
Enable GitHub Pages for the `main` branch and root folder. Add your production Pages URL to Supabase **Authentication → URL Configuration → Redirect URLs**.

## Current integration status
The SQL schema and setup instructions are prepared. The existing `index.html` is still the local prototype until the Supabase project URL and public anon/publishable key are configured and the frontend authentication/data adapter is connected. No live login or cross-device synchronization is active yet.

## Access model
- Authenticated users can read the member roster and payment status.
- A member can submit a pending payment only for a member row linked to their own Auth user.
- Only an admin can manage roster records or verify payments.
- Profile roles are created as `member`; the first admin role is assigned manually by the project owner.

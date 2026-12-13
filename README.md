# MasonOffice

A single-file web office suite (Docs, Sheets, Slides) with a landing page, username/password accounts, plans, Venmo payment approval and free-access links. Backend: Supabase.

## Setup
1. In Supabase, open **SQL Editor**, paste `schema.sql` and run it.
2. In Supabase, go to **Authentication > Sign In / Providers > Email** and turn off **Confirm email**.
3. Enable **GitHub Pages**: repo **Settings > Pages > Deploy from branch > main / root**.
4. Open your Pages URL and sign up first. The first account becomes the admin.

## Plans
- Basic: $0 (Docs)
- Basic Plus: £1 (Docs + Sheets)
- Premium: €3 (Docs + Sheets + Slides)

Payments go to `@masoncorpUk` on Venmo. The admin confirms them on the dashboard.

## Notes
- `index.html` contains your Supabase URL and publishable key. That key is safe in a browser. Never commit a `service_role` key.
- Reset a forgotten password in Supabase: Authentication > Users.

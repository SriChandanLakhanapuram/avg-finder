# Class Marks

This page uses Google sign-in and a shared backend to enforce one submission per account. The backend stores the semester and each course section’s type and total. Students cannot read other students’ individual submissions; the database returns aggregate statistics only.

## Set up the secure database

1. Create a Supabase project at [supabase.com](https://supabase.com). Keep the database password private.
2. In the project dashboard, open **SQL Editor**, paste all of `supabase/schema.sql`, and run it. The table has row-level security enabled, and database functions require a Google OAuth session plus the required VIT student email format. A unique account ID enforces one submission.
3. In [Google Cloud Console](https://console.cloud.google.com/), create an OAuth client with application type **Web application**. Add this authorized redirect URI: `https://nhemdwccjyjvnxmhgzul.supabase.co/auth/v1/callback`. Copy its client ID and client secret.
4. In **Supabase → Authentication → Providers → Google**, enable Google and enter the client ID and secret. Never put the secret in this repository or in `config.js`.
5. In **Authentication → URL Configuration**, set the Site URL to your deployed website and add it to the redirect URL allowlist. For local preview, also allow `http://localhost:8000`.
6. Test Google sign-in with a VIT student account. After it works, disable the **Email** provider in Supabase so password sign-in cannot be used. Google’s `vitstudent.ac.in` domain hint only guides the account picker; the database separately checks the email pattern and OAuth session.
7. In **Project Settings → API**, copy the Project URL and public publishable/`anon` key into `config.js`. The public key is intended for browser use. Never use the `service_role` key in this project or share it.

For initial Google OAuth testing, an External app in Testing mode may require adding test accounts in Google Cloud Console. The site requests only basic identity information (email/profile); Google’s access and publishing rules depend on the OAuth consent configuration.

## Preview locally

Because the page uses ES modules, serve the folder over HTTP instead of opening `index.html` as a file. From this folder, run `python3 -m http.server 8000`, then open `http://localhost:8000`. Stop the server with Ctrl+C.

## Publish

Deploy these files to a static HTTPS host such as Netlify, Vercel, or Cloudflare Pages, then set the deployed HTTPS address as the Supabase Site URL and allowed redirect URL. Keep `config.js` limited to the project URL and public anon key. The database policies and functions, not the page’s checks, enforce access and the one-submission limit.

## Notes

- Each account can submit once. A correction requires an administrator to remove that account’s row from `public.submissions`; do not add a public edit path.
- For an Embedded Lab and Embedded Theory pair, each student's combined score is `(Lab total + 3 × Theory total) ÷ 4` (25% lab, 75% theory). The site calculates class average and sample standard deviation from those per-student combined scores and displays one subject row labeled “Embedded.” Paired ClassNbrs are shown together so sections stay distinct. Incomplete lab-only or theory-only entries are left out of the combined statistics.
- Re-run the updated `supabase/schema.sql` in the SQL Editor and redeploy the updated `index.html` for this calculation to take effect. Older submissions that were saved without course type cannot be paired automatically; an administrator would need to remove those rows and have those students submit again.
- A class with one contribution shows no standard deviation.
- If the copied PDF text omits the semester selector, the site records “Not included in pasted data”; ClassNbr still keeps section statistics separate.
- The PDF copy format can vary by browser. Preview the detected semester, ClassNbr, courses, and totals before sending. If it fails, adjust the parser using an example with all personal identifiers removed.
- Supabase stores authentication data and submitted marks. Sign-in uses Google and the database accepts only Google OAuth sessions whose email matches the required `name.name2025@vitstudent.ac.in` pattern. This checks the Google identity and email domain; it is not a VIT-operated SSO system.
- Supabase stores authentication data and submitted marks. Tell students who operates the project, how long marks are retained, and how they can request deletion before collecting real submissions.

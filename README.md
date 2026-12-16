# Class Marks

This page needs a shared backend to manage password accounts and enforce one submission per account. The backend stores the semester and each course section’s type and total. Students cannot read other students’ individual submissions; the database returns aggregate statistics only.

## Set up the secure database

1. Create a Supabase project at [supabase.com](https://supabase.com). This is the hosted database and password-auth service. Keep the database password private.
2. In the project dashboard, open **SQL Editor**, paste all of `supabase/schema.sql`, and run it. The table has row-level security enabled. A unique account ID enforces one submission, and database functions check the requested `name.name2025@vitstudent.ac.in` format.
3. In **Authentication → Providers → Email**, enable email and password sign-in. Turn **Confirm email** off. This lets users create and sign into password accounts without receiving mail. Supabase normally requires email confirmation by default for hosted projects; disabling it also means the address is not verified.
4. In **Project Settings → API**, copy the Project URL and public `anon` key into `config.js`. The `anon` key is intended for browser use. Never use the `service_role` key in this project or share it.
5. In **Authentication → URL Configuration**, set the Site URL to the website URL you will use. For local preview, use `http://localhost:8000`.

## Preview locally

Because the page uses ES modules, serve the folder over HTTP instead of opening `index.html` as a file. From this folder, run `python3 -m http.server 8000`, then open `http://localhost:8000`. Stop the server with Ctrl+C.

## Publish

Deploy these files to a static HTTPS host such as Netlify, Vercel, or Cloudflare Pages, then set the deployed HTTPS address as the Supabase Site URL and allowed redirect URL. Keep `config.js` limited to the project URL and public anon key. The database policies and functions, not the page’s checks, enforce access and the one-submission limit.

## Notes

- Each account can submit once. A correction requires an administrator to remove that account’s row from `public.submissions`; do not add a public edit path.
- For an Embedded Lab and Embedded Theory pair, each student's combined score is `(Lab total + 3 × Theory total) ÷ 4` (25% lab, 75% theory). The site calculates class average and sample standard deviation from those per-student combined scores. Paired ClassNbrs are shown together so sections stay distinct. If a student submits only one side, that side appears as its own group.
- Re-run the updated `supabase/schema.sql` in the SQL Editor and redeploy the updated `index.html` for this calculation to take effect. Older submissions that were saved without course type cannot be paired automatically; an administrator would need to remove those rows and have those students submit again.
- A class with one contribution shows no standard deviation.
- If the copied PDF text omits the semester selector, the site records “Not included in pasted data”; ClassNbr still keeps section statistics separate.
- The PDF copy format can vary by browser. Preview the detected semester, ClassNbr, courses, and totals before sending. If it fails, adjust the parser using an example with all personal identifiers removed.
- Supabase stores authentication data and submitted marks. Because email confirmation is off, anyone can register a made-up address matching the required pattern. The format check does not prove the person is a VIT student. Password reset also depends on email, so users who forget their password may not be able to recover the account if they cannot receive mail.
- Supabase stores authentication data and submitted marks. Tell students who operates the project, how long marks are retained, and how they can request deletion before collecting real submissions.

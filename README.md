# RexolveX

A public complaint tracker for Pakistan. People post a complaint they already filed with a company or a government office, with picture proof. Everyone can see how many days have passed, if there was a reply, and if the problem was really solved.

Mobile Computing course project, built with Flutter and Supabase.

## What it does

- Feed of public posts with likes, comments, search and filters
- Picture proof is required, and a warning is shown before every post
- Trends by company and city, issue map, report card
- Directory of companies and official complaint portals
- Escalation letter to the next authority (English and Urdu)
- Admin panel: ask companies, reminders, answers, reported posts, users, PDF and CSV export
- Light and dark mode

## Get the Android app

Open **Releases** and download `RexolveX.apk`.

## Run it yourself

1. Make a Supabase project and run the files in `supabase/` in the SQL editor, in number order.
2. Install Flutter 3.24.5 and run:

```bash
flutter create --platforms=android,ios,web --org pk.rexolvex --project-name rexolvex .
python3 tool/prepare_android.py
flutter run --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co --dart-define=SUPABASE_KEY=YOUR_PUBLISHABLE_KEY
```

Never use the `service_role` or secret key in the app.

## Folders

| Folder | What is in it |
|---|---|
| `lib/core` | Theme, icons, models, database calls, letters, shared widgets |
| `lib/screens` | All screens |
| `supabase` | Tables, security rules, functions and data |
| `tool` | Helpers for the Android build |

## Good to know

- Posts with a `RS-` code are samples with made-up pictures.
- RexolveX does not send complaints to a government system. The admin sends messages from their own email.
- Company names and logos belong to their owners. No company supports or runs RexolveX.

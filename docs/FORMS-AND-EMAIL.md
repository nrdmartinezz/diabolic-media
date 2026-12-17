# Forms and email

Contact forms POST to a Firebase Cloud Function on the same domain (`/api/submit/`).
Firebase Hosting rewrites that path to the `submit` function. Hosting cannot run the old PHP mailer.

## How it works

```
Browser form
  → reCAPTCHA v3 token attached, when a site key is set
  → POST /api/submit/ (JSON via fetch, or a normal form post without JS)
  → honeypot + optional reCAPTCHA verified
  → insert contact_submissions in Supabase (email_status pending), when configured
  → Resend SMTP sends the notification from noreply@diabolicsocial.com
  → optional autoreply to the submitter
  → row updated to sent or failed
  → redirect to /thank-you/
```

A saved lead still returns success when Resend rejects the message. The visitor reaches `/thank-you/`. Filter `email_status = failed` in the Supabase table editor to find those rows. The function returns an error only when the row was not saved and the email was not sent.

`noreply@diabolicsocial.com` is a From address only. It has no mailbox. Replies to a notification go to the person who submitted the form. The inbox for new enquiries stays `NOTIFY_TO`.

**Frontend** (`src/config/site.ts`):

- `formEndpoint: '/api/submit/'` — blank disables all forms
- `recaptchaSiteKey` — public reCAPTCHA v3 key

**Backend** (`functions/`):

| Path                               | Role                                      |
| ---------------------------------- | ----------------------------------------- |
| `src/index.ts`                     | HTTPS function `submit`                   |
| `templates/*.html`                 | Branded HTML emails                       |
| `.env` / `.env.diabolic-media`     | Non-secret mail and Supabase URL settings |
| Secret `RESEND_API_KEY`            | Resend API key, used as the SMTP password |
| Secret `SUPABASE_SERVICE_ROLE_KEY` | Service role key. Server-side only.       |
| Secret `RECAPTCHA_SECRET`          | Optional. Only checked when it is set     |

The service role key never goes to the browser. The table has row level security enabled and no policies, so the anon key cannot read or insert leads.

## Mail settings

Copy `functions/.env.example` to `functions/.env` for the emulator. Production reads `functions/.env.diabolic-media` on deploy. Do not commit `.env` or secrets.

| Key                   | Purpose                                                                |
| --------------------- | ---------------------------------------------------------------------- |
| `SMTP_HOST`           | `smtp.resend.com`                                                      |
| `SMTP_PORT`           | `465` for implicit TLS                                                 |
| `SMTP_USER`           | Literal username `resend`                                              |
| `NOTIFY_TO`           | Inbox for new enquiries. Comma-separate several.                       |
| `FROM_EMAIL`          | `noreply@diabolicsocial.com` after the domain is verified in Resend    |
| `FROM_NAME`           | From display name                                                      |
| `SUPABASE_URL`        | `https://<project-ref>.supabase.co`. Blank skips the database write.   |
| `SITE_URL`            | Used in the email templates                                            |
| `SITE_PHONE`          | Display phone in the email footer                                      |
| `SITE_PHONE_HREF`     | `tel:` href, digits only with country code                             |
| `TIMEZONE`            | Timestamp zone. Defaults to `America/New_York`                         |
| `SEND_AUTOREPLY`      | `true` sends the visitor a confirmation. A failed autoreply is logged. |
| `RECAPTCHA_MIN_SCORE` | Score threshold when reCAPTCHA is enabled. Default `0.5`               |

Store secrets in Secret Manager, not in `.env`:

```bash
npx -y firebase-tools@latest functions:secrets:set RESEND_API_KEY --project diabolic-media
npx -y firebase-tools@latest functions:secrets:set SUPABASE_SERVICE_ROLE_KEY --project diabolic-media
```

For local emulators, put the same values in `functions/.secret.local`:

```
RESEND_API_KEY=re_your_api_key
SUPABASE_SERVICE_ROLE_KEY=your-service-role-key
```

### Resend

1. Add the domain `diabolicsocial.com` in Resend.
2. Publish the SPF and DKIM records it shows at the domain host.
3. Create an API key and store it as `RESEND_API_KEY`.

Until those records verify, Resend rejects the From address. The lead is still stored with `email_status = failed`.

### Supabase

Apply [supabase/migrations/20261217010000_contact_submissions.sql](../supabase/migrations/20261217010000_contact_submissions.sql) in the SQL editor (or `supabase db query --linked -f` that file). Then set `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY`.

If either value is missing, the function keeps sending email and logs that the database write was skipped.

### reCAPTCHA

The function expects `RECAPTCHA_SECRET` because it is bound at deploy time. Set it to `off` until you have a key pair. To turn the check on, store the real secret and set `recaptchaSiteKey` in `src/config/site.ts`:

```bash
npx -y firebase-tools@latest functions:secrets:set RECAPTCHA_SECRET --project diabolic-media
```

## Deploy

Hosting serves `dist/`. The rewrite in `firebase.json` sends `/api/submit` and `/api/submit/` to the function in `us-central1`.

```bash
npm run build
npx -y firebase-tools@latest deploy --project diabolic-media --only functions,hosting
```

The function build runs before deploy (`tsc` in `functions/`). Deploy fails until `RESEND_API_KEY`, `SUPABASE_SERVICE_ROLE_KEY`, and `RECAPTCHA_SECRET` exist in Secret Manager. A blank Supabase URL is allowed; a missing secret is not.

## Local testing

```bash
cd functions && npm install && npm run build && cd ..
npx -y firebase-tools@latest emulators:start --only functions,hosting
```

The hosting emulator serves `dist/` and applies the rewrite, so the form posts to the same origin.

## Template placeholders

**Notification** (`notification-contact.html`):

| Placeholder           | Content                               |
| --------------------- | ------------------------------------- |
| `{{subject_line}}`    | Email subject                         |
| `{{name}}`            | Submitter name                        |
| `{{email}}`           | Submitter email (escaped)             |
| `{{email_raw}}`       | Submitter email (for `mailto:` links) |
| `{{phone}}`           | Phone or em dash                      |
| `{{services}}`        | Platform focus, or em dash            |
| `{{hear_about_us}}`   | Referral source or em dash            |
| `{{message}}`         | Message body. Company is prepended.   |
| `{{form_source}}`     | Human-readable form label             |
| `{{submitted_at}}`    | Timestamp                             |
| `{{sender_ip}}`       | Submitter IP address                  |
| `{{site_name}}`       | From name                             |
| `{{site_url}}`        | Site URL                              |
| `{{site_phone}}`      | Phone display string                  |
| `{{site_phone_href}}` | Phone tel: href                       |

**Autoreply** (`autoreply.html`): `{{name}}`, `{{site_name}}`, `{{site_phone}}`, `{{site_phone_href}}`.

Use inline CSS. Email clients strip `<style>` blocks inconsistently.

## Security

- The Resend API key, Supabase service role key, and reCAPTCHA secret stay in Secret Manager.
- Honeypot field `_gotcha`. A filled honeypot gets a fake success response and is not stored.
- reCAPTCHA v3 is verified only when `RECAPTCHA_SECRET` is set and is not `off`.
- Five submissions per IP per minute, per function instance.
- Template filenames are fixed in code. Nothing from the request chooses a path.
- `contact_submissions` has RLS enabled and no policies.

## Troubleshooting

| Symptom                           | Likely cause                                                                     |
| --------------------------------- | -------------------------------------------------------------------------------- |
| "Form is temporarily unavailable" | Mail settings or `RESEND_API_KEY` is blank, and the Supabase insert did not save |
| "Verification failed"             | reCAPTCHA secret mismatch, or the domain is not allowed                          |
| Thank-you page, no email          | Resend rejected the send, or the domain is not verified. Check `email_status`    |
| Lands in spam                     | SPF/DKIM for `diabolicsocial.com` are missing or still propagating               |
| 404 on submit                     | Hosting rewrite missing, or the function was not deployed                        |

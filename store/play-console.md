# Play Console answers

What to enter in each form for ClearSMS 1.0.0. Check them against the form: Google
changes the wording now and then.

## Permissions declaration (SMS)

- **Core functionality:** Default SMS handler
- **Other uses:** none
- **Why the app needs it:**

  > ClearSMS is a default SMS app. It receives, shows, sends, sorts and deletes the
  > user's text messages, which is its only purpose. It asks to become the default SMS
  > app before requesting any SMS permission, and stops reading and sending SMS as soon
  > as another app becomes the default. All processing happens on the device; the app
  > has no internet permission.

- **Video (optional on the form, checked 2026-12-22):** a link reviewers can open without signing in, for example an unlisted
  YouTube video.

### What to record (about one minute)

Use a test phone, or one with no private messages in view. Keep **Block screenshots**
and **App lock** off.

1. Open a fresh install: the welcome screen, with no permission prompt.
2. Tap **Set as default SMS app** and accept Android's prompt.
3. Show the inbox and swipe through the tabs.
4. Receive a text from another phone and open it from the notification.
5. Reply, and show "Sent" under the message.
6. Open **Settings > Default SMS app**, switch to another app, return to ClearSMS and
   show that it is back on the welcome screen.

## Data safety

- **Does your app collect or share any of the required user data types?** No
- Reason: Google counts data as collected when it is sent off the device by the app.
  ClearSMS has no internet permission. Texts the user sends go to the person they
  chose, through the mobile operator.
- The privacy policy link is still required.

## App content

| Form | Answer |
| --- | --- |
| Ads | No ads |
| App access | All functionality is available without special access (no login) |
| Target audience | 18 and over (simplest; 13+ also possible) |
| News app | No |
| Government app | No |
| Financial features | None: the app shows bank messages but offers no financial service |
| Health | None |
| Advertising ID | Not used |

## Content rating

- **Category:** Communication (all other app types, if that is not offered)
- **Violence, sexual content, bad language, drugs, gambling:** No
- **Can users communicate or exchange content with others?** Yes, by SMS
- **Shares the user's location with others:** No
- **Digital purchases:** No

## Other permissions reviewers may ask about

| Permission | Use |
| --- | --- |
| `READ_CONTACTS` | Names and pictures in chats, and choosing who to write to |
| `READ_PHONE_STATE` | Lists the SIMs so the user can choose one |
| `POST_NOTIFICATIONS` | New message alerts |
| `USE_BIOMETRIC` | Optional app lock |

## Testing before production

Personal developer accounts created after 13 November 2023 must first run a closed test
with at least 12 testers who stay opted in for 14 days. Organisation accounts are exempt.
See <https://support.google.com/googleplay/android-developer/answer/14151465>.

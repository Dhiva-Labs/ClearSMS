# Google Play listing

Paste these into Play Console under **Grow users > Store presence > Main store listing**.
Limits: name 30, short description 80, full description 4000 characters.

## App name

ClearSMS: Sorted SMS inbox

## Short description

Private SMS app that sorts your texts on your phone. No ads, no internet access.

## Full description

ClearSMS is a default SMS app that receives, sends and sorts your text messages. Everything happens on your phone: the app has no internet access, no ads and no accounts.

A sorted inbox
• Personal: people and saved contacts
• Transactions: money in and out of banks, cards and wallets
• Orders: orders, bookings, deliveries and service notices
• OTP: verification codes
• Promotions: offers and marketing, delivered silently
• Focused: only the types you pick, shown first

Everyday messaging
• Copy a verification code straight from the notification
• Reply from the notification
• On dual-SIM phones, see and choose the SIM for each text
• See whether a text was sent, and try again if it failed
• Swipe between tabs, and select several chats or messages at once
• Call, save a contact, copy, forward or share from any chat
• Light and dark themes

Optional security, off until you turn it on
• App lock with your fingerprint, face or screen lock
• Block screenshots
• Warnings about risky links and fake bank messages, worked out on your phone
• Delete old verification codes and promotions automatically

Why it asks for access
• SMS: ClearSMS must be your default SMS app to receive, show and send messages. If you switch to another app, it stops using SMS access.
• Contacts: to show names and pictures and help you choose who to write to.
• Phone: to list your SIMs so you can choose one.

Good to know
ClearSMS handles text messages. It does not send or receive picture messages (MMS) or RCS chats. You can change your default SMS app at any time, and your messages stay on your phone.

## Release notes

First release: a private SMS app with a sorted inbox, quick code copying, SIM choice and optional app lock.

## Details

- **App or game:** app. **Price:** free.
- **Category:** Communication
- **Website:** https://github.com/Dhiva-Labs/ClearSMS (switch to
  https://learn.dhivalabs.com/apps/clearsms/ once those guides match this version)
- **Email:** your public support address (Play shows it on the listing)
- **Privacy policy:** https://github.com/Dhiva-Labs/ClearSMS/blob/main/docs/privacy-policy.md

## Graphics

| File | Use | Alt text |
| --- | --- | --- |
| `icon-512.png` | App icon | |
| `feature-graphic.png` | Feature graphic | ClearSMS logo: a speech bubble with a check mark |
| `screenshots/1-inbox.png` | Phone | Inbox with personal messages, a bank alert, a delivery and a code |
| `screenshots/2-transactions.png` | Phone | Transactions tab listing bank and wallet messages |
| `screenshots/3-codes.png` | Phone | Message with a verification code and a Copy button |
| `screenshots/4-sim.png` | Phone | Chat showing which SIM sends the text |
| `screenshots/5-scam.png` | Phone | Fake bank message marked as a possible scam |
| `screenshots/6-security.png` | Phone | Settings for app lock, screenshots and scam warnings |
| `screenshots/7-dark.png` | Phone | Inbox in the dark theme |

The screenshots show the app's real screens with made-up messages. Make them again
after changing the design:

```sh
tool/store_graphics.sh
```

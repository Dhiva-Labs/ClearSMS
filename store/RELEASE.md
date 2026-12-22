# Releasing ClearSMS on Google Play

## 1. Create the upload key (once)

```sh
keytool -genkey -v -keystore ~/clearsms-upload.jks -keyalg RSA -keysize 2048 \
  -validity 10000 -alias upload
```

Back up the `.jks` file and its password. Then create `android/key.properties`
(git ignores it):

```properties
storeFile=/absolute/path/to/clearsms-upload.jks
storePassword=...
keyAlias=upload
keyPassword=...
```

## 2. Build

Raise the number after `+` in `pubspec.yaml` for every upload, then:

```sh
flutter analyze && flutter test
flutter build appbundle --release
(cd android && ./gradlew :app:testDebugUnitTest)
```

If `gradlew` says `JAVA_HOME is not set`, point it at the Java that comes with Android
Studio (`flutter doctor -v` shows where it is).

Upload `build/app/outputs/bundle/release/app-release.aab`. If `key.properties` is
missing, the build is signed with the debug key and Google Play rejects it.

## 3. Test on a real phone

- [ ] Fresh install: the default-app prompt appears before any permission prompt
- [ ] Decline it: the app stays on the welcome screen and reads nothing
- [ ] Receive an SMS with the app open, in the background, and closed
- [ ] Receive an OTP: the notification shows the code, and Copy works
- [ ] Reply from a notification, and from the app
- [ ] Send in airplane mode: "Not sent" appears, and retry works afterwards
- [ ] Send a message longer than 160 characters
- [ ] Dual SIM: reply to a message received on the second SIM
- [ ] Tap "Message" on a contact in the phone's Contacts app
- [ ] Switch back to another SMS app: ClearSMS returns to the welcome screen
- [ ] Scroll to the start of a very long conversation

## 4. Play Console

- **Privacy policy:** needs a public web page. Publish `docs/privacy-policy.md`.
- **Permissions declaration (SMS):** choose **Default SMS handler**. A short screen
  recording should show the welcome screen, the default-app prompt, and a message
  being received and sent.
- **Data safety:** no data collected and no data shared. The release build has no
  internet permission.
- **Ads:** none. **App access:** no login needed.
- **Graphics:** `store/icon-512.png`, `store/feature-graphic.png`, and at least two
  phone screenshots. Use made-up messages, not real ones.

### Listing text

**Name:** ClearSMS: Sorted SMS inbox

**Short description:** Default SMS app that sorts your texts on your phone. No ads.

**Full description:**

ClearSMS is a default SMS app that keeps your inbox in order.

- Personal messages, transactions, orders, verification codes and promotions each get a tab
- Copy a verification code straight from the notification
- Promotions arrive silently
- Reply from the notification
- See when a message fails to send, and try again
- Optionally delete old promotions automatically
- Light and dark themes

Sorting happens on your phone. ClearSMS has no internet access, no ads and no
accounts.

ClearSMS needs to be your default SMS app to receive, show and send messages. It
supports text messages only: picture messages (MMS) and RCS chats are not supported.

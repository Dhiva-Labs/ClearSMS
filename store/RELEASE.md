# Releasing ClearSMS on Google Play

## 1. Create the upload key (once)

```sh
tool/create_upload_key.sh
```

It asks for a new password, then creates `~/clearsms-upload.jks` and
`android/key.properties` (git ignores both). Back up the `.jks` file and its password
outside this computer.

## 2. Build

Raise the number after `+` in `pubspec.yaml` for every upload (the first is `1.0.0+3`;
lower numbers were used by test builds), then:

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
- [ ] Send a text from each SIM; the SIM under the message is right
- [ ] App lock: leave and return, cancel the check, then unlock
- [ ] Block screenshots: taking one fails
- [ ] Delete old verification codes, with codes you don't need

## 4. Play Console

1. Create the app and fill in the listing from [listing.md](listing.md).
2. Answer the forms from [play-console.md](play-console.md).
3. Record the SMS video described there.
4. Upload the bundle to **internal testing** first and install it from Play.
5. Start the closed test if your account needs one, then apply for production.

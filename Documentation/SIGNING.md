# Installing on an iPhone

iPhones only run apps signed by Apple's rules. An unsigned build cannot be installed.

| Way | Needs | Good for |
|---|---|---|
| Sign the CI build yourself | Your own signing tool and certificate or Apple ID | No signing secrets on GitHub |
| Personal Team | Mac, free Apple ID | Trying it on your own phone |
| Ad Hoc IPA | Paid Apple Developer Program | Friends' registered phones, no Mac needed to build |
| TestFlight | Paid Apple Developer Program | Friends' phones without registering each one |

## Sign the CI build yourself

Every successful **iOS CI** run on GitHub produces an unsigned IPA.

1. Open the run under Actions and download the `StrikeAR-unsigned.ipa` artifact. It is kept for 7 days.
2. The download is the IPA itself; there is nothing to unzip. On an iPhone, save it under **On My iPhone**
   if iCloud storage is full.
3. Sign it with your own certificate and profile, or your Apple ID, using your signing tool. The app
   needs no special entitlements, and the bundle ID may be changed.
4. Install the signed file.

The unsigned file cannot be installed as it is. Keep signing keys on your own computer.

## Personal Team (free)

1. On the Mac, run `Scripts/generate-project.sh` and open the project.
2. Xcode > Settings > Accounts: add your Apple ID.
3. Target StrikeAR > Signing & Capabilities: choose your Personal Team. If the bundle ID is taken,
   change `STRIKE_BUNDLE_ID` in `project.yml` to something of your own and generate again.
4. Connect the iPhone, enable Developer Mode in Settings > Privacy & Security, choose it in Xcode and
   press Run.
5. On the iPhone, trust the developer in Settings > General > VPN & Device Management.

The app stops opening after 7 days and has to be installed again. A Personal Team can register up to 3
devices ([Apple](https://developer.apple.com/help/account/basics/about-your-developer-account/)).

## Ad Hoc IPA built by GitHub

### 1. Prepare at developer.apple.com

1. **Identifiers:** register the App ID `com.ks.strikear`, or your own.
2. **Devices:** register the UDID of every iPhone. To find it, connect the phone to a computer: Finder on
   a Mac or the Apple Devices app on Windows shows it when you click the text under the phone's name.
3. **Certificates:** create an Apple Distribution certificate. Without a Mac:

   ```sh
   openssl req -new -newkey rsa:2048 -nodes -keyout strike.key -out strike.csr -subj "/CN=STRIKE AR"
   # Upload strike.csr, download distribution.cer, then:
   openssl x509 -inform DER -in distribution.cer -out strike.pem
   openssl pkcs12 -export -legacy -inkey strike.key -in strike.pem -out strike.p12
   ```

   Choose a password when asked. `-legacy` keeps the file readable by macOS; leave it out if your
   OpenSSL does not know it. Do this outside the repository folder.
4. **Profiles:** create an Ad Hoc profile with that App ID, certificate and those devices.

### 2. Store the secrets in GitHub

Settings > Environments > New environment > `ios-signing`. Limit deployment branches to `main`, then add:

| Secret | Value |
|---|---|
| `APPLE_TEAM_ID` | 10 characters, from Membership details |
| `IOS_DISTRIBUTION_CERTIFICATE_BASE64` | `base64` of `strike.p12`, on one line |
| `IOS_DISTRIBUTION_CERTIFICATE_PASSWORD` | The password you chose |
| `IOS_PROVISIONING_PROFILE_BASE64` | `base64` of the `.mobileprovision` file, on one line |
| `KEYCHAIN_PASSWORD` | Any long random text |

On Linux use `base64 -w0 file`, on a Mac `base64 -i file`. Paste values only into GitHub, never into a
chat, a file in the repository or the Claude cloud environment.

**On GitHub Free**, environment secrets are not available for private repositories. Add the same names
under Settings > Secrets and variables > Actions instead; the workflow finds them there too. Anyone who
can push to the repository could then use them, so give nobody else write access. Required reviewers
on private repositories need GitHub Enterprise
([GitHub](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments)).

### 3. Build and install

1. The workflow must be on the default branch: merge it to `main` first.
2. Actions > Signed IPA > Run workflow.
3. Download the `StrikeAR-ipa` artifact. It is kept for 7 days and lists the registered device IDs, so
   do not post it publicly.
4. Install `StrikeAR.ipa` with the Apple Devices app on Windows, Finder or Apple Configurator on a Mac.

The script checks team, bundle ID, expiry, certificate, signature and embedded profile, and stops with
the reason if one is wrong. To add a phone, register it, regenerate the profile, replace the profile
secret and run the workflow again.

## TestFlight

Use an App Store profile instead of an Ad Hoc one; the script notices and exports for App Store
Connect. Create the app in App Store Connect, upload the IPA with Apple's Transporter app (Mac), and
invite testers. The workflow does not upload by itself.

## Signing on your own Mac

Set the five variables above in the shell and run `Scripts/export-ipa.sh`. It uses a temporary keychain
and removes it, together with any profile it installed, when it ends.

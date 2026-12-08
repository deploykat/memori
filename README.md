<p align="center">
  <img src="Memori/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="128" alt="Memori icon">
</p>

<h1 align="center">Memori</h1>

<p align="center">Go down memory lane and clean your camera roll, one swipe at a time.</p>

Memori is an iPhone app for reviewing your photos and videos one at a time:

- **Swipe right** to keep
- **Swipe left** to move to Memori's Trash (nothing is deleted until you review it)
- **Swipe down** to add to an album
- **Swipe up** to share

It also finds duplicates, similar shots, bursts, blurry photos, screenshots and large videos, and can trim, split or
compress videos right from the card.

The source is public so you can check for yourself what the app does with your photos.

## Privacy

**Your photos never leave your iPhone.** Every scan (duplicates, similar shots, blur, people, content tags) runs
on-device with Apple's Vision framework. There are no servers, no accounts, no analytics, no ads, no tracking and no
third-party SDKs: the project has no package dependencies besides its own `MemoriKit`.

You don't have to take our word for it. Here is everything in the code that touches the network, and you can check it
with a search:

| What | When | What is sent | Where in the code |
|---|---|---|---|
| iCloud Photos | Only when a photo you open, edit or share is stored only in iCloud | Apple's Photos framework downloads your own original | `Memori/Photos/` |
| iCloud Drive backup | Only if you turn on **iCloud Backup** in Settings | A small JSON file with your progress (which photos you kept or deleted), saved to a folder you choose in your own iCloud Drive. No photos | `Memori/Data/BackupService.swift` |
| Supporter Pack purchase | At launch (to check whether you own the pack and load its price) and when you tap Buy / Restore | Handled by Apple's StoreKit. Memori sends nothing of its own | `Memori/Data/SupporterStore.swift` |
| Supporters galaxy: viewing | When you open the galaxy screen | Nothing about you. It downloads the list of supporter stars from the app's public CloudKit database | `Memori/Data/GalaxyService.swift` |
| Supporters galaxy: adding your star | Only after you buy the Supporter Pack **and** choose to add a star | The star name you type, plus Apple's signed proof of the purchase (product, transaction id, purchase date, store country; no Apple ID or email), so other supporters can see your star | `Memori/Data/GalaxyService.swift` |
| App Store review prompt | After a big clean-up, at most once per version | Apple's standard `requestReview` prompt | `Memori/Features/Review/DeckResultView.swift` |

To verify, search the source for `URLSession`, `CloudKit`, `CKContainer` or `http`. You'll find no network code
other than the rows above. The full policy is in [docs/app-store/privacy-policy.md](docs/app-store/privacy-policy.md).

## Build it yourself

Requirements: Xcode 26 or later, iOS 18 or later, [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```sh
git clone https://github.com/deploykat/memori.git
cd memori
xcodegen -q              # generates Memori.xcodeproj from project.yml
open Memori.xcodeproj
```

The simulator works out of the box. To run on your own iPhone, edit `project.yml` first:

1. Set `DEVELOPMENT_TEAM` to your own team id and change the bundle ids (`com.deploykat.memori…`) to your own.
2. Turn off the Supporters galaxy, because the CloudKit container belongs to the original developer: remove
   `CLOUDKIT` from `SWIFT_ACTIVE_COMPILATION_CONDITIONS` **and** delete the `entitlements:` block. Change both together
   or the app crashes at launch. The galaxy then keeps your star on your phone only.
3. Run `xcodegen -q` again.

### Tests

```sh
cd MemoriKit && swift test                 # pure logic (Swift Testing), fast
sh scripts/seed-simulator.sh               # once: puts sample photos in the simulator
sh scripts/test.sh                         # everything, including UI tests (slow)
```

## Project layout

```
Memori/            the app (SwiftUI, Swift 6)
  App/             entry point and tabs
  Features/        one folder per screen (Swipe, Lab = Magic tab, Review, Stats = Settings, Supporters, …)
  Photos/          all PhotoKit and Vision code
  Data/            SwiftData models, settings, backup, purchases, galaxy
MemoriKit/         pure logic as a Swift package, with unit tests
MemoriUITests/     UI tests
scripts/           build, test, seed and release helpers
docs/              CloudKit setup, privacy policy, App Store text
```

## AI disclaimer

Memori is built with heavy help from AI:

- **Code:** almost all of it was written with [Claude Code](https://claude.com/claude-code) (Anthropic's Claude
  models), directed, tested on a real iPhone and reviewed by the developer. Nearly every commit in the private
  development history has a `Co-Authored-By: Claude` trailer.
- **Docs:** this README and the other docs were also written with Claude.
- **Images:** the sample photos in the onboarding (`Memori/Assets.xcassets/sample-*`) were generated with Stable
  Diffusion XL. The app icons are drawn in code by the scripts in `scripts/make-icon*.swift`.

AI-written code can have mistakes like any other code. If you find a bug, especially one that touches privacy or your
photos, please [open an issue](https://github.com/deploykat/memori/issues).

## License

The code is licensed under the [GNU General Public License v3.0](LICENSE). You can read, build, change and share it;
if you distribute a modified version, it must stay open under the same license.

The name **Memori** and the app icon artwork are not covered by the license. Please don't publish a copy of the app
under the Memori name or with its icons.

## Contributing

Issues and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md).

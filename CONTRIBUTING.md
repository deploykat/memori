# Contributing

Thanks for helping out. Bug reports, privacy questions and pull requests are all welcome.

## Before you open a pull request

1. Build with the steps in the [README](README.md#build-it-yourself).
2. Run the unit tests: `cd MemoriKit && swift test`.
3. If you changed a screen, run its UI test class, for example:
   `xcodebuild test -project Memori.xcodeproj -scheme Memori -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -only-testing:MemoriUITests/SettingsTests`
   (seed the simulator once with `sh scripts/seed-simulator.sh`).
4. After adding or removing files, run `xcodegen -q`. `Memori.xcodeproj` is generated and not committed.

## Ground rules

- **Privacy first.** No analytics, ads, tracking or third-party SDKs, and no new network calls without a very good
  reason. Any change that sends data off the device must update the Privacy table in the README and
  `docs/app-store/privacy-policy.md` in the same pull request.
- **Nothing is deleted without review.** Swipes only move items to Memori's Trash; the user confirms before anything
  is removed from the photo library.
- **Don't break old backups.** Older `Nuke-backup.json` files must still restore.
- Put pure logic in `MemoriKit` with Swift Testing tests; keep PhotoKit code in `Memori/Photos/`.
- Keep accessibility identifiers (`deck.*`, `tally.*`, `settings.*`, `mode.*`, `onboarding.*`): the UI tests use them.

## Using AI

AI tools are welcome; most of this codebase was written with Claude Code. You are still responsible for what you
submit: read it, run it, and test it before opening the pull request.

## License

By contributing you agree that your contribution is licensed under the [GPL-3.0](LICENSE).

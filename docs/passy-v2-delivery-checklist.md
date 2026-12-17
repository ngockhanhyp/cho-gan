# Passy V2 delivery checklist

This is an incremental redesign on `copilot/passy-ui-redesign-v2`, not a release. Do not merge until the owner approves.

## Delivered in the isolated preview
- [x] Orange Passy visual direction and Material 3 theme.
- [x] Responsive navigation for narrow and wide screens.
- [x] Home hero, search, category filtering and sample listing cards.
- [x] Posting privacy toggle defaults to approximate location in the sample-only preview.
- [x] Widget tests for filtering and no-write posting interaction (execution pending CI).

## Still required before full UI/UX delivery
- [ ] Replace placeholders with actual, tested map, chat, account and listing-detail screens.
- [ ] Implement image-led product cards, real empty/loading/error states and accessible focus/semantics.
- [ ] Integrate design components into real `cloud_app.dart` feature screens without losing behavior.
- [ ] Implement server-side search/pagination separately after backend and Claude changes stabilize.
- [ ] Verify Vietnamese text search, filters, keyboard and 320/375/768/1280px layouts.
- [ ] Run Flutter analyze/test, web build, Android build and visual/manual QA.
- [ ] Reconcile Claude security work and rebase carefully after it lands; never override privacy logic.
- [ ] Stage on isolated test backend and get owner approval before production release.

## Run locally
```sh
flutter pub get
flutter run -d chrome -t lib/passy_v2_preview.dart
flutter test test/passy_v2_preview_test.dart
```

Sample listings are fictional. The preview does not contact Supabase or persist anything.

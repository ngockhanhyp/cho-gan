# Android location permission (for the Google Play listing)

Passy's Android app declares both `ACCESS_COARSE_LOCATION` and
`ACCESS_FINE_LOCATION` (since 20/12/2026, on staging first). Android 12 and
later then lets each person choose **precise** or **approximate** location,
as Chrome does on passy.id.vn. Passy works with either choice.

## Why Passy asks for location

Location is used only while the app is open and only after the person taps a
location button. It is never collected in the background.

| Where | What it does | Accuracy used |
| --- | --- | --- |
| Đăng tin / địa chỉ giao dịch, "Vị trí hiện tại" on the map picker | Puts the seller's pickup pin on the map, which the seller can then drag | Precise if allowed, otherwise approximate |
| Bản đồ, "Vị trí của tôi" | Centres the market map on the person | Precise if allowed, otherwise approximate |
| Chọn khu vực, "Dùng vị trí hiện tại" | Suggests the ward or district to browse | Approximate (balanced) |
| First visit on a wide screen | Shows listings near the visitor | Approximate (balanced) |

## Privacy

- Buyers see an approximate pickup area by default. A seller's exact pin is
  shown only if the seller turns on exact pickup in account privacy.
- Public listing coordinates are rounded (about 1 km) before they are stored
  in the public listing row.
- No location is sent to analytics or error tracking; Sentry events carry no
  user, request or location data.

## Play Console answers (suggested)

- **Data safety, Location:** "Approximate location" and "Precise location"
  collected, not shared, optional, for **App functionality** (placing a pickup
  point and finding nearby listings). Data is processed when the person taps a
  location button; the pickup pin a seller saves is stored with the listing.
- **Permission declaration:** foreground location only. No
  `ACCESS_BACKGROUND_LOCATION` is declared, so no background-location form is
  needed.

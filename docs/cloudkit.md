# CloudKit: Supporters galaxy

Container `iCloud.com.deploykat.memori`, **public database**. Code: `Memori/Data/GalaxyService.swift`.
Dashboard: https://icloud.developer.apple.com → CloudKit Database → `iCloud.com.deploykat.memori`.

## Schema

Debug builds from Xcode write to the **Development** environment, and the record types get created there on the first
save. TestFlight and App Store builds read **Production**, which has no schema until it is deployed.

| Record type | Field | Type | Index |
|---|---|---|---|
| `Supporter` | `name` | String | |
| | `hidden` | Int64 (0 or 1) | Queryable |
| | `proof` | String (App Store signed transaction, JWS) | |
| | `creationDate` (system) | | Sortable |
| | `recordName` (system) | | Queryable |
| `Report` | `supporter` | Reference → Supporter | |
| `HiddenSupporter` | (no fields; the record name is the hidden `Supporter`'s record name) | | |
| | `recordName` (system) | | Queryable |

The app queries every `Supporter` sorted by `creationDate` (hidden ones too, so copies of their proof stay hidden),
so the `creationDate` Sortable and `recordName` Queryable indexes are required. Without them the query fails and the
galaxy falls back to your own star only. `hidden` is legacy: the app still writes 0 but no longer reads it.

`HiddenSupporter` is read separately. If it can't be read (type missing, offline), the phone uses the last list it read.

## Security roles (spam guard, level 1)

Schema → Security Roles. For **both** `Supporter` and `Report`:

| Role | Create | Read | Write |
|---|---|---|---|
| World | – | ✓ | – |
| Authenticated | ✓ | ✓ | – |
| Creator | ✓ | ✓ | – (untick Write) |

Result:
- Anyone can read.
- Only people signed in to iCloud can add records.
- Nobody can change a record after saving it, not even the person who made it. The app never edits a star.
- The app also ignores the proof on any record modified after it was created. That covers anyone who left Creator
  Write on and then pasted another supporter's proof into an older record.

`HiddenSupporter` (developer only):

| Role | Create | Read | Write |
|---|---|---|---|
| World | – | ✓ | – |
| Authenticated | – | ✓ | – |
| Creator | – | ✓ | – |

The dashboard writes as the developer and isn't bound by these roles, so only you can hide a star.

## Purchase proof (spam guard, level 2)

Every star carries `proof`, the StoreKit 2 `jwsRepresentation` of the Supporter Pack purchase. Before drawing a star,
each phone runs `PurchaseProof` in MemoriKit and checks:

1. The signature chain leads to the pinned Apple Root CA - G3.
2. The leaf and intermediate certificates carry Apple's marker OIDs.
3. The ES256 signature is valid.
4. Bundle id `com.deploykat.memori`, product `com.deploykat.memori.supporter`, and the purchase is not refunded.
5. Environment is `Production`. TestFlight and dev builds also accept `Sandbox`.

Stars without a valid proof are not drawn, except your own on your phone.

Refunds: the proof is a snapshot from when the star was made, so a refund later doesn't remove the star. It is one
star per refunded purchase. Hide it through Reports if it matters.

Duplicates: one star per purchase (`originalTransactionId`). The earliest record wins, so copying someone else's proof
onto a new record does nothing.

The proof is public. It contains the transaction ids, the purchase date, the storefront country and the price. It
contains no name, Apple ID or email. Mention this in the privacy label: "Purchases", not linked to identity.

## Going to production (checklist)

1. In Development, save one star from a debug build so the record types exist, or create them by hand from the table
   above.
2. Create `HiddenSupporter` by hand (Schema → Record Types → +, no fields). Add the indexes: `Supporter`
   `creationDate` Sortable + `recordName` Queryable, `HiddenSupporter` `recordName` Queryable.
3. Set the security roles above.
4. Schema → **Deploy Schema Changes…** → to Production.
5. Check in Production: Schema shows `Supporter`, `Report` and `HiddenSupporter` with the same indexes and roles.

## Moderation

- **Reports:** Records → Production → Public → type `Report`. Each one points at a `Supporter` record.
- **Hide a star for everyone:** Records → Production → Public → **create** a `HiddenSupporter` record and set its
  record name to the `Supporter`'s record name (copy it from the `Report` or the `Supporter`). Don't edit the
  `Supporter` itself. The star disappears on the next load (its owner still sees it) and gives up its join number.
  Its purchase stays taken, so a copy of its proof on another record doesn't show either.
- **Un-hide:** delete the `HiddenSupporter` record.
- Old hides (`hidden` = 1 on the `Supporter`) still hide the star (the edit makes it not count), but copies of its
  proof can show. Add a `HiddenSupporter` for each one: its purchase is then taken again and copies stay hidden.
- Only ban a record that really owns its proof. Banning a record someone pasted a stolen proof into also hides the
  real owner's star (check the proof's purchase date is before the record's creation date).
- Deleting works too, but hiding keeps a record of what happened.

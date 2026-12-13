# tabkeeper — group IOU ledger on Gno.land

A minimal Gno realm for splitting group bills: one person pays, friends
record their shares, mark them paid, and the payer confirms. When every
share is confirmed, the bill is settled. It is a ledger only — it never
custodies or transfers tokens, and amounts are display strings.

Built for the Gnome Tavern Hackathon (Gno.land × DoraHacks), targeting
the Onyx testnet (`onyx-1`).

## How it works

1. `CreateBill(title, total)` — caller becomes the payer.
2. `AddShare(billID, member, amount)` — payer only, before settlement,
   no duplicate members.
3. `MarkPaid(billID)` — a member marks their own share paid.
4. `ConfirmShare(billID, member)` — payer only, only after that member
   marked paid.
5. `IsSettled(billID)` — true once every share is confirmed.
6. `Render("")` lists bills; `Render("<id>")` shows who still owes.

Every invalid transition panics with a clear message: empty title/total,
duplicate member, non-payer add/confirm, confirm-before-marked-paid,
double mark/confirm, and changes after settlement.

## Design choices & limitations

- **No escrow, no transfers.** Amounts are strings ("30", "12.50 USD");
  settlement happens off-chain however the group likes. This keeps the
  realm a pure state machine with a small attack surface.
- **Trust model:** the payer is the source of truth for confirmation.
  Members cannot be marked paid by anyone else, and the payer cannot
  confirm a share the member has not marked paid.
- Bills and shares are stored in realm state; there is no pagination yet,
  so `Render` lists everything (fine at hackathon scale).
- `CreatedAt` records the block timestamp (Unix seconds) via `time.Now().Unix()`.

## Test

```sh
gno test -v .
gno lint .
```

Tests cover the settle happy path, duplicate-member rejection,
confirm-by-non-payer rejection, confirm-before-marked-paid rejection,
add-share-after-settlement rejection, and basic guards.

## Deploy (Onyx testnet)

Realm path: `gno.land/r/g1mnygnfs7uhvx7st6d07denug5plcqlpjqjxex0/tabkeeper`

Option A — Gno Playground + Adena (no terminal):
1. Install the Adena wallet extension, create/import the account, switch
   to the Onyx testnet, and fund it from https://faucet.gno.land.
2. Open https://play.gno.land, paste `tabkeeper.gno`, set the package
   path above, connect Adena on Onyx, and deploy. Approve in Adena.
3. Verify at https://onyx.testnets.gno.land/r/g1mnygnfs7uhvx7st6d07denug5plcqlpjqjxex0/tabkeeper

Option B — gnokey:
```sh
gnokey maketx addpkg \
  -pkgpath gno.land/r/g1mnygnfs7uhvx7st6d07denug5plcqlpjqjxex0/tabkeeper \
  -pkgdir . \
  -gas-fee 1000000ugnot -gas-wanted 200000000 \
  -chainid onyx-1 -remote https://rpc.onyx.testnets.gno.land:443 \
  -broadcast <your-key-name>
```

## Demo script

1. CreateBill("Dinner", "90") → bill 1.
2. AddShare for two friends, "30" each.
3. Each friend calls MarkPaid.
4. Payer confirms both → Render shows the bill settled.

## AI collaboration disclosure

This code was generated with Gemini from the submitter's specification,
then reviewed and tested against the Gno v1.8.x toolchain
(`gno test` 6/6 passing, `gno lint` clean) before submission.

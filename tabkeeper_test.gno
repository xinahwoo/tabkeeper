package tabkeeper

import (
	"chain"
	"strings"
	"testing"
)

// resetState clears package globals between tests because realm globals persist
// across all test functions within a single gno test run.
func resetState() {
	bills = nil
	shares = map[int][]*Share{}
}

// testAddr derives deterministic, valid Bech32 addresses using only the Gno
// stdlib ("chain"), avoiding external testutils imports.
func testAddr(label string) address {
	addr := chain.PackageAddress("gno.land/r/tabkeeper/test/" + label)
	if !addr.IsValid() {
		panic("tabkeeper_test: derived invalid address for " + label)
	}
	return addr
}

// assertAbortContains verifies that a revive(...) call captured an abort whose
// message contains want. In Gno v1.8.x, panics crossing a realm boundary become
// aborts and must be caught with the revive() builtin rather than recover().
func assertAbortContains(t *testing.T, rec any, want string) {
	t.Helper()
	if rec == nil {
		t.Fatalf("expected abort containing '%s', but call succeeded", want)
	}
	msg, ok := rec.(string)
	if !ok {
		if err, isErr := rec.(error); isErr {
			msg = err.Error()
		} else {
			t.Fatalf("expected string abort containing '%s', got %v", want, rec)
		}
	}
	if !strings.Contains(msg, want) {
		t.Fatalf("expected abort containing '%s', got '%s'", want, msg)
	}
}

func TestHappyPathSettled(cur realm, t *testing.T) {
	resetState()

	alice := testAddr("alice")
	bob := testAddr("bob")
	carol := testAddr("carol")

	testing.SetRealm(testing.NewUserRealm(alice))
	billID := CreateBill(cross(cur), "Team Dinner", "$90")
	if billID != 1 {
		t.Fatalf("expected bill ID 1, got %d", billID)
	}
	if IsSettled(billID) {
		t.Fatalf("bill with zero shares must not be settled")
	}

	testing.SetRealm(testing.NewUserRealm(alice))
	AddShare(cross(cur), billID, bob, "$30")
	testing.SetRealm(testing.NewUserRealm(alice))
	AddShare(cross(cur), billID, carol, "$30")

	if IsSettled(billID) {
		t.Fatalf("bill with unpaid shares must not be settled")
	}

	// Both members mark their own shares paid.
	testing.SetRealm(testing.NewUserRealm(bob))
	MarkPaid(cross(cur), billID)

	testing.SetRealm(testing.NewUserRealm(carol))
	MarkPaid(cross(cur), billID)

	if IsSettled(billID) {
		t.Fatalf("bill with unconfirmed shares must not be settled")
	}

	// Payer confirms Bob first: still unsettled because Carol is unconfirmed.
	testing.SetRealm(testing.NewUserRealm(alice))
	ConfirmShare(cross(cur), billID, bob)
	if IsSettled(billID) {
		t.Fatalf("bill must not be settled until every share is confirmed")
	}

	midDetail := Render("1")
	if !strings.Contains(midDetail, "Confirmed") || !strings.Contains(midDetail, "Pending Confirmation") {
		t.Fatalf("expected detail render to show Confirmed and Pending Confirmation states, got:\n%s", midDetail)
	}
	if !strings.Contains(midDetail, carol.String()+"` — $30 (marked paid, awaiting payer confirmation)") {
		t.Fatalf("expected Carol in Who Still Owes section, got:\n%s", midDetail)
	}

	// Payer confirms Carol: bill transitions to settled.
	testing.SetRealm(testing.NewUserRealm(alice))
	ConfirmShare(cross(cur), billID, carol)

	if !IsSettled(billID) {
		t.Fatalf("expected IsSettled to return true after all shares are confirmed")
	}
	if !bills[billID-1].Settled {
		t.Fatalf("expected Bill.Settled to be true after all shares are confirmed")
	}

	listView := Render("")
	if !strings.Contains(listView, "Team Dinner") || !strings.Contains(listView, "Settled") {
		t.Fatalf("expected list render to show settled bill, got:\n%s", listView)
	}
	finalDetail := Render("1")
	if !strings.Contains(finalDetail, "Nobody — all shares are confirmed") {
		t.Fatalf("expected detail render to show everyone settled, got:\n%s", finalDetail)
	}
}

func TestDuplicateMemberRejected(cur realm, t *testing.T) {
	resetState()

	alice := testAddr("alice")
	bob := testAddr("bob")

	testing.SetRealm(testing.NewUserRealm(alice))
	billID := CreateBill(cross(cur), "Cabin Rental", "$400")

	testing.SetRealm(testing.NewUserRealm(alice))
	AddShare(cross(cur), billID, bob, "$200")

	testing.SetRealm(testing.NewUserRealm(alice))
	rec := revive(func() {
		AddShare(cross(cur), billID, bob, "$100")
	})
	assertAbortContains(t, rec, "duplicate share")
}

func TestConfirmByNonPayerRejected(cur realm, t *testing.T) {
	resetState()

	alice := testAddr("alice")
	bob := testAddr("bob")
	mallory := testAddr("mallory")

	testing.SetRealm(testing.NewUserRealm(alice))
	billID := CreateBill(cross(cur), "Groceries", "$60")

	testing.SetRealm(testing.NewUserRealm(alice))
	AddShare(cross(cur), billID, bob, "$30")

	testing.SetRealm(testing.NewUserRealm(bob))
	MarkPaid(cross(cur), billID)

	// Member trying to self-confirm must abort.
	testing.SetRealm(testing.NewUserRealm(bob))
	rec := revive(func() {
		ConfirmShare(cross(cur), billID, bob)
	})
	assertAbortContains(t, rec, "only the payer can confirm shares")

	// Unrelated third party trying to confirm must abort.
	testing.SetRealm(testing.NewUserRealm(mallory))
	rec = revive(func() {
		ConfirmShare(cross(cur), billID, bob)
	})
	assertAbortContains(t, rec, "only the payer can confirm shares")
}

func TestConfirmBeforeMarkedPaidRejected(cur realm, t *testing.T) {
	resetState()

	alice := testAddr("alice")
	bob := testAddr("bob")

	testing.SetRealm(testing.NewUserRealm(alice))
	billID := CreateBill(cross(cur), "Concert Tickets", "$120")

	testing.SetRealm(testing.NewUserRealm(alice))
	AddShare(cross(cur), billID, bob, "$60")

	testing.SetRealm(testing.NewUserRealm(alice))
	rec := revive(func() {
		ConfirmShare(cross(cur), billID, bob)
	})
	assertAbortContains(t, rec, "before member marks it paid")
}

func TestAddShareAfterSettlementRejected(cur realm, t *testing.T) {
	resetState()

	alice := testAddr("alice")
	bob := testAddr("bob")
	carol := testAddr("carol")

	testing.SetRealm(testing.NewUserRealm(alice))
	billID := CreateBill(cross(cur), "Lunch", "$40")

	testing.SetRealm(testing.NewUserRealm(alice))
	AddShare(cross(cur), billID, bob, "$20")

	testing.SetRealm(testing.NewUserRealm(bob))
	MarkPaid(cross(cur), billID)

	testing.SetRealm(testing.NewUserRealm(alice))
	ConfirmShare(cross(cur), billID, bob)

	if !IsSettled(billID) {
		t.Fatalf("expected bill to be settled")
	}

	testing.SetRealm(testing.NewUserRealm(alice))
	rec := revive(func() {
		AddShare(cross(cur), billID, carol, "$20")
	})
	assertAbortContains(t, rec, "cannot add share after settlement")
}

func TestValidationAndExtraTransitionGuards(cur realm, t *testing.T) {
	resetState()

	alice := testAddr("alice")
	bob := testAddr("bob")
	carol := testAddr("carol")

	// Empty title / total rejected.
	testing.SetRealm(testing.NewUserRealm(alice))
	rec := revive(func() {
		CreateBill(cross(cur), "   ", "$50")
	})
	assertAbortContains(t, rec, "bill title cannot be empty")

	testing.SetRealm(testing.NewUserRealm(alice))
	rec = revive(func() {
		CreateBill(cross(cur), "Coffee", "")
	})
	assertAbortContains(t, rec, "bill total cannot be empty")

	testing.SetRealm(testing.NewUserRealm(alice))
	billID := CreateBill(cross(cur), "Coffee", "$15")

	// Non-payer cannot add a share.
	testing.SetRealm(testing.NewUserRealm(bob))
	rec = revive(func() {
		AddShare(cross(cur), billID, carol, "$5")
	})
	assertAbortContains(t, rec, "only the payer can add shares")

	// Add Bob's share; Carol (no share) cannot mark paid.
	testing.SetRealm(testing.NewUserRealm(alice))
	AddShare(cross(cur), billID, bob, "$5")

	testing.SetRealm(testing.NewUserRealm(carol))
	rec = revive(func() {
		MarkPaid(cross(cur), billID)
	})
	assertAbortContains(t, rec, "caller has no share")

	// Bob cannot mark paid twice.
	testing.SetRealm(testing.NewUserRealm(bob))
	MarkPaid(cross(cur), billID)

	testing.SetRealm(testing.NewUserRealm(bob))
	rec = revive(func() {
		MarkPaid(cross(cur), billID)
	})
	assertAbortContains(t, rec, "already marked paid")
}

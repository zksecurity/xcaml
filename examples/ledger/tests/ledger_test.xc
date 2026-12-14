use crate::account;
use crate::crypto::hash;

#[test]
fn test_signed_withdraw_and_deposit() {
    let acc = account::new_account("Carol", 500);
    let sig = hash::fingerprint(200, 5);
    match account::signed_withdraw(acc, 200, sig) {
        Ok(after_w) => {
            assert_eq(after_w.balance, 300);
            match account::deposit(after_w, 50) {
                Ok(after_d) => assert_eq(after_d.balance, 350),
                Err(_) => panic("deposit failed"),
            }
        },
        Err(_) => panic("signed_withdraw failed"),
    }
}

#[test]
fn test_bad_signature_rejected() {
    let acc = account::new_account("Dave", 500);
    match account::signed_withdraw(acc, 100, 0) {
        Err(account::InvalidSignature) => (),
        _ => panic("expected InvalidSignature"),
    }
}

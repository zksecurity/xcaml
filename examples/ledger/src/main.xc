use crate::account;
use crate::crypto::hash;
use std::list;

fn main() {
    let alice = account::new_account("Alice", 1000);

    match account::withdraw(alice, 100) {
        Ok(updated) => println("Alice balance after withdraw: " ++ int_to_string(updated.balance)),
        Err(err) => println("Error: " ++ account::format_error(err)),
    }

    let sig = hash::fingerprint(250, 5);
    match account::signed_withdraw(alice, 250, sig) {
        Ok(updated) => println("Signed withdraw ok, balance: " ++ int_to_string(updated.balance)),
        Err(err) => println("Signed withdraw error: " ++ account::format_error(err)),
    }

    match account::withdraw(alice, 5000) {
        Ok(_) => println("Unexpected success"),
        Err(err) => println("Expected rejection: " ++ account::format_error(err)),
    }

    // Explicit closures and std::list higher-order functions
    let amounts = [10, 20, 30, 40];
    let doubled = list::map(amounts, (x) => x * 2);
    let total = list::sum(doubled);
    println("Doubled total: " ++ int_to_string(total));
}

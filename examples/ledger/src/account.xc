use crate::crypto::hash;

pub type Account = {
    name: String,
    balance: Int,
};

pub type TransferError =
    | InsufficientFunds(Int, Int)
    | InvalidAmount
    | InvalidSignature;

// Private helper — inaccessible from other modules (enforced by E0020)
fn has_enough(account: Account, amount: Int) -> Bool {
    account.balance >= amount
}

pub fn new_account(name: String, balance: Int) -> Account {
    {
        name: name,
        balance: balance,
    }
}

pub fn deposit(account: Account, amount: Int) -> Result<Account, TransferError> {
    if amount <= 0 {
        Err(InvalidAmount)
    } else {
        Ok({
            ...account,
            balance: account.balance + amount,
        })
    }
}

pub fn withdraw(account: Account, amount: Int) -> Result<Account, TransferError> {
    if amount <= 0 {
        Err(InvalidAmount)
    } else if !has_enough(account, amount) {
        Err(InsufficientFunds(account.balance, amount))
    } else {
        Ok({
            ...account,
            balance: account.balance - amount,
        })
    }
}

pub fn signed_withdraw(account: Account, amount: Int, sig: Int) -> Result<Account, TransferError> {
    let expected = hash::fingerprint(amount, 5);
    if !hash::verify_tag(expected, sig) {
        Err(InvalidSignature)
    } else {
        withdraw(account, amount)
    }
}

pub fn format_error(err: TransferError) -> String {
    match err {
        InsufficientFunds(have, need) =>
            "insufficient funds: have " ++ int_to_string(have) ++ ", need " ++ int_to_string(need),
        InvalidAmount => "amount must be positive",
        InvalidSignature => "invalid transaction signature",
    }
}

#[test]
fn test_withdraw_ok() {
    let acc = new_account("Alice", 1000);
    match withdraw(acc, 250) {
        Ok(updated) => assert_eq(updated.balance, 750),
        Err(_) => panic("expected Ok"),
    }
}

#[test]
fn test_withdraw_insufficient() {
    let acc = new_account("Bob", 50);
    match withdraw(acc, 100) {
        Err(InsufficientFunds(have, need)) => {
            assert_eq(have, 50);
            assert_eq(need, 100);
        },
        _ => panic("expected InsufficientFunds"),
    }
}

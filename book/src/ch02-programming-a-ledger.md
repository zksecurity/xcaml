# 2. Programming a Typed Ledger

To see how XCaml's pieces fit together, let's build a small multi-module account ledger with records, algebraic data types, explicit errors, and unit tests.

```bash
xcaml new ledger
cd ledger
```

## Defining the Domain Model (`src/account.xc`)

Create `src/account.xc`. Definitions are **private by default**, so we mark exported types and functions with `pub`:

```rust
pub type Account = {
    name: String,
    balance: Int,
};

pub type TransferError =
    | InsufficientFunds(Int, Int)
    | InvalidAmount;

// Private helper: inaccessible outside `crate::account`
fn has_enough(acc: Account, amount: Int) -> Bool {
    acc.balance >= amount
}

pub fn withdraw(acc: Account, amount: Int) -> Result<Account, TransferError> {
    if amount <= 0 {
        Err(InvalidAmount)
    } else if !has_enough(acc, amount) {
        Err(InsufficientFunds(acc.balance, amount))
    } else {
        Ok({
            ...acc,
            balance: acc.balance - amount,
        })
    }
}

pub fn format_error(err: TransferError) -> String {
    match err {
        InsufficientFunds(have, need) =>
            "insufficient funds: have " ++ int_to_string(have) ++ ", need " ++ int_to_string(need),
        InvalidAmount => "amount must be positive",
    }
}
```

Key things to notice:
- `{ ...acc, balance: acc.balance - amount }` creates an updated copy of the immutable record without mutating the original.
- `Result<Account, TransferError>` uses `Ok(v)` and `Err(e)` — errors are ordinary values, never surprise exceptions.
- `match` is **checked for exhaustiveness** at compile time.

## Using the Module from `src/main.xc`

```rust
use crate::account;

fn main() {
    let alice = {
        name: "Alice",
        balance: 1000,
    };

    match account::withdraw(alice, 250) {
        Ok(updated) => println("New balance: " ++ int_to_string(updated.balance)),
        Err(err) => println("Failed: " ++ account::format_error(err)),
    }
}
```

Run `xcaml run`:

```text
New balance: 750
```

Try calling `account::has_enough(alice, 100)` from `src/main.xc` and running `xcaml check` — XCaml stops you with cross-file diagnostic `E0020`, pointing to both the call site and the private declaration in `src/account.xc`.

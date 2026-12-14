# 8. Algebraic Effect Handlers

Because XCaml is built directly on OCaml 5.5, it supports **first-class, zero-macro algebraic effect handlers** powered by OCaml 5's segmented fiber stacks.

Effects let you separate *what* side-effecting operation a function performs from *how* that operation is interpreted — unlocking clean dependency injection, structured logging, resumable state, and lightweight cooperative concurrency without monad transformers or `async`/`await` function coloring.

## Declaring and Performing Effects

Declare an effect with `effect Name(ArgTypes...) -> ReturnType;` and invoke it with `perform(...)`:

```rust
effect Ask() -> Int;
effect Log(String) -> Unit;

fn compute() -> Int {
    let x = perform(Ask());
    perform(Log("received value " ++ int_to_string(x)));
    x * 2
}
```

## Handling Effects and Resuming Continuations

Use `handle expr { ... }` to intercept effects. Each `effect Pat, k => body` arm receives the effect payload and its delimited continuation `k`. Resume the computation by calling `continue(k, value)`:

```rust
fn main() {
    let answer = handle compute() {
        effect Ask(), k => continue(k, 21),
        effect Log(msg), k => {
            println("[LOG] " ++ msg);
            continue(k, ())
        },
    };
    println("Answer: " ++ int_to_string(answer));
}
```

You can also supply a value arm alongside effect arms if you want to transform the final return value of the handled expression. In tests, simply wrap your code in a deterministic `handle` block to mock clocks, network calls, or loggers with zero boilerplate.

/// Standard library `std::chan` — Go-style thread-safe channels backed by
/// OCaml 5.5 multicore Mutex and Condition variables.
///
/// Supports both buffered channels (`capacity > 0`, FIFO ring via two-list queue)
/// and unbuffered synchronous rendezvous channels (`capacity == 0`).

pub type Chan<T> = {
    mu: rt::Mutex,
    not_empty: rt::Cond,
    not_full: rt::Cond,
    handoff_done: rt::Cond,
    capacity: Int,
    mut closed: Bool,
    mut inbox: List<T>,
    mut outbox: List<T>,
    mut count: Int,
    mut waiting_receivers: Int,
    mut slot: Option<T>,
    mut slot_busy: Bool,
    mut slot_from_try: Bool,
};

fn rev_acc<T>(acc: List<T>, xs: List<T>) -> List<T> {
    match xs {
        [] => acc,
        [x, ..tl] => rev_acc(rt::list_cons(x, acc), tl),
    }
}

fn rev_list<T>(xs: List<T>) -> List<T> {
    rev_acc([], xs)
}

fn is_none<T>(opt: Option<T>) -> Bool {
    match opt {
        None => true,
        Some(_) => false,
    }
}

/// Create a new channel with the given buffer capacity.
/// A capacity of `0` (or negative) creates an unbuffered synchronous rendezvous channel.
pub fn make<T>(capacity: Int) -> Chan<T> {
    let cap_val = if capacity < 0 { 0 } else { capacity };
    {
        mu: rt::sync_mutex_new(),
        not_empty: rt::sync_cond_new(),
        not_full: rt::sync_cond_new(),
        handoff_done: rt::sync_cond_new(),
        capacity: cap_val,
        closed: false,
        inbox: [],
        outbox: [],
        count: 0,
        waiting_receivers: 0,
        slot: None,
        slot_busy: false,
        slot_from_try: false,
    }
}

/// Pop the oldest item from a buffered channel (caller must hold `ch.mu`).
fn pop_buffered<T>(ch: Chan<T>) -> Option<T> {
    match ch.outbox {
        [x, ..rest] => {
            ch.outbox = rest;
            ch.count = ch.count - 1;
            Some(x)
        },
        [] => {
            let reversed = rev_list(ch.inbox);
            ch.inbox = [];
            match reversed {
                [x, ..rest] => {
                    ch.outbox = rest;
                    ch.count = ch.count - 1;
                    Some(x)
                },
                [] => None,
            }
        },
    }
}

/// Send a value on the channel, blocking while full (or waiting for a receiver on
/// an unbuffered channel). Returns `Err("send on closed channel")` if closed.
pub fn send<T>(ch: Chan<T>, value: T) -> Result<Unit, String> {
    rt::sync_mutex_protect(ch.mu, () => {
        if ch.capacity == 0 {
            while !ch.closed && ch.slot_busy {
                rt::sync_cond_wait(ch.not_full, ch.mu);
            }
            if ch.closed {
                Err("send on closed channel")
            } else {
                ch.slot_busy = true;
                ch.slot_from_try = false;
                ch.slot = Some(value);
                rt::sync_cond_signal(ch.not_empty);
                while !is_none(ch.slot) && !ch.closed {
                    rt::sync_cond_wait(ch.handoff_done, ch.mu);
                }
                let taken = is_none(ch.slot);
                if !taken {
                    ch.slot = None;
                } else {
                    ()
                };
                ch.slot_busy = false;
                rt::sync_cond_signal(ch.not_full);
                if taken {
                    Ok(())
                } else {
                    Err("send on closed channel")
                }
            }
        } else {
            while !ch.closed && ch.count >= ch.capacity {
                rt::sync_cond_wait(ch.not_full, ch.mu);
            }
            if ch.closed {
                Err("send on closed channel")
            } else {
                ch.inbox = rt::list_cons(value, ch.inbox);
                ch.count = ch.count + 1;
                rt::sync_cond_signal(ch.not_empty);
                Ok(())
            }
        }
    })
}

/// Non-blocking send: returns `Ok(true)` if the value was sent, `Ok(false)` if
/// the channel is full (or unbuffered with no waiting receiver), or `Err(...)` if closed.
pub fn try_send<T>(ch: Chan<T>, value: T) -> Result<Bool, String> {
    rt::sync_mutex_protect(ch.mu, () => {
        if ch.closed {
            Err("send on closed channel")
        } else if ch.capacity == 0 {
            if !ch.slot_busy && ch.waiting_receivers > 0 {
                ch.slot_busy = true;
                ch.slot_from_try = true;
                ch.slot = Some(value);
                rt::sync_cond_signal(ch.not_empty);
                Ok(true)
            } else {
                Ok(false)
            }
        } else if ch.count >= ch.capacity {
            Ok(false)
        } else {
            ch.inbox = rt::list_cons(value, ch.inbox);
            ch.count = ch.count + 1;
            rt::sync_cond_signal(ch.not_empty);
            Ok(true)
        }
    })
}

/// Receive a value from the channel, blocking while empty and open.
/// Returns `None` once the channel is closed and all buffered items have been drained.
pub fn recv<T>(ch: Chan<T>) -> Option<T> {
    rt::sync_mutex_protect(ch.mu, () => {
        if ch.capacity == 0 {
            while is_none(ch.slot) && !ch.closed {
                ch.waiting_receivers = ch.waiting_receivers + 1;
                rt::sync_cond_wait(ch.not_empty, ch.mu);
                ch.waiting_receivers = ch.waiting_receivers - 1;
            }
            match ch.slot {
                Some(v) => {
                    ch.slot = None;
                    if ch.slot_from_try {
                        ch.slot_from_try = false;
                        ch.slot_busy = false;
                        rt::sync_cond_signal(ch.not_full);
                    } else {
                        rt::sync_cond_signal(ch.handoff_done);
                    };
                    Some(v)
                },
                None => None,
            }
        } else {
            while ch.count == 0 && !ch.closed {
                rt::sync_cond_wait(ch.not_empty, ch.mu);
            }
            if ch.count == 0 {
                None
            } else {
                let item = pop_buffered(ch);
                rt::sync_cond_signal(ch.not_full);
                item
            }
        }
    })
}

/// Non-blocking receive: returns `Some(v)` if an item is immediately available,
/// or `None` if empty or closed.
pub fn try_recv<T>(ch: Chan<T>) -> Option<T> {
    rt::sync_mutex_protect(ch.mu, () => {
        if ch.capacity == 0 {
            match ch.slot {
                Some(v) => {
                    ch.slot = None;
                    if ch.slot_from_try {
                        ch.slot_from_try = false;
                        ch.slot_busy = false;
                        rt::sync_cond_signal(ch.not_full);
                    } else {
                        rt::sync_cond_signal(ch.handoff_done);
                    };
                    Some(v)
                },
                None => None,
            }
        } else if ch.count == 0 {
            None
        } else {
            let item = pop_buffered(ch);
            rt::sync_cond_signal(ch.not_full);
            item
        }
    })
}

/// Close the channel and wake all blocked senders and receivers.
/// Closing an already-closed channel is a safe no-op.
pub fn close<T>(ch: Chan<T>) -> Unit {
    rt::sync_mutex_protect(ch.mu, () => {
        if !ch.closed {
            ch.closed = true;
            rt::sync_cond_broadcast(ch.not_empty);
            rt::sync_cond_broadcast(ch.not_full);
            rt::sync_cond_broadcast(ch.handoff_done);
        } else {
            ()
        }
    })
}

/// Return `true` if the channel has been closed.
pub fn is_closed<T>(ch: Chan<T>) -> Bool {
    rt::sync_mutex_protect(ch.mu, () => ch.closed)
}

/// Return the number of items currently buffered in the channel.
pub fn len<T>(ch: Chan<T>) -> Int {
    rt::sync_mutex_protect(ch.mu, () => ch.count)
}

/// Return the buffer capacity of the channel (`0` for unbuffered channels).
pub fn cap<T>(ch: Chan<T>) -> Int {
    ch.capacity
}

fn drain_acc<T>(ch: Chan<T>, acc: List<T>) -> List<T> {
    match recv(ch) {
        Some(v) => drain_acc(ch, rt::list_cons(v, acc)),
        None => rev_list(acc),
    }
}

/// Receive all remaining items until the channel closes and return them in FIFO order.
pub fn drain<T>(ch: Chan<T>) -> List<T> {
    drain_acc(ch, [])
}

/// Standard library `std::collections` — HashMap & HashSet.

pub type HashMap<K, V> = rt::HashMap<K, V>;

pub fn new_map<K, V>() -> HashMap<K, V> { rt::map_new() }
pub fn insert<K, V>(m: HashMap<K, V>, k: K, v: V) -> Unit { rt::map_insert(m, k, v) }
pub fn get<K, V>(m: HashMap<K, V>, k: K) -> Option<V> { rt::map_get(m, k) }
pub fn contains<K, V>(m: HashMap<K, V>, k: K) -> Bool { rt::map_contains(m, k) }
pub fn remove<K, V>(m: HashMap<K, V>, k: K) -> Unit { rt::map_remove(m, k) }
pub fn length<K, V>(m: HashMap<K, V>) -> Int { rt::map_length(m) }
pub fn keys<K, V>(m: HashMap<K, V>) -> List<K> { rt::map_keys(m) }
pub fn entries<K, V>(m: HashMap<K, V>) -> List<(K, V)> { rt::map_entries(m) }

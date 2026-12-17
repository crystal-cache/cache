# Changelog

## [...]

## 1.2.1

* Add `cleanup` to `MemoryStore` and `FileStore` to remove expired entries without waiting for a read. [PR #52](https://github.com/crystal-cache/cache/pull/52)

## 1.2.0

* Make `FileStore#keys` discover entries written by other instances by persisting original keys; older entries remain readable but must be rewritten to appear in key listings
* Preserve the original entry expiration when incrementing or decrementing counters in `MemoryStore` and `FileStore`
* Fix concurrent access races in shared `MemoryStore` and `FileStore` instances, including lost `increment`/`decrement` updates and unsafe key iteration https://github.com/crystal-cache/cache/pull/51
* Prevent partially written `FileStore` entries from being read by writing to temporary files and atomically renaming them
* Handle files disappearing during `FileStore` reads, deletes, and clears

## 1.1.0

* Harden `FileStore` key handling by storing entries under SHA256-derived filenames
* Make `FileStore#delete` return `false` for missing keys
* Make `FileStore#clear` safe when the cache directory does not exist
* **breaking change** Make `NullStore` fully stateless: `exists?` always returns `false` and `delete` always returns `false`
* Clarify shared store return values
* Fix documentation examples and minor wording issues

## 1.0.0

* **breaking change** Simplified store interface: `Store(K, V)` → `Store(V)` where keys are always strings https://github.com/crystal-cache/cache/pull/44
* Implement compression for `FileStore` https://github.com/crystal-cache/cache/pull/42

## 0.15.1

* Return only non-expired keys in the cache https://github.com/crystal-cache/cache/pull/41

## 0.15.0

* Refine spec in https://github.com/crystal-cache/cache/pull/36
* Do not use sleep in specs in https://github.com/crystal-cache/cache/pull/37
* Add add a type annotation for expires_in in https://github.com/crystal-cache/cache/pull/39 (fixes https://github.com/crystal-cache/cache/issues/38)

## 0.14.0

* **breaking change** underlying cache implementations must implement `delete_impl` and `exists_impl` methods instead of `delete` and `exists?` accordingly
* **breaking change** Added `namespace` property to `Cache::Store`. It can be used by underlying cache implementations for keys with namespace
* Logging `delete` method

## 0.13.0

* Store keys as the actual key datatype, not String. by @rymiel in https://github.com/crystal-cache/cache/pull/29

## 0.12.1

* Internal changes

## 0.12.0

* **breaking change** Split Redis and Memcached stores out into their own shards

## 0.11.1

* Internal changes

## 0.11.0

* Add logging

## 0.10.0

* Allow to set `false` as a value
* Fix `MemoryStore` and `FileStore` with generic types values
* Add `Store#exists?` to check if the cache contains an entry for the given key.
* Add `Store#increment` and `Store#decrement` for integer values in the cache.

## 0.9.0

* Ignore `compress` options for other then `MemoryStore(String, String)`
* Fix `MemoryStore(K, V)` can store any serializable Crystal object.

## 0.8.0

* Crystal 0.35.0 support

## 0.7.0

* Crystal 0.34.0 support

## 0.6.0

* Crystal 0.32.0 support

## 0.5.0

* Allow `Redis::PooledClient` in `RedisStore`
* Compress data with Zlib in `MemoryStore`

## 0.4.0

* Crystal 0.30 support
* Use latest Redis and Memcached shards

## 0.3.0

* Crystal 0.27 support

## 0.2.1

* Use crystal-redis 2.1.0

## 0.2.0

* add `.clear` method which deletes all entries from the cache.

## 0.1.0

* Crystal 0.26 support
* Add `FileStore` which stores everything on the filesystem
* Add method to delete an entry in the cache
* Bug fixes and other improvements

## 0.0.7

* Memcached support

## 0.0.6

* Crystal 0.25 support

## 0.0.5

* Add NullStore - store implementation which doesn't actually store anything

## 0.0.4

* Redis support improvements

## 0.0.3

* Redis support

## 0.0.2

* Add expires in

## 0.0.1

* Initial release

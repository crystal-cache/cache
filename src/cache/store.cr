require "mutex"
require "./entry"

module Cache
  # An abstract cache store class.
  #
  # There are multiple cache store implementations,
  # each having its own additional features.
  #
  # See the classes
  # under the `/src/cache/stores` directory, e.g.
  # All implementations should support `write`, `read`, `fetch`, `delete`, `exists?`, and `clear`.
  abstract struct Store(V)
    @keys : Set(String) = Set(String).new
    @mutex : Mutex = Mutex.new(:reentrant)
    @namespace : String? = nil
    @expires_in : Time::Span = Time::Span::ZERO

    # Returns only non-expired keys in the cache.
    def keys : Set(String)
      @mutex.synchronize { @keys.to_a }.select { |key| exists?(key) }.to_set
    end

    # Returns all keys in the cache, including expired ones (for internal use).
    private def all_keys : Set(String)
      @keys
    end

    # Fetches data from the cache, using the given `key`. If there is data in the cache
    # with the given `key`, then that data is returned.
    #
    # If there is no such data in the cache, then a `block` will be passed the `key`
    # and executed in the event of a cache miss.
    # Setting `:expires_in` will set an expiration time on the cache.
    # All caches support auto-expiring content after a specified number of seconds.
    # This value can be specified as an option to the constructor (in which case all entries will be affected),
    # or it can be supplied to the `fetch` or `write` method to affect just one entry.
    #
    # ```
    # cache = Cache::MemoryStore(String).new(expires_in: 1.hours)
    # # Set a lower value for one entry
    # cache.fetch("today", expires_in: 10.minutes) do
    #   Time.utc.day_of_week.to_s
    # end
    # ```
    def fetch(key : String, *, expires_in = @expires_in, &)
      value = read(key)
      return value unless value.nil?

      value = yield

      write(key, value, expires_in: expires_in)
      value
    end

    # :nodoc:
    def fetch(key : String)
      read(key)
    end

    # Writes the `value` to the cache, with the `key`, and returns the value.
    #
    # Optional `expires_in` will set an expiration time on the `key`.
    #
    # Options are passed to the underlying cache implementation.
    def write(key : String, value : V, *, expires_in = @expires_in)
      key = namespace_key(key)

      instrument(:write, key) do
        write_impl(key, value, expires_in: expires_in)
      end

      value
    end

    # Reads data from the cache, using the given `key`.
    #
    # If there is data in the cache with the given `key`, then that data is returned.
    # Otherwise, `nil` is returned.
    def read(key : String)
      key = namespace_key(key)

      instrument(:read, key) do
        read_impl(key)
      end
    end

    def delete(key : String) : Bool
      key = namespace_key(key)

      instrument(:delete, key) do
        delete_impl(key)
      end
    end

    def exists?(key : String) : Bool
      key = namespace_key(key)

      instrument(:exists, key) do
        exists_impl(key)
      end
    end

    private def instrument(operation, key, &)
      Log.debug { "Cache #{operation}: #{key}" }

      yield
    end

    # Implementation of writing an entry.
    private abstract def write_impl(key : String, value : V, *, expires_in)

    # Implementation of reading an entry.
    # Returns the entry, if it existed, `nil` otherwise.
    private abstract def read_impl(key : String)

    # Deletes an entry in the cache. Returns `true` if an entry is deleted.
    #
    # Options are passed to the underlying cache implementation.
    private abstract def delete_impl(key : String) : Bool

    # Returns true if the cache contains an entry for the given key.
    #
    # Options are passed to the underlying cache implementation.
    private abstract def exists_impl(key : String) : Bool

    # Deletes all entries from the cache.
    #
    # Options are passed to the underlying cache implementation.
    abstract def clear

    # Preemptively removes expired entries from the cache.
    #
    # Subclasses can override this to reclaim memory or disk space.
    def cleanup
    end

    private def clear_keys
      @mutex.synchronize { all_keys.clear }
    end

    # Increment an integer value in the cache.
    #
    # Returns the updated value, or `nil` when the key is missing or not an integer.
    def increment(key : String, amount = 1)
      @mutex.synchronize do
        if num = read(key)
          return unless num.is_a?(Int)

          num += amount
          write_counter(key, num)
          num
        end
      end
    end

    # Decrement an integer value in the cache.
    #
    # Returns the updated value, or `nil` when the key is missing or not an integer.
    def decrement(key : String, amount = 1)
      @mutex.synchronize do
        if num = read(key)
          return unless num.is_a?(Int)

          num -= amount
          write_counter(key, num)
          num
        end
      end
    end

    # Stores can override this to preserve counter expiration. Called with @mutex held.
    private def write_counter(key : String, value : V)
      write(key, value)
    end

    private def namespace_key(key : String) : String
      if @namespace
        "#{@namespace}:#{key}"
      else
        key
      end
    end
  end
end

require "./stores/*"

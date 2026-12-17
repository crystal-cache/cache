require "../store"

module Cache
  # A cache store implementation which stores everything into memory in the
  # same process.
  #
  # Cached data are compressed by default for String values. To turn off compression, pass `compress: false` to the initializer.
  #
  # ```
  # cache = Cache::MemoryStore(String).new(expires_in: 1.minute)
  # cache.fetch("today") do
  #   Time.utc.day_of_week.to_s
  # end
  # ```
  struct MemoryStore(V) < Store(V)
    def initialize(@expires_in : Time::Span, @compress : Bool = true)
      @cache = {} of String => Entry(V)
    end

    private def write_impl(key : String, value : V, *, expires_in = @expires_in)
      {% if V == String %}
        value = Cache::DataCompressor.deflate(value) if @compress
      {% end %}

      @mutex.synchronize do
        @cache[key] = Entry(V).new(value, expires_in)
        all_keys << key
      end
    end

    private def write_counter(key : String, value : V)
      key = namespace_key(key)

      instrument(:write, key) do
        entry = @cache[key]
        @cache[key] = Entry(V).new(value, expires_at: entry.expires_at)
      end
    end

    private def read_impl(key : String)
      value = @mutex.synchronize do
        if entry = @cache[key]?
          if entry.expired?
            delete_impl(key)

            nil
          else
            entry.value
          end
        end
      end

      return if value.nil?

      {% if V == String %}
        value = Cache::DataCompressor.inflate(value) if @compress
      {% end %}

      value
    end

    private def delete_impl(key : String) : Bool
      @mutex.synchronize do
        all_keys.delete(key)

        @cache.delete(key).nil? ? false : true
      end
    end

    private def exists_impl(key : String) : Bool
      @mutex.synchronize do
        if entry = @cache[key]?
          if entry.expired?
            delete_impl(key)

            false
          else
            true
          end
        else
          false
        end
      end
    end

    def clear
      @mutex.synchronize do
        clear_keys

        @cache.clear
      end
    end

    # Preemptively removes expired entries from the cache.
    def cleanup
      @mutex.synchronize do
        @cache.reject! do |key, entry|
          expired = entry.expired?
          all_keys.delete(key) if expired
          expired
        end
      end

      nil
    end
  end
end

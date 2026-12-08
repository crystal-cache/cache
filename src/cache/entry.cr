require "yaml"

module Cache
  # Used to represent cache entries. Cache entries have a value, and expiration time.
  struct Entry(V)
    include YAML::Serializable

    @expires_at : Time

    getter value : V
    getter expires_at
    getter key : String? = nil

    def initialize(@value : V, expires_in : Time::Span = Time::Span::ZERO, *, @key : String? = nil)
      @expires_at = Time.utc + expires_in
    end

    def initialize(@value : V, *, @expires_at : Time, @key : String? = nil)
    end

    # Checks if the entry is expired.
    def expired?
      @expires_at && @expires_at <= Time.utc
    end
  end
end

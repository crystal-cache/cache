require "../store"
require "file_utils"
require "digest/sha256"

module Cache
  private struct EntryMetadata
    include YAML::Serializable

    getter expires_at : Time
    getter key : String? = nil

    def expired?
      @expires_at <= Time.utc
    end
  end

  # A cache store implementation which stores everything on the filesystem.
  #
  # Cached data are not compressed by default for String values. To enable compression, pass `compress: true` to the initializer.
  #
  # ```
  # cache_path = "#{__DIR__}/cache"
  # store = Cache::FileStore(String).new(expires_in: 12.hours, cache_path: cache_path)
  # store.fetch("today") do
  #   Time.utc.day_of_week.to_s
  # end
  # ```
  struct FileStore(V) < Store(V)
    EXCLUDED_DIRS = [".", ".."]

    private LOCK_FILENAME  = ".cache.lock"
    private ENTRY_FILENAME = /\A[0-9a-f]{64}\z/

    property cache_path

    def initialize(@expires_in : Time::Span, @cache_path : String, @compress : Bool = false)
    end

    def keys : Set(String)
      @mutex.synchronize do
        files = begin
          Dir.children(@cache_path)
        rescue File::NotFoundError
          [] of String
        end

        files.each do |name|
          next unless ENTRY_FILENAME.matches?(name)

          file = File.join(@cache_path, name)
          if entry = entry_from_file(file)
            if key = entry.key
              all_keys << key if file == key_file(key)
            end
          end
        end

        super
      end
    end

    private def write_impl(key : String, value : V, *, expires_in = @expires_in)
      {% if V == String %}
        value = Cache::DataCompressor.deflate(value) if @compress
      {% end %}

      @mutex.synchronize do
        write_entry(key, Entry(V).new(value, expires_in, key: key))
      end
    end

    private def write_counter(key : String, value : V)
      key = namespace_key(key)

      instrument(:write, key) do
        if entry = entry_for(key)
          write_entry(key, Entry(V).new(value, expires_at: entry.expires_at, key: key))
        end
      end
    end

    private def write_entry(key : String, entry : Entry(V))
      file = key_file(key)

      ensure_cache_path(File.dirname(file))
      tmp_file = "#{file}.#{Random::Secure.hex(8)}.tmp"
      begin
        File.write(tmp_file, entry.to_yaml)
        with_cache_dir_lock do
          File.rename(tmp_file, file)
        end
      rescue ex
        begin
          File.delete(tmp_file)
        rescue File::NotFoundError
        end
        raise ex
      end

      all_keys << key
    end

    private def read_impl(key : String)
      value = @mutex.synchronize do
        if entry = entry_for(key)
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
        File.delete(key_file(key))
        true
      rescue File::NotFoundError
        false
      end
    end

    private def exists_impl(key : String) : Bool
      @mutex.synchronize do
        if entry = entry_for(key)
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

        return unless Dir.exists?(cache_path)

        root_dirs = begin
          Dir.entries(cache_path)
        rescue File::NotFoundError
          return
        end

        root_dirs = root_dirs.reject do |entry|
          EXCLUDED_DIRS.includes?(entry) || entry == LOCK_FILENAME
        end

        root_dirs.each do |entry|
          path = File.join(cache_path, entry)
          begin
            FileUtils.rm_r(path)
          rescue File::NotFoundError
          end
        end
      end
    end

    # Preemptively removes expired entries from the cache directory.
    def cleanup
      @mutex.synchronize do
        files = begin
          Dir.children(@cache_path)
        rescue File::NotFoundError
          clear_keys
          return
        end

        files.each do |name|
          next unless ENTRY_FILENAME.matches?(name)

          file = File.join(@cache_path, name)
          entry = entry_metadata_from_file(file)
          next unless entry && entry.expired?

          delete_expired_entry(file)
        end

        all_keys.reject! { |key| !File.exists?(key_file(key)) }
      end

      nil
    end

    private def delete_expired_entry(file : String)
      with_cache_dir_lock do
        if entry = entry_metadata_from_file(file)
          return unless entry.expired?

          begin
            File.delete(file)
          rescue File::NotFoundError
          end

          if key = entry.key
            all_keys.delete(key)
          end
        end
      end
    rescue File::NotFoundError
    end

    private def entry_for(key : String)
      entry_from_file(key_file(key))
    end

    private def entry_from_file(file : String)
      Entry(V).from_yaml(File.read(file))
    rescue File::NotFoundError
      nil
    end

    private def entry_metadata_from_file(file : String)
      EntryMetadata.from_yaml(File.read(file))
    rescue File::NotFoundError | YAML::ParseException
      nil
    end

    private def with_cache_dir_lock(&)
      File.open(File.join(@cache_path, LOCK_FILENAME), "a") do |lock|
        lock.flock_exclusive { yield }
      end
    end

    # Make sure a file path's directories exist.
    private def ensure_cache_path(path)
      FileUtils.mkdir_p(path) unless Dir.exists?(path)
    end

    private def key_file(key : String)
      File.join(@cache_path, Digest::SHA256.hexdigest(key))
    end
  end
end

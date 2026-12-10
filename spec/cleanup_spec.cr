require "./spec_helper"

struct Cache::FileStore(V)
  class_property before_cleanup_delete : Proc(String, Nil)? = nil

  private def delete_expired_entry(file : String)
    if callback = Cache::FileStore(V).before_cleanup_delete
      Cache::FileStore(V).before_cleanup_delete = nil
      callback.call(file)
    end

    previous_def
  end
end

describe "Cache::Store#cleanup" do
  context Cache::MemoryStore do
    it "removes expired entries from memory while preserving non-expired entries" do
      freeze do |time|
        store = Cache::MemoryStore(String).new(1.hour)
        store.write("expired", "value", expires_in: 1.second)
        store.write("live", "value", expires_in: 10.minutes)

        Timecop.travel(time + 2.seconds)
        store.cleanup.should be_nil

        # Travel back before the original deadline to verify eager eviction rather than lazy expiration on read
        Timecop.travel(time)
        store.read("expired").should be_nil
        store.read("live").should eq("value")
        store.keys.should eq(Set{"live"})
      end
    end

    it "is a no-op on an empty store" do
      store = Cache::MemoryStore(String).new(1.hour)

      store.cleanup.should be_nil
      store.keys.should be_empty
    end
  end

  context Cache::FileStore do
    cache_path = File.join(Dir.tempdir, "cache-cleanup-#{Random::Secure.hex(8)}")

    after_each do
      FileUtils.rm_rf(cache_path)
    end

    it "deletes expired files on disk while keeping live files intact" do
      freeze do |time|
        store = Cache::FileStore(String).new(1.hour, cache_path)
        store.write("expired", "value", expires_in: 1.second)
        store.write("live", "value", expires_in: 10.minutes)

        expired_file = File.join(cache_path, Digest::SHA256.hexdigest("expired"))
        live_file = File.join(cache_path, Digest::SHA256.hexdigest("live"))

        Timecop.travel(time + 2.seconds)
        store.cleanup.should be_nil

        File.exists?(expired_file).should be_false
        File.exists?(live_file).should be_true
        store.keys.should eq(Set{"live"})
      end
    end

    it "removes expired entries from other instances and legacy entries without key metadata" do
      freeze do |time|
        writer = Cache::FileStore(String).new(1.hour, cache_path)
        cleaner = Cache::FileStore(String).new(1.hour, cache_path)

        writer.write("other_expired", "value", expires_in: 1.second)
        writer.write("other_live", "value", expires_in: 10.minutes)

        legacy_file = File.join(cache_path, Digest::SHA256.hexdigest("legacy"))
        File.write(legacy_file, Cache::Entry(String).new("value", 1.second).to_yaml)

        Timecop.travel(time + 2.seconds)
        cleaner.cleanup.should be_nil

        File.exists?(File.join(cache_path, Digest::SHA256.hexdigest("other_expired"))).should be_false
        File.exists?(legacy_file).should be_false
        File.exists?(File.join(cache_path, Digest::SHA256.hexdigest("other_live"))).should be_true
        cleaner.keys.should eq(Set{"other_live"})
      end
    end

    it "leaves temporary and unrelated files untouched" do
      freeze do |time|
        store = Cache::FileStore(String).new(1.hour, cache_path)
        store.write("expired", "value", expires_in: 1.second)

        tmp_file = File.join(cache_path, "#{Digest::SHA256.hexdigest("pending")}.tmp")
        unrelated_file = File.join(cache_path, "unrelated")
        File.write(tmp_file, "incomplete YAML: [")
        File.write(unrelated_file, "not a cache entry")

        Timecop.travel(time + 2.seconds)
        store.cleanup.should be_nil

        File.exists?(tmp_file).should be_true
        File.exists?(unrelated_file).should be_true
      end
    end

    it "is a safe no-op when the cache directory does not exist" do
      store = Cache::FileStore(String).new(1.hour, cache_path)

      store.cleanup.should be_nil
      store.keys.should be_empty
    end

    it "cleans up directories containing entries of different value types" do
      freeze do |time|
        int_store = Cache::FileStore(Int32).new(1.hour, cache_path)
        string_store = Cache::FileStore(String).new(1.hour, cache_path)
        compressed_store = Cache::FileStore(String).new(1.hour, cache_path, compress: true)

        int_store.write("int_expired", 1, expires_in: 1.second)
        int_store.write("int_live", 42, expires_in: 10.minutes)
        string_store.write("str_expired", "stale", expires_in: 1.second)
        string_store.write("str_live", "live", expires_in: 10.minutes)
        compressed_store.write("compressed_expired", "stale compressed", expires_in: 1.second)
        compressed_store.write("compressed_live", "live compressed", expires_in: 10.minutes)

        Timecop.travel(time + 2.seconds)
        int_store.cleanup.should be_nil

        File.exists?(File.join(cache_path, Digest::SHA256.hexdigest("int_expired"))).should be_false
        File.exists?(File.join(cache_path, Digest::SHA256.hexdigest("str_expired"))).should be_false
        File.exists?(File.join(cache_path, Digest::SHA256.hexdigest("compressed_expired"))).should be_false
        File.exists?(File.join(cache_path, Digest::SHA256.hexdigest("int_live"))).should be_true
        File.exists?(File.join(cache_path, Digest::SHA256.hexdigest("str_live"))).should be_true
        File.exists?(File.join(cache_path, Digest::SHA256.hexdigest("compressed_live"))).should be_true
        int_store.read("int_live").should eq(42)
        string_store.read("str_live").should eq("live")
        compressed_store.read("compressed_live").should eq("live compressed")

        int_store.write("int_expired_2", 7, expires_in: 1.second)
        string_store.write("str_expired_2", "stale 2", expires_in: 1.second)
        Timecop.travel(time + 4.seconds)
        string_store.cleanup.should be_nil

        File.exists?(File.join(cache_path, Digest::SHA256.hexdigest("int_expired_2"))).should be_false
        File.exists?(File.join(cache_path, Digest::SHA256.hexdigest("str_expired_2"))).should be_false
        int_store.read("int_live").should eq(42)
        string_store.read("str_live").should eq("live")
        compressed_store.read("compressed_live").should eq("live compressed")
      end
    end

    it "preserves an entry replaced concurrently between cleanup read and delete" do
      freeze do |time|
        cleaner = Cache::FileStore(String).new(1.hour, cache_path)
        writer = Cache::FileStore(String).new(1.hour, cache_path)

        cleaner.write("foo", "stale", expires_in: 1.second)
        Timecop.travel(time + 2.seconds)

        replaced = false
        Cache::FileStore(String).before_cleanup_delete = ->(_file : String) do
          writer.write("foo", "fresh", expires_in: 10.minutes)
          replaced = true
          nil
        end

        begin
          cleaner.cleanup.should be_nil
        ensure
          Cache::FileStore(String).before_cleanup_delete = nil
        end

        replaced.should be_true
        File.exists?(File.join(cache_path, Digest::SHA256.hexdigest("foo"))).should be_true
        writer.read("foo").should eq("fresh")
        cleaner.read("foo").should eq("fresh")
        cleaner.keys.should eq(Set{"foo"})
      end
    end
  end

  context Cache::NullStore do
    it "is a no-op and works through Cache::Store(V)" do
      cache_path = File.join(Dir.tempdir, "cache-cleanup-poly-#{Random::Secure.hex(8)}")

      begin
        stores = [
          Cache::MemoryStore(String).new(1.hour).as(Cache::Store(String)),
          Cache::FileStore(String).new(1.hour, cache_path).as(Cache::Store(String)),
          Cache::NullStore(String).new(1.hour).as(Cache::Store(String)),
        ]

        stores.each do |store|
          store.cleanup.should be_nil
        end
      ensure
        FileUtils.rm_rf(cache_path)
      end
    end
  end
end

require "./spec_helper"

describe "FileStore persisted keys" do
  cache_path = File.join(Dir.tempdir, "cache-keys-#{Random::Secure.hex(8)}")

  after_each do
    FileUtils.rm_rf(cache_path)
  end

  it "lists keys written by another instance, including after its own writes" do
    first = Cache::FileStore(String).new(1.hour, cache_path)
    second = Cache::FileStore(String).new(1.hour, cache_path)
    keys = ["../nested/key", "", "ключ"]

    keys.each { |key| first.write(key, "value") }
    second.keys.should eq(keys.to_set)

    first.write("later", "value")
    second.write("local", "value")
    second.keys.should eq((keys + ["later", "local"]).to_set)
  end

  it "excludes expired and deleted entries and reflects clears from another instance" do
    freeze do |time|
      first = Cache::FileStore(String).new(1.hour, cache_path)
      second = Cache::FileStore(String).new(1.hour, cache_path)
      first.write("expired", "value", expires_in: 1.second)
      first.write("deleted", "value")
      first.write("live", "value")
      second.keys.size.should eq(3)

      first.delete("deleted")
      Timecop.travel(time + 2.seconds)
      second.keys.should eq(Set{"live"})

      first.clear
      second.keys.should be_empty
    end
  end

  it "returns no keys when the directory does not exist" do
    store = Cache::FileStore(String).new(1.hour, cache_path)
    store.keys.should be_empty
  end

  it "ignores temporary files and unrelated files" do
    store = Cache::FileStore(String).new(1.hour, cache_path)
    store.write("live", "value")
    File.write(File.join(cache_path, "#{Digest::SHA256.hexdigest("pending")}.tmp"), "incomplete YAML: [")
    File.write(File.join(cache_path, "unrelated"), "not a cache entry")

    Cache::FileStore(String).new(1.hour, cache_path).keys.should eq(Set{"live"})
  end

  it "reads legacy entries without key metadata and lists them after rewriting" do
    store = Cache::FileStore(String).new(1.hour, cache_path)
    Dir.mkdir_p(cache_path)
    file = File.join(cache_path, Digest::SHA256.hexdigest("legacy"))
    File.write(file, Cache::Entry(String).new("value", 1.hour).to_yaml)

    store.read("legacy").should eq("value")
    store.keys.should be_empty
    store.write("legacy", "updated")
    Cache::FileStore(String).new(1.hour, cache_path).keys.should eq(Set{"legacy"})
  end

  it "preserves key metadata during counter updates" do
    store = Cache::FileStore(Int32).new(1.hour, cache_path)
    store.write("counter", 1)
    store.increment("counter")
    store.decrement("counter")

    Cache::FileStore(Int32).new(1.hour, cache_path).keys.should eq(Set{"counter"})
  end
end

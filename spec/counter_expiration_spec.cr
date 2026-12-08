require "./spec_helper"

describe "counter expiration" do
  {% for store_type in ["MemoryStore", "FileStore"] %}
    context {{ store_type }} do
      [2.seconds, 10.seconds].each do |expires_in|
        it "preserves a #{expires_in} expiration when updating counters" do
          cache_path = File.join(Dir.tempdir, "cache-counter-expiration-#{Random::Secure.hex(8)}")

          begin
            freeze do |time|
              {% if store_type == "FileStore" %}
                store = Cache::{{ store_type.id }}(Int32).new(expires_in: 5.seconds, cache_path: cache_path)
              {% else %}
                store = Cache::{{ store_type.id }}(Int32).new(expires_in: 5.seconds)
              {% end %}

              store.write("increment", 1, expires_in: expires_in)
              store.write("decrement", 1, expires_in: expires_in)

              Timecop.travel(time + 1.second)
              store.increment("increment").should eq(2)
              store.decrement("decrement").should eq(0)

              Timecop.travel(time + expires_in - 1.millisecond)
              store.read("increment").should eq(2)
              store.read("decrement").should eq(0)

              Timecop.travel(time + expires_in)
              store.read("increment").should be_nil
              store.read("decrement").should be_nil
            end
          ensure
            FileUtils.rm_rf(cache_path)
          end
        end
      end
    end
  {% end %}
end

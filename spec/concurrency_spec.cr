require "./spec_helper"
require "file_utils"

{% if Fiber.has_constant?("ExecutionContext") %}
  private PARALLEL_CONTEXT = Fiber::ExecutionContext::Parallel.new("cache-concurrency-spec", 4)
{% end %}

private def run_parallel(workers : Int32 = 4, &block : Int32 ->) : Nil
  done = Channel(Exception?).new(workers)
  worker = ->(worker_id : Int32) do
    block.call(worker_id)
    done.send(nil)
rescue ex
  done.send(ex)
  end

  workers.times do |worker_id|
    {% if Fiber.has_constant?("ExecutionContext") %}
      PARALLEL_CONTEXT.spawn { worker.call(worker_id) }
    {% else %}
      spawn { worker.call(worker_id) }
    {% end %}
  end

  first_error : Exception? = nil
  workers.times do
    if ex = done.receive
      first_error ||= ex
    end
  end

  if ex = first_error
    raise ex
  end
end

describe Cache do
  context "concurrency" do
    context Cache::MemoryStore do
      it "handles parallel read, write, fetch, exists?, keys, delete, cleanup, and clear" do
        [false, true].each do |compress|
          store = Cache::MemoryStore(String).new(expires_in: 1.minute, compress: compress)

          run_parallel(4) do |worker_id|
            200.times do |i|
              key = "key-#{i % 16}"
              case i % 8
              when 0
                store.write(key, "val-#{worker_id}-#{i}")
              when 1
                store.read(key)
              when 2
                store.fetch(key) { "fetched-#{worker_id}-#{i}" }
              when 3
                store.exists?(key)
              when 4
                store.keys
              when 5
                store.delete(key)
              when 6
                store.cleanup
              else
                store.clear if i % 49 == 0
              end
            end
          end
        end
      end

      it "performs atomic increment and decrement under parallel access" do
        store = Cache::MemoryStore(Int32).new(expires_in: 1.minute)
        store.write("counter", 0)

        run_parallel(4) do
          250.times do
            store.increment("counter")
          end
        end
        store.read("counter").should eq(1000)

        run_parallel(4) do
          250.times do
            store.decrement("counter")
          end
        end
        store.read("counter").should eq(0)
      end

      it "supports nested store operations inside fetch without deadlocking" do
        store = Cache::MemoryStore(String).new(expires_in: 1.minute)

        value = store.fetch("outer") do
          store.write("inner", "nested-value")
          inner = store.read("inner")
          "outer:#{inner}"
        end

        value.should eq("outer:nested-value")
        store.read("outer").should eq("outer:nested-value")
      end
    end

    context Cache::FileStore do
      it "handles parallel read, write, fetch, exists?, keys, delete, cleanup, and clear" do
        [false, true].each do |compress|
          cache_path = File.join(Dir.tempdir, "cache-concurrency-#{Random::Secure.hex(8)}")
          Dir.mkdir_p(cache_path)

          begin
            store = Cache::FileStore(String).new(expires_in: 1.minute, cache_path: cache_path, compress: compress)

            run_parallel(4) do |worker_id|
              60.times do |i|
                key = "key-#{i % 8}"
                case i % 8
                when 0
                  store.write(key, "val-#{worker_id}-#{i}")
                when 1
                  store.read(key)
                when 2
                  store.fetch(key) { "fetched-#{worker_id}-#{i}" }
                when 3
                  store.exists?(key)
                when 4
                  store.keys
                when 5
                  store.delete(key)
                when 6
                  store.cleanup
                else
                  store.clear if i % 21 == 0
                end
              end
            end
          ensure
            FileUtils.rm_rf(cache_path)
          end
        end
      end

      it "performs atomic increment and decrement under parallel access" do
        cache_path = File.join(Dir.tempdir, "cache-concurrency-inc-#{Random::Secure.hex(8)}")
        Dir.mkdir_p(cache_path)

        begin
          store = Cache::FileStore(Int32).new(expires_in: 1.minute, cache_path: cache_path)
          store.write("counter", 0)

          run_parallel(4) do
            50.times do
              store.increment("counter")
            end
          end
          store.read("counter").should eq(200)

          run_parallel(4) do
            50.times do
              store.decrement("counter")
            end
          end
          store.read("counter").should eq(0)
        ensure
          FileUtils.rm_rf(cache_path)
        end
      end
    end

    context Cache::NullStore do
      it "handles parallel operations safely" do
        store = Cache::NullStore(String).new(expires_in: 1.minute)

        run_parallel(4) do |worker_id|
          100.times do |i|
            key = "key-#{i % 10}"
            store.write(key, "val-#{worker_id}")
            store.read(key).should be_nil
            store.exists?(key).should be_false
            store.delete(key).should be_false
            store.clear
          end
        end
      end
    end
  end
end

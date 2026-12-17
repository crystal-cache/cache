require "compress/zlib"

module Cache
  module DataCompressor
    extend self

    def deflate(data : String) : String
      io = IO::Memory.new

      writer = Compress::Zlib::Writer.new(io)
      begin
        writer.print(data)
      ensure
        writer.close
      end

      # base64-encode the compressed data to make it printable
      Base64.encode(io.to_s)
    end

    def inflate(data : String) : String
      encoded_data = Base64.decode_string(data)

      io = IO::Memory.new(encoded_data.to_slice)

      reader = Compress::Zlib::Reader.new(io)
      begin
        reader.gets_to_end
      ensure
        reader.close
      end
    end
  end
end

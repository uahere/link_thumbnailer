# frozen_string_literal: true

require 'forwardable'

module LinkThumbnailer
  class Response
    extend Forwardable

    # +raw_body+ lets the caller pass the body explicitly, e.g. '' for a
    # response whose body was deliberately not downloaded.
    def initialize(response, raw_body = response.body)
      @response = response
      @raw_body = raw_body.to_s
    end

    def charset
      @charset ||= extract_charset
    end

    def body
      @body ||= extract_body
    end

    def_delegators :@response, :header, :code

    private

    def extract_charset
      content_type = @response['Content-Type'] || ''
      m = content_type.match(/charset=([\w-]+)/)
      (m && m[1]) || @raw_body.scrub =~ /<meta[^>]*charset\s*=\s*["']?(.+?)["' >]/i && $1 || ''
    end

    def extract_body
      should_convert_body_to_utf8? ? convert_encoding_to_utf8(@raw_body, charset) : @raw_body
    end

    def should_convert_body_to_utf8?
      charset != '' && charset != 'utf-8'
    end

    def convert_encoding_to_utf8(body, from)
      Encoding::Converter.new(from, 'utf-8').convert(body)
    rescue EncodingError
      body
    end
  end
end

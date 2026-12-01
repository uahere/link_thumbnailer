# frozen_string_literal: true

require 'link_thumbnailer/model'

module LinkThumbnailer
  module Models
    class HttpResponse < ::LinkThumbnailer::Model

      # Content types we download and parse as a document. A missing
      # Content-Type is treated as HTML too: plenty of real sites omit it.
      PARSEABLE_TYPE = %r{\A(text/html|application/html|application/xhtml\+xml|application/xml|text/xml|text/plain)\z}.freeze

      attr_reader :code, :headers, :body

      # Whether a response with these headers should have its body read
      # and parsed (as opposed to a direct file link: PDF, archive, image...).
      def self.parseable?(content_type, content_disposition = nil)
        return false if content_disposition.to_s.match?(/attachment/i)

        mime = mime_type(content_type)
        mime.empty? || mime.match?(PARSEABLE_TYPE)
      end

      def self.mime_type(content_type)
        content_type.to_s.split(';').first.to_s.strip.downcase
      end

      def initialize(http_response)
        @code = http_response.code
        @headers = http_response.header.to_hash
        @body = http_response.body
      end

      def content_type
        Array(headers['content-type'] || headers['Content-Type']).first
      end

      def content_disposition
        Array(headers['content-disposition'] || headers['Content-Disposition']).first
      end

      def mime_type
        self.class.mime_type(content_type)
      end

      def image?
        mime_type.start_with?('image/')
      end

      def html?
        self.class.parseable?(content_type, content_disposition)
      end

    end
  end
end
